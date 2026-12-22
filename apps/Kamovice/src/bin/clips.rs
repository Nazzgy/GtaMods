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
use rage_formats::clip6;
fn load(r:&Rpf9,i:usize)->Option<rage_formats::clip::ClipDictionary>{
 let file=res(r,i)?;
 let mut other=vec![];
 let es=r.entries().ok()?;
 for hash in clip6::outside_dictionaries(&file).ok()?{
   if let Some(idx)=es.iter().position(|v|r.unnamed_hash(v)==Some(hash)) && let Some(part)=res(r,idx){other.push(part);}
 }
 clip6::parse_with(&file,&other).ok()
}
fn main()->Result<(),Box<dyn std::error::Error>>{
 let args:Vec<String>=std::env::args().collect();
 let r=Rpf9::open(Path::new(&args[1]))?;
 let es=r.entries()?;
 let mut out=BufWriter::new(std::fs::File::create(&args[2])?);
 let mut n=0;let mut ok=0;let mut clips=0;
 for (i,e) in es.iter().enumerate(){
    if !r.is_archive(e){continue}
    let child=r.open_child(e)?;
    let entries=child.entries()?;
    for (j,f) in entries.iter().enumerate(){
      let name=child.entry_name(f);
      if !name.ends_with(".#cd"){continue}
      n+=1;
      let Some(d)=load(&child,j) else {continue};
      ok+=1;
      for (k,c) in d.clips.iter().enumerate(){
         let Some(p)=c.parts.first() else{continue};
         let Some(a)=d.animations.get(p.animation) else{continue};
         if a.frames==0||a.tracks.is_empty(){continue}
         let title=c.name.replace(['\t','\n','\r']," ");
         writeln!(out,"{i}:{j}:{k}\t{}\t{}\t{:.3}\t{}\t{}",name.trim_end_matches(".#cd"),title,c.duration(),a.frames,a.tracks.len())?;
         clips+=1;
      }
    }
    out.flush()?;
    if i%10==0 {eprintln!("{i} {n} {ok} {clips}");}
 }
 eprintln!("total {n} dictionaries, parsed {ok} with {clips} clips");
 Ok(())
}
