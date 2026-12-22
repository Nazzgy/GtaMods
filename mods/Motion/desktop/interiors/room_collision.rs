//! Pair interior props with isolated box primitives in the stock interior's collision.
#[path = "instance.rs"]
mod instance;
use glam::{Mat4, Vec3};
use or_io::container::rpf::{Rpf9Form, Rpf9Sections};
use or_io::gta6::hash::{name_hash32, name_hash64};
use or_io::gta6::headerless::{
    self, Bound, BoundHolder, BoundReshape, ChildBound, Primitive, delete_bound_primitive,
    reshape_bound_body,
};
use or_world_gta6::interior::Child;
use or_world_gta6::motion_rooms::{Mesh, Plan, Support, Volume, placement};
use or_world_gta6::stream::pick::Bodies;
use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

type Piece = (usize, usize);
type Result<T> = std::result::Result<T, String>;
type Corners = [Vec3; 8];
const TOLERANCE: f32 = 0.005;

// The first four box vertices are alternate corners. The opposites of
// vertices 1, 2 and 3 are the three neighbours of vertex 0.
fn inside(b: &Corners, point: Vec3) -> bool {
    let edges = [b[5] - b[0], b[6] - b[0], b[7] - b[0]];
    let basis = glam::Mat3::from_cols(edges[0], edges[1], edges[2]);
    let local = basis.inverse() * (point - b[0]);
    let margin = Vec3::splat(TOLERANCE) / Vec3::from_array(edges.map(Vec3::length));
    local.is_finite()
        && margin.is_finite()
        && local.cmpge(-margin).all()
        && local.cmple(Vec3::ONE + margin).all()
}

fn extent<'a>(boxes: impl Iterator<Item = &'a Corners>) -> (Vec3, Vec3) {
    boxes.flatten().fold(
        (Vec3::splat(f32::INFINITY), Vec3::splat(f32::NEG_INFINITY)),
        |(lo, hi), &p| (lo.min(p), hi.max(p)),
    )
}

// Keep each arm of a composite separate. Corners 0 and 4 are opposite,
// and corners 5..7 share edges with corner zero.
fn coarse_volume(b: &Corners, to_world: Mat4) -> Option<Volume> {
    let centre = to_world.transform_point3((b[0] + b[4]) * 0.5);
    let axes = [5, 6, 7].map(|i| to_world.transform_vector3((b[i] - b[0]) * 0.5));
    Volume::new(centre, axes)
}

// Only retain connected, extended faces of the stock building. Short
// stair panels and ramps require additional evidence from actual treads.
fn structural_face(points: [Vec3; 3], neighbours: [u16; 3]) -> bool {
    let [a, b, c] = points;
    let cross = (b - a).cross(c - a);
    let Some(normal) = cross.try_normalize() else {
        return false;
    };
    neighbours.iter().any(|&i| i != u16::MAX)
        && cross.length() >= 0.3
        && (normal.z >= 0.999 || normal.z.abs() <= 0.01)
        && [b - a, c - b, a - c]
            .iter()
            .any(|e| e.truncate().length() >= 2.)
}

// A narrow stair side or ramp is only eligible near a flight of at least
// three equally spaced tread levels. Keep the actual bounded face.
fn beside_steps(tri: [Vec3; 3], treads: &[[Vec3; 3]]) -> bool {
    let [a, b, c] = tri;
    let Some(n) = (b - a).cross(c - a).try_normalize() else {
        return false;
    };
    if n.z.abs() > 0.01 && !(0.60..0.95).contains(&n.z.abs()) {
        return false;
    }
    let low = a.z.min(b.z).min(c.z);
    let high = a.z.max(b.z).max(c.z);
    let mut levels = Vec::new();
    for floor in treads {
        let z = floor[0].z;
        if z < low - 1.10 || z > high + 0.1 {
            continue;
        }
        if floor.iter().any(|p| {
            [(a, b), (b, c), (c, a)].into_iter().any(|(u, v)| {
                let edge = (v - u).truncate();
                let q = (*p - u).truncate();
                let t = (q.dot(edge) / edge.length_squared().max(1e-8)).clamp(0., 1.);
                (q - edge * t).length_squared() <= 0.13 * 0.13
            })
        }) {
            levels.push(z);
        }
    }
    levels.sort_by(f32::total_cmp);
    levels.dedup_by(|a, b| (*a - *b).abs() < 0.03);
    levels.windows(3).any(|s| {
        (0.10..=0.35).contains(&(s[1] - s[0])) && ((s[2] - s[1]) - (s[1] - s[0])).abs() < 0.015
    })
}

// Several short triangles can close the side of a staircase. Require all
// their vertices to follow one sloped edge of the verified stair ramp.
fn step_end(tri: [Vec3; 3], ramps: &[[Vec3; 3]]) -> bool {
    let [a, b, c] = tri;
    let Some(n) = (b - a).cross(c - a).try_normalize() else {
        return false;
    };
    if n.z.abs() > 0.01 {
        return false;
    }
    ramps.iter().any(|&[a, b, c]| {
        [(a, b), (b, c), (c, a)].into_iter().any(|(u, v)| {
            let edge = (v - u).truncate();
            if (v.z - u.z).abs() < 0.3 || edge.length() < 0.5 {
                return false;
            }
            tri.iter().all(|p| {
                let q = (*p - u).truncate();
                let t = (q.dot(edge) / edge.length_squared()).clamp(0., 1.);
                (q - edge * t).length() <= 0.02
                    && p.z >= u.z.min(v.z) - 0.02
                    && p.z <= u.z.max(v.z) + 0.02
            })
        })
    })
}

fn on_floor(p: Vec3, [a, b, c]: [Vec3; 3]) -> bool {
    let n = (b - a).cross(c - a).normalize_or_zero();
    n.z >= 0.999
        && (p - a).dot(n).abs() <= 0.015
        && [(a, b), (b, c), (c, a)]
            .into_iter()
            .all(|(start, end)| (end - start).cross(p - start).dot(n) >= 0.)
}

// Thin floor fixtures are not floors. Require an actual stock box seated
// on a floor and corroborate its top with triangles of an unremoved mesh.
fn floor_detail(b: &Corners, world: Mat4, faces: &[[Vec3; 3]]) -> Option<Corners> {
    let points = b.map(|p| world.transform_point3(p));
    let (lo, hi) = extent(std::iter::once(&points));
    let height = hi.z - lo.z;
    let base = ((lo + hi) * 0.5).with_z(lo.z);
    ((0.01..=0.08).contains(&height)
        && (hi - lo).truncate().length() < 0.75
        && points
            .iter()
            .filter(|p| (p.z - hi.z).abs() <= 0.001)
            .count()
            == 4
        && points
            .iter()
            .filter(|p| (p.z - lo.z).abs() <= 0.001)
            .count()
            == 4
        && faces.iter().any(|&face| on_floor(base, face)))
    .then_some(points)
}

fn covers_detail(b: &Corners, tri: [Vec3; 3]) -> bool {
    let top = b.iter().map(|p| p.z).fold(f32::NEG_INFINITY, f32::max);
    let [a, b1, c] = tri;
    (b1 - a).cross(c - a).length() > 0.00001
        && tri
            .iter()
            .all(|&p| (p.z - top).abs() <= TOLERANCE && inside(b, p))
}

