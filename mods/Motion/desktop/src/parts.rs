// OpenRAGE v0.9.0 GPL-3.0, adapted for local preview
use std::collections::HashMap;
use rage_formats::drawable::{Bone, Drawable, Skeleton};
use rage_formats::math;
const MIN_WEIGHT:f32=0.3;
fn bind_to(skeleton: &mut Skeleton, drawables: &mut [(String, Drawable)]) {
    let places =
        |s: &Skeleton| -> Vec<[f32; 3]> { s.world_transforms().iter().map(|m| [m[12], m[13], m[14]]).collect() };
    // The main bones of the body, with their places.
    let body: Vec<(usize, [f32; 3])> = places(skeleton)
        .into_iter()
        .enumerate()
        .filter(|(i, _)| skeleton.bones[*i].name.starts_with("SKEL_"))
        .collect();
    let nearest = |at: &[f32; 3]| -> Option<usize> {
        let far = |p: &[f32; 3]| (0..3).map(|k| (p[k] - at[k]).powi(2)).sum::<f32>();
        body.iter().min_by(|a, b| far(&a.1).total_cmp(&far(&b.1))).map(|(i, _)| *i)
    };
    let garment = garment_bones(skeleton);
    // Where the bones of each drawable's own skeleton are.
    let mut of_own: Vec<Vec<i16>> = Vec::new();
    for (_, d) in drawables.iter() {
        let Some(own) = &d.skeleton else {
            of_own.push(Vec::new());
            continue;
        };
        let at = places(own);
        let mut placed: Vec<i16> = Vec::with_capacity(own.bones.len());
        for (i, b) in own.bones.iter().enumerate() {
            if let Some(there) = skeleton.find_hash(rage_core::hash::joaat(&b.name)) {
                placed.push(there as i16);
                continue;
            }
            let mut bone = b.clone();
            let hangs = usize::try_from(b.parent).ok().and_then(|p| placed.get(p)).copied();
            // A garment's bone is placed from the body's bone it is named after.
            let named = || garment.get(&rage_core::hash::joaat(&b.name)).map(|&p| p as i16);
            bone.parent = match hangs.or_else(named) {
                Some(p) => p,
                // Loose: it hangs from the nearest bone of the body.
                None => {
                    let Some(nearest) = nearest(&at[i]) else {
                        placed.push(0);
                        continue;
                    };
                    attach(&mut bone, skeleton, nearest);
                    nearest as i16
                }
            };
            placed.push(skeleton.bones.len() as i16);
            skeleton.bones.push(bone);
        }
        of_own.push(placed);
    }
    for (k, (_, d)) in drawables.iter_mut().enumerate() {
        for mesh in &mut d.meshes {
            if mesh.bone_hashes.is_empty() {
                // Bound to the drawable's own skeleton.
                let own = &of_own[k];
                let there = |b: u16| own.get(usize::from(b)).map_or(b, |&b| b as u16);
                mesh.bone_indices.iter_mut().flatten().for_each(|b| *b = there(*b));
                continue;
            }
            // A garment's bone that no file has moves with the body's bone it hangs from.
            let find = |h: u32| skeleton.find_hash(h).or_else(|| garment.get(&h).copied());
            let map: Vec<Option<u16>> = mesh.bone_hashes.iter().map(|&h| find(h).map(|b| b as u16)).collect();
            mesh.bone_hashes.clear();
            let vertices = mesh.positions.iter().zip(mesh.bone_indices.iter_mut().zip(&mut mesh.bone_weights));
            for (position, (bones, weights)) in vertices {
                // Bones of yet another skeleton do not count.
                for (b, w) in bones.iter_mut().zip(weights.iter_mut()) {
                    match map.get(usize::from(*b)).copied().flatten() {
                        Some(there) => *b = there,
                        None => (*b, *w) = (0, 0.0),
                    }
                }
                let total: f32 = weights.iter().sum();
                if total > MIN_WEIGHT {
                    weights.iter_mut().for_each(|w| *w /= total);
                } else {
                    *bones = [nearest(position).unwrap_or(0) as u16, 0, 0, 0];
                    *weights = [1.0, 0.0, 0.0, 0.0];
                }
            }
        }
    }
}

