use rage_resource::Resource;
use rage_rpf::Rpf9;
use std::path::Path;
fn res(rpf: &Rpf9, i: usize) -> Option<Resource> {
    let es = rpf.entries().ok()?;
    let e = es.get(i)?;
    let (n, _) = rpf.resource_parts(e)?;
    let mut system = rpf.read(e).ok()?;
    if n as usize > system.len() {
        return None;
    }
    let graphics = system.split_off(n as usize);
    Some(Resource {
        version: 0,
        system,
        graphics,
    })
}
use rage_formats::clip6;
use std::io::{BufWriter, Write};
fn load(r: &Rpf9, i: usize) -> Option<rage_formats::clip::ClipDictionary> {
    let file = res(r, i)?;
    let mut other = vec![];
    let es = r.entries().ok()?;
    for hash in clip6::outside_dictionaries(&file).ok()? {
        if let Some(idx) = es.iter().position(|v| r.unnamed_hash(v) == Some(hash))
            && let Some(part) = res(r, idx)
        {
            other.push(part);
        }
    }
    clip6::parse_with(&file, &other).ok()
}

mod anim;
mod expr;
mod hair;
include!("parts.rs");
include!("wrist.rs");
use rage_formats::drawable6;
type ResultT<T> = Result<T, Box<dyn std::error::Error>>;
fn archive(name: &str) -> ResultT<Rpf9> {
    if !matches!(
        name,
        "packs.rpf" | "levels.rpf" | "anim.rpf" | "data.rpf" | "common.rpf" | "appdata0.rpf"
    ) {
        return Err("Neznámý archiv".into());
    }
    Ok(Rpf9::open(
        &game_dir()?.join(name),
    )?)
}
fn child(r: &Rpf9, n: usize) -> ResultT<Rpf9> {
    Ok(r.open_child(r.entries()?.get(n).ok_or("Chybí archiv")?)?)
}
fn read(r: &Rpf9, n: usize) -> ResultT<Vec<Drawable>> {
    let file = res(r, n).ok_or("Chybí data modelu")?;
    Ok(drawable6::parse(&file.system, &file.graphics)?)
}
mod ik;
mod pair;
fn dictionary(
    id: &str,
    archive_ref: Option<&Rpf9>,
) -> ResultT<(rage_formats::clip::ClipDictionary, usize)> {
    let mut ids = id.split(':');
    if id.starts_with("vise:") {
        let bytes = std::fs::read(std::env::current_exe()?.parent().ok_or("Engine folder")?.join("../Library/hc_motion85.zcd"))?;
        if !bytes.starts_with(b"RSC8") {
            return Err("Chybí hlavička VISE".into());
        }
        let file = Resource {
            version: 0x41,
            system: bytes.get(16..).ok_or("ZCD")?.to_vec(),
            graphics: vec![],
        };
        let dic = clip6::parse_with(&file, &[])?;
        let name = id.trim_start_matches("vise:");
        let k = dic
            .clips
            .iter()
            .position(|c| c.name == name)
            .ok_or_else(|| {
                format!(
                    "Klip {} chybí: {:?}",
                    name,
                    dic.clips.iter().map(|c| &c.name).collect::<Vec<_>>()
                )
            })?;
        Ok((dic, k))
    } else {
        let i = ids.next().ok_or("ID")?.parse()?;
        let j = ids.next().ok_or("ID")?.parse()?;
        let k: usize = ids.next().ok_or("ID")?.parse()?;
        let dic =
            load(&child(archive_ref.ok_or("Archiv animací")?, i)?, j).ok_or("Nelze načíst klip")?;
        Ok((dic, k))
    }
}