// Only send the actual top triangles reached by downward probes. Do not
// spend the room's support budget on the rest of a detailed mesh.
fn probes_top(volume: Volume, [a, b, c]: [Vec3; 3]) -> bool {
    let [o, x, y, z] = volume.parts();
    let axes = [x, y, z];
    let n = (b - a).cross(c - a).normalize_or_zero();
    (0..3).any(|i| {
        let d = axes[i];
        if d.z.abs() <= 0.75 * d.length() {
            return false;
        }
        let u = axes[(i + 1) % 3] * 0.64;
        let v = axes[(i + 2) % 3] * 0.64;
        [o, o + u + v, o - u - v, o + u - v, o - u + v]
            .into_iter()
            .any(|origin| {
                let t = n.dot(a - origin) / n.dot(d);
                t.abs() <= 1. + 0.04 / d.length() && on_floor(origin + d * t, [a, b, c])
            })
    })
}

// A railing is a long, thin upright panel seated on retained floor faces.
// Test both ends and the middle. Preserve its exact axes, including signs.
fn rail(b: &Corners, to_world: Mat4, faces: &[[Vec3; 3]]) -> Option<Support> {
    let [centre, a, b, d] = coarse_volume(b, to_world)?.parts();
    let mut axes = [a, b, d];
    axes.sort_by(|x, y| x.length_squared().total_cmp(&y.length_squared()));
    let [thin, up, long] = axes;
    if !(0.012..=0.1).contains(&thin.length())
        || !(0.375..=0.65).contains(&up.length())
        || long.length() < 1.5
        || up.normalize().z.abs() < 0.999
        || long.normalize().z.abs() > 0.01
        || thin.normalize().z.abs() > 0.01
        || thin
            .normalize()
            .dot(long.normalize().cross(up.normalize()))
            .abs()
            < 0.9991
    {
        return None;
    }
    let base = centre - up * up.z.signum();
    if ![-0.95, 0., 0.95]
        .into_iter()
        .all(|t| faces.iter().any(|&face| on_floor(base + long * t, face)))
    {
        return None;
    }
    Some(Support::Box([centre, thin, long, up]))
}

fn projected_radius(axes: [Vec3; 3], direction: Vec3) -> f32 {
    axes.iter().map(|axis| axis.dot(direction).abs()).sum()
}

// Require the fixture's centre and a substantial part of its solid to
// extend beyond the target on at least one of the target's face normals.
fn separate_fixture(volume: Volume, fixture: Support) -> bool {
    let Support::Box([origin, u, v, w]) = fixture else {
        return false;
    };
    let [centre, a, b, d] = volume.parts();
    [a.cross(b), b.cross(d), d.cross(a)]
        .into_iter()
        .any(|axis| {
            let n = axis.normalize();
            let gap = (origin - centre).dot(n).abs() - projected_radius([a, b, d], n);
            gap > TOLERANCE && gap + projected_radius([u, v, w], n) > 0.1
        })
}

// Separating axes for a probe volume and a retained triangle or box. Include
// the 35 mm ray lead, but require a horizontal span beyond the selected prop.
fn overlaps(volume: Volume, support: Support, margin: f32) -> bool {
    let [centre, a, b, d] = volume.parts();
    let axes = [a, b, d];
    let (edges, tangent) = match support {
        Support::Triangle([u, v, w]) => {
            let edges = [v - u, w - v, u - w];
            let longest = edges
                .into_iter()
                .max_by(|a, b| {
                    a.truncate()
                        .length_squared()
                        .total_cmp(&b.truncate().length_squared())
                })
                .unwrap();
            (edges, longest.truncate().extend(0.))
        }
        Support::Box([_, thin, long, up]) => ([thin, long, up], long * 2.),
    };
    let span = tangent.length();
    // Faces with a span below 2 m only enter via the stair check above.
    if span >= 2. && span < 2. * projected_radius(axes, tangent / span) + 0.5 {
        return false;
    }
    let separate = |direction: Vec3| {
        let Some(n) = direction.try_normalize() else {
            return false;
        };
        let r = projected_radius(axes, n) + margin;
        match support {
            Support::Triangle(points) => {
                let distances = points.map(|p| (p - centre).dot(n));
                distances.iter().all(|&s| s > r) || distances.iter().all(|&s| s < -r)
            }
            Support::Box([origin, ..]) => {
                (origin - centre).dot(n).abs() > r + projected_radius(edges, n)
            }
        }
    };
    let normals = |[x, y, z]: [Vec3; 3]| [x.cross(y), y.cross(z), z.cross(x)];
    !normals(axes).into_iter().any(separate)
        && !normals(edges).into_iter().any(separate)
        && !axes
            .iter()
            .any(|a| edges.iter().any(|&b| separate(a.cross(b))))
}

// A coarse, dedicated group can have a second representation made of thin
// panels in several shared geometries. Require a complete matching envelope.
// The inside of an L-shaped counter is empty, so never use its AABB alone.
fn include_detail(
    links: &mut BTreeMap<u32, Vec<Piece>>,
    authored: &std::collections::BTreeSet<u32>,
    boxes: &BTreeMap<Piece, Corners>,
    unavailable: &std::collections::BTreeSet<Piece>,
) {
    let groups: Vec<_> = links
        .iter()
        .filter(|(slot, _)| authored.contains(slot))
        .map(|(&slot, ids)| {
            let volumes = ids.iter().map(|k| &boxes[k]).collect::<Vec<_>>();
            (slot, volumes)
        })
        .collect();
    let mut additional = BTreeMap::<u32, Vec<Piece>>::new();
    for (id, points) in boxes {
        if unavailable.contains(id) {
            continue;
        }
        let mut owners = groups
            .iter()
            .filter(|(_, group)| points.iter().all(|&p| group.iter().any(|b| inside(b, p))));
        if let (Some((slot, _)), None) = (owners.next(), owners.next()) {
            additional.entry(*slot).or_default().push(*id);
        }
    }
    for (slot, volumes) in groups {
        let Some(details) = additional.remove(&slot) else {
            continue;
        };
        if details.len() < 2 {
            continue;
        }
        let (lo, hi) = extent(volumes.into_iter());
        let (min, max) = extent(details.iter().map(|id| &boxes[id]));
        if (min - lo).abs().max_element() > TOLERANCE || (max - hi).abs().max_element() > TOLERANCE
        {
            continue;
        }
        // Never take a floor plate from another geometry at the base.
        if details
            .iter()
            .any(|id| boxes[id].iter().all(|v| v.z < lo.z + 0.08))
        {
            continue;
        }
        links.get_mut(&slot).unwrap().extend(details);
    }
}

struct Source {
    name: String,
    shared: bool,
    sys: u32,
    bytes: Rpf9Sections,
}

impl Source {
    fn parse(data: &[u8], word: u64, name: u32) -> Result<Self> {
        let invalid = "Kolize neodpovídá budově nebo verzi hry.";
        let n = data.iter().position(|&b| b == b'\n').ok_or(invalid)?;
        let label = &data[..n];
        let shared = label.starts_with(b"@");
        let stem = label.strip_prefix(b"@").unwrap_or(label);
        let header = data.get(n + 1..n + 17).ok_or(invalid)?;
        let bytes = &data[n + 17..];
        let sys = u32::from_le_bytes(header[8..12].try_into().unwrap());
        if stem.is_empty()
            || word == 0
            || bytes.is_empty()
            || !stem.iter().all(|b| b.is_ascii_alphanumeric() || *b == b'_')
            || name_hash64(stem) != word
            || name_hash32(stem) != name
            || header[..8] != word.to_le_bytes()
            || sys & 15 != 2
            || header[12..] != 15u32.to_le_bytes()
            || bytes.len() != (sys & 0x7ffffff0) as usize
            || bytes.len() > 32 << 20
        {
            return Err(invalid.into());
        }
        Ok(Self {
            name: String::from_utf8(stem.to_vec()).map_err(|_| invalid)?,
            shared,
            sys,
            bytes: Rpf9Sections {
                form: Rpf9Form::BlockMapped,
                virtual_section: bytes.to_vec(),
                physical: Vec::new(),
            },
        })
    }

