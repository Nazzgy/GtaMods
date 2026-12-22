use super::*;

#[test]
fn motion_low_details_need_a_floor_and_the_actual_contact_triangle() {
    let floor = [[
        Vec3::new(-1., -1., 0.),
        Vec3::new(3., -1., 0.),
        Vec3::new(-1., 3., 0.),
    ]];
    let (a, b, c) = (Vec3::X * 0.25, Vec3::Y * 0.1, Vec3::Z * 0.025);
    let corners = [Vec3::ZERO, b + c, a + c, a + b, a + b + c, a, b, c];
    let tri = [c, a + c, b + c];
    assert!(floor_detail(&corners, Mat4::IDENTITY, &floor).is_some());
    assert!(floor_detail(&corners, Mat4::IDENTITY, &[]).is_none());
    assert!(covers_detail(&corners, tri));
    assert!(!covers_detail(&corners, tri.map(|p| p - c)));
    assert!(!covers_detail(&corners, tri.map(|p| p + a)));
    let probe = |x| {
        Volume::new(
            Vec3::new(x, 0.02, 0.3),
            [Vec3::X * 0.2, Vec3::Y * 0.2, Vec3::Z * 0.3],
        )
        .unwrap()
    };
    assert!(probes_top(probe(0.03), tri));
    assert!(!probes_top(probe(-0.15), tri));
}

#[test]
fn motion_fixture_requires_distinct_matching_corners_outside_the_target() {
    let (a, b, c) = (Vec3::X, Vec3::Y, Vec3::Z);
    let corners = [Vec3::ZERO, b + c, a + c, a + b, Vec3::ONE, a, b, c];
    let candidate = Candidate {
        slot: 2,
        from_room: Mat4::IDENTITY,
        mesh: Mesh {
            low: Vec3::ZERO,
            high: Vec3::ONE,
            name: "stand".into(),
        },
    };
    let shape = candidate.exact_box(&corners, Mat4::IDENTITY).unwrap();
    let target = |x| Volume::new(Vec3::new(x, 0.5, 0.5), [a * 0.4, b * 0.5, c * 0.5]).unwrap();
    assert!(separate_fixture(target(0.), shape));
    assert!(!separate_fixture(target(0.5), shape));
    let mut broken = corners;
    broken[1] = corners[2];
    assert!(candidate.exact_box(&broken, Mat4::IDENTITY).is_none());
    broken[1] = corners[1] + Vec3::Y * 0.01;
    assert!(candidate.exact_box(&broken, Mat4::IDENTITY).is_none());
}

#[test]
fn motion_shared_bounds_require_both_hashes_and_a_verified_placement() {
    let stem = b"INT_TEST_1";
    let (word, short) = (name_hash64(stem), name_hash32(stem));
    let mut data = b"@INT_TEST_1\n".to_vec();
    data.extend(word.to_le_bytes());
    data.extend(18u32.to_le_bytes());
    data.extend(15u32.to_le_bytes());
    data.extend([0; 16]);
    let shared = Source::parse(&data, word, short).unwrap();
    assert!(shared.shared);
    assert!(
        shared
            .edit(&[(0, 0)], None)
            .unwrap_err()
            .contains("Sdílený")
    );
    assert!(!Source::parse(&data[1..], word, short).unwrap().shared);
    assert!(Source::parse(&data, word, short ^ 1).is_err());
    assert!(Source::parse(&data, word ^ 1, short).is_err());
    data[12] ^= 1;
    assert!(Source::parse(&data, word, short).is_err());
}

#[test]
fn motion_stair_end_needs_connected_levels_and_a_matching_edge() {
    let flight = [0.2, 0.4, 0.6, 0.8].map(|z| {
        let p = Vec3::new(z, 0., z);
        [p, p + Vec3::X * 0.2, p + Vec3::Y * 3.]
    });
    let ramp = [Vec3::ZERO, Vec3::new(1.2, 0., 1.), Vec3::Y * 3.];
    let side = [Vec3::ZERO, Vec3::new(0.7, 0., 0.4), Vec3::new(0.5, 0., 0.1)];
    assert!(beside_steps(ramp, &flight));
    assert!(!beside_steps(ramp, &flight[..2]));
    assert!(step_end(side, &[ramp]));
    assert!(!step_end(side.map(|p| p + Vec3::Y * 0.15), &[ramp]));
    assert!(!step_end(side, &[]));
}

