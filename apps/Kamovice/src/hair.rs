use super::{HashMap, ResultT, Rpf9, Write};
// Read the character secondary-motion asset map in memory. Fields follow
// SixNG v0.53.2 furlink / groom (piece table, B5 guide positions).
fn field<const N: usize>(data: &[u8], at: usize) -> Option<[u8; N]> {
    data.get(at..at.checked_add(N)?)?.try_into().ok()
}
fn word(data: &[u8], at: usize) -> Option<usize> {
    usize::try_from(u32::from_le_bytes(field(data, at)?)).ok()
}
fn address(data: &[u8], at: usize, base: u64) -> Option<usize> {
    let raw = u64::from_le_bytes(field(data, at)?);
    let offset = raw.checked_sub(base)?;
    if offset >= 0x10000000 {
        return None;
    }
    usize::try_from(offset).ok()
}
fn piece_map(buf: &[u8]) -> Option<HashMap<u64, Vec<u64>>> {
    let groups = word(buf, 16)?;
    if groups != 256 || address(buf, 24, 0x50000000)? != 96 {
        return None;
    }
    let mut map = HashMap::new();
    for block in buf.get(96..)?.chunks_exact(528).take(groups) {
        for row in block[16..].chunks_exact(32) {
            let asset = u64::from_le_bytes(field(row, 0)?);
            if asset == 0 || row[8..24].iter().any(|&v| v != 0) {
                continue;
            }
            let Some(ptr) = address(row, 24, 0x50000000) else {
                continue;
            };
            let Some(size) = word(buf, ptr) else { continue };
            if size == 0 || size > 2048 || size % 8 != 0 {
                continue;
            }
            let Some(list) = buf.get(ptr + 4..ptr + 4 + size) else {
                continue;
            };
            let values = list
                .chunks_exact(8)
                .filter_map(|x| field(x, 0).map(u64::from_le_bytes))
                .collect();
            map.insert(asset, values);
        }
    }
    Some(map)
}
pub(super) struct Hair {
    r: Rpf9,
    assets: HashMap<u64, Vec<usize>>,
}
impl Hair {
    pub(super) fn load(root: &Rpf9) -> ResultT<Self> {
        let table = root.open_child(root.entries()?.get(5).ok_or("Mapa vlasů")?)?;
        let buf = table.read_at(0)?;
        let raw = piece_map(&buf).ok_or("Neznámá mapa vlasů")?;
        let r = root.open_child(root.entries()?.get(50).ok_or("Vlasy")?)?;
        let rows = r.entries()?;
        let mut files = HashMap::new();
        for (i, e) in rows.iter().enumerate() {
            let name = r.entry_name(e);
            if let Some(key) = name
                .split('.')
                .next()
                .and_then(|s| s.rsplit('_').next())
                .and_then(|s| u64::from_str_radix(s, 16).ok())
            {
                files.insert(key, i);
            }
        }
        let assets = raw
            .into_iter()
            .map(|(asset, ids)| {
                (
                    asset,
                    ids.iter().filter_map(|k| files.get(k).copied()).collect(),
                )
            })
            .collect();
        Ok(Self { r, assets })
    }
}
fn half(v: u16) -> f32 {
    let sign = if v & 0x8000 == 0 { 1.0 } else { -1.0 };
    let e = i32::from((v >> 10) & 31);
    let m = f32::from(v & 1023);
    match e {
        0 => sign * m * 2.0f32.powi(-24),
        31 => f32::NAN,
        _ => sign * (1.0 + m / 1024.) * 2.0f32.powi(e - 15),
    }
}
type V = [f32; 3];
fn cross(a: V, b: V) -> V {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}
fn unit(v: V) -> Option<V> {
    let len = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    if len > 0.0000001 {
        Some(v.map(|x| x / len))
    } else {
        None
    }
}
#[derive(Default)]
struct Strands {
    positions: Vec<V>,
    faces: Vec<u32>,
}
impl Strands {
    // Each guide is a tapered triangle tube. The viewer does not simulate hair physics.
    fn tube(&mut self, pts: &[V], radius: f32) {
        if pts.len() < 2 || pts.len() > 256 || self.positions.len() + pts.len() * 3 > 240000 {
            return;
        }
        let mut side = [1., 0., 0.];
        let mut last = None;
        let Ok(end) = u16::try_from(pts.len() - 1) else {
            return;
        };
        for (i, p) in pts.iter().enumerate() {
            let a = pts[i.saturating_sub(1)];
            let b = pts[(i + 1).min(pts.len() - 1)];
            let Some(axis) = unit(std::array::from_fn(|k| b[k] - a[k])) else {
                continue;
            };
            let Some(up) = unit(cross(axis, side)).or_else(|| unit(cross(axis, [0., 1., 0.])))
            else {
                continue;
            };
            side = cross(up, axis);
            let Ok(step) = u16::try_from(i) else { return };
            let width = radius * (1. - 0.94 * (f32::from(step) / f32::from(end)).powi(3));
            let Ok(base) = u32::try_from(self.positions.len()) else {
                return;
            };
            for (u, v) in [(1., 0.), (-0.5, 0.8660254), (-0.5, -0.8660254)] {
                self.positions.push(std::array::from_fn(|k| {
                    p[k] + width * (side[k] * u + up[k] * v)
                }));
            }
            if let Some(prev) = last {
                for j in 0..3 {
                    let k = (j + 1) % 3;
                    self.faces
                        .extend([prev + j, prev + k, base + j, base + j, prev + k, base + k]);
                }
            }
            last = Some(base);
        }
    }
    // A soft sheet under each lock follows the scalp tangent and tapers
    // towards the tip. It fills the space between sparse simulation guides.
    fn ribbon(&mut self, pts: &[V], width: f32) {
        if pts.len() < 2 || self.positions.len() + pts.len() * 2 > 320000 {
            return;
        }
        let Ok(end) = u16::try_from(pts.len() - 1) else {
            return;
        };
        let mut previous: Option<V> = None;
        let mut last = None;
        for (i, p) in pts.iter().enumerate() {
            let Ok(step) = u16::try_from(i) else { return };
            let t = f32::from(step) / f32::from(end);
            let normal = unit([p[0], p[1] - 0.008, p[2] - 0.615]).unwrap_or([0., 0., 1.]);
            let a = pts[i.saturating_sub(1)];
            let b = pts[(i + 1).min(pts.len() - 1)];
            let tangent = std::array::from_fn(|k| b[k] - a[k]);
            let Some(mut side) = unit(cross(normal, tangent)).or(previous) else {
                continue;
            };
            if let Some(old) = previous {
                let dot = old[0] * side[0] + old[1] * side[1] + old[2] * side[2];
                if dot < 0. {
                    side = side.map(|v| -v);
                }
                side =
                    unit(std::array::from_fn(|j| old[j] * 0.55 + side[j] * 0.45)).unwrap_or(side);
            }
            previous = Some(side);
            let span = width * (1. - t.powi(3)).max(0.01);
            let Ok(j) = u32::try_from(self.positions.len()) else {
                return;
            };
            for d in [-span, span] {
                self.positions.push(std::array::from_fn(|k| {
                    p[k] + side[k] * d - normal[k] * 0.001
                }));
            }
            if let Some(z) = last {
                self.faces.extend([z, z + 1, j, j, z + 1, j + 1]);
            }
            last = Some(j);
        }
    }