    fn load(game: &Path, reader: &Path, word: u64, name: u32) -> Result<Self> {
        let mut command = Command::new(reader);
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x08000000);
        }
        let output = command
            .arg("--bounds")
            .arg(game)
            .arg(name.to_string())
            .output()
            .map_err(|e| e.to_string())?;
        if !output.status.success() {
            return Err("Nenašel se jednoznačný soubor kolizí budovy.".into());
        }
        Self::parse(&output.stdout, word, name)
    }

    fn edit(&self, pieces: &[Piece], private: Option<instance::Placement>) -> Result<Vec<u8>> {
        if self.shared != private.is_some()
            || private.is_some_and(|p| {
                p.original_word != name_hash64(self.name.as_bytes())
                    || p.stem().eq_ignore_ascii_case(&self.name)
            })
        {
            return Err("Sdílený soubor kolizí vyžaduje ověřené umístění interiéru.".into());
        }
        let mut work = self.bytes.clone();
        let mut expected = read(&work)?;
        let mut ordered = pieces.to_vec();
        ordered.sort_unstable();
        ordered.dedup();
        if ordered.is_empty() || ordered.len() != pieces.len() {
            return Err("Nejednoznačné kolize.".into());
        }
        let mut compacted = false;
        // A geometry has to retain at least one primitive. A dedicated group
        // consisting solely of the selected boxes can leave as a whole instead.
        for group in ordered.chunk_by(|a, b| a.0 == b.0).rev() {
            let child = group[0].0;
            let Some(Ok(ChildBound::Geometry(g))) = expected
                .children
                .get_mut(child)
                .and_then(|c| c.bound.as_mut())
            else {
                return Err("Nečitelná geometrie.".into());
            };
            if group
                .iter()
                .any(|&(_, i)| !matches!(g.primitives.get(i), Some(Primitive::Box(_))))
            {
                return Err("Neočekávaný tvar.".into());
            }
            if group.len() == g.primitives.len() {
                headerless::delete_bound_child(&mut expected, child).map_err(|e| e.to_string())?;
                reshape_bound_body(
                    &mut work,
                    BoundHolder::Bound,
                    &BoundReshape::DeleteChild { child },
                )
                .map_err(|e| e.to_string())?;
                compacted = true;
                continue;
            }
            // Independently edit the decoded reference for comparison after serialization.
            for &(_, primitive) in group.iter().rev() {
                delete_bound_primitive(g, primitive).map_err(|e| e.to_string())?;
                reshape_bound_body(
                    &mut work,
                    BoundHolder::Bound,
                    &BoundReshape::DeletePrimitive { child, primitive },
                )
                .map_err(|e| e.to_string())?;
            }
        }
        if compacted {
            let mut fitted = read(&work)?;
            headerless::fit_composite_box(&mut fitted).map_err(|e| e.to_string())?;
            headerless::write_bound(&mut work.virtual_section, &fitted)
                .map_err(|e| e.to_string())?;
        }
        // Uncompressed RSC8, same version and allocation bit. Only the system section is present.
        if work.virtual_section.len() != self.bytes.virtual_section.len()
            || !work.physical.is_empty()
        {
            return Err("Velikost kolizní sekce se změnila.".into());
        }
        let size =
            work.virtual_section
                .len()
                .next_multiple_of(if work.virtual_section.len() > 65536 {
                    65536
                } else {
                    16
                });
        let mut out = Vec::with_capacity(16 + size);
        for word in [
            0x38435352u32,
            0x1f2f,
            (self.sys & 0x8000000f) | size as u32,
            15,
        ] {
            out.extend(word.to_le_bytes());
        }
        out.extend(work.virtual_section);
        out.resize(16 + size, 0);
        let got = headerless::read_bound(&out[16..]).map_err(|e| e.to_string())?;
        verify(&expected, &got)?;
        Ok(out)
    }
}

fn read(data: &Rpf9Sections) -> Result<Bound> {
    let b = BoundHolder::Bound.read(data).map_err(|e| e.to_string())?;
    if b.children.iter().any(|c| !matches!(c.bound, Some(Ok(_)))) {
        return Err("Část kolizí nelze načíst.".into());
    }
    Ok(b)
}

fn verify(expected: &Bound, got: &Bound) -> Result<()> {
    let bad = "Kontrola původních povrchů po úpravě selhala.";
    if expected.children.len() != got.children.len()
        || expected.box_min != got.box_min
        || expected.box_max != got.box_max
        || expected.bvh.is_some() != got.bvh.is_some()
    {
        return Err(bad.into());
    }
    for (a, b) in expected.children.iter().zip(&got.children) {
        if a.flags != b.flags || a.matrix != b.matrix || a.material_id != b.material_id {
            return Err(bad.into());
        }
        match (&a.bound, &b.bound) {
            (Some(Ok(ChildBound::Geometry(x))), Some(Ok(ChildBound::Geometry(y)))) => {
                if x.vertices != y.vertices
                    || x.primitives != y.primitives
                    || x.material_ids != y.material_ids
                    || x.primitive_materials != y.primitive_materials
                    || x.unknown_shapes != y.unknown_shapes
                    || x.bvh.is_some() != y.bvh.is_some()
                {
                    return Err(bad.into());
                }
            }
            (Some(Ok(x)), Some(Ok(y))) if format!("{x:?}") == format!("{y:?}") => {}
            _ => return Err(bad.into()),
        }
    }
    Ok(())
}

struct Candidate {
    slot: u32,
    from_room: Mat4,
    mesh: Mesh,
}

impl Candidate {
    fn new(plan: &Plan, child: &Child, mesh: Mesh) -> Self {
        let world = placement(child);
        Self {
            slot: child.slot,
            from_room: (plan.building.own * world).inverse(),
            mesh,
        }
    }

    fn fits(&self, corners: &[Vec3; 8]) -> bool {
        let mut min = Vec3::splat(f32::INFINITY);
        let mut max = -min;
        for &p in corners {
            let v = self.from_room.transform_point3(p);
            if !v.is_finite() {
                return false;
            }
            min = min.min(v);
            max = max.max(v);
        }
        // Work in the child's oriented frame, not the broad world sphere.
        let (low, high) = (self.mesh.low, self.mesh.high);
        let size = high - low;
        let slack = Vec3::splat(0.06);
        size.is_finite()
            && size.min_element() > 0.08
            && size.z > 0.15
            && size.max_element() < 4.5
            && min.cmpge(low - slack).all()
            && max.cmple(high + slack).all()
            && ((max - min) / size).min_element() >= 0.60
            && ((max + min - high - low).abs() / size).max_element() < 0.35
    }

    // Using a neighbour as evidence needs a tighter test than proposing an
    // edit. Require all eight distinct model corners in the original frame.
    fn exact_box(&self, corners: &Corners, to_world: Mat4) -> Option<Support> {
        let mut mask = 0u8;
        for &p in corners {
            let q = self.from_room.transform_point3(p);
            let lo = (q - self.mesh.low).abs();
            let hi = (q - self.mesh.high).abs();
            if !q.is_finite() || lo.min(hi).max_element() > TOLERANCE {
                return None;
            }
            mask |= 1 << hi.cmplt(lo).bitmask();
        }
        let [centre, a, b, d] = coarse_volume(corners, to_world)?.parts();
        (mask == 255
            && a.normalize().dot(b.normalize().cross(d.normalize())).abs() > 0.999
            && [5, 6, 7]
                .into_iter()
                .all(|i| to_world.transform_vector3(corners[i] - corners[0]).length() >= 0.02))
        .then_some(Support::Box([centre, a, b, d]))
    }