#[test]
fn motion_supports_require_bounded_overlapping_retained_geometry() {
    let up = [1, 2, u16::MAX];
    let floor = [
        Vec3::new(-4., -4., 1.),
        Vec3::new(4., -4., 1.),
        Vec3::new(4., 4., 1.),
    ];
    let stair = [
        Vec3::new(1., 2., 0.6),
        Vec3::new(1., -0.25, 0.6),
        Vec3::new(1., 2., 0.4),
    ];
    assert!(structural_face(floor, up));
    assert!(structural_face(stair, up));
    assert!(!structural_face(floor, [u16::MAX; 3]));
    assert!(!structural_face(floor.map(|p| p * 0.1), up));
    assert!(!structural_face(
        [floor[0], floor[1], floor[2] + Vec3::Z * 4.],
        up
    ));
    let probe = |centre, half: f32| {
        Volume::new(centre, [Vec3::X * half, Vec3::Y * half, Vec3::Z * half]).unwrap()
    };
    assert!(overlaps(
        probe(Vec3::new(1., 1.98, 0.6), 0.2),
        Support::Triangle(stair),
        0.04
    ));
    assert!(overlaps(
        probe(Vec3::new(2., -2., 1.1), 0.2),
        Support::Triangle(floor),
        0.04
    ));
    // Inside the triangle's AABB but beyond its diagonal edge.
    assert!(!overlaps(
        probe(Vec3::new(-2., 2., 1.), 0.2),
        Support::Triangle(floor),
        0.04
    ));
    assert!(!overlaps(
        probe(Vec3::new(2., -2., 2.), 0.2),
        Support::Triangle(floor),
        0.04
    ));
    // A long thin rail on a known platform, not the contents of a shelf.
    let x = Vec3::X * 4.;
    let y = Vec3::Y * 0.06;
    let z = Vec3::Z;
    let panel = [Vec3::ZERO, y + z, x + z, x + y, x + y + z, x, y, z]
        .map(|p| p + Vec3::new(-2., -3., 1.007));
    let known = rail(&panel, Mat4::IDENTITY, &[floor]).unwrap();
    assert!(overlaps(probe(Vec3::new(0., -3., 1.4), 0.4), known, 0.04));
    assert!(!overlaps(probe(Vec3::new(0., -3., 1.4), 2.), known, 0.04));
    assert!(!overlaps(probe(Vec3::new(0., -2., 1.4), 0.4), known, 0.04));
    assert!(rail(&panel, Mat4::IDENTITY, &[]).is_none());
    assert!(rail(&panel, Mat4::from_translation(Vec3::Z), &[floor]).is_none());
}