/// The layers clothes are worn in: under and lower ones, the surface, and
/// what is cut away under other clothes.
const GARMENT_LAYERS: [&str; 10] = ["CULL", "SRFL", "L00", "L01", "L02", "L03", "U00", "U01", "U02", "U03"];
/// Where around the body a garment's bone is: centre, left, right, back,
/// front, inside, outside; or nowhere in particular.
const GARMENT_SIDES: [&str; 14] =
    ["", "_B", "_CB", "_CF", "_CM", "_F", "_I", "_L", "_LB", "_LF", "_O", "_R", "_RB", "_RF"];
/// The limbs with rings of garment bones along them (`Calf01`, `Calf02`).
const GARMENT_LIMBS: [&str; 7] = ["Clavicle", "UpperArm", "Forearm", "Hand", "Thigh", "Calf", "Foot"];
/// Garment bones named after another place than the bone they hang from.
const GARMENT_PLACES: [(&str, &str); 5] =
    [("Trap", "Clavicle"), ("Armpit", "UpperArm"), ("Delt", "UpperArm"), ("Knee", "Calf"), ("ThighButt", "Thigh")];

/// Clothes have bones of their own around the body (`GM_L01_L_Calf02_CB`:
/// lower layer 1, left calf, second ring, back), which hang from the body's
/// bone there (`SKEL_L_Calf`). A file has few of them or none, and names the
/// others by hash only: the bone each name the scheme allows hangs from, by
/// the hash of that name.
fn garment_bones(skeleton: &Skeleton) -> HashMap<u32, usize> {
    let mut places: Vec<(String, usize)> = Vec::new();
    let mut place = |part: String, bone: &str| {
        if let Some(i) = skeleton.find_name(bone) {
            places.push((part, i));
        }
    };
    place("C_Pelvis".to_owned(), "SKEL_Pelvis");
    place("C_Trap".to_owned(), "SKEL_Spine6");
    for n in 0..8 {
        place(format!("C_Spine{n}"), &format!("SKEL_Spine{n}"));
        place(format!("C_Neck{n}"), &format!("SKEL_Neck{n}"));
        // Between the thighs.
        place(format!("C_Thigh{n:02}"), "SKEL_Pelvis");
    }
    for side in ["L", "R"] {
        for (part, limb) in GARMENT_PLACES {
            place(format!("{side}_{part}"), &format!("SKEL_{side}_{limb}"));
        }
        for (limb, ring) in GARMENT_LIMBS.iter().flat_map(|limb| (0..8).map(move |ring| (limb, ring))) {
            place(format!("{side}_{limb}{ring:02}"), &format!("SKEL_{side}_{limb}"));
        }
    }
    let mut out = HashMap::new();
    for (part, bone) in &places {
        for (layer, side) in GARMENT_LAYERS.iter().flat_map(|layer| GARMENT_SIDES.iter().map(move |side| (layer, side)))
        {
            out.insert(rage_core::hash::joaat(&format!("GM_{layer}_{part}{side}")), *bone);
        }
    }
    out
}

/// Moves a bone without a parent under one of the skeleton's, where it stays.
fn attach(bone: &mut Bone, skeleton: &Skeleton, parent: usize) {
    let inverse = math::inverse_affine(&skeleton.world_transforms()[parent]);
    bone.translation = math::transform_point(&inverse, bone.translation);
    let (mut turn, mut at) = ([0.0, 0.0, 0.0, 1.0], Some(parent));
    while let Some(b) = at.and_then(|i| skeleton.bones.get(i)) {
        turn = turned(b.rotation, turn);
        at = usize::try_from(b.parent).ok();
    }
    let back = [-turn[0], -turn[1], -turn[2], turn[3]];
    bone.rotation = turned(back, bone.rotation);
}

/// The rotation `b`, then `a`.
fn turned(a: [f32; 4], b: [f32; 4]) -> [f32; 4] {
    let ([ax, ay, az, aw], [bx, by, bz, bw]) = (a, b);
    [
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    ]
}
