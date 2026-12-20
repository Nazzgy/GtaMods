#[path = "../hair.rs"]
mod hair;
use hair::Hair;
// Local preview stream for Motion Studio. Uses OpenRAGE 0.9.0, GPL-3.0-only.
use rage_resource::Resource;
use rage_rpf::Rpf9;
use std::io::{self, BufRead, Write};

type ResultT<T> = Result<T, Box<dyn std::error::Error>>;

fn read(archive: &Rpf9, id: &str) -> ResultT<Vec<rage_formats::drawable::Drawable>> {
    let mut fields = id.split(':');
    if fields.next() != Some("packs.rpf") {
        return Err("Archiv".into());
    }
    let child: usize = fields.next().ok_or("Skupina")?.parse()?;
    let item: usize = fields.next().ok_or("Díl")?.parse()?;
    if fields.next().is_some() {
        return Err("ID".into());
    }
    let r = archive.open_child(archive.entries()?.get(child).ok_or("Skupina")?)?;
    let entries = r.entries()?;
    let entry = entries.get(item).ok_or("Díl")?;
    let (n, _) = r.resource_parts(entry).ok_or("Formát")?;
    let mut system = r.read(entry)?;
    let cut = usize::try_from(n)?;
    if cut > system.len() {
        return Err("Neúplná data".into());
    }
    let graphics = system.split_off(cut);
    let file = Resource {
        version: 0,
        system,
        graphics,
    };
    let drawables = rage_formats::drawable6::parse(&file.system, &file.graphics)?;
    Ok(drawables)
}
use rage_formats::ttpf::Pool;
use std::collections::HashMap;

