use super::*;
use or_io::gta6::map::links::EntitySetLocation;
use or_world::streaming::Level;

fn sample() -> Plan {
    let children = (0..3)
        .map(|slot| Child {
            slot,
            room: 1,
            word: 0xFEED_FADE_1234_5678,
            fixed: slot == 2,
            model: ModelRef {
                archive: 1,
                offset: 2,
                entry: None,
            },
            rows: [
                [1., 0., 0., 3. + slot as f32],
                [0., 1., 0., -2.],
                [0., 0., 1., 1.],
            ],
            centre: Vec3::new(3. + slot as f32, -2., 1.),
            radius: 0.4,
            lod_dist: 100.,
            level: Level::Hd,
            hours: 0xFFFFFF,
            location: EntitySetLocation::Room(1),
            ambient: [1., 1.],
        })
        .collect();
    Plan::new(
        (10, 7),
        Placed {
            entity: 7,
            name: 18,
            children,
            centre: Vec3::ZERO,
            radius: 10.,
            lod_dist: 100.,
            own: glam::Mat4::IDENTITY,
            rooms: vec![],
            names: vec![],
            doors: vec![],
            portals: vec![],
            flux: vec![],
        },
    )
}

#[test]
fn pick_and_preview_only_one_copy() {
    let mut plan = sample();
    let c = *plan.child(1).unwrap();
    let pick = Tinted {
        node: plan.node,
        model: c.model,
        rows: c.rows,
        whole: true,
    };
    assert_eq!(plan.hit(&pick).unwrap(), 1);
    assert!(
        plan.hit(&Tinted {
            node: (10, 8),
            ..pick
        })
        .is_err()
    );
    plan.change(&[1], true).unwrap();
    plan.show(Some(1), false);
    let p = preview().unwrap();
    assert!(p.matches(10, &plan.building));
    assert!(!p.matches(11, &plan.building));
    assert!(p.tint(&c).is_none());
    assert!(p.tint(plan.child(0).unwrap()).is_some());
    plan.show(None, true);
    assert!(preview().unwrap().tint(&c).is_some());
    clear();
    assert!(preview().is_none());
}

#[test]
fn invalid_batch_is_atomic_and_history_branches() {
    let mut p = sample();
    assert!(p.change(&[0, 2], true).is_err());
    assert!(p.change(&[0, 999], true).is_err());
    assert!(!p.dirty() && !p.can_undo());
    p.change(&[0, 1], true).unwrap();
    p.history(false);
    assert_eq!(p.count(), 0);
    p.history(true);
    assert_eq!(p.count(), 2);
    p.history(false);
    p.change(&[1], true).unwrap();
    assert!(!p.can_redo());
    p.change(&[1], false).unwrap();
    assert!(!p.dirty());
}

#[test]
fn stale_or_duplicate_placement_never_moves_to_a_sibling() {
    let mut p = sample();
    p.change(&[0], true).unwrap();
    let data = p.project().unwrap();
    let q = sample().load(Project::parse(&data).unwrap()).unwrap();
    assert!(!q.dirty() && q.removed(0));
    assert!(q.script().unwrap_err().contains("#0"));
    let mesh = Mesh {
        low: Vec3::splat(-0.25),
        high: Vec3::splat(0.25),
        name: "crate".into(),
    };
    let volumes = q.model_volumes(&HashMap::from([(q.child(0).unwrap().model, mesh)]));
    let script = q.entry(false, &BTreeMap::new(), &volumes).unwrap();
    assert!(script.contains(
        "model=\"0xFEEDFADE12345678\",x=3,y=-2,z=1,slot=0,volumes={{3,-2,1,0.25,0,0,0,0.25,0,0,0,0.25}}"
    ));
    let mut stale = Project::parse(&data).unwrap();
    stale.removed[0].transform[0][3] += 0.01;
    assert!(sample().load(stale).is_err());
    let mut wrong = Project::parse(&data).unwrap();
    wrong.node.1 += 1;
    assert!(sample().load(wrong).is_err());
    let mut s = sample();
    s.building.children[1].rows = s.building.children[0].rows;
    assert!(s.change(&[0], true).is_err());
    s.building.children[1].rows[0][3] += 0.04;
    assert!(s.change(&[1], true).is_err());
    s.building.children[1].rows[0][3] += 0.15;
    s.change(&[0, 1], true).unwrap();
    let mut coincident = volumes.clone();
    coincident.insert(1, volumes[&0].clone());
    assert!(s.entry(false, &BTreeMap::new(), &coincident).is_err());
}

fn probe_box(centre: Vec3, half: Vec3) -> Volume {
    Volume::new(
        centre,
        [Vec3::X * half.x, Vec3::Y * half.y, Vec3::Z * half.z],
    )
    .unwrap()
}

