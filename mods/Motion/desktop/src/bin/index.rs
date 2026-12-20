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
