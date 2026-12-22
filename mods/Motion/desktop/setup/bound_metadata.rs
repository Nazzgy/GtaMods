// Compiled inside a private build copy of the pinned rage-rpf module.
// Preserve the archive directory's exact stock identity and RSC8 descriptors.
impl Rpf9 {
    pub fn motion_bound(&self, entry: &Entry) -> Option<(u64, u32, u32)> {
        let (_, e) = self.native_entry(entry)?;
        if e.type_id != 6 {
            return None;
        }
        let Storage::Resource {system_flags, graphics_flags} = e.storage else {return None};
        Some((e.name_hash64?, system_flags, graphics_flags))
    }
}