#[test]
fn narrow_lookup_preserves_distinct_siblings_and_never_uses_a_coincident_origin() {
    let mut plan = sample();
    plan.building.children[1].rows[0][3] = 3.19;
    plan.change(&[0, 1], true).unwrap();
    let groups = plan
        .building
        .children
        .iter()
        .map(|c| (c.slot, vec![probe_box(origin(&c.rows), Vec3::splat(0.04))]))
        .collect();
    let empty = BTreeMap::new();
    let rules = plan.hide_rules(&empty, &groups).unwrap();
    for (slot, rule) in &rules {
        assert_eq!(rule.point, origin(&plan.child(*slot).unwrap().rows));
        assert!((rule.radius - 0.0855).abs() < 0.00001);
    }
    let script = plan.entry(false, &empty, &groups).unwrap();
    assert_eq!(script.matches(",radius=").count(), 2);
    assert!(!script.contains(",hide="));
    plan.building.children[1].rows[0][3] = 3.044;
    assert!(plan.hide_rules(&empty, &groups).is_err());
    plan.building.children[1].rows[0][3] = f32::NAN;
    assert!(plan.hide_rules(&empty, &groups).is_err());
}

#[test]
fn visual_rules_account_for_unselected_and_protected_siblings() {
    let mut plan = sample();
    plan.change(&[0], true).unwrap();
    let original = origin(&plan.child(0).unwrap().rows);
    let panel = probe_box(original + Vec3::Y, Vec3::new(0.2, 1., 0.4));
    let mut groups = BTreeMap::from([(0, vec![panel])]);
    let empty = BTreeMap::new();
    let get = |volumes: &BTreeMap<u32, Vec<Volume>>| plan.hide_rules(&empty, volumes).unwrap()[&0];
    let first = get(&groups);
    assert_eq!(first.point, original);
    assert_eq!(first.retry, Some(original + Vec3::Y));
    assert!(
        plan.entry(false, &empty, &groups)
            .unwrap()
            .contains(",retry={x=3,y=-1,z=1}")
    );
    // The unselected copy occupies the proposed retry, not our pivot.
    groups.insert(1, vec![probe_box(original + Vec3::Y, Vec3::splat(0.2))]);
    let no_retry = get(&groups);
    assert_eq!(no_retry.point, original);
    assert!(no_retry.retry.is_none());
    // The protected copy covers the pivot. Neither pivot nor centre is safe.
    groups.insert(2, vec![probe_box(original, Vec3::splat(0.2))]);
    let offset = get(&groups);
    assert!(offset.point.distance(original) > 0.3);
    assert!(offset.point.distance(original + Vec3::Y) > 0.3);
    assert_eq!(offset.radius, DEFAULT_RADIUS);
    assert!(offset.retry.is_none());
    assert!(
        plan.entry(false, &empty, &groups)
            .unwrap()
            .contains("x=3,y=-2,z=1,hide=")
    );
    // A matched custom anchor must not shift silently to another arm.
    assert!(
        plan.hide_rules(&BTreeMap::from([(0, original)]), &groups)
            .is_err()
    );
    groups.insert(2, vec![panel]);
    assert!(plan.hide_rules(&empty, &groups).is_err());
}

#[test]
fn spacing_includes_other_rules_and_their_approved_retries() {
    let mut plan = sample();
    plan.change(&[0, 1], true).unwrap();
    let a = origin(&plan.child(0).unwrap().rows);
    let b = origin(&plan.child(1).unwrap().rows);
    let groups = BTreeMap::from([
        (0, vec![probe_box(a + Vec3::X * 0.49, Vec3::splat(0.02))]),
        (1, vec![probe_box(b - Vec3::X * 0.36, Vec3::splat(0.02))]),
    ]);
    let rules = plan.hide_rules(&BTreeMap::new(), &groups).unwrap();
    let (one, two) = (rules[&0], rules[&1]);
    assert!(one.point.distance(two.point) > one.radius + two.radius + 0.001);
    assert!((MIN_RADIUS..=DEFAULT_RADIUS).contains(&two.radius) && two.radius < DEFAULT_RADIUS);
    assert!(one.retry.is_none() && two.retry.is_none());

    // Two parallel panels have safe original pivots at opposite ends.
    // Their centres clear the other mesh but not one another's retry sphere.
    let c = a + Vec3::Y;
    let d = c + Vec3::X * 0.15;
    plan.building.children[1].rows[0][3] = d.x;
    plan.building.children[1].rows[1][3] = d.y + 1.;
    let half = Vec3::new(0.02, 1., 0.1);
    let groups = BTreeMap::from([(0, vec![probe_box(c, half)]), (1, vec![probe_box(d, half)])]);
    let rules = plan.hide_rules(&BTreeMap::new(), &groups).unwrap();
    assert_eq!(rules[&0].retry, Some(c));
    assert!(rules[&1].retry.is_none());
}

