//! Reversible edits to individual drawable children of a single GTA VI interior.
use crate::index::{ModelRef, WorldIndex};
use crate::interior::{Child, Placed, read_placed};
use crate::stream::Rows;
use crate::stream::pick::{Bodies, Tinted};
use glam::{Mat3, Mat4, Vec3};
use or_io::container::rpf::{Rpf9BodyKind, Rpf9ZlibRun, read_rpf9_body};
use or_io::gta6::headerless::{self, Entry, Resource};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs::File;
use std::sync::{
    Arc, RwLock,
    atomic::{AtomicU64, Ordering},
};

type Node = (u32, u32);
const FORMAT: &str = "motion.interior.1";
const BUILD: &str = "1.0.2.1";
const LIMIT: usize = 256;
const MAX_VOLUMES: usize = 512;
const DEFAULT_RADIUS: f32 = 0.10;
const MIN_RADIUS: f32 = 0.02;
const MIN_SEPARATION: f32 = 0.045;

/// Read model space bounds independently of the optional building collision file.
#[derive(Clone)]
pub struct Mesh {
    pub low: Vec3,
    pub high: Vec3,
    pub name: String,
}

fn mesh(
    files: &mut HashMap<u32, File>,
    index: &WorldIndex,
    key: ModelRef,
    detail: Option<(Mat4, &mut dyn FnMut([Vec3; 3]))>,
) -> Option<Mesh> {
    let file = match files.entry(key.archive) {
        std::collections::hash_map::Entry::Occupied(e) => e.into_mut(),
        std::collections::hash_map::Entry::Vacant(e) => {
            e.insert(File::open(index.archives.get(key.archive as usize)?).ok()?)
        }
    };
    let (find, bytes) = read_rpf9_body(&*file, key.offset, 128 << 20).ok()?;
    let Rpf9BodyKind::Zlib(Rpf9ZlibRun {
        resource: Some(resource),
        signature: Some(signature),
        ..
    }) = find.kind
    else {
        return None;
    };
    let (v, p) = resource.sections(&bytes);
    let read = headerless::read(signature, v, Some(p)).ok()?;
    let d = match (&read, key.entry) {
        (Resource::Drawable(d), None) => d,
        (Resource::DrawableWithBound(r), None) => &r.drawable,
        (Resource::Dictionary(dict), Some(code)) => {
            dict.entries.iter().find_map(|(k, e)| match e {
                Ok(Entry::Drawable(d)) if *k == code => Some(&**d),
                _ => None,
            })?
        }
        _ => return None,
    };
    // Only opaque, unskinned high-detail faces of a static drawable can
    // corroborate a retained solid. Bounds and decal planes are insufficient.
    if let (Some((world, visit)), Resource::Drawable(_)) = (detail, &read) {
        let models = d.levels[0].as_ref()?;
        let buckets = headerless::shader_buckets(signature, v, key.entry).ok()?;
        for g in models.iter().flat_map(|m| &m.geometries).flatten() {
            if !g.vertices.weights.is_empty()
                || !buckets
                    .get(g.shader as usize)
                    .is_some_and(|b| b & 0x7f == 0)
            {
                continue;
            }
            let Ok(vertices) = &g.positions else { continue };
            for tri in &g.triangles {
                let [Some(a), Some(b), Some(c)] = tri.map(|i| vertices.get(i as usize)) else {
                    continue;
                };
                let points = [a, b, c].map(|p| world.transform_point3(Vec3::from(*p)));
                let [a, b, c] = points;
                if (b - a).cross(c - a).normalize_or_zero().z >= 0.999 {
                    visit(points);
                }
            }
        }
    }
    Some(Mesh {
        low: d.box_min.into(),
        high: d.box_max.into(),
        name: d.name.clone(),
    })
}

pub fn placement(child: &Child) -> Mat4 {
    let [a, b, c] = child.rows;
    Mat4::from_cols_array_2d(&[a, b, c, [0., 0., 0., 1.]]).transpose()
}

