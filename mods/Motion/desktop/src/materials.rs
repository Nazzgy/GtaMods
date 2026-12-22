// The local catalogue links clothing item hashes to surface presets and dye rows.
// Compose the maps at preview time so changes of variant reuse the same drawable.
#[derive(Default)]
struct Materials {
    styles: HashMap<u32, Style>,
    layers: HashMap<u32, [Option<Layer>; 8]>,
    palettes: HashMap<u32, Vec<u8>>,
}
#[derive(Default, Copy, Clone)]
struct Style {
    preset: Option<u32>,
    color: Option<u32>,
    palette: Option<u32>,
    rows: [u8; 3],
}
struct Layer {
    rgb: u32,
    metal: f32,
    rough: f32,
    fabric: String,
    normal: String,
    scale: f32,
    sin: f32,
    cos: f32,
    blend: f32,
}
fn hex(s: &str) -> Option<u32> {
    u32::from_str_radix(s, 16).ok()
}
impl Materials {
    fn load() -> Self {
        let mut m = Self::default();
        if let Ok(data) = std::fs::read_to_string("Library/Materials.tsv") {
            for line in data.lines() {
                m.record(line);
            }
            m.palettes = palettes().unwrap_or_default();
        }
        m
    }
    fn record(&mut self, line: &str) -> Option<()> {
        let fields: Vec<_> = line.split_ascii_whitespace().collect();
        let number = |s: &str| s.parse::<f32>().ok().filter(|x| x.is_finite());
        match fields.as_slice() {
            ["I", id, preset, rgb, pal, a, b, c] => {
                self.styles.insert(
                    hex(id)?,
                    Style {
                        preset: hex(preset),
                        color: hex(rgb),
                        palette: hex(pal),
                        rows: [a.parse().ok()?, b.parse().ok()?, c.parse().ok()?],
                    },
                );
            }
            [
                "P",
                id,
                index,
                rgb,
                metal,
                rough,
                tile,
                normal,
                scale,
                angle,
                blend,
            ] => {
                let (sin, cos) = number(angle)?.sin_cos();
                let layer = Layer {
                    rgb: hex(rgb)?,
                    metal: number(metal)?,
                    rough: number(rough)?,
                    fabric: tile.to_string(),
                    normal: normal.to_string(),
                    scale: number(scale)?,
                    sin,
                    cos,
                    blend: number(blend)?,
                };
                *self
                    .layers
                    .entry(hex(id)?)
                    .or_default()
                    .get_mut(index.parse::<usize>().ok()?)? = Some(layer);
            }
            _ => return None,
        }
        Some(())
    }
}
fn palettes() -> ResultT<HashMap<u32, Vec<u8>>> {
    let archive = Rpf9::open(&game_dir()?.join("textures.rpf"))?;
    let mut result = HashMap::new();
    for sub in archive
        .entries()?
        .iter()
        .filter(|e| archive.entry_name(e) == "textures/graphics.rpf")
    {
        let a = archive.open_child(sub)?;
        for e in a
            .entries()?
            .iter()
            .filter(|e| a.entry_name(e) == "graphics.#td")
        {
            if let Some((n, _)) = a.resource_parts(e) {
                let bytes = a.read(e)?;
                let (sys, g) = bytes
                    .split_at_checked(usize::try_from(n)?)
                    .ok_or("Neúplná paleta")?;
                let d = rage_formats::td6::parse(sys, g)?;
                for t in d
                    .textures
                    .iter()
                    .filter(|t| t.width == 64 && t.height == 256)
                {
                    if let Some(px) = t.to_rgba().filter(|v| v.len() == 64 * 256 * 4) {
                        result.insert(rage_core::hash::joaat(&t.name), px);
                    }
                }
            }
        }
    }
    Ok(result)
}