    fn add(&mut self, sys: &[u8], gfx: &[u8], radius: f32) -> Option<()> {
        if sys.get(26) != Some(&3) || word(sys, 28)? != 0x7d8f3db3 {
            return None;
        }
        let desc = address(sys, 112, 0x50000000)?;
        let g = gfx.get(address(sys, desc + 24, 0x60000000)?..)?;
        let count = usize::from(u16::from_le_bytes(field(g, 88)?));
        let tri = usize::from(u16::from_le_bytes(field(g, 90)?));
        let steps = word(g, 92)?;
        if count == 0 || !(2..=256).contains(&steps) || count.checked_mul(steps)? > 1000000 {
            return None;
        }
        let data = g.get(word(g, 68)?..)?.get(..count * steps * 8)?;
        let guides: Vec<Vec<V>> = data
            .chunks_exact(steps * 8)
            .map(|row| {
                row.chunks_exact(8)
                    .map(|q| {
                        std::array::from_fn(|i| half(u16::from_le_bytes([q[2 * i], q[2 * i + 1]])))
                    })
                    .collect()
            })
            .collect();
        if guides
            .iter()
            .flatten()
            .flatten()
            .any(|v| !v.is_finite() || v.abs() > 8.)
        {
            return None;
        }
        for guide in &guides {
            if radius > 0.0008 {
                self.ribbon(guide, if count < 250 { 0.0065 } else { 0.0039 });
            }
            self.tube(guide, radius);
        }
        // Fill between nearby guides using the file's root triangles. Avoid bridging different locks.
        let start = word(g, 64)?;
        if start != 0 {
            for face in g.get(start..)?.get(..tri * 6)?.chunks_exact(6) {
                let idx = |i: usize| usize::from(u16::from_le_bytes([face[i], face[i + 1]]));
                let (Some(a), Some(b), Some(c)) =
                    (guides.get(idx(0)), guides.get(idx(2)), guides.get(idx(4)))
                else {
                    continue;
                };
                if (0..3)
                    .any(|k| (a[0][k] - b[0][k]).abs() > 0.03 || (a[0][k] - c[0][k]).abs() > 0.03)
                {
                    continue;
                }
                if self.positions.len() >= 180000 {
                    break;
                }
                let mid: Vec<V> = (0..steps)
                    .map(|j| std::array::from_fn(|k| (a[j][k] + b[j][k] + c[j][k]) / 3.))
                    .collect();
                if radius > 0.0008 {
                    self.ribbon(&mid, 0.003);
                }
                self.tube(&mid, radius * 0.7);
            }
        }
        Some(())
    }
}
impl Hair {
    fn shape(&self, cmd: &str) -> ResultT<Strands> {
        let (key, slot) = cmd.split_once(' ').ok_or("ID")?;
        let guid = if key.len() == 16 && key.bytes().all(|c| c.is_ascii_hexdigit()) {
            u64::from_str_radix(key, 16)?
        } else {
            rage_rpf::rpf9::names::hash64(key.as_bytes())
        };
        let pieces = self.assets.get(&guid).ok_or("Prameny")?;
        let width = match slot {
            "lashes" => 0.00016,
            "brows" => 0.00032,
            "beard" => 0.0007,
            _ => 0.00094,
        };
        let mut shape = Strands::default();
        let entries = self.r.entries()?;
        for &i in pieces.iter().take(32) {
            let Some(e) = entries.get(i) else { continue };
            let Some((n, _)) = self.r.resource_parts(e) else {
                continue;
            };
            let Ok(buf) = self.r.read(e) else { continue };
            let Some((sys, gfx)) = buf.split_at_checked(usize::try_from(n)?) else {
                continue;
            };
            shape.add(sys, gfx, width);
        }
        if shape.faces.is_empty() {
            return Err("Chybí prameny".into());
        }
        Ok(shape)
    }
    pub(super) fn mesh(&self, cmd: &str) -> ResultT<rage_formats::drawable::Mesh> {
        let shape = self.shape(cmd)?;
        Ok(rage_formats::drawable::Mesh {
            positions: shape.positions,
            indices: shape.faces,
            ..Default::default()
        })
    }
    pub(super) fn preview(&self, cmd: &str) -> ResultT<Vec<u8>> {
        let shape = self.shape(cmd)?;
        let mut out = Vec::new();
        out.write_all(b"HCM1")?;
        for n in [
            1,
            u32::try_from(shape.positions.len())?,
            u32::try_from(shape.faces.len())?,
            0x493328,
        ] {
            out.write_all(&n.to_le_bytes())?;
        }
        for f in shape.positions.iter().flatten() {
            out.write_all(&f.to_le_bytes())?;
        }
        for n in shape.faces {
            out.write_all(&n.to_le_bytes())?;
        }
        out.write_all(&[0; 8])?;
        Ok(out)
    }
}
