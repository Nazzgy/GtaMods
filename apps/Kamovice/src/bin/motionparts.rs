#[path = "../hair.rs"]
mod hair;
use hair::Hair;
// Local preview stream for Motion Studio. Uses OpenRAGE 0.9.0, GPL-3.0-only.
use rage_resource::Resource;
use rage_rpf::Rpf9;
use std::io::{self, BufRead, Write};
type ResultT<T> = Result<T, Box<dyn std::error::Error>>;

fn read(archive: &Rpf9, id: &str) -> ResultT<Vec<rage_formats::drawable::Drawable>> {
    read_from(archive, id, "packs.rpf")
}
fn read_from(archive: &Rpf9, id: &str, name: &str) -> ResultT<Vec<rage_formats::drawable::Drawable>> {
    let mut fields = id.split(':');
    if fields.next() != Some(name) {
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
use rage_formats::texture;
#[path = "../preview_bcpack.rs"]
mod bcpack;
#[path = "../ttpf/mod.rs"]
#[allow(dead_code, unused_imports)]
mod ttpf;
use ttpf::Pool;
use std::collections::HashMap;

use rage_formats::alias::{AliasTable, AliasTables};

// Shared materials can be stored once under a different key in the pools.
fn texture_aliases() -> ResultT<AliasTables> {
    let archive = Rpf9::open(&game_dir()?.join("textures.rpf"))?;
    let mut tables = AliasTables::default();
    for entry in archive.entries()?.iter() {
        if entry.size > 32 * 1024 * 1024 || archive.is_archive(entry) ||
           !archive.read_start(entry, 4).is_ok_and(|head| head.starts_with(b"EDUP")) {
            continue;
        }
        if let Some(table) = archive.read(entry).ok().and_then(|bytes| AliasTable::parse(&bytes)) {
            tables.push(table);
        }
    }
    Ok(tables)
}

struct Maps {
    world: bool,
    materials: Materials,
    aliases: AliasTables,
    pools: Vec<Pool>,
    entries: HashMap<u64, (usize, usize, u32)>,
}
impl Maps {
    fn load(world: bool) -> Self {
        let mut result = Self {
            world,
            materials: if world { Materials::default() } else { Materials::load() },
            aliases: texture_aliases().unwrap_or_default(),
            pools: Vec::new(),
            entries: HashMap::new(),
        };
        let Ok(game) = game_dir() else { return result };
        let mut roots = vec![game.join("data/ttdb")];
        if world {
            // World drawables can refer to shared graphics and expansion packs.
            if let Ok(packs) = std::fs::read_dir(game.join("pack")) {
                roots.extend(packs.flatten().map(|p| p.path().join("data/ttdb")));
            }
        } else {
            roots.push(game.join("pack/core_restofworld/data/ttdb"));
        }
        let mut dirs = Vec::new();
        for root in roots {
            if world {
                if let Ok(children) = std::fs::read_dir(&root) {
                    dirs.extend(children.flatten().filter(|p| p.file_type().is_ok_and(|t|t.is_dir())).map(|p|p.path()));
                }
                dirs.push(root);
            } else {
                dirs.push(root.join("peds"));
            }
        }
        dirs.sort();
        for dir in dirs {
            let Ok(files) = std::fs::read_dir(dir) else { continue };
            let mut paths: Vec<_> = files.flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|s|s.eq_ignore_ascii_case("ttpf"))).collect();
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
        if !world {
            // The original catalog skips gear with zero or inherited dye rows.
            for row in include_str!("../gear_styles.txt").lines() {
                let key = row.split_ascii_whitespace().nth(1).and_then(hex);
                if key.is_some_and(|k| !result.materials.styles.contains_key(&k)) {
                    result.materials.record(row);
                }
            }
        }
        result
    }
    fn lookup(&self, key: &str) -> Option<(&Pool, usize)> {
        let k = u64::from_str_radix(key, 16).ok()?;
        let &(slot, i, _) = self.entries.get(&self.aliases.resolve(k)).or_else(|| self.entries.get(&k))?;
        Some((self.pools.get(slot)?, i))
    }
    fn format(&self, key: &str) -> Option<u32> {
        let (pool, i) = self.lookup(key)?;
        Some(pool.descriptor(i)?.format)
    }
    fn color(&self, key: &str) -> Option<Bitmap> {
        self.color_mip(key,2048)
    }
    fn color_mip(&self, key: &str, limit:u32) -> Option<Bitmap> {
        let (pool, i) = self.lookup(key)?;
        let t = pool.texture(i, Some(limit)).ok()?;
        if t.width > 2048 || t.height > 2048 || t.width == 0 || t.height == 0 {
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
type Bitmap = (u32, u32, Vec<u8>);

// Linear material masks encode regions in R/B and intensity in G. Never
// interpret a regular sRGB print as a mask, even if its colours are vivid.
fn region_mask(format: Option<u32>, pixels: &[u8]) -> bool {
    if !matches!(format, Some(71 | 77 | 98)) || pixels.len() < 4 {
        return false;
    }
    let sample = pixels.chunks_exact(4).step_by((pixels.len() / 8192) | 1);
    let total = sample.len();
    let mut regions = 0;
    let mut midtones = 0;
    for p in sample {
        if (p[0] < 18 || p[0] > 237) && (p[2] < 18 || p[2] > 237) {
            regions += 1;
            if (64..=168).contains(&p[1]) { midtones += 1; }
        }
    }
    regions * 10 >= total * 8 && midtones * 2 >= total
}

// Preserve the watch dial, markings and metallic trim of the original
// diffuse layer. Used only for items without a palette.
fn colour_regions(mut base: Bitmap, mask: &Bitmap, tint: u32) -> Bitmap {
    let [_, r, g, b] = tint.to_be_bytes();
    let w = base.0 as usize;
    let mw = mask.0 as usize;
    for (i, pixel) in base.2.chunks_exact_mut(4).enumerate() {
        let x = i % w * mw / w;
        let y = i / w * mask.1 as usize / base.1 as usize;
        let offset = 4 * (y * mw + x);
        let weight = 255 - u32::from(mask.2[offset].max(mask.2[offset + 2]));
        for (c, dye) in pixel.iter_mut().zip([b, g, r]) {
            let dyed = (u32::from(*c) * u32::from(dye) / 220).min(255);
            *c = ((u32::from(*c) * (255 - weight) + dyed * weight) / 255) as u8;
        }
    }
    base
}

include!("../materials.rs");
include!("../bags.rs");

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
include!("../wrist.rs");
// Preview-only fallback when the catalog contains a tint but no diffuse texture.
fn shaded_detail(base: (u32,u32,Vec<u8>), detail: (u32,u32,Vec<u8>), strength:f32) -> (u32,u32,Vec<u8>) {
    let (w,h,mut color)=base;
    let (dw,dh,normal)=detail;
    for (i,pixel) in color.chunks_exact_mut(4).enumerate() {
        let w=w as usize;
        let x=(i%w)*dw as usize/w;
        let y=(i/w)*dh as usize/h as usize;
        let start=4*(y*dw as usize+x);
        let nx=(f32::from(normal[start+2])-127.5)/127.5;
        let ny=(f32::from(normal[start+1])-127.5)/127.5;
        let gain=1.+strength*(0.46*nx-0.58*ny-0.29*(nx*nx+ny*ny)).clamp(-0.65,0.35);
        for c in &mut pixel[..3] { *c=(f32::from(*c)*gain).round().clamp(0.,255.) as u8; }
    }
    (w,h,color)
}
fn preview(archive: &Rpf9, request: &str, maps: &Maps) -> ResultT<Vec<u8>> {
    if let Some(id) = request.strip_prefix("rig ") {
        return rig(archive, id);
    }
    let (wrist,request)=if let Some(rest)=request.strip_prefix("watch "){
        let (rig,tail)=rest.split_once(' ').ok_or("Kostra hodinek")?;
        (Some(rig),tail)
    }else{(None,request)};
    let mut fields = request.split(' ').peekable();
    let mut drawables = read_from(archive, fields.next().ok_or("ID")?,
        if maps.world { "levels.rpf" } else { "packs.rpf" })?;
    if let Some(rig)=wrist {
        if let Some(sk)=read(archive,rig)?.into_iter().find_map(|d|d.skeleton){
            for d in &mut drawables {fit_watch(&sk,d)?;}
        }
    }
    let kind=if matches!(fields.peek(),Some(&"gear"|&"face"|&"skin"|&"cloth"|&"denim"|&"plain")){fields.next().unwrap_or("plain")}else{"plain"};
    let tag=fields.next_if(|s|s.starts_with('@'));
    let item=tag.and_then(|s|hex(&s[1..]));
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
    let mut limit = 2048;
    if maps.world {
        // Keep complex scenery within the preview stream budget. Use real mip levels.
        let sides: Vec<_> = meshes.iter().filter_map(|(d,m)| {
            let shader = d.shaders.get(usize::from(m.shader))?;
            let (_, key) = shader.samplers.iter().find(|(hash,_)| *hash == 0xc8e8c282)?;
            let (pool, i) = maps.lookup(key)?;
            let desc = pool.descriptor(i)?;
            Some((desc.width, desc.height))
        }).collect();
        while limit > 64 && sides.iter().map(|&(w,h)| {
            u64::from(w.min(limit)) * u64::from(h.min(limit)) * 4
        }).sum::<u64>() > 64 * 1024 * 1024 {
            limit /= 2;
        }
    }
    // Tagged wardrobe requests can share the bitmap for identical shader slots.
    // Keep distinct UV streams and the original per-slot material selection.
    let gear = kind == "gear" && tag.is_some();
    let shared = gear || (!maps.world && tag.is_some() && matches!(kind, "cloth" | "denim"));
    let mut previous = HashMap::new();
    bytes.write_all(if shared { b"HCM8" } else if tag.is_some(){b"HCM7"}else{b"HCM3"})?;
    bytes.write_all(&u32::try_from(meshes.len())?.to_le_bytes())?;
    for (part_index, (d, m)) in meshes.into_iter().enumerate() {
        if m.positions.len() > 500000 || m.indices.len() > 3000000 || bytes.len() > 72000000 {
            return Err("Příliš velký díl".into());
        }
        let header=bytes.len();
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
        let slots=d.shaders.get(slot).map(|s|s.samplers.as_slice()).unwrap_or_default();
        let shader_key = (std::ptr::from_ref(d), slot);
        if shared && m.uvs.len() == m.positions.len() {
            if let Some(&first) = previous.get(&shader_key) {
                bytes.write_all(&u32::MAX.to_le_bytes())?;
                bytes.write_all(&u32::to_le_bytes(first))?;
                for f in m.uvs.iter().flatten() {
                    bytes.write_all(&f.to_le_bytes())?;
                }
                continue;
            }
        }
        let tex = if maps.world && shared && item != Some(0) && m.uvs.len() == m.positions.len() && slots.iter().any(|s|s.0==0x8adb8480) {
            let mut coat = maps.material("0","0",slots,None,"gear",item);
            if let Some(bitmap) = coat.base.as_mut() {
                stamp_bag(maps,request,d,slot,bitmap)?;
            }
            coat
        } else if maps.world && m.uvs.len() == m.positions.len() {
            // Use the material's actual diffuse binding, never a normal or a mask.
            let diffuse = slots.iter().find(|(hash, _)| *hash == 0xc8e8c282)
                .and_then(|(_, key)| maps.color_mip(key,limit));
            Coating { base: diffuse, ..Coating::default() }
        } else if m.uvs.len() == m.positions.len() {
            let spec = if gear && skins.len()==1 {skins[0]} else if skins.len() == 1 && base.is_none() && matches!(kind, "cloth" | "denim") {
                skins[0]
            } else {
                skins.get(slot).copied().unwrap_or("")
            };
            let mut fields = spec.split(':');
            let key = fields.next().unwrap_or("");
            let bump = fields.next().unwrap_or("");
            let tint = fields.next().and_then(|v| u32::from_str_radix(v, 16).ok());
            maps.material(key,bump,slots,tint,kind,item)
        } else {
            Coating::default()
        };
        if let Some((w,h,pixels))=tex.base{
            if shared {
                previous.insert(shader_key,u32::try_from(part_index)?);
            }
            if tex.substitute {
                let start=header+8;
                bytes[start..start+4].copy_from_slice(&0x91aabb_u32.to_le_bytes());
            }
            bytes.write_all(&w.to_le_bytes())?;
            bytes.write_all(&h.to_le_bytes())?;
            bytes.write_all(&pixels)?;
            for f in m.uvs.iter().flatten() {
                bytes.write_all(&f.to_le_bytes())?;
            }
            if tag.is_some(){
                if tex.lobes[0].is_empty(){bytes.push(0);}else{
                    bytes.push(2);
                    for lobe in tex.lobes {bytes.write_all(&lobe)?;}
                }
            }
        } else {
            bytes.write_all(&0u32.to_le_bytes())?;
        }
        if bytes.len() > 94000000 {
            return Err("Velikost".into());
        }
    }
    bytes.write_all(&[0; 8])?;
    Ok(bytes)
}
fn main() -> ResultT<()> {
    let mut args = std::env::args().skip(1);
    let mode=args.next();
    if mode.as_deref() == Some("world") {
        let id = args.next().ok_or("ID")?;
        if id.split_whitespace().count() != 1 || !id.starts_with("levels.rpf:") {
            return Err("ID předmětu".into());
        }
        let archive = Rpf9::open(&game_dir()?.join("levels.rpf"))?;
        let bytes = match args.next() {
            Some(skin) => preview(&archive, &bag_request(&id,&skin)?, &bag_maps())?,
            None => preview(&archive, &id, &Maps::load(true))?,
        };
        io::stdout().lock().write_all(&bytes)?;
        return Ok(());
    }
    let bags = mode.as_deref()==Some("bags");
    let archive = Rpf9::open(&game_dir()?.join(if bags {"levels.rpf"} else {"packs.rpf"}))?;
    let maps = if bags {bag_maps()} else {Maps::load(false)};
    let hair = if bags {None} else {Hair::load(&archive).ok()};
    let mut out = io::BufWriter::new(io::stdout().lock());
    for line in io::stdin().lock().lines() {
        let id = line?;
        let result = if bags {
            id.split_once(' ').ok_or_else(|| Box::<dyn std::error::Error>::from("Varianta"))
                .and_then(|(id,skin)|bag_request(id,skin)).and_then(|r|preview(&archive,&r,&maps))
        } else if let Some(cmd) = id.strip_prefix("hair ") {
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn region_detection_samples_inside_the_texture_and_respects_srgb() {
        let mut pixels = [0, 100, 255, 255].repeat(512 * 512);
        for row in pixels.chunks_exact_mut(512 * 4) {
            row[..4].copy_from_slice(&[0, 0, 0, 255]);
        }
        assert!(region_mask(Some(71), &pixels));
        assert!(!region_mask(Some(72), &pixels));
        assert!(!region_mask(Some(83), &pixels));
        assert!(!region_mask(Some(71), &[255, 127, 128, 255]));
    }

    #[test]
    fn tint_only_changes_the_strap_and_keeps_detail() {
        let colour = (4, 1, vec![220,220,220,255,110,110,110,255,3,7,9,255,42,45,46,255]);
        let mask = (2,1,vec![0,128,0,255,0,128,255,255]);
        let result = colour_regions(colour, &mask, 0x785a32);
        assert_eq!(result.2, [50,90,120,255,25,45,60,255,3,7,9,255,42,45,46,255]);
    }
}
