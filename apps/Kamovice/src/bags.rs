fn bag_maps() -> Maps {
    let mut maps = Maps::load(true);
    for line in include_str!("bag_materials.txt").lines() {
        maps.materials.record(line);
    }
    maps
}

fn bag_request(id: &str, skin: &str) -> ResultT<String> {
    let valid = include_str!("BagCatalog.tsv").lines().any(|line| {
        let mut cols = line.split('\t');
        cols.next() == Some(id) && cols.nth(2) == Some(skin)
    });
    if !valid { return Err("Neznámá varianta tašky".into()); }
    Ok(format!("{id} gear @{skin}"))
}

fn stamp_bag(maps: &Maps, request: &str, drawable:&rage_formats::drawable::Drawable, shader:usize, (w,h,base): &mut Bitmap) -> ResultT<()> {
    let id = request.split_ascii_whitespace().next().ok_or("ID")?;
    let skin = request.split_once('@').ok_or("Varianta")?.1;
    let mut coords = None;
    for line in include_str!("bag_decals.txt").lines() {
        let mut fields = line.split_ascii_whitespace();
        if fields.next()!=Some(id) || fields.next()!=Some(skin) { continue; }
        let key = fields.next().ok_or("Potisk")?;
        let (pool,i) = maps.lookup(key).ok_or("Chybí potisk")?;
        let tex = pool.texture(i,Some(1024))?;
        let rgba = tex.to_rgba().ok_or("Formát potisku")?;
        let matrix: Vec<f32> = fields.map(str::parse).collect::<Result<_,_>>()?;
        if matrix.len()!=13 || tex.width==0 || tex.height==0 { return Err("Rozměry potisku".into()); }
        let coords = coords.get_or_insert_with(|| print_uvs(drawable,shader,*w,*h));
        for (p, &[mut u,mut v]) in base.chunks_exact_mut(4).zip(coords.iter()) {
            if !u.is_finite() {continue;}
            for m in matrix[1..].chunks_exact(6) {
                (u,v) = (u*m[0]+v*m[2]+m[4],u*m[1]+v*m[3]+m[5]);
                if !(0.0..1.0).contains(&u) || !(0.0..1.0).contains(&v) { break; }
            }
            if !(0.0..1.0).contains(&u) || !(0.0..1.0).contains(&v) {continue;}
            let x=(u*tex.width as f32) as usize;
            let y=(v*tex.height as f32) as usize;
            let at=4*(y*tex.width as usize+x);
            let ink=rgba.get(at..at+4).ok_or("Neúplný potisk")?;
            let a=(matrix[0]*f32::from(ink[3])/255.).clamp(0.,1.);
            for j in 0..3 {
                p[j]=(f32::from(p[j])*(1.-a)+f32::from(ink[2-j])*a).round() as u8;
            }
        }
    }
    Ok(())
}

// A print uses TEXCOORD1. Bake it once per shader into the repeating TEXCOORD0
// atlas used by the desktop renderer. The same shader spans several submeshes.
fn print_uvs(drawable:&rage_formats::drawable::Drawable, shader:usize, width:u32, height:u32) -> Vec<[f32;2]> {
    let (w,h)=(width as i32,height as i32);
    let mut out=vec![[f32::NAN;2];width as usize*height as usize];
    for mesh in &drawable.meshes {
        if usize::from(mesh.shader)!=shader || mesh.uvs1.len()!=mesh.uvs.len(){continue;}
        for tri in mesh.indices.chunks_exact(3) {
            let idx=[tri[0] as usize,tri[1] as usize,tri[2] as usize];
            if idx.iter().any(|&i| i>=mesh.uvs.len()){continue;}
            let [a,b,c]=idx.map(|i|[mesh.uvs[i][0]*width as f32,mesh.uvs[i][1]*height as f32]);
            let [p,q,r]=idx.map(|i|mesh.uvs1[i]);
            let (dx,dy,ex,ey)=(b[0]-a[0],b[1]-a[1],c[0]-a[0],c[1]-a[1]);
            let det=dx*ey-dy*ex;
            if !det.is_finite() || det.abs()<0.0001 {continue;}
            let range=|i:usize| (a[i].min(b[i]).min(c[i]).floor() as i32)..(a[i].max(b[i]).max(c[i]).ceil() as i32);
            let xs=range(0);
            let ys=range(1);
            if xs.end.saturating_sub(xs.start)>w*2 || ys.end.saturating_sub(ys.start)>h*2 {continue;}
            for y in ys {
                let v=y as f32+0.5-a[1];
                for x in xs.clone() {
                    let u=x as f32+0.5-a[0];
                    let s=(u*ey-v*ex)/det;
                    let t=(v*dx-u*dy)/det;
                    if s<0. || t<0. || s+t>1. {continue;}
                    let dest=(y.rem_euclid(h)*w+x.rem_euclid(w)) as usize;
                    out[dest]=[0,1].map(|i|p[i]+s*(q[i]-p[i])+t*(r[i]-p[i]));
                }
            }
        }
    }
    out
}
