use std::sync::OnceLock;

pub fn reads_mode(mode: u8) -> bool {
    matches!(mode, 6 | 7) || rage_formats::bcpack::reads_mode(mode)
}

pub fn unpack(data: &[u8], mode: u8, size: usize) -> Result<Vec<u8>, String> {
    if !matches!(mode, 6 | 7) {
        return rage_formats::bcpack::unpack(data,mode,size).map_err(|e|e.to_string());
    }
    static TABLES: OnceLock<Result<fast_bcpack::Tables,String>> = OnceLock::new();
    let tables = TABLES.get_or_init(||fast_bcpack::Tables::parse(
        include_bytes!("bcpack-tables.bin")
    ).map_err(|e|e.to_string())).as_ref().map_err(Clone::clone)?;
    let mut blocks=vec![0;size];
    fast_bcpack::decode(mode,data,&mut blocks,tables).map_err(|e|e.to_string())?;
    Ok(blocks)
}
