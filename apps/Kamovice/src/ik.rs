use crate::{ResultT, expr::Local};
use rage_formats::{
    drawable::Skeleton,
    math::{self, Mat4},
};
type V = [f32; 3];
fn add(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] + b[i])
}
fn sub(a: V, b: V) -> V {
    std::array::from_fn(|i| a[i] - b[i])
}
fn scale(a: V, t: f32) -> V {
    a.map(|x| x * t)
}
fn dot(a: V, b: V) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}
fn len(a: V) -> f32 {
    dot(a, a).sqrt()
}
fn cross(a: V, b: V) -> V {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}
fn normal(a: V) -> Option<V> {
    let n = len(a);
    if n > 1e-6 && n.is_finite() {
        Some(scale(a, 1. / n))
    } else {
        None
    }
}
fn mix(a: V, b: V, t: f32) -> V {
    add(a, scale(sub(b, a), t))
}
fn position(m: &Mat4) -> V {
    [m[12], m[13], m[14]]
}
fn shift(m: &mut Mat4, d: V) {
    for j in 0..3 {
        m[j + 12] += d[j]
    }
}
fn orthogonal(axis: V) -> V {
    normal(cross(
        axis,
        if axis[2].abs() < 0.8 {
            [0., 0., 1.]
        } else {
            [1., 0., 0.]
        },
    ))
    .unwrap_or([0., 1., 0.])
}
// Two-link solution with a pole in the original bend plane. Never stretch a limb.
fn solve(a: V, b: V, c: V, target: V, pole: V) -> Option<(V, V)> {
    let (upper, lower) = (len(sub(b, a)), len(sub(c, b)));
    if upper < 1e-5 || lower < 1e-5 || !target.iter().all(|x| x.is_finite()) {
        return None;
    }
    let direction = normal(sub(target, a)).or_else(|| normal(sub(c, a)))?;
    let d = len(sub(target, a)).clamp((upper - lower).abs() + 1e-6, upper + lower);
    let projected = (upper * upper - lower * lower + d * d) / (2. * d);
    let height = (upper * upper - projected * projected).max(0.).sqrt();
    let axis = |p: V| normal(sub(p, scale(direction, dot(p, direction))));
    let bend = axis(sub(b, a))
        .or_else(|| axis(pole))
        .unwrap_or_else(|| orthogonal(direction));
    Some((
        add(a, add(scale(direction, projected), scale(bend, height))),
        add(a, scale(direction, d)),
    ))
}
fn turn(from: V, to: V, origin: V, new_origin: V) -> Option<Mat4> {
    let (u, v) = (normal(from)?, normal(to)?);
    let w = 1. + dot(u, v);
    let (axis, s) = if w < 1e-6 {
        (orthogonal(u), 0.)
    } else {
        let c = cross(u, v);
        let n = (dot(c, c) + w * w).sqrt();
        (scale(c, 1. / n), w / n)
    };
    let mut m = math::from_trs([0.; 3], [axis[0], axis[1], axis[2], s], [1.; 3]);
    let d = sub(new_origin, math::transform_dir(&m, origin));
    shift(&mut m, d);
    Some(m)
}
fn world(sk: &Skeleton, pose: &[Local]) -> Vec<Mat4> {
    let mut out = Vec::with_capacity(pose.len());
    for (i, (b, p)) in sk.bones.iter().zip(pose).enumerate() {
        let local = math::from_trs(p.translation, p.rotation, p.scale);
        let m = match usize::try_from(b.parent).ok().filter(|&j| j < i) {
            Some(j) => math::mul(&out[j], &local),
            None => local,
        };
        out.push(m);
    }
    out
}
fn quat(a: [f32; 4], b: [f32; 4], t: f32) -> [f32; 4] {
    let signed = if a.iter().zip(b).map(|(x, y)| x * y).sum::<f32>() < 0. {
        -t
    } else {
        t
    };
    let q: [f32; 4] = std::array::from_fn(|i| a[i] * (1. - t) + b[i] * signed);
    let length = q.iter().map(|x| x * x).sum::<f32>().sqrt();
    if length < 1e-6 {
        a
    } else {
        q.map(|x| x / length)
    }
}
pub struct Sample {
    local: Vec<Local>,
    delta: V,
    goals: [V; 4],
}
struct Chain {
    bones: [usize; 3],
    members: Vec<(usize, usize)>,
}
pub struct Rig {
    pub joints: [usize; 15],
    chains: Vec<Chain>,
    inverse: Vec<Mat4>,
    anchors: [Option<V>; 4],
    previous: [Option<V>; 4],
}
impl Rig {
    pub fn new(sk: &Skeleton) -> ResultT<Self> {
        let names = [
            "Pelvis",
            "Spine2",
            "Head",
            "L_UpperArm",
            "R_UpperArm",
            "L_Thigh",
            "R_Thigh",
            "L_Calf",
            "R_Calf",
            "L_Foot",
            "R_Foot",
            "L_Forearm",
            "R_Forearm",
            "L_Hand",
            "R_Hand",
        ];
        let mut joints = [0; 15];
        for (slot, name) in joints.iter_mut().zip(names) {
            *slot = sk
                .find_name(&format!("SKEL_{name}"))
                .ok_or_else(|| format!("Chybí kloub {name}"))?;
        }
        let mut chains = Vec::new();
        for ids in [[3, 11, 13], [4, 12, 14], [5, 7, 9], [6, 8, 10]] {
            let bones = ids.map(|j| joints[j]);
            let mut group = vec![None; sk.bones.len()];
            let mut members = Vec::new();
            for (i, b) in sk.bones.iter().enumerate() {
                let inherited = usize::try_from(b.parent)
                    .ok()
                    .filter(|&j| j < i)
                    .and_then(|j| group[j]);
                group[i] = bones.iter().position(|&x| x == i).or(inherited);
                if let Some(segment) = group[i] {
                    members.push((i, segment));
                }
            }
            chains.push(Chain { bones, members });
        }
        Ok(Self {
            joints,
            chains,
            inverse: sk
                .world_transforms()
                .iter()
                .map(math::inverse_affine)
                .collect(),
            anchors: [None; 4],
            previous: [None; 4],
        })
    }
    pub fn sample(&self, sk: &Skeleton, local: Vec<Local>) -> Sample {
        let w = world(sk, &local);
        // Raw IK helpers may be relative to a vehicle or prop. Use the actual
        // limb endpoints in the same model space as the preview instead.
        let goals = std::array::from_fn(|i| position(&w[self.chains[i].bones[2]]));
        Sample {
            local,
            delta: [0.; 3],
            goals,
        }
    }
    // Compare smooth overlaps in pelvis space. Reject long fades when a
    // short one already preserves velocity. The preview still uses the
    // normal joint rotations and limb solver for the selected overlap.
    pub fn overlap(&self, sk:&Skeleton, prev:&[Sample], next:&[Sample], cap:usize) -> usize {
        if cap <= 3 { return cap; }
        let points = |s:&Sample| {
            let w=world(sk,&s.local);
            let root=position(&w[self.joints[0]]);
            [1,2,7,8,9,10,11,12,13,14].map(|i| sub(position(&w[self.joints[i]]),root))
        };
        let before:Vec<_>=prev[prev.len()-cap-1..].iter().map(points).collect();
        let after:Vec<_>=next[..=cap].iter().map(points).collect();
        let mut best=(f32::INFINITY,cap);
        for n in 3..=cap {
            let mut peak=0f32;
            let mut accel=0f32;
            let mut last=before[cap-n];
            let mut speed=None;
            for k in 0..=n {
                let x=(k+1) as f32/(n+1) as f32;
                let t=x*x*(3.-2.*x);
                let current=if k==n { after[k] } else {
                    std::array::from_fn(|j| mix(before[cap-n+k+1][j],after[k][j],t))
                };
                let delta:[V;10]=std::array::from_fn(|j| sub(current[j],last[j]));
                for j in 0..10 {
                    peak=peak.max(len(delta[j]));
                    if let Some(ref v)=speed {
                        let older:&[V;10]=v;
                        accel=accel.max(len(sub(delta[j],older[j])));
                    }
                }
                last=current;
                speed=Some(delta);
            }
            let cost=peak+0.6*accel+0.002*n as f32;
            if cost < best.0 { best=(cost,n); }
        }
        best.1
    }
    pub fn join(
        &self,
        sk: &Skeleton,
        all: &mut Vec<Sample>,
        mut next: Vec<Sample>,
        overlap: usize,
        paired: bool,
    ) {
        if all.is_empty() {
            all.append(&mut next);
            return;
        }
        let pelvis = |s: &Sample| add(position(&world(sk, &s.local)[self.joints[0]]), s.delta);
        let mut offset = sub(pelvis(&all[all.len() - overlap.max(1)]), pelvis(&next[0]));
        offset[2] = 0.;
        if paired {
            offset = [0.; 3];
        }
        for s in &mut next {
            s.delta = offset;
            for g in &mut s.goals {
                *g = add(*g, offset);
            }
        }
        let start = all.len() - overlap;
        for (i, n) in next.drain(..overlap).enumerate() {
            let prev = &mut all[start + i];
            let x = (i + 1) as f32 / (overlap + 1) as f32;
            let t = x * x * (3. - 2. * x);
            for (a, b) in prev.local.iter_mut().zip(n.local) {
                a.translation = mix(a.translation, b.translation, t);
                a.rotation = quat(a.rotation, b.rotation, t);
                a.scale = mix(a.scale, b.scale, t);
            }
            for (a, b) in prev.goals.iter_mut().zip(n.goals) {
                *a = mix(*a, b, t);
            }
            prev.delta = mix(prev.delta, n.delta, t);
        }
        all.append(&mut next);
    }
    pub fn pose(
        &mut self,
        sk: &Skeleton,
        sample: &Sample,
        enabled: bool,
    ) -> ResultT<(Vec<Mat4>, [V; 15])> {
        let mut w = world(sk, &sample.local);
        for m in &mut w {
            shift(m, sample.delta);
        }
        if enabled {
            for (i, chain) in self.chains.iter().enumerate() {
                let [a, b, c] = chain.bones.map(|j| position(&w[j]));
                let mut target = sample.goals[i];
                {
                    let j = i;
                    let limit = if i < 2 { 0.018 } else { 0.045 };
                    let release = if i < 2 { 0.004 } else { 0.010 };
                    // Stabilize a nearly stationary hand or foot, release on movement. No ground or vehicle collision model.
                    if let Some(old) = self.previous[j] {
                        let movement = len(sub(target, old));
                        let pin = self.anchors[j].get_or_insert(old);
                        let error = len(sub(target, *pin));
                        if movement > release || error > limit {
                            self.anchors[j] = None;
                        } else {
                            let weight = ((limit - error) / (limit * 0.55)).clamp(0., 1.)
                                * ((release - movement) / (release * 0.60)).clamp(0., 1.);
                            target = mix(target, *pin, weight);
                        }
                    }
                    self.previous[j] = Some(sample.goals[i]);
                }
                if len(sub(target, c)) < 0.00001 {
                    continue;
                }
                let pole = if i < 2 { [0., 1., 0.] } else { [0., -1., 0.] };
                let Some((mid, end)) = solve(a, b, c, target, pole) else {
                    continue;
                };
                let Some(first) = turn(sub(b, a), sub(mid, a), a, a) else {
                    continue;
                };
                let Some(second) = turn(sub(c, b), sub(end, mid), b, mid) else {
                    continue;
                };
                for &(idx, segment) in &chain.members {
                    match segment {
                        0 => w[idx] = math::mul(&first, &w[idx]),
                        1 => w[idx] = math::mul(&second, &w[idx]),
                        _ => shift(&mut w[idx], sub(end, c)),
                    }
                }
            }
        }
        let points = self.joints.map(|i| position(&w[i]));
        if !points
            .iter()
            .flatten()
            .all(|x| x.is_finite() && x.abs() < 10000.)
        {
            return Err("Neplatná póza".into());
        }
        let skin = w
            .iter()
            .zip(&self.inverse)
            .map(|(m, inv)| math::mul(m, inv))
            .collect();
        Ok((skin, points))
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reachable_and_clamped() {
        let a = [0.; 3];
        let b = [1., 0., 0.];
        let c = [1., 1., 0.];
        for (t, d) in [([1., 0., 0.], 1.), ([4., 0., 0.], 2.), ([0., 0., 0.], 0.)] {
            let (m, e) = solve(a, b, c, t, [0., 1., 0.]).unwrap();
            assert!(
                (len(e) - d).abs() < 0.00001
                    && (len(m) - 1.).abs() < 0.00001
                    && (len(sub(e, m)) - 1.).abs() < 0.00001
            );
        }
    }
    #[test]
    fn same_rotation() {
        assert_eq!(
            quat([0., 0., 0., 1.], [0., 0., 0., -1.], 0.5),
            [0., 0., 0., 1.]
        );
    }
}