#[test]
fn motion_detail_follows_both_arms_without_taking_the_floor_or_gap() {
    let make = |origin: Vec3, size: Vec3| {
        let x = Vec3::X * size.x;
        let y = Vec3::Y * size.y;
        let z = Vec3::Z * size.z;
        [Vec3::ZERO, y + z, x + z, x + y, size, x, y, z].map(|p| p + origin)
    };
    let mut boxes = BTreeMap::from([
        ((0, 0), make(Vec3::ZERO, Vec3::new(4., 1., 1.))),
        ((0, 1), make(Vec3::ZERO, Vec3::new(1., 3., 1.))),
        ((1, 4), make(Vec3::ZERO, Vec3::new(4., 0.04, 1.))),
        ((2, 7), make(Vec3::ZERO, Vec3::new(0.04, 3., 1.))),
        ((2, 8), make(Vec3::new(2., 2., 0.), Vec3::splat(0.4))),
    ]);
    let base = vec![(0, 0), (0, 1)];
    let transform = Mat4::from_translation(Vec3::new(4., 7., 2.));
    let probes = base
        .iter()
        .map(|id| coarse_volume(&boxes[id], transform))
        .collect::<Option<Vec<_>>>()
        .unwrap();
    assert_eq!(
        probes,
        [
            Volume::new(
                Vec3::new(6., 7.5, 2.5),
                [Vec3::X * 2., Vec3::Y * 0.5, Vec3::Z * 0.5]
            )
            .unwrap(),
            Volume::new(
                Vec3::new(4.5, 8.5, 2.5),
                [Vec3::X * 0.5, Vec3::Y * 1.5, Vec3::Z * 0.5]
            )
            .unwrap(),
        ]
    );
    assert!(coarse_volume(&boxes[&(0, 0)], Mat4::ZERO).is_none());
    let collect = |b: &BTreeMap<Piece, Corners>| {
        let mut links = BTreeMap::from([(9, base.clone())]);
        include_detail(&mut links, &[9].into(), b, &[(0, 0), (0, 1)].into());
        links.remove(&9).unwrap()
    };
    assert_eq!(collect(&boxes), vec![(0, 0), (0, 1), (1, 4), (2, 7)]);
    boxes.insert((2, 9), make(Vec3::ZERO, Vec3::new(2., 1., 0.02)));
    assert_eq!(collect(&boxes), base);
    boxes.remove(&(2, 9));
    boxes.remove(&(1, 4));
    assert_eq!(collect(&boxes), base);
}

#[test]
fn motion_box_matching_rejects_shared_and_structural_shapes() {
    let c = Candidate {
        slot: 1,
        from_room: Mat4::IDENTITY,
        mesh: Mesh {
            low: Vec3::ZERO,
            high: Vec3::ONE,
            name: "chair".into(),
        },
    };
    let other = Candidate {
        slot: 2,
        from_room: Mat4::IDENTITY,
        mesh: c.mesh.clone(),
    };
    let corners = std::array::from_fn(|i| {
        Vec3::new((i & 1) as f32, ((i >> 1) & 1) as f32, ((i >> 2) & 1) as f32)
    });
    assert!(owner(std::slice::from_ref(&c), &corners, None).is_some());
    assert!(
        owner(
            std::slice::from_ref(&c),
            &corners.map(|p| p + Vec3::X),
            None
        )
        .is_none()
    );
    assert!(
        owner(
            std::slice::from_ref(&c),
            &corners.map(|p| p * Vec3::new(1., 1., 0.02)),
            None
        )
        .is_none()
    );
    let mut both = [c, other];
    assert!(owner(&both, &corners, None).is_none());
    both[0].mesh.name = "bespoke_floor".into();
    assert!(owner(&both[..1], &corners, None).is_none());
}

#[cfg(test)]
fn check_vfs_export(output: &Path) {
    assert_eq!(fs::read(output.join("plugins/vise-vfs.asi")).unwrap(), VFS);
    assert!(VFS.starts_with(b"MZ"));
    assert_eq!(fs::read_dir(output.join("plugins")).unwrap().count(), 1);
    assert_eq!(
        fs::read(output.join("licenses/Motion-VFS.txt")).unwrap(),
        VFS_NOTICE
    );
    assert!(
        std::str::from_utf8(VFS_NOTICE)
            .unwrap()
            .contains("MIT License")
    );
    assert!(!output.join("vise.ini").exists());
    assert!(!output.join("vise-vfs.ini").exists());
    assert!(!output.join("vise_core.dll").exists());
}