fn main() -> ResultT<()> {
    let mut args = std::env::args().skip(1);
    let cmd = args.next().ok_or("model / clip")?;
    let paired = cmd == "pair";
    let id = args.next().ok_or("Chybí ID")?;
    let mut ids = id.split(':');
    let mut parts = vec![];
    let mut colors = vec![];
    let mut motion = None;
    let mut sequence = None;
    let mut actor = None;
    let wardrobe = cmd == "ward";
    if wardrobe {
        let packs = archive("packs.rpf")?;
        let piece = |key: &str| -> ResultT<Vec<Drawable>> {
            let mut fields = key.split(':');
            if fields.next() != Some("packs.rpf") { return Err("Archiv dílu".into()); }
            read(&child(&packs, fields.next().ok_or("Skupina")?.parse()?)?,
                 fields.next().ok_or("Model")?.parse()?)
        };
        let mut sk = piece(&args.next().ok_or("Kostra")?)?.into_iter()
            .find_map(|d| d.skeleton).ok_or("Chybí kostra postavy")?;
        for key in args.take(64) {
            let (slot, key) = key.split_once('=').ok_or("Typ dílu")?;
            for mut d in piece(key)? {
                d.meshes.retain(|m| m.positions.len() > 6 && !m.indices.is_empty());
                parts.push((slot.to_owned(), d));
                colors.push(0xaaaaaa_u32);
            }
        }
        bind_to(&mut sk, &mut parts);
        // Footwear can carry local bone indices. Bind each side to the matching foot.
        let world = sk.world_transforms();
        let left = sk.find_name("SKEL_L_Foot").ok_or("Levá noha")?;
        let right = sk.find_name("SKEL_R_Foot").ok_or("Pravá noha")?;
        for (slot, drawable) in &mut parts {
            if slot == "watch" { fit_watch(&sk,drawable)?; }
            // Keep each bangle rigid on its own wrist, including paired sets.
            if slot == "bracelet" {
                if let (Some(l),Some(r))=(sk.find_name("SKEL_L_Hand"),sk.find_name("SKEL_R_Hand")) {
                    for mesh in &mut drawable.meshes {
                        mesh.bone_indices.resize(mesh.positions.len(),[0;4]);
                        mesh.bone_weights.resize(mesh.positions.len(),[0.;4]);
                        for (i,p) in mesh.positions.iter().enumerate() {
                            if p[0].abs()<0.18 {continue;}
                            let hand=if (world[l][12]-p[0]).abs()<(world[r][12]-p[0]).abs(){l}else{r};
                            mesh.bone_indices[i]=[u16::try_from(hand)?,0,0,0];
                            mesh.bone_weights[i]=[1.,0.,0.,0.];
                        }
                    }
                }
            }
            for mesh in &mut drawable.meshes {
                for (i,p) in mesh.positions.iter().enumerate() {
                    if slot != "feet" && !(slot == "body_lower" && p[2] < -0.91) { continue; }
                    let foot = if (world[left][12]-p[0]).abs() < (world[right][12]-p[0]).abs() { left } else { right };
                    mesh.bone_indices.resize(mesh.positions.len(), [0; 4]);
                    mesh.bone_weights.resize(mesh.positions.len(), [0.; 4]);
                    mesh.bone_indices[i] = [u16::try_from(foot)?, 0, 0, 0];
                    mesh.bone_weights[i] = [1., 0., 0., 0.];
                }
            }
        }
        let source = if id.starts_with("vise:") { None } else { Some(archive("anim.rpf")?) };
        let (dic, k) = dictionary(&id, source.as_ref())?;
        motion = Some((dic, k, sk, false));
    } else if cmd == "model" && !matches!(&*id, "mandy" | "vicki") {
        let mut r = archive(ids.next().ok_or("Archiv")?)?;
        let mut seq = ids.peekable();
        while let Some(s) = seq.next() {
            let n = s.parse()?;
            if seq.peek().is_some() {
                r = child(&r, n)?;
                continue;
            }
            for d in read(&r, n)? {
                colors.push(0x87a9bd_u32);
                parts.push((d.name.clone(), d))
            }
        }
    } else {
        let v = if cmd == "clip" || cmd == "mix" || paired {
            args.next().as_deref() == Some("vicki")
        } else {
            id == "vicki"
        };
        actor = Some(v);
        let r = archive("packs.rpf")?;
        let mut sk = read(&child(&r, 26)?, 255)?
            .into_iter()
            .find_map(|d| d.skeleton)
            .ok_or("Chybí kostra")?;
        let skin = if v { 0xbf8975 } else { 0xdfa780 };
        let face = if v { 39 } else { 44 };
        let hair = if v { 0x392722 } else { 0x985732 };
        let mut dirs = HashMap::new();
        for (dir, n, col) in [
            (
                57,
                if v { 1057 } else { 303 },
                if v { 0x373841 } else { 0xe0b989 },
            ),
            (face, if v { 106 } else { 2879 }, skin),
            (face, if v { 11 } else { 1875 }, 0x495152),
            (7, 39, skin),
            (25, 120, skin),
            (
                52,
                if v { 1445 } else { 2143 },
                if v { 0x808594 } else { 0x496389 },
            ),
            (9, if v { 330 } else { 8 }, 0xeabf73),
            (if v { 32 } else { 17 }, if v { 285 } else { 116 }, 0xcbad8d),
            (
                if v { 32 } else { 52 },
                if v { 1160 } else { 2004 },
                if v { 0x292a31 } else { 0xdedddb },
            ),
        ] {
            if let std::collections::hash_map::Entry::Vacant(slot) = dirs.entry(dir) {
                slot.insert(child(&r, dir)?);
            }
            let sub = dirs.get(&dir).ok_or("Archiv")?;
            for d in read(sub, n)? {
                if std::env::var_os("HCM_INFO").is_some() {
                    eprintln!(
                        "{dir}:{n} {} {:?} {:?} {:?}",
                        d.name,
                        d.bounds_min,
                        d.bounds_max,
                        d.meshes
                            .iter()
                            .map(|m| m.positions.len())
                            .collect::<Vec<_>>()
                    )
                }
                parts.push((d.name.clone(), d));
                colors.push(col);
            }
        }
        bind_to(&mut sk, &mut parts);
        let head = u16::try_from(sk.find_name("SKEL_Head").ok_or("Chybí kost hlavy")?)?;
        for mesh in &mut parts.get_mut(4).ok_or("Chybí nohy")?.1.meshes {
            let mut keep = Vec::new();
            for tri in mesh.indices.chunks_exact(3) {
                if tri.iter().any(|&i| {
                    mesh.positions
                        .get(i as usize)
                        .is_some_and(|p| p[2] > -0.923)
                }) {
                    keep.extend_from_slice(tri)
                }
            }
            mesh.indices = keep;
        }
        let left = sk.find_name("SKEL_L_Foot").ok_or("L")?;
        let right = sk.find_name("SKEL_R_Foot").ok_or("R")?;
        let world = sk.world_transforms();
        if !v {
            // The watch uses local wrist space, unlike the garments in model space.
            let wrist = sk.find_name("SKEL_L_Hand").ok_or("Chybí levé zápěstí")?;
            for mesh in &mut parts.get_mut(7).ok_or("Chybí hodinky")?.1.meshes {
                let mut center = [0.; 3];
                for p in &mesh.positions {
                    for k in 0..3 {
                        center[k] += p[k] / mesh.positions.len() as f32;
                    }
                }
                for p in &mut mesh.positions {
                    *p = math::transform_point(
                        &world[wrist],
                        [p[0] - center[0], p[1] - center[1], p[2] - center[2]],
                    );
                }
                mesh.bone_indices = vec![[u16::try_from(wrist)?, 0, 0, 0]; mesh.positions.len()];
                mesh.bone_weights = vec![[1., 0., 0., 0.]; mesh.positions.len()];
            }
        }

        for mesh in &mut parts.last_mut().ok_or("Boty")?.1.meshes {
            mesh.bone_indices = mesh
                .positions
                .iter()
                .map(|p| {
                    let near = if (world[left][12] - p[0]).abs() < (world[right][12] - p[0]).abs() {
                        left
                    } else {
                        right
                    };
                    Ok([u16::try_from(near)?, 0, 0, 0])
                })
                .collect::<ResultT<Vec<_>>>()?;
            mesh.bone_weights = vec![[1., 0., 0., 0.]; mesh.positions.len()];
        }
        let grooms = hair::Hair::load(&r)?;
        let asset = if v {
            "c250b72ad48db665 hair"
        } else {
            "88198c2f2f8f3a56 hair"
        };
        let strands = grooms.mesh(asset)?;
        parts.push((
            "hair".into(),
            Drawable {
                meshes: vec![strands],
                ..Default::default()
            },
        ));
        colors.push(hair);
        for index in [1, 2] {
            for mesh in &mut parts.get_mut(index).ok_or("Chybí část obličeje")?.1.meshes {
                mesh.bone_indices = vec![[head, 0, 0, 0]; mesh.positions.len()];
                mesh.bone_weights = vec![[1., 0., 0., 0.]; mesh.positions.len()];
            }
        }
        if cmd == "mix" || paired {
            let request = args.next().ok_or("Přechod")?;
            let auto = request == "auto";
            let fade: usize = if auto { if paired { 6 } else { 24 } } else { request.parse()? };
            let enabled = args.next().as_deref() == Some("1");
            let list: Vec<_> = std::iter::once(id.clone()).chain(args).collect();
            if list.len() > 12 || fade > 48 {
                return Err("Neplatná délka sestavy".into());
            }
            sequence = Some((sk, list, fade, enabled, auto));
        } else if cmd == "clip" {
            let archive = if id.starts_with("vise:") {
                None
            } else {
                Some(archive("anim.rpf")?)
            };
            let (dic, k) = dictionary(&id, archive.as_ref())?;
            motion = Some((dic, k, sk, args.next().as_deref() == Some("ik")));
        }
    }
    let meshes: Vec<_> = parts
        .iter()
        .zip(colors)
        .flat_map(|((_, d), c)| {
            d.meshes
                .iter()
                .filter(|m| !m.positions.is_empty() && !m.indices.is_empty())
                .map(move |m| (m, c))
        })
        .collect();
    let nv: usize = meshes.iter().map(|(m, _)| m.positions.len()).sum();
    if nv == 0 || nv > 2000000 {
        return Err("Model nemá podporovanou geometrii".into());
    }
    let mut out = BufWriter::new(std::io::stdout().lock());
    // HCM4: the last mesh follows the head rigidly. Only its transform
    // changes per sample, so the curve vertices cross the pipe once.
    // HCM6 streams all requested meshes. The client attaches hair to the head transform.
    out.write_all(if wardrobe {
        b"HCM6"
    } else if sequence.is_some() {
        b"HCM5"
    } else if actor.is_some() {
        b"HCM4"
    } else {
        b"HCM2"
    })?;
    out.write_all(&u32::try_from(meshes.len())?.to_le_bytes())?;
    for (i, (m, c)) in meshes.iter().enumerate() {
        for n in [
            u32::try_from(m.positions.len())?,
            u32::try_from(m.indices.len())?,
            *c,
        ] {
            out.write_all(&n.to_le_bytes())?
        }
        for v in m.positions.iter().flatten() {
            out.write_all(&v.to_le_bytes())?
        }
        for n in &m.indices {
            out.write_all(&n.to_le_bytes())?
        }
        let tex = actor
            .filter(|_| m.positions.len() == m.uvs.len())
            .and_then(|v| texture(v, i));
        if let Some((w, h, pixels)) = tex {
            out.write_all(&w.to_le_bytes())?;
            out.write_all(&h.to_le_bytes())?;
            out.write_all(&pixels)?;
            for uv in &m.uvs {
                for f in uv {
                    out.write_all(&f.to_le_bytes())?
                }
            }
        } else {
            out.write_all(&0u32.to_le_bytes())?
        }
    }
    if let Some((sk, list, fade, enabled, auto)) = sequence {
        let archive = if list.iter().any(|id| !id.starts_with("vise:")) {
            Some(archive("anim.rpf")?)
        } else {
            None
        };
        let mut rig = ik::Rig::new(&sk)?;
        let mut samples = Vec::new();
        let mut starts = Vec::new();
        let mut previous = 0;
        let mut anchor = None;
        for (number, id) in list.iter().enumerate() {
            let (id, reference) = if paired {
                let (value, ref_id) = id.split_once('/').ok_or("Chybí role")?;
                (value, Some(ref_id.parse::<usize>()?))
            } else {
                (id.as_str(), None)
            };
            let (dic, k) = dictionary(id, archive.as_ref())
                .map_err(|e| format!("Klip {} ({id}): {e}", number + 1))?;
            let clip = dic.clips.get(k).ok_or("Klip mimo rozsah")?;
            let duration = clip.duration();
            if !duration.is_finite() || duration <= 0. || duration > 150. {
                return Err("Neplatná délka klipu nebo více než 150 s.".into());
            }
            let count = (duration * 24.).round().max(2.) as usize;
            let cap = fade.min(previous / 2).min(count / 2);
            if samples.len() - cap + count > 3600 {
                return Err("Sestava je delší než 150 sekund.".into());
            }
            let mut next = Vec::with_capacity(count);
            let shared = if let Some(role) = reference {
                let start_pose = pair::at(&dic, role, 0.)?;
                let basis = anchor.map_or(pair::Pose::identity(), |prior: pair::Pose| {
                    prior.combine(start_pose.inverse())
                });
                let end = pair::at(&dic, role, duration * (count - 1) as f32 / count as f32)?;
                anchor = Some(basis.combine(end));
                Some(basis)
            } else {
                None
            };
            let mut bindings = HashMap::new();
            for frame in 0..count {
                let t = duration * (frame as f32) / (count as f32);
                let (_, part, at) = clip.part_at(t).ok_or("Chybí část klipu")?;
                let anim = dic.animations.get(part.animation).ok_or("Chybí animace")?;
                let binding = bindings
                    .entry(part.animation)
                    .or_insert_with(|| anim::Binding::new(&sk, anim));
                if binding.animated_bones() == 0 {
                    return Err(format!("Klip {} nemá pohyb lidské kostry.", number + 1).into());
                }
                let mut local = binding.locals(
                    &sk,
                    anim,
                    anim.frame_at(at),
                    id.starts_with("vise:"),
                    expr::Controls::new(),
                );
                if let Some(basis) = shared {
                    let motion = basis.combine(pair::at(&dic, k, t)?);
                    for (bone, pose) in sk.bones.iter().zip(&mut local) {
                        if bone.parent < 0 {
                            motion.apply(pose);
                        }
                    }
                }
                next.push(rig.sample(&sk, local));
            }
            // All linked actors must use identical boundaries.
            let overlap = if auto && !paired && cap > 0 {
                rig.overlap(&sk, &samples, &next, cap).max((samples.len()+count).saturating_sub(3600))
            } else { cap };
            let start = samples.len() - overlap;
            starts.push(start);
            rig.join(&sk, &mut samples, next, overlap, paired);
            previous = count;
        }
        let moving = nv
            .checked_sub(meshes.last().ok_or("Vlasy")?.0.positions.len())
            .filter(|&n| n > 0)
            .ok_or("Tělo")?;
        let limit = ((if paired { 112 } else { 192 }) * 1024 * 1024 / (12 * moving)).max(2);
        let stride = samples.len().div_ceil(limit);
        for n in [samples.len(), stride, starts.len()]
            .into_iter()
            .chain(starts)
        {
            out.write_all(&u32::try_from(n)?.to_le_bytes())?;
        }
        for (i, sample) in samples.iter().enumerate() {
            let (skin, points) = rig.pose(&sk, sample, enabled)?;
            for v in points.iter().flatten() {
                out.write_all(&v.to_le_bytes())?;
            }
            if i % stride != 0 && i + 1 != samples.len() {
                continue;
            }
            for value in &skin[rig.joints[2]] {
                out.write_all(&value.to_le_bytes())?;
            }
            for (m, _) in meshes.iter().take(meshes.len() - 1) {
                for (j, &pos) in m.positions.iter().enumerate() {
                    let pt = match m.bone_indices.get(j).zip(m.bone_weights.get(j)) {
                        Some((&ix, &w)) => anim::skin_point(&skin, ix, w, pos, false),
                        None => pos,
                    };
                    for v in pt {
                        out.write_all(&v.to_le_bytes())?;
                    }
                }
            }
        }
    } else if let Some((dic, k, sk, solve)) = motion {
        let clip = dic.clips.get(k).ok_or("Klip mimo rozsah")?;
        let dur = clip.duration().max(1. / 30.);
        let moving = nv
            .checked_sub(if wardrobe { 0 } else { meshes.last().ok_or("Vlasy")?.0.positions.len() })
            .filter(|&v| v > 0)
            .ok_or("Chybí tělo")?;
        let frames = ((dur * 24.).ceil() as usize)
            .clamp(2, (120 * 1024 * 1024 / (12 * moving)).clamp(2, 1800));
        let fps = (frames - 1) as f32 / dur;
        let mut single = if solve {
            Some(ik::Rig::new(&sk)?)
        } else {
            None
        };
        let rest = sk.world_transforms();
        let indices = [
            0x8133DE19, 0xF242374F, 0x34C53E77, 0x3363E579, 0x0295D8F8, 0x3314F242, 0x364E7F26,
            0xAF6F89C0, 0xD1BD2D01, 0x3EC3BB37, 0xAFCE3373,
        ]
        .map(|h| sk.find_hash(h));
        let mut bindings = HashMap::new();
        out.write_all(&u32::try_from(frames)?.to_le_bytes())?;
        out.write_all(&fps.to_le_bytes())?;
        for f in 0..frames {
            let (_, p, t) = clip.part_at(f as f32 / fps).ok_or("Prázdný klip")?;
            let a = dic.animations.get(p.animation).ok_or("Chybí animace")?;
            let b = bindings
                .entry(p.animation)
                .or_insert_with(|| anim::Binding::new(&sk, a));
            if b.animated_bones() == 0 {
                return Err("Klip neobsahuje pohyb pro lidskou kostru".into());
            }
            let skin = if let Some(rig) = &mut single {
                let local = b.locals(
                    &sk,
                    a,
                    a.frame_at(t),
                    id.starts_with("vise:"),
                    expr::Controls::new(),
                );
                let sample = rig.sample(&sk, local);
                rig.pose(&sk, &sample, true)?.0
            } else {
                b.skin(&sk, a, a.frame_at(t), id.starts_with("vise:"))
            };
            let mut root = [0.; 3];
            for (joint, idx) in indices.iter().enumerate() {
                let k = idx.ok_or("Neznámý kloub")?;
                let pose = math::mul(&skin[k], &rest[k]);
                if joint == 0 {
                    root = [pose[12], pose[13], pose[14]]
                }
                for c in 0..3 {
                    out.write_all(&(pose[12 + c] - root[c]).to_le_bytes())?
                }
            }
            let head = indices[2].ok_or("Chybí hlava")?;
            for value in skin.get(head).ok_or("Pohyb hlavy")? {
                out.write_all(&value.to_le_bytes())?;
            }
            for (m, _) in meshes.iter().take(meshes.len() - usize::from(!wardrobe)) {
                for (i, &pos) in m.positions.iter().enumerate() {
                    let pt = match m.bone_indices.get(i).zip(m.bone_weights.get(i)) {
                        Some((&ix, &w)) => anim::skin_point(&skin, ix, w, pos, false),
                        None => pos,
                    };
                    for v in pt {
                        out.write_all(&v.to_le_bytes())?
                    }
                }
            }
        }
    } else {
        out.write_all(&[0; 8])?
    }
    out.flush()?;
    Ok(())
}