/// World centre followed by the three world half axes. Keep the orientation of
/// thin or turned furniture, even when its placement scales the original mesh.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Volume([Vec3; 4]);

/// Exact retained world geometry, never a plane extending past its vertices.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Support {
    Triangle([Vec3; 3]),
    Box([Vec3; 4]),
}

fn vectors_luau(vectors: &[Vec3]) -> String {
    let values = vectors
        .iter()
        .flat_map(|v| v.to_array())
        .map(|x| x.to_string())
        .collect::<Vec<_>>();
    format!("{{{}}}", values.join(","))
}

impl Support {
    fn luau(&self) -> String {
        match self {
            Self::Triangle(points) => vectors_luau(points),
            Self::Box(parts) => vectors_luau(parts),
        }
    }
}

impl Volume {
    pub fn parts(&self) -> [Vec3; 4] {
        self.0
    }

    pub fn new(centre: Vec3, mut axes: [Vec3; 3]) -> Option<Self> {
        if !centre.is_finite()
            || centre.x.abs() >= 100000.
            || centre.y.abs() >= 100000.
            || centre.z.abs() >= 4000.
        {
            return None;
        }
        for axis in &mut axes {
            let length = axis.length();
            if !length.is_finite() || length <= 0. || length > 12. {
                return None;
            }
            if length < 0.01 {
                *axis *= 0.01 / length;
            }
        }
        let [a, b, d] = axes;
        let determinant = a.normalize().cross(b.normalize()).dot(d.normalize());
        if !determinant.is_finite() || determinant.abs() < 0.99 {
            return None;
        }
        Some(Self([centre, a, b, d]))
    }

    fn model(child: &Child, mesh: &Mesh) -> Option<Self> {
        let half = (mesh.high - mesh.low) * 0.5;
        if !half.is_finite() || half.min_element() <= 0. {
            return None;
        }
        let world = placement(child);
        Self::new(
            world.transform_point3(mesh.low + half),
            [
                world.x_axis.truncate() * half.x,
                world.y_axis.truncate() * half.y,
                world.z_axis.truncate() * half.z,
            ],
        )
    }

    fn luau(&self) -> String {
        vectors_luau(&self.0)
    }

    // The clamped point lies on or inside this oriented box. The support
    // plane gives a lower bound even for slightly skewed quantised axes.
    // Use the upper distance for the target, the lower one for siblings.
    fn distances(&self, point: Vec3) -> (f32, f32) {
        let [centre, a, b, d] = self.0;
        let basis = Mat3::from_cols(a, b, d);
        let offset = point - centre;
        let local = (basis.inverse() * offset).clamp(-Vec3::ONE, Vec3::ONE);
        let delta = offset - basis * local;
        let n = delta.normalize_or_zero();
        let extent = a.dot(n).abs() + b.dot(n).abs() + d.dot(n).abs();
        ((offset.dot(n) - extent).max(0.), delta.length())
    }
}

#[derive(Clone, Copy, Debug)]
struct HideRule {
    point: Vec3,
    radius: f32,
    retry: Option<Vec3>,
}

fn lookup_radius(child: &Child, siblings: &[Child]) -> Option<f32> {
    let pivot = origin(&child.rows);
    let mut radius = DEFAULT_RADIUS;
    for other in siblings {
        if other.slot == child.slot || other.word != child.word {
            continue;
        }
        let distance = pivot.distance(origin(&other.rows));
        if !distance.is_finite() || distance < MIN_SEPARATION {
            return None;
        }
        radius = radius.min(0.45 * distance);
    }
    Some(radius)
}

struct Anchors<'a> {
    siblings: Vec<&'a Child>,
    volumes: &'a BTreeMap<u32, Vec<Volume>>,
    rules: &'a BTreeMap<u32, HideRule>,
}

