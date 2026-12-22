//! The private collision key uses the map's original MLO and exact world origin.
//! It never rebinds the shared archetype or the original map.
use or_io::gta6::hash::{name_hash32, name_hash64};
use or_io::gta6::map::stream::StreamMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Placement {
    pub original_word: u64,
    origin: [u32; 3],
}

impl Placement {
    pub fn from_map(map: &StreamMap, node: (u32, u32), stem: &str) -> Result<Self, String> {
        let entity = map
            .entities
            .get(node.1 as usize)
            .filter(|e| map.name == node.0 && e.interior)
            .ok_or("V mapě chybí vybrané umístění interiéru.")?;
        let key = Self::checked(
            stem,
            entity.archetype_name,
            entity.archetype_word,
            entity.position,
        )?;
        if map.entities.iter().enumerate().any(|(i, e)| {
            i != node.1 as usize
                && e.interior
                && e.archetype_word == key.original_word
                && Self::overlaps(entity.position, e.position)
        }) {
            return Err("Stejný interiér se v mapě opakuje příliš blízko tohoto místa.".into());
        }
        Ok(key)
    }

    // Two 1 cm matching spheres may not touch, including after f32 rounding.
    fn overlaps(a: [f32; 3], b: [f32; 3]) -> bool {
        let distance = glam::Vec3::from(a).distance_squared(glam::Vec3::from(b));
        !distance.is_finite() || distance <= 0.02_f32.powi(2)
    }

    fn checked(stem: &str, short: u32, word: u64, origin: [f32; 3]) -> Result<Self, String> {
        if word == 0
            || stem.is_empty()
            || name_hash64(stem.as_bytes()) != word
            || name_hash32(stem.as_bytes()) != short
            || !origin.iter().all(|v| v.is_finite())
            || origin[0].abs() >= 100000.
            || origin[1].abs() >= 100000.
            || origin[2].abs() >= 4000.
        {
            return Err("Sdílená kolize neodpovídá umístění interiéru v mapě.".into());
        }
        Ok(Self {
            original_word: word,
            origin: origin.map(f32::to_bits),
        })
    }

    pub fn stem(self) -> String {
        let [x, y, z] = self.origin;
        format!("mlo_{:016x}_{x:08x}_{y:08x}_{z:08x}", self.original_word)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn motion_instance_stem_uses_original_f32_bits() {
        let stem = "INT_CLT_3_GFA";
        let short = name_hash32(stem.as_bytes());
        let word = name_hash64(stem.as_bytes());
        let position = [0xc4dc5f45, 0xc5177f90, 0x41165ceb].map(f32::from_bits);
        let id = Placement::checked(stem, short, word, position).unwrap();
        assert_eq!(id.stem(), "mlo_57feae0697470f97_c4dc5f45_c5177f90_41165ceb");
        let mut next = position;
        next[2] = f32::from_bits(next[2].to_bits() + 1);
        assert_ne!(
            id.stem(),
            Placement::checked(stem, short, word, next).unwrap().stem()
        );
        assert!(
            Placement::checked(stem, short, word, [-0., 0., 1.])
                .unwrap()
                .stem()
                .ends_with("_80000000_00000000_3f800000")
        );
    }

    #[test]
    fn motion_instance_rejects_wrong_keys_or_invalid_origin() {
        let stem = "INT_CLT_3_GFA";
        let short = name_hash32(stem.as_bytes());
        let word = name_hash64(stem.as_bytes());
        assert!(Placement::checked(stem, short ^ 1, word, [0.; 3]).is_err());
        assert!(Placement::checked(stem, short, word ^ 1, [0.; 3]).is_err());
        assert!(Placement::checked(stem, short, word, [0., f32::NAN, 0.]).is_err());
        assert!(Placement::checked(stem, short, word, [0., 0., f32::INFINITY]).is_err());
        for bad in [
            [100000., 0., 0.],
            [0., -100000., 0.],
            [0., 0., 4000.],
            [0., 0., -4000.],
        ] {
            assert!(Placement::checked(stem, short, word, bad).is_err());
        }
        assert!(Placement::overlaps([0.; 3], [0.02, 0., 0.]));
        assert!(Placement::overlaps([0.; 3], [0.01, -0.01, 0.01]));
        assert!(!Placement::overlaps([0.; 3], [0., 0., 0.0201]));
    }
}
