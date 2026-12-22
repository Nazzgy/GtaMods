//! Geometric tests for collision ownership, retained supports and fine detail.
use super::{Corners, Piece, TOLERANCE};
use glam::{Mat4, Vec3};
use or_world_gta6::motion_rooms::{Support, Volume};
use std::collections::BTreeMap;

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
pub(super) fn coarse_volume(b: &Corners, to_world: Mat4) -> Option<Volume> {
    let centre = to_world.transform_point3((b[0] + b[4]) * 0.5);
    let axes = [5, 6, 7].map(|i| to_world.transform_vector3((b[i] - b[0]) * 0.5));
    Volume::new(centre, axes)
}

// Only retain connected, extended faces of the stock building. Short
// stair panels and ramps require additional evidence from actual treads.
pub(super) fn structural_face(points: [Vec3; 3], neighbours: [u16; 3]) -> bool {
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
pub(super) fn beside_steps(tri: [Vec3; 3], treads: &[[Vec3; 3]]) -> bool {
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
pub(super) fn step_end(tri: [Vec3; 3], ramps: &[[Vec3; 3]]) -> bool {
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
pub(super) fn floor_detail(b: &Corners, world: Mat4, faces: &[[Vec3; 3]]) -> Option<Corners> {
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

pub(super) fn covers_detail(b: &Corners, tri: [Vec3; 3]) -> bool {
    let top = b.iter().map(|p| p.z).fold(f32::NEG_INFINITY, f32::max);
    let [a, b1, c] = tri;
    (b1 - a).cross(c - a).length() > 0.00001
        && tri
            .iter()
            .all(|&p| (p.z - top).abs() <= TOLERANCE && inside(b, p))
}

// Only send the actual top triangles reached by downward probes. Do not
// spend the room's support budget on the rest of a detailed mesh.
pub(super) fn probes_top(volume: Volume, [a, b, c]: [Vec3; 3]) -> bool {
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
pub(super) fn rail(b: &Corners, to_world: Mat4, faces: &[[Vec3; 3]]) -> Option<Support> {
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
pub(super) fn separate_fixture(volume: Volume, fixture: Support) -> bool {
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
pub(super) fn overlaps(volume: Volume, support: Support, margin: f32) -> bool {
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
pub(super) fn include_detail(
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
