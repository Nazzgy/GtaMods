// Some wrist props are stored around a local origin, rather than in body space.
fn fit_watch(sk: &rage_formats::drawable::Skeleton, d: &mut rage_formats::drawable::Drawable) -> ResultT<()> {
    let Some(wrist)=sk.find_name("SKEL_L_Hand") else {return Ok(())};
    let world=sk.world_transforms();
    let mut lo=[f32::INFINITY;3];
    let mut hi=[f32::NEG_INFINITY;3];
    for p in d.meshes.iter().flat_map(|m| m.positions.iter()) {
        for k in 0..3 {lo[k]=lo[k].min(p[k]);hi[k]=hi[k].max(p[k]);}
    }
    let center:[f32;3]=std::array::from_fn(|i| (lo[i]+hi[i])*0.5);
    if center[0].abs()>0.18 {return Ok(())}
    // Centre a local strap just above the joint, along the actual forearm.
    let mut mount=world[wrist];
    if let Some(arm)=sk.find_name("SKEL_L_Forearm"){
        for k in 12..15 { mount[k]+=(world[arm][k]-world[wrist][k])*0.065; }
    }
    for mesh in &mut d.meshes {
        for p in &mut mesh.positions {
            *p=rage_formats::math::transform_point(&mount,std::array::from_fn(|i| p[i]-center[i]));
        }
        for n in &mut mesh.normals {*n=rage_formats::math::transform_dir(&world[wrist],*n);}
        mesh.bone_indices=vec![[u16::try_from(wrist)?,0,0,0];mesh.positions.len()];
        mesh.bone_weights=vec![[1.,0.,0.,0.];mesh.positions.len()];
    }
    Ok(())
}
