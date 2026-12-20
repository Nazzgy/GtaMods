use crate::{
    ResultT,
    expr::{Local, quat_mul},
};
use rage_formats::{clip::ClipDictionary, math};

// Absolute mover tracks identified by SixNG v0.53.2 anim::track.
// Keep both roles in one coordinate system, including their initial offset.
#[derive(Clone, Copy)]
pub struct Pose {
    p: [f32; 3],
    q: [f32; 4],
}
impl Pose {
    pub fn identity() -> Self {
        Self {
            p: [0.; 3],
            q: [0., 0., 0., 1.],
        }
    }
    fn rotate(self, v: [f32; 3]) -> [f32; 3] {
        math::transform_dir(&math::from_trs([0.; 3], self.q, [1.; 3]), v)
    }
    pub fn inverse(self) -> Self {
        let [x, y, z, w] = self.q;
        let mut result = Self {
            q: [-x, -y, -z, w],
            p: [0.; 3],
        };
        result.p = result.rotate(self.p.map(|x| -x));
        result
    }
    pub fn combine(self, b: Self) -> Self {
        let v = self.rotate(b.p);
        Self {
            p: std::array::from_fn(|i| self.p[i] + v[i]),
            q: quat_mul(self.q, b.q),
        }
    }
    pub fn apply(self, local: &mut Local) {
        let next = self.combine(Self {
            p: local.translation,
            q: local.rotation,
        });
        local.rotation = next.q;
        local.translation = next.p;
    }
}
pub fn at(dic: &ClipDictionary, k: usize, time: f32) -> ResultT<Pose> {
    let clip = dic.clips.get(k).ok_or("Chybí druhá role")?;
    let (_, part, t) = clip.part_at(time).ok_or("Chybí pohyb")?;
    let a = dic.animations.get(part.animation).ok_or("Chybí animace")?;
    let frame = a.frame_at(t);
    let track = |kind| {
        a.tracks
            .iter()
            .position(|v| v.bone_hash == 0 && v.kind_hash == kind)
            .and_then(|i| a.value(i, frame))
    };
    let p = track(0x7e58c0a0).unwrap_or([0.; 4]);
    let mut q = track(0x103ca38a)
        .or_else(|| track(0xbd8d191d))
        .unwrap_or([0., 0., 0., 1.]);
    let len = q.iter().map(|x| x * x).sum::<f32>().sqrt();
    if !(0.1..=2.).contains(&len) {
        return Err("Neplatné natočení role".into());
    }
    q = q.map(|x| x / len);
    Ok(Pose {
        p: [p[0], p[1], p[2]],
        q,
    })
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn offset_survives() {
        let t = Pose {
            p: [1., 2., 3.],
            q: [0., 0., 1., 0.],
        };
        let b = t.combine(Pose {
            p: [0.5, 0., 0.],
            ..Pose::identity()
        });
        assert_eq!(b.p, [0.5, 2., 3.]);
        assert_eq!(t.inverse().combine(b).p, [0.5, 0., 0.]);
    }
}