fn texture(v: bool, i: usize) -> Option<(u32, u32, Vec<u8>)> {
    let (part, idx, key) = match (v, i) {
        (true, 1) => (2, 5731, 0xe492269a9eaf77a6u64),
        (false, 1) => (0, 5665, 0xdd22d536fb38b8a8),
        (true, 2) => (1, 1439, 0x39e23c8d94a8e2a1),
        (false, 2) => (0, 1295, 0x307eedd0f1687fbc),
        _ => return None,
    };
    let path = game_dir().ok()?.join(format!("data/ttdb/peds/ttdb_peds_{part}_3.ttpf"));
    let pool = rage_formats::ttpf::Pool::open(Path::new(&path)).ok()?;
    if *pool.keys().get(idx)? != key {
        return None;
    }
    let tex = pool.texture(idx, Some(1024)).ok()?;
    let mut pixels = tex.to_rgba()?;
    for p in pixels.chunks_exact_mut(4) {
        if i == 1 {
            for (k, b) in p[..3].iter_mut().enumerate() {
                *b = ((*b as f32) * [1.20, 1.10, 1.01][k]).min(255.) as u8;
            }
        }
        p.swap(0, 2);
        p[3] = 255;
    }
    Some((tex.width, tex.height, pixels))
}

fn game_dir() -> std::io::Result<std::path::PathBuf> {
    std::env::var_os("MOTION_GAME").map(std::path::PathBuf::from).filter(|p| p.is_absolute() && p.is_dir())
        .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::NotFound, "Missing game directory"))
}