#[test]
#[ignore = "requires MOTION_GAME, MOTION_CHECK, MOTION_READER and MOTION_LIB"]
fn motion_instance_collision_round_trip() {
    use or_job::{Cancel, Progress};
    use or_world_gta6::index;
    let path = |key| PathBuf::from(std::env::var_os(key).unwrap());
    let (game, check, reader, library) = (
        path("MOTION_GAME"),
        path("MOTION_CHECK"),
        path("MOTION_READER"),
        path("MOTION_LIB"),
    );
    let opened = index::open(
        &game,
        Some(&check),
        None,
        false,
        &Cancel::new(),
        &Progress::new(),
    )
    .unwrap()
    .unwrap();
    let bodies = Bodies::of(opened.index);
    let node = (4281430927, 0);
    let mut plan = Plan::read(&bodies, node).unwrap();
    let analysis = Analysis::inspect(&bodies, node, &game, &reader).unwrap();
    assert!(analysis.shared());
    assert_eq!(analysis.links[&76], [(2, 11)]);
    let mut keys = std::collections::BTreeSet::new();
    for map_id in [
        node.0, 3951942185, 1438519889, 2715222548, 1145526150, 2361313877,
    ] {
        let map = bodies.read_install(map_id).unwrap().map;
        let placement =
            instance::Placement::from_map(&map, (map_id, 0), &analysis.source.name).unwrap();
        assert_eq!(placement.original_word, 0x57feae0697470f97);
        assert!(keys.insert(placement.stem()));
    }
    let expected = "mlo_57feae0697470f97_c4dc5f45_c5177f90_41165ceb";
    assert_eq!(analysis.output_stem(), expected);
    assert!(analysis.replacement(&plan).unwrap().is_none());
    plan.change(&[76], true).unwrap();
    let mut wrong = analysis.replacement(&plan).unwrap().unwrap();
    wrong.stem = analysis.source.name.clone();
    assert!(bundle(&check, &plan, Some(&analysis), Some(wrong), &library).is_err());
    let output = bundle(
        &check,
        &plan,
        Some(&analysis),
        analysis.replacement(&plan).unwrap(),
        &library,
    )
    .unwrap();
    let folder = output.join("mods/stream/InteriorObjRemove");
    println!("Private export {}", output.display());
    check_vfs_export(&output);
    let addon = folder.join("addon");
    assert_eq!(fs::read_dir(&folder).unwrap().count(), 1);
    assert_eq!(fs::read_dir(&addon).unwrap().count(), 1);
    let bytes = fs::read(addon.join(format!("{expected}.zbn"))).unwrap();
    let after = headerless::read_bound(&bytes[16..]).unwrap();
    let mut reference = read(&analysis.source.bytes).unwrap();
    let Some(Ok(ChildBound::Geometry(g))) = reference.children[2].bound.as_mut() else {
        panic!("Missing shop geometry")
    };
    assert!(matches!(g.primitives[11], Primitive::Box(_)));
    delete_bound_primitive(g, 11).unwrap();
    verify(&reference, &after).unwrap();
    let script = fs::read_to_string(output.join("scripts/InteriorObjRemove.luau")).unwrap();
    assert!(script.contains(",slot=76,"));
    assert!(script.ends_with("}, true, \"0x57FEAE0697470F97\")\n"));
    assert_eq!(
        fs::read(output.join("scripts/lib/interior_obj_remove.luau")).unwrap(),
        fs::read(library).unwrap()
    );
    plan.history(false);
    assert!(analysis.replacement(&plan).unwrap().is_none());
    plan.history(true);
    assert_eq!(analysis.replacement(&plan).unwrap().unwrap().bounds, bytes);
}