struct Maps {
    pools: Vec<Pool>,
    entries: HashMap<u64, (usize, usize, u32)>,
}
impl Maps {
    fn load() -> Self {
        let mut result = Self {
            pools: Vec::new(),
            entries: HashMap::new(),
        };
        for dir in ["data/ttdb/peds", "pack/core_restofworld/data/ttdb/peds"] {
            let Ok(files) = std::fs::read_dir(std::path::PathBuf::from(std::env::var_os("MOTION_GAME").unwrap_or_default()).join(dir)) else {
                continue;
            };
            let mut paths: Vec<_> = files.flatten().map(|e| e.path()).collect();
            paths.sort();
            for path in paths {
                let Ok(pool) = Pool::open(&path) else {
                    continue;
                };
                let slot = result.pools.len();
                for (i, key) in pool.keys().iter().enumerate() {
                    let Some(d) = pool.descriptor(i) else {
                        continue;
                    };
                    if *key == 0 || !d.is_2d() {
                        continue;
                    }
                    let side = d.width.max(d.height);
                    if result.entries.get(key).is_none_or(|v| v.2 < side) {
                        result.entries.insert(*key, (slot, i, side));
                    }
                }
                result.pools.push(pool);
            }
        }
        result
    }
    fn color(&self, key: &str) -> Option<(u32, u32, Vec<u8>)> {
        let k = u64::from_str_radix(key, 16).ok()?;
        let &(slot, i, _) = self.entries.get(&k)?;
        let t = self.pools.get(slot)?.texture(i, Some(1024)).ok()?;
        if t.width > 1024 || t.height > 1024 || t.width == 0 || t.height == 0 {
            return None;
        }
        let mut pixels = t.to_rgba()?;
        if pixels.len() != usize::try_from(t.width.checked_mul(t.height)?.checked_mul(4)?).ok()? {
            return None;
        }
        // WPF previews the diffuse layer as opaque. Material mask alpha isn't transparency.
        for p in pixels.chunks_exact_mut(4) {
            p.swap(0, 2);
            p[3] = 255;
        }
        Some((t.width, t.height, pixels))
    }
}
fn rig(archive: &Rpf9, id: &str) -> ResultT<Vec<u8>> {
    let sk = read(archive, id)?
        .into_iter()
        .find_map(|d| d.skeleton)
        .ok_or("Kostra")?;
    let world = sk.world_transforms();
    let mut out = Vec::new();
    out.write_all(b"RIG1")?;
    out.write_all(&u32::try_from(sk.bones.len())?.to_le_bytes())?;
    for (bone, mat) in sk.bones.iter().zip(world) {
        out.write_all(&bone.parent.to_le_bytes())?;
        out.write_all(&u16::try_from(bone.name.len())?.to_le_bytes())?;
        out.write_all(bone.name.as_bytes())?;
        for v in &mat[12..15] {
            out.write_all(&v.to_le_bytes())?;
        }
    }
    Ok(out)
}
fn preview(archive: &Rpf9, request: &str, maps: &Maps) -> ResultT<Vec<u8>> {
    if let Some(id) = request.strip_prefix("rig ") {
        return rig(archive, id);
    }
    let mut fields = request.split(' ');
    let drawables = read(archive, fields.next().ok_or("ID")?)?;
    let skins: Vec<_> = fields.take(32).collect();
    let meshes: Vec<_> = drawables
        .iter()
        .flat_map(|d| d.meshes.iter().map(move |m| (d, m)))
        .filter(|(_, m)| !m.positions.is_empty() && !m.indices.is_empty())
        .collect();
    let mut bytes = Vec::new();
    if meshes.is_empty() || meshes.len() > 1024 {
        return Err("Geometrie".into());
    }
    bytes.write_all(b"HCM3")?;
    bytes.write_all(&u32::try_from(meshes.len())?.to_le_bytes())?;
    for (d, m) in meshes {
        if m.positions.len() > 500000 || m.indices.len() > 3000000 || bytes.len() > 16000000 {
            return Err("Příliš velký díl".into());
        }
        for v in [
            u32::try_from(m.positions.len())?,
            u32::try_from(m.indices.len())?,
            0x91aaba_u32,
        ] {
            bytes.write_all(&v.to_le_bytes())?;
        }
        for v in m.positions.iter().flatten() {
            bytes.write_all(&v.to_le_bytes())?;
        }
        let normals = m.normals.len() == m.positions.len();
        bytes.push(u8::from(normals));
        if normals {
            for v in m.normals.iter().flatten() {
                bytes.write_all(&v.to_le_bytes())?;
            }
        }
        for v in &m.indices {
            bytes.write_all(&v.to_le_bytes())?;
        }
        let slot = usize::from(m.shader);
        let base = d.shaders.get(slot).and_then(|s| s.textures.first());
        let tex = if m.uvs.len() == m.positions.len() {
            let spec = skins.get(slot).copied().unwrap_or("");
            let mut fields = spec.split(':');
            let key = fields.next().unwrap_or("");
            let bump = fields.next().unwrap_or("");
            let tint = fields.next().and_then(|v| u32::from_str_radix(v, 16).ok());
            let base_map = maps
                .color(key)
                .or_else(|| base.and_then(|key| maps.color(key)));
            // Shared textile masks have no final colour. Approximate the
            // material tint and a fixed diffuse light from its normal XY.
            if key == "2e67967223889f9d" || base_map.is_none() && tint.is_some() {
                let [_, red, green, blue] = tint.unwrap_or(0x697381).to_be_bytes();
                maps.color(bump).or(base_map).map(|(w, h, mut pixels)| {
                    for pixel in pixels.chunks_exact_mut(4) {
                        let light = if bump == "0" {
                            1.0
                        } else {
                            let x = (f32::from(pixel[2]) - 127.5) / 127.5;
                            let y = (f32::from(pixel[1]) - 127.5) / 127.5;
                            (1. + 0.46 * x - 0.58 * y - 0.29 * (x * x + y * y)).clamp(0.35, 1.35)
                        };
                        for (out, value) in pixel.iter_mut().zip([blue, green, red]) {
                            *out = (light * f32::from(value)).round().clamp(0., 255.) as u8;
                        }
                    }
                    (w, h, pixels)
                })
            } else {
                base_map
            }
        } else {
            None
        };
        if let Some((w, h, pixels)) = tex {
            bytes.write_all(&w.to_le_bytes())?;
            bytes.write_all(&h.to_le_bytes())?;
            bytes.write_all(&pixels)?;
            for f in m.uvs.iter().flatten() {
                bytes.write_all(&f.to_le_bytes())?;
            }
        } else {
            bytes.write_all(&0u32.to_le_bytes())?;
        }
        if bytes.len() > 35000000 {
            return Err("Velikost".into());
        }
    }
    bytes.write_all(&[0; 8])?;
    Ok(bytes)
}
fn main() -> ResultT<()> {
    let archive = Rpf9::open(&game_dir()?.join("packs.rpf"))?;
    let maps = Maps::load();
    let hair = Hair::load(&archive).ok();
    let mut out = io::BufWriter::new(io::stdout().lock());
    for line in io::stdin().lock().lines() {
        let id = line?;
        let result = if let Some(cmd) = id.strip_prefix("hair ") {
            hair.as_ref()
                .ok_or_else(|| Box::<dyn std::error::Error>::from("Vlasy"))
                .and_then(|h| h.preview(cmd))
        } else {
            preview(&archive, &id, &maps)
        };
        let bytes = match result {
            Ok(bytes) => bytes,
            Err(e) => {
                eprintln!("Náhled: {e}");
                Vec::new()
            }
        };
        out.write_all(&u32::try_from(bytes.len())?.to_le_bytes())?;
        out.write_all(&bytes)?;
        out.flush()?;
    }
    Ok(())
}

fn game_dir() -> std::io::Result<std::path::PathBuf> {
    std::env::var_os("MOTION_GAME").map(std::path::PathBuf::from).filter(|p| p.is_absolute() && p.is_dir())
        .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::NotFound, "Missing game directory"))
}