    // Bespoke meshes authored around the building pivot can share the full
    // local extents of one isolated collision group. Never apply this rule to
    // translated props, embedded triangles, or a box that also holds a floor.
    fn authored_group(&self, low: Vec3, high: Vec3) -> bool {
        let size = high - low;
        self.from_room.transform_point3(Vec3::ZERO).length() < 0.002
            && self.mesh.name.to_ascii_lowercase().contains("_bespoke_")
            && size.max_element() < 5.
            && size.min_element() > 0.12
            && (self.mesh.low - low).abs().max_element() < 0.005
            && (self.mesh.high - high).abs().max_element() < 0.005
    }

    fn structural(&self) -> bool {
        let label = self.mesh.name.to_ascii_lowercase();
        [
            "shell", "floor", "wall", "stairs", "pillar", "ceiling", "roof", "door", "window",
            "frame", "portal",
        ]
        .iter()
        .any(|token| label.contains(token))
    }
}

pub struct Analysis {
    source: Source,
    private: Option<instance::Placement>,
    hide_points: BTreeMap<u32, Vec3>,
    volumes: BTreeMap<u32, Vec<Volume>>,
    retained: Vec<Support>,
    fixtures: Vec<(u32, Support)>,
    details: Vec<(u32, [Vec3; 3])>,
    links: BTreeMap<u32, Vec<Piece>>,
    pub labels: HashMap<u64, String>,
    authored: std::collections::BTreeSet<u32>,
    node: (u32, u32),
}

impl Analysis {
    pub fn inspect(bodies: &Bodies, node: (u32, u32), game: &Path, reader: &Path) -> Result<Self> {
        let plan = Plan::read(bodies, node)?;
        let map = bodies.read_install(node.0).map_err(|e| e.to_string())?.map;
        let word = map
            .entities
            .get(node.1 as usize)
            .filter(|e| e.interior)
            .ok_or("Chybí interiér.")?
            .archetype_word;
        let source = Source::load(game, reader, word, plan.building.name)?;
        let private = source
            .shared
            .then(|| instance::Placement::from_map(&map, node, &source.name))
            .transpose()?;
        let bound = read(&source.bytes)?;
        let meshes = plan.meshes(|_| true);
        let mut volumes = plan.model_volumes(&meshes);
        let mut labels = HashMap::new();
        let mut candidates = Vec::new();
        for c in &plan.building.children {
            if let Some(info) = meshes.get(&c.model) {
                if !info.name.is_empty() {
                    labels.insert(c.word, info.name.clone());
                }
                // Protected siblings still participate in ambiguity detection.
                candidates.push(Candidate::new(&plan, c, info.clone()));
            }
        }
        let mut links = BTreeMap::<u32, Vec<Piece>>::new();
        let mut fixtures = Vec::new();
        let mut boxes = BTreeMap::new();
        let mut faces = Vec::new();
        let mut short_faces = Vec::new();
        let to_world = plan.building.own.inverse();
        let mut unavailable = std::collections::BTreeSet::new();
        let mut authored = std::collections::BTreeSet::new();
        for (ci, child) in bound.children.iter().enumerate() {
            let Some(Ok(ChildBound::Geometry(g))) = &child.bound else {
                continue;
            };
            if g.bvh.is_none() || g.primitives.is_empty() || !g.unknown_shapes.is_empty() {
                continue;
            }
            let matrix = Mat4::from_cols_array_2d(&child.matrix);
            let local_group = matrix.x_axis.truncate() == Vec3::X
                && matrix.y_axis.truncate() == Vec3::Y
                && matrix.z_axis.truncate() == Vec3::Z
                && matrix.w_axis.truncate() == Vec3::ZERO
                && g.primitives.len() <= 16
                && g.primitives.iter().all(|p| matches!(p, Primitive::Box(_)));
            let (lo, hi) = (Vec3::from(g.box_min), Vec3::from(g.box_max));
            for (pi, prim) in g.primitives.iter().enumerate() {
                if let Primitive::Triangle {
                    vertices,
                    neighbours,
                    ..
                } = prim
                {
                    // The decoded vertex indices were range-checked by read_bound.
                    let points = vertices.map(|i| {
                        let point = matrix.transform_point3(Vec3::from(g.vertices[i as usize]));
                        to_world.transform_point3(point)
                    });
                    if structural_face(points, *neighbours) {
                        faces.push(points);
                    } else if neighbours.iter().any(|&i| i != u16::MAX) {
                        short_faces.push(points);
                    }
                    continue;
                }
                let Primitive::Box(v) = prim else {
                    continue;
                };
                let mut corners = [Vec3::ZERO; 8];
                for (i, &id) in v.iter().enumerate() {
                    let point = g.vertices.get(id as usize).ok_or("Neplatný vrchol.")?;
                    corners[i] = matrix.transform_point3(Vec3::from(*point));
                }
                let half = corners[..4].iter().copied().sum::<Vec3>() * 0.5;
                for i in 0..4 {
                    corners[4 + i] = half - corners[i];
                }
                boxes.insert((ci, pi), corners);
                let group = local_group.then_some((lo, hi));
                if candidates.iter().any(|c| {
                    c.fits(&corners) || group.is_some_and(|(lo, hi)| c.authored_group(lo, hi))
                }) {
                    unavailable.insert((ci, pi));
                }
                if let Some(c) = owner(&candidates, &corners, group) {
                    if plan
                        .child(c.slot)
                        .is_some_and(|p| plan.blocked(p).is_none())
                    {
                        if !c.fits(&corners) {
                            authored.insert(c.slot);
                        } else if let Some(shape) = c.exact_box(&corners, to_world) {
                            fixtures.push((c.slot, shape));
                        }
                        links.entry(c.slot).or_default().push((ci, pi));
                    }
                }
            }
        }
        // A dedicated group must match in full. An ambiguous member vetoes the group.
        links.retain(|slot, pieces| {
            !authored.contains(slot)
                || pieces.iter().all(|&(i, _)| {
                    matches!(&bound.children[i].bound,Some(Ok(ChildBound::Geometry(g))) if
                g.primitives.len()==pieces.iter().filter(|(j,_)|i==*j).count())
                })
        });
        // The entity's pivot may lie outside its drawable. Centre the hide
        // on a coarse box, while keeping handle lookup at the real origin.
        let mut hide_points = BTreeMap::new();
        for (&slot, parts) in &links {
            if !authored.contains(&slot) {
                continue;
            }
            // Probe the original coarse shapes, before include_detail adds
            // duplicate panels from shared geometries. Fail the complete slot
            // if even one arm has an unusable transform.
            let group = parts
                .iter()
                .map(|id| coarse_volume(&boxes[id], to_world))
                .collect::<Option<Vec<_>>>();
            volumes.insert(slot, group.unwrap_or_default());
            let Some(corners) = parts.iter().map(|id| &boxes[id]).max_by(|a, b| {
                a[0].distance_squared(a[4])
                    .total_cmp(&b[0].distance_squared(b[4]))
            }) else {
                continue;
            };
            let point = to_world.transform_point3((corners[0] + corners[4]) * 0.5);
            let word = plan.child(slot).unwrap().word;
            if point.is_finite()
                && !plan.building.children.iter().any(|c| {
                    c.word == word && c.slot != slot && point.distance(c.centre) <= c.radius + 0.1
                })
            {
                hide_points.insert(slot, point);
            }
        }
        include_detail(&mut links, &authored, &boxes, &unavailable);
        fixtures.retain(|(slot, _)| {
            !authored.contains(slot) && links.get(slot).is_some_and(|group| group.len() == 1)
        });
        // Exclude even ambiguous and currently unselected prop matches. The
        // same analysis must remain safe after changing the selection.
        unavailable.extend(links.values().flatten().copied());
        let low: Vec<_> = boxes
            .iter()
            .filter(|(id, _)| !unavailable.contains(*id))
            .filter_map(|(_, b)| floor_detail(b, to_world, &faces))
            .collect();
        let mut details = Vec::new();
        if !low.is_empty() {
            for candidate in &candidates {
                let name = candidate.mesh.name.to_ascii_lowercase();
                if !name.ends_with(".#dr")
                    || !["shell", "structure", "floor"]
                        .iter()
                        .any(|s| name.contains(s))
                {
                    continue;
                }
                let child = plan.child(candidate.slot).unwrap();
                plan.visit_opaque_tops(child, |tri| {
                    if low.iter().any(|b| covers_detail(b, tri)) {
                        details.push((child.slot, tri));
                    }
                });
            }
        }
        let mut retained: Vec<_> = boxes
            .iter()
            .filter(|(id, _)| !unavailable.contains(*id))
            .filter_map(|(_, b)| rail(b, to_world, &faces))
            .collect();
        let treads: Vec<_> = faces
            .iter()
            .copied()
            .filter(|[a, b, c]| {
                let normal = (*b - *a).cross(*c - *a).normalize_or_zero();
                normal.z > 0.999
                    && [*b - *a, *c - *b, *a - *c]
                        .into_iter()
                        .any(|e| (0.15..=0.5).contains(&e.length()))
            })
            .collect();
        let (stair_faces, other): (Vec<_>, Vec<_>) = short_faces
            .into_iter()
            .partition(|&p| beside_steps(p, &treads));
        let ramps: Vec<_> = stair_faces
            .iter()
            .copied()
            .filter(|[a, b, c]| (*b - *a).cross(*c - *a).normalize_or_zero().z.abs() >= 0.60)
            .collect();
        retained.extend(
            other
                .into_iter()
                .filter(|&p| step_end(p, &ramps))
                .map(Support::Triangle),
        );
        retained.extend(stair_faces.into_iter().map(Support::Triangle));
        retained.extend(faces.into_iter().map(Support::Triangle));
        Ok(Self {
            source,
            private,
            hide_points,
            volumes,
            retained,
            fixtures,
            details,
            links,
            labels,
            authored,
            node,
        })
    }