#[test]
fn rotated_thin_sibling_uses_its_oriented_extent_and_missing_bounds_fail_closed() {
    let mut plan = sample();
    plan.change(&[0], true).unwrap();
    let pivot = origin(&plan.child(0).unwrap().rows);
    let diagonal = Volume::new(
        pivot + Vec3::X * 0.5,
        [
            Vec3::new(1., 1., 0.),
            Vec3::new(-0.03, 0.03, 0.),
            Vec3::Z * 0.3,
        ],
    )
    .unwrap();
    let mut groups = BTreeMap::from([
        (0, vec![probe_box(pivot, Vec3::splat(0.1))]),
        (1, vec![diagonal]),
    ]);
    let empty = BTreeMap::new();
    assert_eq!(plan.hide_rules(&empty, &groups).unwrap()[&0].point, pivot);
    groups.remove(&1);
    plan.building.children[1].centre = pivot;
    assert!(plan.hide_rules(&empty, &groups).is_err());
    plan.building.children[1].radius = f32::NAN;
    assert!(plan.hide_rules(&empty, &groups).is_err());
}

#[test]
fn export_keeps_the_stock_triangle_and_box_on_their_own_slot() {
    let mut plan = sample();
    plan.change(&[0, 1], true).unwrap();
    let mesh = Mesh {
        low: Vec3::splat(-0.25),
        high: Vec3::splat(0.25),
        name: "cargo".into(),
    };
    let volumes = plan.model_volumes(&HashMap::from([(plan.child(0).unwrap().model, mesh)]));
    let supports = BTreeMap::from([(
        1,
        vec![
            Support::Triangle([Vec3::ZERO, Vec3::X * 4., Vec3::Y * 4.]),
            Support::Box([Vec3::ONE, Vec3::X * 2., Vec3::Y * 0.02, Vec3::Z * 0.5]),
        ],
    )]);
    let entry = plan
        .entry_with_supports(false, &BTreeMap::new(), &volumes, &supports, None)
        .unwrap();
    assert_eq!(entry.matches("supports=").count(), 1);
    let row = entry.lines().find(|line| line.contains("slot=1,")).unwrap();
    assert!(row.ends_with(",supports={{0,0,0,4,0,0,0,4,0},{1,1,1,2,0,0,0,0.02,0,0,0,0.5}}},"));
    let private = |mounted, word| {
        plan.entry_with_supports(mounted, &BTreeMap::new(), &volumes, &supports, Some(word))
    };
    assert!(private(false, 1).is_err());
    assert!(private(true, 0).is_err());
    let script = private(true, 0x57feae0697470f97).unwrap();
    assert!(script.ends_with("}, true, \"0x57FEAE0697470F97\")\n"));
}

#[test]
fn probes_follow_the_drawable_instead_of_its_pivot_or_world_aabb() {
    let mut child = *sample().child(1).unwrap();
    child.rows = [[0., -2., 0., 10.], [1., 0., 0., 20.], [0., 0., 0.5, 3.]];
    let mut mesh = Mesh {
        low: Vec3::new(1., -2., 0.),
        high: Vec3::new(5., 0., 0.02),
        name: "panel".into(),
    };
    let Volume([centre, a, b, d]) = Volume::model(&child, &mesh).unwrap();
    assert_eq!(centre, Vec3::new(12., 23., 3.005));
    assert_eq!(a, Vec3::Y * 2.);
    assert_eq!(b, Vec3::NEG_X * 2.);
    assert_eq!(d, Vec3::Z * 0.01);
    mesh.high.z = 0.;
    assert!(Volume::model(&child, &mesh).is_none());
    mesh.high.z = -1.;
    assert!(Volume::model(&child, &mesh).is_none());
    mesh.high.z = f32::NAN;
    assert!(Volume::model(&child, &mesh).is_none());
    let axes = [Vec3::X, Vec3::Y, Vec3::Z];
    assert!(Volume::new(Vec3::splat(f32::INFINITY), axes).is_none());
    for bad in [Vec3::ZERO, Vec3::Y, Vec3::Z * 12.1, Vec3::splat(f32::NAN)] {
        assert!(Volume::new(Vec3::ZERO, [Vec3::X, Vec3::Y, bad]).is_none());
    }
}

