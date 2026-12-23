use rage_formats::alias::{AliasTable, AliasTables};
use rage_formats::ttpf::Pool;
use rage_rpf::Rpf9;
use std::{
    collections::HashMap,
    io::{self, BufRead, Write},
    path::PathBuf,
};
fn aliases(dir: &std::path::Path) -> Result<AliasTables, Box<dyn std::error::Error>> {
    let archive = Rpf9::open(&dir.join("textures.rpf"))?;
    let mut aliases = AliasTables::default();
    for e in archive.entries()?.iter() {
        if e.size <= 32 * 1024 * 1024
            && !archive.is_archive(e)
            && archive
                .read_start(e, 4)
                .is_ok_and(|h| h.starts_with(b"EDUP"))
        {
            if let Some(t) = archive.read(e).ok().and_then(|b| AliasTable::parse(&b)) {
                aliases.push(t);
            }
        }
    }
    Ok(aliases)
}
fn main() -> io::Result<()> {
    let dir = PathBuf::from(
        std::env::args_os()
            .nth(1)
            .ok_or(io::ErrorKind::InvalidInput)?,
    );
    let aliases = aliases(&dir).unwrap_or_default();
    let mut pools = Vec::new();
    let mut entries = HashMap::<u64, (usize, usize, u32)>::new();
    let mut dirs = vec![dir.join("data/ttdb/peds")];
    if let Ok(packs) = dir.join("pack").read_dir() {
        dirs.extend(packs.flatten().map(|p| p.path().join("data/ttdb/peds")));
    }
    let extra: Vec<_> = dirs
        .iter()
        .filter_map(|p| p.parent().map(|q| q.to_owned()))
        .collect();
    dirs.extend(extra);
    dirs.sort();
    for dir in dirs {
        let Ok(files) = dir.read_dir() else { continue };
        let mut files: Vec<_> = files
            .flatten()
            .map(|f| f.path())
            .filter(|p| {
                p.extension()
                    .is_some_and(|s| s.eq_ignore_ascii_case("ttpf"))
            })
            .collect();
        files.sort();
        for path in files {
            let Ok(pool) = Pool::open(&path) else {
                continue;
            };
            for (i, key) in pool.keys().iter().enumerate() {
                let Some(d) = pool.descriptor(i) else {
                    continue;
                };
                let side = d.width.max(d.height);
                if d.is_2d() && *key != 0 && entries.get(key).is_none_or(|v| v.2 < side) {
                    entries.insert(*key, (pools.len(), i, side));
                }
            }
            pools.push(pool);
        }
    }
    let mut out = io::BufWriter::new(io::stdout().lock());
    for line in io::stdin().lock().lines() {
        let line = line?;
        let mut fields = line.split_whitespace();
        let limit = fields
            .next()
            .and_then(|f| f.parse::<u32>().ok())
            .unwrap_or(256)
            .min(2048);
        let mut get = || {
            let key = u64::from_str_radix(fields.next()?, 16).ok()?;
            let &(slot, i, side) = entries
                .get(&aliases.resolve(key))
                .or_else(|| entries.get(&key))?;
            if limit == 0 {
                return Some((side, 0, Vec::new()));
            }
            let t = pools[slot].texture(i, Some(limit)).ok()?;
            if t.width > 2048 || t.height > 2048 || t.width == 0 || t.height == 0 {
                return None;
            }
            let data = t.to_rgba()?;
            if data.len() != usize::try_from(t.width.checked_mul(t.height)?.checked_mul(4)?).ok()? {
                return None;
            }
            Some((t.width, t.height, data))
        };
        let (w, h, bytes) = get().unwrap_or_default();
        out.write_all(&w.to_le_bytes())?;
        out.write_all(&h.to_le_bytes())?;
        out.write_all(&bytes)?;
        out.flush()?;
    }
    Ok(())
}