fn layer_index(red: u8) -> usize {
    (usize::from(red) * 63 + 127) / 255
}
fn sample(b: &Bitmap, x: u32, y: u32, w: u32, h: u32) -> &[u8] {
    let i = ((y * b.1 / h) * b.0 + x * b.0 / w) as usize * 4;
    &b.2[i..i + 4]
}
fn tile_pixel(b: &Bitmap, u: f32, v: f32) -> &[u8] {
    let x = ((u.rem_euclid(1.) * b.0 as f32) as u32).min(b.0 - 1);
    let y = ((v.rem_euclid(1.) * b.1 as f32) as u32).min(b.1 - 1);
    sample(b, x, y, b.0, b.1)
}
fn dye(palette: &[u8], rows: [u8; 3], mask: &[u8]) -> [u8; 3] {
    let col = (usize::from(mask[1]) * 63 + 127) / 255;
    let row = |i: u8| 4 * (usize::from(i) * 64 + col);
    let [a, b, c] = rows.map(row);
    let r = u32::from(mask[2]);
    let blue = u32::from(mask[0]);
    [2, 1, 0].map(|i| {
        let mix = (u32::from(palette[a + i]) * (255 - r) + u32::from(palette[b + i]) * r) / 255;
        ((mix * (255 - blue) + u32::from(palette[c + i]) * blue) / 255) as u8
    })
}
fn bgr(color: u32) -> [u8; 3] {
    let [_, r, g, b] = color.to_be_bytes();
    [b, g, r]
}
fn channel(x: f32) -> u8 {
    x.round().clamp(0., 255.) as u8
}
fn finish(metal: f32, rough: f32) -> [u8; 2] {
    // Approximate a spatially varying roughness with two WPF specular lobes.
    let smooth = 1. - rough.clamp(0., 1.);
    let shine = (0.12 + metal.clamp(0., 1.) * 0.68) * (0.15 + smooth);
    let sharp = (smooth * 1.6 - 0.45).clamp(0., 1.);
    [
        channel(255. * shine * (1. - sharp)),
        channel(255. * shine * sharp),
    ]
}
#[derive(Default)]
struct Coating {
    base: Option<Bitmap>,
    lobes: [Vec<u8>; 2],
    substitute: bool,
}
impl Maps {
    fn material(
        &self,
        key: &str,
        bump: &str,
        slots: &[(u32, String)],
        tint: Option<u32>,
        kind: &str,
        item: Option<u32>,
    ) -> Coating {
        let style = item
            .and_then(|id| self.materials.styles.get(&id))
            .copied()
            .unwrap_or_default();
        let slot = |hash| {
            slots
                .iter()
                .find(|(k, _)| *k == hash)
                .map(|(_, v)| v.as_str())
        };
        let embedded = slot(0xc8e8c282);
        let palette = style
            .palette
            .and_then(|id| self.materials.palettes.get(&id));
        let mut mask = None;
        let mut image = None;
        for candidate in std::iter::once(key).chain(embedded.filter(|k| *k != key)) {
            let format = self.format(candidate);
            if matches!(candidate, "2e67967223889f9d" | "d2288f458ac8c7e2")
                || matches!(format, None | Some(83 | 84))
            {
                continue;
            }
            let Some(bitmap) = self.color(candidate) else {
                continue;
            };
            let has_diffuse = embedded
                .is_some_and(|id| id != candidate && matches!(self.format(id), Some(72 | 78 | 99)));
            if region_mask(format, &bitmap.2)
                || (has_diffuse && matches!(format, Some(71 | 77 | 98)))
            {
                mask = Some(bitmap);
                continue;
            }
            image = Some(bitmap);
            break;
        }
        let normal = (bump != "0" && bump != key)
            .then(|| self.color(bump))
            .flatten()
            .or_else(|| slot(0x1e77bf4c).and_then(|id| self.color(id)));
        let spec = slot(0xc6f46e79).and_then(|id| self.color(id));
        let preset = style.preset.and_then(|id| self.materials.layers.get(&id));
        let ids = preset
            .and_then(|_| slot(0x8adb8480))
            .and_then(|id| self.color(id));
        let layer0 = preset.and_then(|p| p.iter().flatten().next());
        let multi = slot(0x8adb8480).is_some() || layer0.is_some();
        let detail = multi
            .then(|| slot(0x739e3d0d).and_then(|k| self.color(k)))
            .flatten();
        let mut out = Coating::default();
        let has_color = image.is_some();
        let dyed = palette.is_some() && (mask.is_some() || (!has_color && layer0.is_none()));
        if !has_color && !dyed && layer0.is_none() && style.color.is_none() {
            if tint.is_none() && mask.is_none() {
                return out;
            }
            out.substitute = true;
        }
        if let (Some(region), None, Some(rgb)) = (&mask, palette, style.color.or(tint)) {
            if let Some(base) = image.take() {
                image = Some(colour_regions(base, region, rgb));
                out.substitute = style.color.is_none();
            }
        }
        let (w, h) = [&image, &mask, &ids, &spec, &normal, &detail]
            .into_iter()
            .flatten()
            .max_by_key(|b| b.0 * b.1)
            .map(|b| (b.0, b.1))
            .unwrap_or((1, 1));
        let mut tiles = HashMap::new();
        if let Some(layers) = preset {
            let mut used = [false; 8];
            if let Some(map) = &ids {
                for p in map.2.chunks_exact(4) {
                    if let Some(flag) = used.get_mut(layer_index(p[2])) {
                        *flag = true;
                    }
                }
            }
            for (i, entry) in layers.iter().enumerate() {
                let Some(layer) = entry.as_ref().filter(|l| l.scale > 0.) else {
                    continue;
                };
                if !used[i] && !layer0.is_some_and(|first| std::ptr::eq(layer, first)) {
                    continue;
                }
                for k in [&layer.fabric, &layer.normal] {
                    if k != "-" {
                        let limit = ((w.max(h) as f32 / layer.scale).ceil() as u32).clamp(8, 512);
                        tiles
                            .entry((k.as_str(), limit))
                            .or_insert_with(|| self.color_mip(k, limit));
                    }
                }
            }
        }
        let count = (w * h) as usize;
        let mut pixels = Vec::with_capacity(count * 4);
        let gloss = spec.is_some() || layer0.is_some();
        if gloss {
            out.lobes = [Vec::with_capacity(count), Vec::with_capacity(count)];
        }
        for y in 0..h {
            for x in 0..w {
                let at = |b: &Bitmap| {
                    let p = sample(b, x, y, w, h);
                    [p[0], p[1], p[2]]
                };
                let region = mask.as_ref().map(at);
                let index = ids.as_ref().map(|b| layer_index(at(b)[2])).unwrap_or(0);
                let layer = preset
                    .and_then(|l| l.get(index))
                    .and_then(Option::as_ref)
                    .or(layer0);
                let mut rgb = image.as_ref().map(at).unwrap_or_else(|| {
                    bgr(layer
                        .map(|l| l.rgb)
                        .or(style.color)
                        .or(tint)
                        .unwrap_or(0x808080))
                });
                let mut gain = 1.;
                if dyed {
                    if let Some(pal) = palette {
                        let color = dye(pal, style.rows, &region.unwrap_or([0, 128, 0]));
                        if has_color {
                            for i in 0..3 {
                                rgb[i] = channel(f32::from(rgb[i]) * f32::from(color[i]) / 230.);
                            }
                        } else {
                            rgb = color;
                        }
                    }
                } else if !has_color && let Some(p) = region {
                    gain *= f32::from(p[1]) / 128.;
                }
                let mut metal = layer.map_or(0., |l| l.metal);
                let mut rough = layer.map_or(0.55, |l| l.rough);
                if let Some(b) = &spec {
                    let [blue, green, red] = at(b).map(f32::from);
                    if multi {
                        gain *=
                            1. + (green - 128.) / 300. + (blue - 128.) / 380. + (red - 32.) / 640.;
                    } else {
                        metal = red / 255.;
                        rough = green / 255.;
                    }
                }
                if let Some(b) = &detail {
                    let [_, g, r] = at(b);
                    gain *= f32::from(r) / 255.;
                    rough += (f32::from(g) - 128.) / 510.;
                }
                if let Some(l) = layer.filter(|l| l.scale > 0.) {
                    let limit = ((w.max(h) as f32 / l.scale).ceil() as u32).clamp(8, 512);
                    let a = x as f32 / w as f32 * l.scale;
                    let b = y as f32 / h as f32 * l.scale;
                    let u = l.cos * a - l.sin * b;
                    let v = l.sin * a + l.cos * b;
                    if let Some(Some(t)) = tiles.get(&(l.fabric.as_str(), limit)) {
                        let p = tile_pixel(t, u, v);
                        gain *= 0.75 + f32::from(p[2]) / 1020.;
                        rough += (f32::from(p[1]) - 128.) / 510.;
                    }
                    if let Some(Some(t)) = tiles.get(&(l.normal.as_str(), limit)) {
                        let p = tile_pixel(t, u, v);
                        gain *= 1.
                            + ((f32::from(p[2]) - f32::from(p[1])) * l.blend / 850.)
                                .clamp(-0.15, 0.15);
                    }
                }
                pixels.extend(rgb.map(|v| channel(f32::from(v) * gain)));
                pixels.push(255);
                if gloss {
                    let [a, b] = finish(metal, rough);
                    out.lobes[0].push(a);
                    out.lobes[1].push(b);
                }
            }
        }
        let base = (w, h, pixels);
        let strength = if matches!(kind, "face" | "skin") {
            0.34
        } else {
            0.65
        };
        out.base = Some(match normal {
            Some(n) => shaded_detail(base, n, strength),
            None => base,
        });
        out
    }
}