#[test]
#[ignore = "requires MOTION_GAME, MOTION_CHECK, MOTION_READER, MOTION_LIB and the real_interior sample"]
fn motion_collision_round_trip() {
    use or_job::{Cancel, Progress};
    use or_world_gta6::{index, motion_rooms::Project};
    let path = |k| PathBuf::from(std::env::var_os(k).unwrap());
    let (game, check, reader) = (
        path("MOTION_GAME"),
        path("MOTION_CHECK"),
        path("MOTION_READER"),
    );
    let project = Project::parse(&fs::read(check.join("example.motionroom")).unwrap()).unwrap();
    let index = index::open(
        &game,
        Some(&check),
        None,
        false,
        &Cancel::new(),
        &Progress::new(),
    )
    .unwrap()
    .unwrap()
    .index;
    let bodies = Bodies::of(index);
    let mut plan = Plan::read(&bodies, project.node).unwrap();
    let a = Analysis::inspect(&bodies, plan.node, &game, &reader).unwrap();
    println!(
        "{} matched objects, {} model labels",
        a.links.len(),
        a.labels.len()
    );
    for (slot, ps) in a.links.iter().take(15) {
        println!(
            "slot {slot}: {:?} -> {ps:?}",
            a.labels.get(&plan.child(*slot).unwrap().word)
        );
    }
    let slot = *a.links.keys().next().expect("no matched box");
    assert!(a.replacement(&plan).unwrap().is_none());
    plan.change(&[slot], true).unwrap();
    let replacement = a.replacement(&plan).unwrap().unwrap();
    let name = format!("{}.zbn", replacement.stem);
    let bytes = replacement.bounds;
    assert_eq!(&bytes[..8], b"RSC8\x2f\x1f\0\0");
    let count = |b: &Bound| {
        b.children
            .iter()
            .map(|c| match &c.bound {
                Some(Ok(ChildBound::Geometry(g))) => g.primitives.len(),
                _ => 0,
            })
            .sum::<usize>()
    };
    assert_eq!(
        count(&read(&a.source.bytes).unwrap()) - a.count(slot),
        count(&headerless::read_bound(&bytes[16..]).unwrap())
    );
    let triangles = |b: &Bound| {
        b.children
            .iter()
            .map(|c| match &c.bound {
                Some(Ok(ChildBound::Geometry(g))) => g
                    .primitives
                    .iter()
                    .filter(|p| matches!(p, Primitive::Triangle { .. }))
                    .count(),
                _ => 0,
            })
            .sum::<usize>()
    };
    let before = read(&a.source.bytes).unwrap();
    let after = headerless::read_bound(&bytes[16..]).unwrap();
    assert_eq!(triangles(&before), triangles(&after));
    println!(
        "Primitives {} -> {}, retained {} triangles",
        count(&before),
        count(&after),
        triangles(&before)
    );
    let dir = bundle(
        &check,
        &plan,
        Some(&a),
        a.replacement(&plan).unwrap(),
        &path("MOTION_LIB"),
    )
    .unwrap();
    check_vfs_export(&dir);
    assert_eq!(
        fs::read(dir.join("mods/stream/InteriorObjRemove").join(name)).unwrap(),
        bytes
    );
    let script = a.entry(&plan, true).unwrap();
    assert_eq!(
        fs::read_to_string(dir.join("scripts/InteriorObjRemove.luau")).unwrap(),
        script
    );
    assert!(script.ends_with("}, true)\n"));
    assert!(script.contains(&format!(",slot={slot},volumes=")));
    if a.authored(slot) {
        assert!(script.contains(",hide={"));
        if a.source
            .name
            .eq_ignore_ascii_case("AP02B_TER_1_GFA_BESPOKE")
            && slot == 9
        {
            assert_eq!(a.volumes[&slot].len(), 2);
            assert_eq!(a.count(slot), 22);
        }
    }
    println!("Output {}", dir.display());
    fs::write(check.join("collision.motionroom"), plan.project().unwrap()).unwrap();
    plan.history(false);
    assert!(a.replacement(&plan).unwrap().is_none());
    let mut scripts_only = Plan::read(&bodies, project.node).unwrap();
    scripts_only.change(&[slot], true).unwrap();
    let scripts = bundle(&check, &scripts_only, None, None, &path("MOTION_LIB")).unwrap();
    check_vfs_export(&scripts);
    assert!(
        fs::read_to_string(scripts.join("scripts/InteriorObjRemove.luau"))
            .unwrap()
            .contains(&format!(",slot={slot},"))
    );
    println!("Script export {}", scripts.display());
    assert!(!scripts.join("mods").exists());
    check_vfs_export(&dir);
    plan.history(true);
    assert_eq!(a.replacement(&plan).unwrap().unwrap().bounds, bytes);
}