impl Anchors<'_> {
    fn clearance(&self, child: &Child, candidate: Vec3, mut radius: f32) -> Option<f32> {
        if !candidate.is_finite()
            || candidate.x.abs() >= 100000.
            || candidate.y.abs() >= 100000.
            || candidate.z.abs() >= 4000.
            || candidate.distance(origin(&child.rows)) > 100.
        {
            return None;
        }
        for &other in &self.siblings {
            if other.slot == child.slot {
                continue;
            }
            let distance = match self
                .volumes
                .get(&other.slot)
                .filter(|boxes| !boxes.is_empty())
            {
                Some(boxes) => boxes
                    .iter()
                    .map(|b| b.distances(candidate).0)
                    .fold(f32::INFINITY, f32::min),
                None if other.centre.is_finite()
                    && other.radius.is_finite()
                    && other.radius > 0. =>
                {
                    candidate.distance(other.centre) - other.radius
                }
                None => return None,
            };
            if !distance.is_finite() {
                return None;
            }
            // Reserve a little extra clearance for archive quantisation. Keep
            // the hide sphere outside the other object's pivot as well.
            radius = radius.min(distance - 0.005);
            let pivot = origin(&other.rows);
            let other_max = DEFAULT_RADIUS.min(0.45 * origin(&child.rows).distance(pivot));
            radius = radius.min(candidate.distance(pivot) - other_max - 0.0015);
            if let Some(rule) = self.rules.get(&other.slot) {
                for anchor in [Some(rule.point), rule.retry].into_iter().flatten() {
                    radius = radius.min(candidate.distance(anchor) - rule.radius - 0.0015);
                }
            }
            if radius < MIN_RADIUS {
                return None;
            }
        }
        Some(radius)
    }

    fn choose(&self, child: &Child, authored: Option<Vec3>, max_radius: f32) -> Option<HideRule> {
        let boxes = self.volumes.get(&child.slot)?;
        let mut best: Option<HideRule> = None;
        let mut consider = |point: Vec3| {
            let Some(radius) = self.clearance(child, point, max_radius) else {
                return false;
            };
            if best.is_none_or(|old| radius > old.radius)
                && boxes.iter().any(|b| b.distances(point).1 <= radius)
            {
                best = Some(HideRule {
                    point,
                    radius,
                    retry: None,
                });
                return radius == max_radius;
            }
            false
        };
        // A matched custom mesh can have a pivot in a completely empty gap.
        // Do not reinterpret its explicitly verified hide point.
        if let Some(point) = authored {
            consider(point);
            return best;
        }
        if consider(origin(&child.rows)) || boxes.iter().any(|b| consider(b.0[0])) {
            return best;
        }
        // Search inside each actual arm, never the enclosing world AABB.
        for &Volume([centre, a, b, d]) in boxes {
            const SAMPLE: [f32; 5] = [0., -0.5, 0.5, -0.8, 0.8];
            for x in SAMPLE {
                for y in SAMPLE {
                    for z in SAMPLE {
                        if consider(centre + a * x + b * y + d * z) {
                            return best;
                        }
                    }
                }
            }
        }
        best
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Placement {
    slot: u32,
    room: u32,
    model: String,
    transform: Rows,
}

fn origin(rows: &Rows) -> Vec3 {
    Vec3::new(rows[0][3], rows[1][3], rows[2][3])
}

fn identity(child: &Child) -> Placement {
    Placement {
        slot: child.slot,
        room: child.room,
        model: format!("0x{:016X}", child.word),
        transform: child.rows,
    }
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Project {
    format: String,
    game: String,
    pub node: Node,
    interior: u32,
    removed: Vec<Placement>,
}

impl Project {
    pub fn parse(json: &[u8]) -> Result<Self, String> {
        let project: Self = serde_json::from_slice(json).map_err(|e| e.to_string())?;
        if project.format != FORMAT || project.game != BUILD || project.removed.len() > LIMIT {
            return Err("Nepodporovaný projekt, verze hry nebo počet změn.".into());
        }
        Ok(project)
    }
}

pub struct Plan {
    pub node: Node,
    pub building: Placed,
    source: Option<Bodies>,
    removed: BTreeSet<u32>,
    saved: BTreeSet<u32>,
    undo: Vec<BTreeSet<u32>>,
    redo: Vec<BTreeSet<u32>>,
}

impl Plan {
    /// Resolve against the source map. Project files never supply executable data or geometry.
    pub fn read(bodies: &Bodies, node: Node) -> Result<Self, String> {
        let body = bodies.read_install(node.0).map_err(|e| e.to_string())?;
        let sections = body.sections.ok_or("Mapa nemá data interiéru.")?;
        let placed = read_placed(
            bodies.index(),
            &mut HashMap::new(),
            &body.map,
            &sections.0,
            &sections.1,
        );
        let building = placed
            .into_iter()
            .find(|p| p.entity == node.1 as usize)
            .ok_or("V mapě chybí vybraná budova.")?;
        let mut plan = Self::new(node, building);
        plan.source = Some(bodies.clone());
        Ok(plan)
    }

    fn new(node: Node, building: Placed) -> Self {
        Self {
            node,
            building,
            source: None,
            removed: BTreeSet::new(),
            saved: BTreeSet::new(),
            undo: Vec::new(),
            redo: Vec::new(),
        }
    }

    pub fn child(&self, slot: u32) -> Option<&Child> {
        self.building
            .children
            .binary_search_by_key(&slot, |c| c.slot)
            .ok()
            .map(|i| &self.building.children[i])
    }

    pub fn hit(&self, pick: &Tinted) -> Result<u32, String> {
        if pick.node != self.node {
            return Err("Jiná budova.".into());
        }
        let mut candidates = self
            .building
            .children
            .iter()
            .filter(|c| c.model == pick.model && c.rows == pick.rows);
        let first = candidates
            .next()
            .ok_or("Vybraná část není samostatný objekt.")?;
        if candidates.next().is_some() {
            return Err("Na tomto místě je více stejných objektů.".into());
        }
        Ok(first.slot)
    }

    pub fn blocked(&self, c: &Child) -> Option<&'static str> {
        let xyz = origin(&c.rows);
        if c.fixed {
            return Some("Dveře nebo průchod mezi místnostmi.");
        }
        if c.word == 0
            || !xyz.is_finite()
            || xyz.x.abs() >= 100000.
            || xyz.y.abs() >= 100000.
            || xyz.z.abs() >= 4000.
            || !c.radius.is_finite()
            || c.radius <= 0.
        {
            return Some("Neplatný model nebo poloha.");
        }
        if c.radius > 5.0 {
            return Some("Velká část stavby nebo společná geometrie.");
        }
        // Keep enough separation for two disjoint 2 cm handle lookups.
        // Export also checks the actual geometry and emitted visual rules.
        if lookup_radius(c, &self.building.children).is_none() {
            return Some("Příliš blízko stejného modelu.");
        }
        None
    }

    pub fn removed(&self, slot: u32) -> bool {
        self.removed.contains(&slot)
    }
    pub fn count(&self) -> usize {
        self.removed.len()
    }
    pub fn dirty(&self) -> bool {
        self.removed != self.saved
    }
    pub fn mark_saved(&mut self) {
        self.saved.clone_from(&self.removed);
    }
    pub fn can_undo(&self) -> bool {
        !self.undo.is_empty()
    }
    pub fn can_redo(&self) -> bool {
        !self.redo.is_empty()
    }

    pub fn change(&mut self, slots: &[u32], remove: bool) -> Result<(), String> {
        let mut next = self.removed.clone();
        for &slot in slots {
            let child = self.child(slot).ok_or("Objekt už neexistuje.")?;
            if remove {
                if let Some(reason) = self.blocked(child) {
                    return Err(reason.into());
                }
                next.insert(slot);
            } else {
                next.remove(&slot);
            }
        }
        if next.len() > LIMIT {
            return Err(format!("Limit je {LIMIT} objektů na projekt."));
        }
        if next != self.removed {
            if self.undo.len() == 128 {
                self.undo.remove(0);
            }
            self.undo.push(std::mem::replace(&mut self.removed, next));
            self.redo.clear();
        }
        Ok(())
    }

    pub fn history(&mut self, redo: bool) {
        let (from, to) = if redo {
            (&mut self.redo, &mut self.undo)
        } else {
            (&mut self.undo, &mut self.redo)
        };
        if let Some(next) = from.pop() {
            to.push(std::mem::replace(&mut self.removed, next));
        }
    }

    pub fn project(&self) -> Result<Vec<u8>, String> {
        serde_json::to_vec_pretty(&Project {
            format: FORMAT.into(),
            game: BUILD.into(),
            node: self.node,
            interior: self.building.name,
            removed: self
                .removed
                .iter()
                .map(|&slot| identity(self.child(slot).unwrap()))
                .collect(),
        })
        .map_err(|e| e.to_string())
    }

    pub fn load(mut self, data: Project) -> Result<Self, String> {
        if self.node != data.node || self.building.name != data.interior {
            return Err("Projekt patří k jiné budově.".into());
        }
        let mut slots = Vec::new();
        for saved in data.removed {
            if self.child(saved.slot).map(identity).as_ref() != Some(&saved)
                || slots.contains(&saved.slot)
            {
                return Err(
                    "Objekt se v archivech liší nebo se opakuje. Projekt se nenačetl.".into(),
                );
            }
            slots.push(saved.slot);
        }
        self.change(&slots, true)?;
        self.undo.clear();
        self.mark_saved();
        Ok(self)
    }

    /// The background collision scan needs siblings for ambiguous matches.
    /// The script-only fallback includes all copies of selected model hashes.
    pub fn meshes(&self, include: impl Fn(&Child) -> bool) -> HashMap<ModelRef, Mesh> {
        let Some(source) = &self.source else {
            return HashMap::new();
        };
        let mut files = HashMap::new();
        let mut cache = HashMap::new();
        for c in &self.building.children {
            if include(c) {
                cache
                    .entry(c.model)
                    .or_insert_with(|| mesh(&mut files, source.index(), c.model, None));
            }
        }
        cache
            .into_iter()
            .filter_map(|(key, value)| Some((key, value?)))
            .collect()
    }

    pub fn visit_opaque_tops(&self, child: &Child, mut visit: impl FnMut([Vec3; 3])) {
        if let Some(source) = &self.source {
            mesh(
                &mut HashMap::new(),
                source.index(),
                child.model,
                Some((placement(child), &mut visit)),
            );
        }
    }

    pub fn model_volumes(&self, meshes: &HashMap<ModelRef, Mesh>) -> BTreeMap<u32, Vec<Volume>> {
        self.building
            .children
            .iter()
            .filter_map(|c| Some((c.slot, vec![Volume::model(c, meshes.get(&c.model)?)?])))
            .collect()
    }

    pub fn script(&self) -> Result<String, String> {
        let selected: BTreeSet<_> = self
            .removed
            .iter()
            .map(|&slot| self.child(slot).unwrap().word)
            .collect();
        let meshes = self.meshes(|c| selected.contains(&c.word));
        self.entry(false, &BTreeMap::new(), &self.model_volumes(&meshes))
    }

    fn hide_rules(
        &self,
        hide_points: &BTreeMap<u32, Vec3>,
        volumes: &BTreeMap<u32, Vec<Volume>>,
    ) -> Result<BTreeMap<u32, HideRule>, String> {
        let mut rules = BTreeMap::new();
        let mut invalid = Vec::new();
        let mut order = Vec::new();
        for &slot in &self.removed {
            let child = self.child(slot).unwrap();
            let Some(radius) = lookup_radius(child, &self.building.children) else {
                invalid.push(format!("#{slot}"));
                continue;
            };
            order.push((child, radius));
        }
        // Reserve fixed points first, then the most closely spaced copies.
        order.sort_by(|(a, ra), (b, rb)| {
            hide_points
                .contains_key(&b.slot)
                .cmp(&hide_points.contains_key(&a.slot))
                .then_with(|| ra.total_cmp(rb))
        });
        for &(child, radius) in &order {
            let anchors = Anchors {
                siblings: self
                    .building
                    .children
                    .iter()
                    .filter(|c| c.word == child.word)
                    .collect(),
                volumes,
                rules: &rules,
            };
            match anchors.choose(child, hide_points.get(&child.slot).copied(), radius) {
                Some(rule) => {
                    rules.insert(child.slot, rule);
                }
                None => invalid.push(format!("#{}", child.slot)),
            }
        }
        if !invalid.is_empty() {
            return Err(format!(
                "Objekty {} nelze skrýt odděleně od stejného modelu v okolí. Vrať je do scény a export zopakuj.",
                invalid.join(", ")
            ));
        }
        // Approve an alternative only after *all* primary rules are fixed.
        // The runtime has no access to the unselected copies in the building.
        for (child, _) in order {
            let slot = child.slot;
            let rule = rules[&slot];
            let [volume] = volumes[&slot].as_slice() else {
                continue;
            };
            let centre = volume.0[0];
            if hide_points.contains_key(&slot)
                || rule.point != origin(&child.rows)
                || centre.distance(rule.point) < 0.15
            {
                continue;
            }
            let anchors = Anchors {
                siblings: self
                    .building
                    .children
                    .iter()
                    .filter(|c| c.word == child.word)
                    .collect(),
                volumes,
                rules: &rules,
            };
            if anchors.clearance(child, centre, rule.radius) == Some(rule.radius) {
                rules.get_mut(&slot).unwrap().retry = Some(centre);
            }
        }
        Ok(rules)
    }

    /// The script contains only typed, archive-derived values. Keep model IDs out of floating point.
    pub fn entry(
        &self,
        static_bounds: bool,
        hide_points: &BTreeMap<u32, Vec3>,
        volumes: &BTreeMap<u32, Vec<Volume>>,
    ) -> Result<String, String> {
        self.entry_with_supports(static_bounds, hide_points, volumes, &BTreeMap::new(), None)
    }

    pub fn entry_with_supports(
        &self,
        static_bounds: bool,
        hide_points: &BTreeMap<u32, Vec3>,
        volumes: &BTreeMap<u32, Vec<Volume>>,
        supports: &BTreeMap<u32, Vec<Support>>,
        private: Option<u64>,
    ) -> Result<String, String> {
        if private.is_some_and(|word| !static_bounds || word == 0) {
            return Err(
                "Kontrola sdíleného interiéru vyžaduje původní identifikátor a samostatnou kolizi."
                    .into(),
            );
        }
        let mut invalid = Vec::new();
        let mut total = 0;
        for &slot in &self.removed {
            let pivot = origin(&self.child(slot).unwrap().rows);
            let near = |point: Vec3| point.distance_squared(pivot) <= 100. * 100.;
            let group = volumes.get(&slot).map(Vec::as_slice).unwrap_or_default();
            if !(1..=16).contains(&group.len())
                || group.iter().any(|v| !near(v.0[0]))
                || hide_points.get(&slot).is_some_and(|p| !near(*p))
            {
                invalid.push(format!("#{slot}"));
            }
            total += group.len();
            if total > MAX_VOLUMES {
                return Err(format!(
                    "U objektu #{slot} byl překročen limit {MAX_VOLUMES} kontrolních objemů. Zmenši výběr."
                ));
            }
        }
        if !invalid.is_empty() {
            return Err(format!(
                "U objektů {} nelze určit spolehlivý tvar pro kontrolu kolizí. Vrať je do scény a export zopakuj.",
                invalid.join(", ")
            ));
        }
        let rules = self.hide_rules(hide_points, volumes)?;
        let mut out = String::from("-- InteriorObjRemove | GTA VI 1.0.2.1\n");
        if private.is_some() {
            out.push_str("-- Requires per-instance collision support in VISE VFS. Keep the private .zbn and scripts together. Restart on changes.\n");
        } else if static_bounds {
            out.push_str("-- Requires the matching .zbn at startup. Remove both files together and restart.\n");
        }
        out.push_str("require(\"interior_obj_remove\").start({\n");
        for &slot in &self.removed {
            let c = self.child(slot).unwrap();
            let [x, y, z] = origin(&c.rows).to_array();
            let rule = rules[&slot];
            let mut hide = String::new();
            if rule.radius != DEFAULT_RADIUS {
                hide.push_str(&format!(",radius={}", rule.radius));
            }
            let primary = (rule.point != origin(&c.rows)).then_some(rule.point);
            for (field, point) in [("hide", primary), ("retry", rule.retry)] {
                if let Some(p) = point {
                    hide.push_str(&format!(",{field}={{x={},y={},z={}}}", p.x, p.y, p.z));
                }
            }
            let group = volumes[&slot]
                .iter()
                .map(Volume::luau)
                .collect::<Vec<_>>()
                .join(",");
            let retained = supports
                .get(&slot)
                .filter(|s| !s.is_empty())
                .map(|s| {
                    let values = s.iter().map(Support::luau).collect::<Vec<_>>().join(",");
                    format!(",supports={{{values}}}")
                })
                .unwrap_or_default();
            out.push_str(&format!(
                "    {{model=\"0x{:016X}\",x={x},y={y},z={z}{hide},slot={slot},volumes={{{group}}}{retained}}},\n",
                c.word
            ));
        }
        if let Some(key) = private {
            out.push_str(&format!("}}, true, \"0x{key:016X}\")\n"));
        } else {
            out.push_str(if static_bounds { "}, true)\n" } else { "})\n" });
        }
        Ok(out)
    }

    pub fn show(&self, selected: Option<u32>, original: bool) {
        let key = |slot| {
            let c = self.child(slot)?;
            Some((slot, (c.word, c.rows)))
        };
        let removed = self.removed.iter().filter_map(|&s| key(s)).collect();
        set_preview(Some(Preview {
            node: self.node,
            interior: self.building.name,
            removed,
            selected: selected.and_then(key),
            original,
        }));
    }
}

type Stamp = (u64, Rows);
pub struct Preview {
    node: Node,
    interior: u32,
    removed: BTreeMap<u32, Stamp>,
    selected: Option<(u32, Stamp)>,
    original: bool,
}

impl Preview {
    pub fn matches(&self, map: u32, placed: &Placed) -> bool {
        self.node == (map, placed.entity as u32) && self.interior == placed.name
    }

    pub fn tint(&self, child: &Child) -> Option<[f32; 3]> {
        let stamp = (child.word, child.rows);
        if self.removed.get(&child.slot) == Some(&stamp) {
            return self.original.then_some([1.; 3]);
        }
        if !self.original && self.selected == Some((child.slot, stamp)) {
            return Some([2., 1.25, 0.1]);
        }
        Some([1.; 3])
    }
}

// One embedded viewer. Publish immutable state only when the user changes it.
static PREVIEW: RwLock<Option<Arc<Preview>>> = RwLock::new(None);
static REVISION: AtomicU64 = AtomicU64::new(0);

fn set_preview(value: Option<Preview>) {
    *PREVIEW.write().unwrap_or_else(|e| e.into_inner()) = value.map(Arc::new);
    REVISION.fetch_add(1, Ordering::Release);
}
pub fn clear() {
    set_preview(None);
}
pub fn preview() -> Option<Arc<Preview>> {
    PREVIEW.read().unwrap_or_else(|e| e.into_inner()).clone()
}
pub fn revision() -> u64 {
    REVISION.load(Ordering::Acquire)
}

#[cfg(test)]
mod tests;