    pub fn shared(&self) -> bool {
        self.source.shared
    }

    fn output_stem(&self) -> String {
        self.private
            .map_or_else(|| self.source.name.clone(), instance::Placement::stem)
    }

    pub fn count(&self, slot: u32) -> usize {
        self.links.get(&slot).map_or(0, Vec::len)
    }

    fn entry(&self, plan: &Plan, static_bounds: bool) -> Result<String> {
        if self.shared() && static_bounds == self.pieces(plan).is_empty() {
            return Err("Chybí odpovídající kolize pro vybrané umístění.".into());
        }
        let mut supports = BTreeMap::new();
        let mut remaining = 512usize;
        for (&slot, group) in &self.volumes {
            if !plan.removed(slot) {
                continue;
            }
            let Some(child) = plan.child(slot) else {
                continue;
            };
            let pivot = placement(child).w_axis.truncate();
            let nearby = |s: &Support| {
                let near = |p: Vec3| {
                    p.x.abs() < 100000.
                        && p.y.abs() < 100000.
                        && p.z.abs() < 4000.
                        && p.distance_squared(pivot) < 99. * 99.
                };
                match *s {
                    Support::Triangle(points) => points.into_iter().all(near),
                    Support::Box([origin, ..]) => near(origin),
                }
            };
            let mut hits: Vec<_> = self
                .retained
                .iter()
                .copied()
                // A verified, separately owned fixture can protrude inside a
                // target's broad box. Re-evaluate ownership on every export.
                .chain(self.fixtures.iter().filter_map(|&(owner, shape)| {
                    if plan.removed(owner) {
                        return None;
                    }
                    group
                        .iter()
                        .all(|v| separate_fixture(*v, shape))
                        .then_some(shape)
                }))
                .chain(self.details.iter().filter_map(|&(owner, tri)| {
                    (!plan.removed(owner) && group.iter().any(|&v| probes_top(v, tri)))
                        .then_some(Support::Triangle(tri))
                }))
                .filter(nearby)
                .filter(|&s| group.iter().any(|&v| overlaps(v, s, 0.04)))
                .collect();
            // Prioritize faces crossing the actual volume over ones reached
            // only in the ray lead. Missing evidence can only block a hide.
            if hits.len() > remaining.min(48) {
                hits.sort_by_key(|&s| !group.iter().any(|&v| overlaps(v, s, 0.)));
                hits.truncate(remaining.min(48));
            }
            if !hits.is_empty() {
                remaining -= hits.len();
                supports.insert(slot, hits);
            }
        }
        let private = self
            .private
            .filter(|_| static_bounds)
            .map(|p| p.original_word);
        plan.entry_with_supports(
            static_bounds,
            &self.hide_points,
            &self.volumes,
            &supports,
            private,
        )
    }
    pub fn authored(&self, slot: u32) -> bool {
        self.count(slot) > 0 && self.authored.contains(&slot)
    }
    pub fn summary(&self, plan: &Plan) -> String {
        let mut details = Vec::new();
        for (&slot, pieces) in &self.links {
            if !plan.removed(slot) {
                continue;
            }
            let hint = if self.authored(slot) {
                "shoda rozměrů skupiny u počátku budovy"
            } else {
                "odhad podle polohy a rozměrů"
            };
            let name = self
                .labels
                .get(&plan.child(slot).unwrap().word)
                .map(String::as_str)
                .unwrap_or("objekt");
            details.push(format!("#{slot} {name} • {} • {hint}", pieces.len()));
        }
        if details.len() < plan.count() {
            details.push(format!(
                "Pouze skript bez pevných tvarů: {}",
                plan.count() - details.len()
            ));
        }
        details.join("\n")
    }
    pub fn pieces(&self, plan: &Plan) -> Vec<Piece> {
        self.links
            .iter()
            .filter(|(slot, _)| plan.removed(**slot))
            .flat_map(|(_, p)| p.iter().copied())
            .collect()
    }
    pub fn replacement(&self, plan: &Plan) -> Result<Option<Replacement>> {
        if self.node != plan.node || name_hash32(self.source.name.as_bytes()) != plan.building.name
        {
            return Err("Kolize patří k jiné budově.".into());
        }
        let pieces = self.pieces(plan);
        if pieces.is_empty() {
            return Ok(None);
        }
        Ok(Some(Replacement {
            stem: self.output_stem(),
            bounds: self.source.edit(&pieces, self.private)?,
            private: self.private,
            pieces,
        }))
    }
}
pub struct Replacement {
    pub stem: String,
    bounds: Vec<u8>,
    private: Option<instance::Placement>,
    pieces: Vec<Piece>,
}

// The plugin and its provenance travel in the editor DLL. Never use a
// runner's installed plugin or depend on the developer checkout at export.
const VFS: &[u8] = include_bytes!("motion_vfs/vise-vfs.asi");
const VFS_NOTICE: &[u8] = include_bytes!("motion_vfs/Motion-VFS.txt");

