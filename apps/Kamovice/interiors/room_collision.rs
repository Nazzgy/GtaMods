//! Pair interior props with isolated box primitives in the stock interior's collision.
#[path = "room_collision_geometry.rs"]
mod geometry;
#[path = "instance.rs"]
mod instance;
use geometry::{
    beside_steps, coarse_volume, covers_detail, floor_detail, include_detail, overlaps, probes_top,
    rail, separate_fixture, step_end, structural_face,
};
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
    let path = parent.join(format!("InteriorObjRemove-{suffix}"));
    let stage = parent.join(format!(".InteriorObjRemove-{suffix}.partial"));
    fs::create_dir(&stage).map_err(|e| e.to_string())?;
    let write = || -> std::io::Result<()> {
        write_vfs(&stage)?;
        fs::create_dir_all(stage.join("scripts/lib"))?;
        fs::write(stage.join("scripts/lib/interior_obj_remove.luau"), runtime)?;
        fs::write(stage.join("scripts/InteriorObjRemove.luau"), script)?;
        if let Some(r) = replacement {
            let mut folder = stage.join("mods/stream/InteriorObjRemove");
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

#[cfg(test)]
#[path = "room_collision_tests.rs"]
mod tests;