#[test]
fn export_checks_every_slot_and_the_whole_runtime_budget() {
    let mut plan = sample();
    let child = *plan.child(0).unwrap();
    plan.building.children = (0..256)
        .map(|slot| {
            let mut c = child;
            c.slot = slot;
            c.rows[0][3] = slot as f32;
            c
        })
        .collect();
    let slots: Vec<_> = (0..256).collect();
    plan.change(&slots, true).unwrap();
    let mesh = Mesh {
        low: Vec3::splat(-0.25),
        high: Vec3::splat(0.25),
        name: "cargo".into(),
    };
    let mut groups = plan.model_volumes(&HashMap::from([(child.model, mesh)]));
    let anchors = BTreeMap::new();
    let export = |volumes: &BTreeMap<u32, Vec<Volume>>| plan.entry(false, &anchors, volumes);
    for group in groups.values_mut() {
        group.push(group[0]);
    }
    let script = export(&groups).unwrap();
    assert_eq!(script.matches(",volumes={{").count(), 256);
    assert!(script.contains(",slot=255,volumes="));
    let first = groups[&0][0];
    groups.get_mut(&0).unwrap().push(first);
    assert!(export(&groups).unwrap_err().contains("512"));
    groups.insert(0, vec![first; 17]);
    for group in groups.values_mut().skip(1) {
        group.truncate(1);
    }
    groups.remove(&1);
    groups.insert(2, vec![]);
    groups.insert(255, vec![first]);
    let invalid = export(&groups).unwrap_err();
    for slot in ["#0,", "#1,", "#2,", "#255"] {
        assert!(invalid.contains(slot), "{invalid}");
    }
}

#[test]
#[ignore = "requires local MOTION_GAME archives and an output directory in MOTION_CHECK"]
fn real_interior() {
    use crate::index;
    use or_job::{Cancel, Progress};
    use std::path::PathBuf;
    let game = PathBuf::from(std::env::var_os("MOTION_GAME").unwrap());
    let out = PathBuf::from(std::env::var_os("MOTION_CHECK").unwrap());
    let opened = index::open(
        &game,
        Some(&out),
        None,
        false,
        &Cancel::new(),
        &Progress::new(),
    )
    .unwrap()
    .unwrap();
    let bodies = Bodies::of(opened.index.clone());
    for row in opened.index.maps.iter().filter(|r| r.held == 0) {
        let Ok(body) = bodies.read_install(row.name) else {
            continue;
        };
        for (i, e) in body.map.entities.iter().enumerate() {
            if !e.interior {
                continue;
            }
            let node = (row.name, i as u32);
            let Ok(mut plan) = Plan::read(&bodies, node) else {
                continue;
            };
            if plan.building.children.len() < 15 {
                continue;
            }
            let Some(c) = plan
                .building
                .children
                .iter()
                .find(|c| plan.blocked(c).is_none())
            else {
                continue;
            };
            let slot = c.slot;
            let c = *c;
            // Exercise the real world selection loop, with only GPU readiness simulated.
            let mut stream = crate::stream::Streamer::new(opened.index.clone());
            let view = or_world::streaming::View::at(c.centre, 1.);
            let visible = |frame: &crate::stream::Selected| {
                frame
                    .instances
                    .iter()
                    .filter(|item| {
                        item.node == node
                            && item.rows == c.rows
                            && frame.models[item.model as usize] == c.model
                    })
                    .count()
            };
            let start = std::time::Instant::now();
            loop {
                stream.stream(&view);
                if visible(&stream.select(&view, &|_| Some(true))) == 1 {
                    break;
                }
                assert!(start.elapsed().as_secs() < 45, "Placement was not drawn");
                std::thread::sleep(std::time::Duration::from_millis(50));
            }
            plan.change(&[slot], true).unwrap();
            plan.show(None, false);
            let frame = stream.select(&view, &|_| Some(true));
            assert_eq!(visible(&frame), 0);
            clear();
            assert_eq!(visible(&stream.select(&view, &|_| Some(true))), 1);
            let saved = plan.project().unwrap();
            let again = Plan::read(&bodies, node)
                .unwrap()
                .load(Project::parse(&saved).unwrap())
                .unwrap();
            assert!(again.removed(slot));
            let script = again.script().unwrap();
            assert_eq!(script, plan.script().unwrap());
            assert!(script.contains(&format!(",slot={slot},volumes=")));
            plan.history(false);
            assert_eq!(plan.count(), 0);
            std::fs::write(out.join("example.motionroom"), saved).unwrap();
            std::fs::write(out.join("InteriorObjRemove.luau"), script).unwrap();
            println!(
                "Round trip with {} independent placements",
                plan.building.children.len()
            );
            return;
        }
    }
    panic!("No editable interior located");
}