fn write_vfs(stage: &Path) -> std::io::Result<()> {
    fs::create_dir(stage.join("plugins"))?;
    fs::create_dir(stage.join("licenses"))?;
    fs::write(stage.join("plugins/vise-vfs.asi"), VFS)?;
    fs::write(stage.join("licenses/Motion-VFS.txt"), VFS_NOTICE)
}

// A new export never inherits the previous project's static replacement.
pub fn bundle(
    parent: &Path,
    plan: &Plan,
    analysis: Option<&Analysis>,
    replacement: Option<Replacement>,
    library: &Path,
) -> Result<PathBuf> {
    let runtime = fs::read(library).map_err(|e| format!("Chybí knihovna Motion: {e}"))?;
    let script = match analysis {
        Some(a)
            if a.node == plan.node
                && name_hash32(a.source.name.as_bytes()) == plan.building.name =>
        {
            if let Some(r) = &replacement {
                if r.private.is_some() != a.shared()
                    || r.private != a.private
                    || r.stem != a.output_stem()
                    || r.pieces != a.pieces(plan)
                    || (a.shared() && r.stem.eq_ignore_ascii_case(&a.source.name))
                {
                    return Err("Kolizní soubor neodpovídá vybrané budově.".into());
                }
            }
            a.entry(plan, replacement.is_some())
        }
        Some(_) => return Err("Kontrolní objemy patří k jiné budově.".into()),
        None if replacement.is_none() => plan.script(),
        None => return Err("Pro export kolizí chybí analýza budovy.".into()),
    }?;
    let suffix = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(|e| e.to_string())?
        .as_millis();
    let path = parent.join(format!("MotionInterior-{suffix}"));
    let stage = parent.join(format!(".MotionInterior-{suffix}.partial"));
    fs::create_dir(&stage).map_err(|e| e.to_string())?;
    let write = || -> std::io::Result<()> {
        write_vfs(&stage)?;
        fs::create_dir_all(stage.join("scripts/lib"))?;
        fs::write(stage.join("scripts/lib/motion_interior.luau"), runtime)?;
        fs::write(stage.join("scripts/MotionInterior.luau"), script)?;
        if let Some(r) = replacement {
            let mut folder = stage.join("mods/stream/MotionInterior");
            if r.private.is_some() {
                folder.push("addon");
            }
            fs::create_dir_all(&folder)?;
            fs::write(folder.join(format!("{}.zbn", r.stem)), r.bounds)?;
        }
        fs::rename(&stage, &path)
    };
    if let Err(e) = write() {
        // Only clean the fresh stage we just created. Never touch an older export.
        let _ = fs::remove_dir_all(&stage);
        return Err(format!("Export VISE se nepodařilo dokončit: {e}"));
    }
    Ok(path)
}

fn owner<'a>(
    candidates: &'a [Candidate],
    corners: &[Vec3; 8],
    group: Option<(Vec3, Vec3)>,
) -> Option<&'a Candidate> {
    let mut matching = candidates
        .iter()
        .filter(|c| c.fits(corners) || group.is_some_and(|(lo, hi)| c.authored_group(lo, hi)));
    let c = matching.next()?;
    (matching.next().is_none() && !c.structural() && !c.mesh.name.is_empty()).then_some(c)
}

#[test]
fn motion_low_details_need_a_floor_and_the_actual_contact_triangle() {
    let floor = [[
        Vec3::new(-1., -1., 0.),
        Vec3::new(3., -1., 0.),
        Vec3::new(-1., 3., 0.),
    ]];
    let (a, b, c) = (Vec3::X * 0.25, Vec3::Y * 0.1, Vec3::Z * 0.025);
    let corners = [Vec3::ZERO, b + c, a + c, a + b, a + b + c, a, b, c];
    let tri = [c, a + c, b + c];
    assert!(floor_detail(&corners, Mat4::IDENTITY, &floor).is_some());
    assert!(floor_detail(&corners, Mat4::IDENTITY, &[]).is_none());
    assert!(covers_detail(&corners, tri));
    assert!(!covers_detail(&corners, tri.map(|p| p - c)));
    assert!(!covers_detail(&corners, tri.map(|p| p + a)));
    let probe = |x| {
        Volume::new(
            Vec3::new(x, 0.02, 0.3),
            [Vec3::X * 0.2, Vec3::Y * 0.2, Vec3::Z * 0.3],
        )
        .unwrap()
    };
    assert!(probes_top(probe(0.03), tri));
    assert!(!probes_top(probe(-0.15), tri));
}

#[test]
fn motion_fixture_requires_distinct_matching_corners_outside_the_target() {
    let (a, b, c) = (Vec3::X, Vec3::Y, Vec3::Z);
    let corners = [Vec3::ZERO, b + c, a + c, a + b, Vec3::ONE, a, b, c];
    let candidate = Candidate {
        slot: 2,
        from_room: Mat4::IDENTITY,
        mesh: Mesh {
            low: Vec3::ZERO,
            high: Vec3::ONE,
            name: "stand".into(),
        },
    };
    let shape = candidate.exact_box(&corners, Mat4::IDENTITY).unwrap();
    let target = |x| Volume::new(Vec3::new(x, 0.5, 0.5), [a * 0.4, b * 0.5, c * 0.5]).unwrap();
    assert!(separate_fixture(target(0.), shape));
    assert!(!separate_fixture(target(0.5), shape));
    let mut broken = corners;
    broken[1] = corners[2];
    assert!(candidate.exact_box(&broken, Mat4::IDENTITY).is_none());
    broken[1] = corners[1] + Vec3::Y * 0.01;
    assert!(candidate.exact_box(&broken, Mat4::IDENTITY).is_none());
}

#[test]
fn motion_shared_bounds_require_both_hashes_and_a_verified_placement() {
    let stem = b"INT_TEST_1";
    let (word, short) = (name_hash64(stem), name_hash32(stem));
    let mut data = b"@INT_TEST_1\n".to_vec();
    data.extend(word.to_le_bytes());
    data.extend(18u32.to_le_bytes());
    data.extend(15u32.to_le_bytes());
    data.extend([0; 16]);
    let shared = Source::parse(&data, word, short).unwrap();
    assert!(shared.shared);
    assert!(
        shared
            .edit(&[(0, 0)], None)
            .unwrap_err()
            .contains("Sdílený")
    );
    assert!(!Source::parse(&data[1..], word, short).unwrap().shared);
    assert!(Source::parse(&data, word, short ^ 1).is_err());
    assert!(Source::parse(&data, word ^ 1, short).is_err());
    data[12] ^= 1;
    assert!(Source::parse(&data, word, short).is_err());
}

#[test]
fn motion_stair_end_needs_connected_levels_and_a_matching_edge() {
    let flight = [0.2, 0.4, 0.6, 0.8].map(|z| {
        let p = Vec3::new(z, 0., z);
        [p, p + Vec3::X * 0.2, p + Vec3::Y * 3.]
    });
    let ramp = [Vec3::ZERO, Vec3::new(1.2, 0., 1.), Vec3::Y * 3.];
    let side = [Vec3::ZERO, Vec3::new(0.7, 0., 0.4), Vec3::new(0.5, 0., 0.1)];
    assert!(beside_steps(ramp, &flight));
    assert!(!beside_steps(ramp, &flight[..2]));
    assert!(step_end(side, &[ramp]));
    assert!(!step_end(side.map(|p| p + Vec3::Y * 0.15), &[ramp]));
    assert!(!step_end(side, &[]));
}