#[cfg(test)]
mod material_tests {
    use super::*;
    #[test]
    fn red_and_blue_select_different_palette_rows() {
        let mut p = vec![0; 64 * 256 * 4];
        for (row, rgb) in [(7, [100, 0, 0]), (11, [0, 100, 0]), (21, [0, 0, 100])] {
            let i = (row * 64 + 32) * 4;
            p[i..i + 3].copy_from_slice(&rgb);
        }
        let rows = [7, 11, 21];
        assert_eq!(dye(&p, rows, &[0, 128, 0]), [0, 0, 100]);
        assert_eq!(dye(&p, rows, &[0, 128, 255]), [0, 100, 0]);
        assert_eq!(dye(&p, rows, &[255, 128, 0]), [100, 0, 0]);
    }
    #[test]
    fn item_selects_surface_and_respects_material_boundaries() {
        let mut m = Materials::default();
        assert!(m.record("I 01020304 99999999 - - 0 0 0").is_some());
        assert!(m.record("P 99999999 1 112233 0.9 0.2 - - 0 0 1").is_some());
        assert!(m.record("P 99999999 8 112233 0.9 0.2 - - 0 0 1").is_none());
        assert_eq!(m.styles[&0x01020304].preset, Some(0x99999999));
        assert_eq!(
            [2, 6, 10, 14, 18, 22, 26, 30].map(layer_index),
            [0, 1, 2, 3, 4, 5, 6, 7]
        );
        assert_eq!(
            m.layers[&0x99999999][1].as_ref().map(|l| bgr(l.rgb)),
            Some([51, 34, 17])
        );
    }
    #[test]
    fn roughness_shifts_highlights_from_sharp_to_soft() {
        let smooth = finish(1., 0.);
        let matte = finish(1., 1.);
        assert_eq!(matte[1], 0);
        assert!(matte[0] > 0);
        assert_eq!(smooth[0], 0);
        assert!(smooth[1] > matte[0]);
    }
    #[test]
    fn lower_resolution_layer_tracks_diffuse_uv() {
        let map = (2, 1, vec![1, 2, 3, 4, 5, 6, 7, 8]);
        assert_eq!(sample(&map, 1, 1, 4, 2), &[1, 2, 3, 4]);
        assert_eq!(sample(&map, 2, 0, 4, 2), &[5, 6, 7, 8]);
        assert_eq!(tile_pixel(&map, -0.25, 1.5), &[5, 6, 7, 8]);
    }
}
