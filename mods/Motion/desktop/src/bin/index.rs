use rage_rpf::Rpf9;
use rage_resource::Resource;
use std::path::Path;
fn res(rpf:&Rpf9,i:usize)->Option<Resource>{
 let es=rpf.entries().ok()?;
 let e=es.get(i)?;
 let (n,_)=rpf.resource_parts(e)?;
 let mut system=rpf.read(e).ok()?;
 if n as usize>system.len(){return None;}
 let graphics=system.split_off(n as usize);
 Some(Resource{version:0,system,graphics})
}
use std::io::{BufWriter,Write};
fn visit(r:&Rpf9,key:&str,parent:&str,out:&mut impl Write,depth:usize)->std::io::Result<()>{
 if depth>8{return Ok(())}
 let es=match r.entries(){Ok(v)=>v,Err(e)=>{eprintln!("{}: {}",key,e);return Ok(())}};
 for (i,e) in es.iter().enumerate(){
    let name=r.entry_name(e).replace(['\t','\n','\r']," ");
    let id=format!("{}:{}",key,i);
    if r.is_archive(e){
        if let Ok(child)=r.open_child(e){visit(&child,&id,&format!("{parent}/{name}"),out,depth+1)?;}
        continue
    }
    writeln!(out,"{}\t{}\t{}\t{}\t{}",id,e.extension(),parent,name,r.unnamed_hash(e).unwrap_or_default())?;
 }
 Ok(())
}
fn main()->Result<(),Box<dyn std::error::Error>>{
 let args:Vec<String>=std::env::args().collect();
 if let [_,cmd,game,hash]=args.as_slice() && cmd=="--bounds" {
    return interior_bounds(Path::new(game),hash.parse()?);
 }
 let game=Path::new(&args[1]);
 for file in &args[3..] {
    let path=game.join(file);
    let r=Rpf9::open(&path)?;
    let mut out=BufWriter::new(std::fs::File::create(Path::new(&args[2]).join(format!("{}.tsv",file)))?);
    visit(&r,file,"",&mut out,0)?;
    out.flush()?;
    eprintln!("done {}",file);
 }
 Ok(())
}

// Keep archive access in the existing reader. The Atlas process validates both
// the MLO's 64-bit key and the placement before using this named resource.
fn interior_bounds(game: &Path, hash: u32) -> Result<(), Box<dyn std::error::Error>> {
    let path = game.join("levels.rpf");
    let levels = Rpf9::open(&path)?;
    if !levels.is_native() { return Err("Missing archive directory".into()); }
    let mut matched = None;
    for pack in levels.entries()?.iter().filter(|e| levels.is_archive(e)) {
        let parent = levels.entry_name(pack).to_ascii_lowercase();
        let shared = parent.contains("/interiors/instanced/");
        if !shared && !parent.contains("/interiors/unique/") { continue; }
        let archive = levels.open_child(pack)?;
        if !archive.is_native() { return Err("Missing interior directory".into()); }
        for entry in archive.entries()?.iter() {
            let name = archive.entry_name(entry);
            let Some(stem) = name.strip_suffix(".#bn") else { continue; };
            if !stem.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_')
                || rage_rpf::rpf9::names::hash32(stem.as_bytes()) != hash { continue; }
            if matched.is_some() { return Err("Ambiguous interior bound".into()); }
            let (system, graphics) = archive.resource_parts(entry).ok_or("Missing sections")?;
            if system == 0 || graphics != 0 || system > 32 << 20 { return Err("Unexpected bound layout".into()); }
            let (word, sys, gfx) = archive.motion_bound(entry).ok_or("Missing bound descriptor")?;
            if word == 0 || rage_rpf::rpf9::names::hash64(stem.as_bytes()) != word
                || sys & 15 != 2 || gfx != 15 { return Err("Wrong resource identity".into()); }
            let mut head = [0;16];
            head[..8].copy_from_slice(&word.to_le_bytes());
            head[8..12].copy_from_slice(&sys.to_le_bytes());
            head[12..].copy_from_slice(&gfx.to_le_bytes());
            let body = archive.read(entry)?;
            if body.len() as u64 != system { return Err("Truncated bound".into()); }
            // Prefix shared resources outside the stem alphabet. Never
            // install a placement-specific edit under the stock name.
            let label = if shared { format!("@{stem}") } else { stem.to_owned() };
            matched = Some((label, head, body));
        }
    }
    let (name, head, body) = matched.ok_or("No named interior bound")?;
    let mut out = std::io::stdout().lock();
    writeln!(out,"{name}")?;
    out.write_all(&head)?;
    out.write_all(&body)?;
    Ok(())
}