#[test]
fn motion_supports_require_bounded_overlapping_retained_geometry() {
    let up = [1, 2, u16::MAX];
    let floor = [
        Vec3::new(-4., -4., 1.),
        Vec3::new(4., -4., 1.),
        Vec3::new(4., 4., 1.),
    ];
    let stair = [
        Vec3::new(1., 2., 0.6),
        Vec3::new(1., -0.25, 0.6),
        Vec3::new(1., 2., 0.4),
    ];
    assert!(structural_face(floor, up));
    assert!(structural_face(stair, up));
    assert!(!structural_face(floor, [u16::MAX; 3]));
    assert!(!structural_face(floor.map(|p| p * 0.1), up));
    assert!(!structural_face(
        [floor[0], floor[1], floor[2] + Vec3::Z * 4.],
        up
    ));
    let probe = |centre, half: f32| {
        Volume::new(centre, [Vec3::X * half, Vec3::Y * half, Vec3::Z * half]).unwrap()
    };
    assert!(overlaps(
        probe(Vec3::new(1., 1.98, 0.6), 0.2),
        Support::Triangle(stair),
        0.04
    ));
    assert!(overlaps(
        probe(Vec3::new(2., -2., 1.1), 0.2),
        Support::Triangle(floor),
        0.04
    ));
    // Inside the triangle's AABB but beyond its diagonal edge.
    assert!(!overlaps(
        probe(Vec3::new(-2., 2., 1.), 0.2),
        Support::Triangle(floor),
        0.04
    ));
    assert!(!overlaps(
        probe(Vec3::new(2., -2., 2.), 0.2),
        Support::Triangle(floor),
        0.04
    ));
    // A long thin rail on a known platform, not the contents of a shelf.
    let x = Vec3::X * 4.;
    let y = Vec3::Y * 0.06;
    let z = Vec3::Z;
    let panel = [Vec3::ZERO, y + z, x + z, x + y, x + y + z, x, y, z]
        .map(|p| p + Vec3::new(-2., -3., 1.007));
    let known = rail(&panel, Mat4::IDENTITY, &[floor]).unwrap();
    assert!(overlaps(probe(Vec3::new(0., -3., 1.4), 0.4), known, 0.04));
    assert!(!overlaps(probe(Vec3::new(0., -3., 1.4), 2.), known, 0.04));
    assert!(!overlaps(probe(Vec3::new(0., -2., 1.4), 0.4), known, 0.04));
    assert!(rail(&panel, Mat4::IDENTITY, &[]).is_none());
    assert!(rail(&panel, Mat4::from_translation(Vec3::Z), &[floor]).is_none());
}

#[test]
fn motion_detail_follows_both_arms_without_taking_the_floor_or_gap() {
    let make = |origin: Vec3, size: Vec3| {
        let x = Vec3::X * size.x;
        let y = Vec3::Y * size.y;
        let z = Vec3::Z * size.z;
        [Vec3::ZERO, y + z, x + z, x + y, size, x, y, z].map(|p| p + origin)
    };
    let mut boxes = BTreeMap::from([
        ((0, 0), make(Vec3::ZERO, Vec3::new(4., 1., 1.))),
        ((0, 1), make(Vec3::ZERO, Vec3::new(1., 3., 1.))),
        ((1, 4), make(Vec3::ZERO, Vec3::new(4., 0.04, 1.))),
        ((2, 7), make(Vec3::ZERO, Vec3::new(0.04, 3., 1.))),
        ((2, 8), make(Vec3::new(2., 2., 0.), Vec3::splat(0.4))),
    ]);
    let base = vec![(0, 0), (0, 1)];
    let transform = Mat4::from_translation(Vec3::new(4., 7., 2.));
    let probes = base
        .iter()
        .map(|id| coarse_volume(&boxes[id], transform))
        .collect::<Option<Vec<_>>>()
        .unwrap();
    assert_eq!(
        probes,
        [
            Volume::new(
                Vec3::new(6., 7.5, 2.5),
                [Vec3::X * 2., Vec3::Y * 0.5, Vec3::Z * 0.5]
            )
            .unwrap(),
            Volume::new(
                Vec3::new(4.5, 8.5, 2.5),
                [Vec3::X * 0.5, Vec3::Y * 1.5, Vec3::Z * 0.5]
            )
            .unwrap(),
        ]
    );
    assert!(coarse_volume(&boxes[&(0, 0)], Mat4::ZERO).is_none());
    let collect = |b: &BTreeMap<Piece, Corners>| {
        let mut links = BTreeMap::from([(9, base.clone())]);
        include_detail(&mut links, &[9].into(), b, &[(0, 0), (0, 1)].into());
        links.remove(&9).unwrap()
    };
    assert_eq!(collect(&boxes), vec![(0, 0), (0, 1), (1, 4), (2, 7)]);
    boxes.insert((2, 9), make(Vec3::ZERO, Vec3::new(2., 1., 0.02)));
    assert_eq!(collect(&boxes), base);
    boxes.remove(&(2, 9));
    boxes.remove(&(1, 4));
    assert_eq!(collect(&boxes), base);
}

#[test]
fn motion_box_matching_rejects_shared_and_structural_shapes() {
    let c = Candidate {
        slot: 1,
        from_room: Mat4::IDENTITY,
        mesh: Mesh {
            low: Vec3::ZERO,
            high: Vec3::ONE,
            name: "chair".into(),
        },
    };
    let other = Candidate {
        slot: 2,
        from_room: Mat4::IDENTITY,
        mesh: c.mesh.clone(),
    };
    let corners = std::array::from_fn(|i| {
        Vec3::new((i & 1) as f32, ((i >> 1) & 1) as f32, ((i >> 2) & 1) as f32)
    });
    assert!(owner(std::slice::from_ref(&c), &corners, None).is_some());
    assert!(
        owner(
            std::slice::from_ref(&c),
            &corners.map(|p| p + Vec3::X),
            None
        )
        .is_none()
    );
    assert!(
        owner(
            std::slice::from_ref(&c),
            &corners.map(|p| p * Vec3::new(1., 1., 0.02)),
            None
        )
        .is_none()
    );
    let mut both = [c, other];
    assert!(owner(&both, &corners, None).is_none());
    both[0].mesh.name = "bespoke_floor".into();
    assert!(owner(&both[..1], &corners, None).is_none());
}

#[cfg(test)]
fn check_vfs_export(output: &Path) {
    assert_eq!(fs::read(output.join("plugins/vise-vfs.asi")).unwrap(), VFS);
    assert!(VFS.starts_with(b"MZ"));
    assert_eq!(fs::read_dir(output.join("plugins")).unwrap().count(), 1);
    assert_eq!(
        fs::read(output.join("licenses/Motion-VFS.txt")).unwrap(),
        VFS_NOTICE
    );
    assert!(
        std::str::from_utf8(VFS_NOTICE)
            .unwrap()
            .contains("MIT License")
    );
    assert!(!output.join("vise.ini").exists());
    assert!(!output.join("vise-vfs.ini").exists());
    assert!(!output.join("vise_core.dll").exists());
}

#[test]
#[ignore = "requires MOTION_GAME, MOTION_CHECK, MOTION_READER and MOTION_LIB"]
fn motion_instance_collision_round_trip() {
    use or_job::{Cancel, Progress};
    use or_world_gta6::index;
    let path = |key| PathBuf::from(std::env::var_os(key).unwrap());
    let (game, check, reader, library) = (
        path("MOTION_GAME"),
        path("MOTION_CHECK"),
        path("MOTION_READER"),
        path("MOTION_LIB"),
    );
    let opened = index::open(
        &game,
        Some(&check),
        None,
        false,
        &Cancel::new(),
        &Progress::new(),
    )
    .unwrap()
    .unwrap();
    let bodies = Bodies::of(opened.index);
    let node = (4281430927, 0);
    let mut plan = Plan::read(&bodies, node).unwrap();
    let analysis = Analysis::inspect(&bodies, node, &game, &reader).unwrap();
    assert!(analysis.shared());
    assert_eq!(analysis.links[&76], [(2, 11)]);
    let mut keys = std::collections::BTreeSet::new();
    for map_id in [
        node.0, 3951942185, 1438519889, 2715222548, 1145526150, 2361313877,
    ] {
        let map = bodies.read_install(map_id).unwrap().map;
        let placement =
            instance::Placement::from_map(&map, (map_id, 0), &analysis.source.name).unwrap();
        assert_eq!(placement.original_word, 0x57feae0697470f97);
        assert!(keys.insert(placement.stem()));
    }
    let expected = "mlo_57feae0697470f97_c4dc5f45_c5177f90_41165ceb";
    assert_eq!(analysis.output_stem(), expected);
    assert!(analysis.replacement(&plan).unwrap().is_none());
    plan.change(&[76], true).unwrap();
    let mut wrong = analysis.replacement(&plan).unwrap().unwrap();
    wrong.stem = analysis.source.name.clone();
    assert!(bundle(&check, &plan, Some(&analysis), Some(wrong), &library).is_err());
    let output = bundle(
        &check,
        &plan,
        Some(&analysis),
        analysis.replacement(&plan).unwrap(),
        &library,
    )
    .unwrap();
    let folder = output.join("mods/stream/MotionInterior");
    println!("Private export {}", output.display());
    check_vfs_export(&output);
    let addon = folder.join("addon");
    assert_eq!(fs::read_dir(&folder).unwrap().count(), 1);
    assert_eq!(fs::read_dir(&addon).unwrap().count(), 1);
    let bytes = fs::read(addon.join(format!("{expected}.zbn"))).unwrap();
    let after = headerless::read_bound(&bytes[16..]).unwrap();
    let mut reference = read(&analysis.source.bytes).unwrap();
    let Some(Ok(ChildBound::Geometry(g))) = reference.children[2].bound.as_mut() else {
        panic!("Missing shop geometry")
    };
    assert!(matches!(g.primitives[11], Primitive::Box(_)));
    delete_bound_primitive(g, 11).unwrap();
    verify(&reference, &after).unwrap();
    let script = fs::read_to_string(output.join("scripts/MotionInterior.luau")).unwrap();
    assert!(script.contains(",slot=76,"));
    assert!(script.ends_with("}, true, \"0x57FEAE0697470F97\")\n"));
    assert_eq!(
        fs::read(output.join("scripts/lib/motion_interior.luau")).unwrap(),
        fs::read(library).unwrap()
    );
    plan.history(false);
    assert!(analysis.replacement(&plan).unwrap().is_none());
    plan.history(true);
    assert_eq!(analysis.replacement(&plan).unwrap().unwrap().bounds, bytes);
}

#[test]
#[ignore = "requires MOTION_GAME, MOTION_CHECK, MOTION_READER, MOTION_LIB and the real_interior sample"]
fn motion_collision_round_trip() {
    use or_job::{Cancel, Progress};
    use or_world_gta6::{index, motion_rooms::Project};
    let path = |k| PathBuf::from(std::env::var_os(k).unwrap());
    let (game, check, reader) = (
        path("MOTION_GAME"),
        path("MOTION_CHECK"),
        path("MOTION_READER"),
    );
    let project = Project::parse(&fs::read(check.join("example.motionroom")).unwrap()).unwrap();
    let index = index::open(
        &game,
        Some(&check),
        None,
        false,
        &Cancel::new(),
        &Progress::new(),
    )
    .unwrap()
    .unwrap()
    .index;
    let bodies = Bodies::of(index);
    let mut plan = Plan::read(&bodies, project.node).unwrap();
    let a = Analysis::inspect(&bodies, plan.node, &game, &reader).unwrap();
    println!(
        "{} matched objects, {} model labels",
        a.links.len(),
        a.labels.len()
    );
    for (slot, ps) in a.links.iter().take(15) {
        println!(
            "slot {slot}: {:?} -> {ps:?}",
            a.labels.get(&plan.child(*slot).unwrap().word)
        );
    }
    let slot = *a.links.keys().next().expect("no matched box");
    assert!(a.replacement(&plan).unwrap().is_none());
    plan.change(&[slot], true).unwrap();
    let replacement = a.replacement(&plan).unwrap().unwrap();
    let name = format!("{}.zbn", replacement.stem);
    let bytes = replacement.bounds;
    assert_eq!(&bytes[..8], b"RSC8\x2f\x1f\0\0");
    let count = |b: &Bound| {
        b.children
            .iter()
            .map(|c| match &c.bound {
                Some(Ok(ChildBound::Geometry(g))) => g.primitives.len(),
                _ => 0,
            })
            .sum::<usize>()
    };
    assert_eq!(
        count(&read(&a.source.bytes).unwrap()) - a.count(slot),
        count(&headerless::read_bound(&bytes[16..]).unwrap())
    );
    let triangles = |b: &Bound| {
        b.children
            .iter()
            .map(|c| match &c.bound {
                Some(Ok(ChildBound::Geometry(g))) => g
                    .primitives
                    .iter()
                    .filter(|p| matches!(p, Primitive::Triangle { .. }))
                    .count(),
                _ => 0,
            })
            .sum::<usize>()
    };
    let before = read(&a.source.bytes).unwrap();
    let after = headerless::read_bound(&bytes[16..]).unwrap();
    assert_eq!(triangles(&before), triangles(&after));
    println!(
        "Primitives {} -> {}, retained {} triangles",
        count(&before),
        count(&after),
        triangles(&before)
    );
    let dir = bundle(
        &check,
        &plan,
        Some(&a),
        a.replacement(&plan).unwrap(),
        &path("MOTION_LIB"),
    )
    .unwrap();
    check_vfs_export(&dir);
    assert_eq!(
        fs::read(dir.join("mods/stream/MotionInterior").join(name)).unwrap(),
        bytes
    );
    let script = a.entry(&plan, true).unwrap();
    assert_eq!(
        fs::read_to_string(dir.join("scripts/MotionInterior.luau")).unwrap(),
        script
    );
    assert!(script.ends_with("}, true)\n"));
    assert!(script.contains(&format!(",slot={slot},volumes=")));
    if a.authored(slot) {
        assert!(script.contains(",hide={"));
        if a.source
            .name
            .eq_ignore_ascii_case("AP02B_TER_1_GFA_BESPOKE")
            && slot == 9
        {
            assert_eq!(a.volumes[&slot].len(), 2);
            assert_eq!(a.count(slot), 22);
        }
    }
    println!("Output {}", dir.display());
    fs::write(check.join("collision.motionroom"), plan.project().unwrap()).unwrap();
    plan.history(false);
    assert!(a.replacement(&plan).unwrap().is_none());
    let mut scripts_only = Plan::read(&bodies, project.node).unwrap();
    scripts_only.change(&[slot], true).unwrap();
    let scripts = bundle(&check, &scripts_only, None, None, &path("MOTION_LIB")).unwrap();
    check_vfs_export(&scripts);
    assert!(
        fs::read_to_string(scripts.join("scripts/MotionInterior.luau"))
            .unwrap()
            .contains(&format!(",slot={slot},"))
    );
    println!("Script export {}", scripts.display());
    assert!(!scripts.join("mods").exists());
    check_vfs_export(&dir);
    plan.history(true);
    assert_eq!(a.replacement(&plan).unwrap().unwrap().bounds, bytes);
}
