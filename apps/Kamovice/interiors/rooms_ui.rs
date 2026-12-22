//! Motion Studio's interior panel. It owns a child selection, independent of the map gizmo.
#[path = "room_collision.rs"]
mod collision;
use crate::platform::file_dialogs;
use crate::state::gta6_world::worldview::viewer;
use egui::{Color32, Key, RichText};
use or_world::pick::Ray;
use or_world_gta6::motion_rooms::{self, Plan, Project};
use or_world_gta6::stream::pick::{Bodies, Kind, Tinted};
use std::cell::RefCell;
use std::collections::{BTreeSet, HashMap};
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, TryRecvError};

static OPEN: AtomicBool = AtomicBool::new(false);
static REVEAL: AtomicBool = AtomicBool::new(false);
static PANEL_VISIBLE: AtomicBool = AtomicBool::new(false);
static UNSAVED: AtomicBool = AtomicBool::new(false);
thread_local! { static EDITOR: RefCell<Editor> = RefCell::new(Editor::default()); }
const GOLD: Color32 = Color32::from_rgb(255, 202, 98);
const MINT: Color32 = Color32::from_rgb(93, 220, 192);

#[unsafe(no_mangle)]
pub extern "C" fn atlas_interiors(open: i32) {
    OPEN.store(open != 0, Ordering::Release);
    if open != 0 {
        REVEAL.store(true, Ordering::Release);
    }
}
// A request only changes OPEN. Acknowledge it after the viewer has processed the panel.
#[unsafe(no_mangle)]
pub extern "C" fn atlas_interiors_visible() -> i32 {
    i32::from(PANEL_VISIBLE.load(Ordering::Acquire))
}

pub fn is_open() -> bool {
    OPEN.load(Ordering::Acquire)
}
// The host has already queued the event for egui. Its global shortcuts must not
// consume these keys or change another open document while editing a room.
pub fn panel_shortcut(key: Option<Key>, mods: winit::keyboard::ModifiersState) -> bool {
    use winit::keyboard::ModifiersState as Mods;
    match key {
        Some(Key::Delete) => mods.is_empty(),
        Some(Key::S | Key::Z | Key::Y) => mods == Mods::CONTROL,
        _ => false,
    }
}

#[test]
fn motion_panel_keeps_its_editing_shortcuts() {
    use winit::keyboard::ModifiersState as Mods;
    assert!(panel_shortcut(Some(Key::Delete), Mods::empty()));
    for key in [Key::S, Key::Z, Key::Y] {
        assert!(panel_shortcut(Some(key), Mods::CONTROL));
        assert!(!panel_shortcut(Some(key), Mods::empty()));
        assert!(!panel_shortcut(Some(key), Mods::CONTROL | Mods::SHIFT));
    }
    assert!(!panel_shortcut(Some(Key::K), Mods::CONTROL));
    assert!(!panel_shortcut(None, Mods::empty()));
}

pub fn reveal() -> bool {
    REVEAL.load(Ordering::Acquire)
}

#[unsafe(no_mangle)]
pub extern "C" fn atlas_unsaved() -> i32 {
    i32::from(UNSAVED.load(Ordering::Acquire))
}

type Node = (u32, u32);
struct Loaded {
    plan: Option<Plan>,
    click: Option<Tinted>,
    focus: bool,
}

#[derive(Default)]
struct Editor {
    plan: Option<Plan>,
    physics: Option<collision::Analysis>,
    scanning: Option<Receiver<Result<collision::Analysis, String>>>,
    scan_error: Option<String>,
    selected: Option<u32>,
    room: Option<u32>,
    query: String,
    removed_only: bool,
    original: bool,
    message: String,
    pending: Option<Receiver<Result<Loaded, String>>>,
    labels: HashMap<u64, String>,
    scroll: bool,
    showing: bool,
}

fn home() -> PathBuf {
    let path = std::env::current_exe().unwrap_or_default();
    let studio = path.parent().unwrap_or(std::path::Path::new("."));
    studio.parent().unwrap_or(studio).join("Projects")
}

fn project_file(save_as: Option<&str>) -> Option<PathBuf> {
    let title = if save_as.is_some() {
        "Uložit projekt interiéru"
    } else {
        "Otevřít projekt interiéru"
    };
    file_dialogs::ask(title, |dialog| {
        let dir = home();
        let _ = fs::create_dir_all(&dir);
        let dialog = dialog
            .set_directory(dir)
            .add_filter("Motion – interiér", &["motionroom"]);
        match save_as {
            Some(name) => dialog.set_file_name(name).save_file(),
            None => dialog.pick_file(),
        }
    })
}

fn save(plan: &Plan) -> Result<Option<PathBuf>, String> {
    let Some(path) = project_file(Some("Interier.motionroom")) else {
        return Ok(None);
    };
    if path.extension().and_then(|e| e.to_str()) != Some("motionroom") {
        return Err("Soubor musí mít příponu .motionroom".into());
    }
    fs::write(&path, plan.project()?).map_err(|e| e.to_string())?;
    Ok(Some(path))
}

fn studio() -> Result<PathBuf, String> {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(PathBuf::from))
        .ok_or_else(|| "Chybí cesta k Motion Studio.".into())
}

fn export(plan: &Plan, analysis: Option<&collision::Analysis>) -> Result<Option<PathBuf>, String> {
    let replacement = analysis.map(|a| a.replacement(plan)).transpose()?.flatten();
    let check = "Export InteriorObjRemove obsahuje modul plugins/vise-vfs.asi pro VISE 0.9.7. Ve hře používej jen jednu verzi modulu. Export nemění instalaci ani nastavení hry.\n\nPokud ve hře zůstane překážka nebo kontrola selže, skript objekt znovu zobrazí.";
    let question = if let Some(r) = &replacement {
        let details = analysis.unwrap().summary(plan);
        if analysis.unwrap().shared() {
            format!(
                "Pouze tato budova\n\n{details}\n\nMotion vytvoří samostatný soubor kolizí pro přesnou polohu této budovy. Původní sdílený soubor zůstane beze změny. Použij přibalený modul a povol načítání kolizí ve VFS. Po instalaci i odstranění celé sady restartuj hru.\n\n{check}\n\nExportovat?"
            )
        } else {
            let name = format!("{}.zbn", r.stem);
            format!(
                "Navržené změny v {name}\n\n{details}\n\n{check}\n\nSoubor kolizí ovlivní i další výskyty stejné budovy. Skript ho nedokáže vrátit za běhu. Po instalaci i odstranění souboru restartuj hru. Exportovat?"
            )
        }
    } else if analysis.is_some_and(|a| a.shared()) {
        format!(
            "Sdílený kolizní soubor zůstane beze změny.\n\n{check}\n\nPro tento výběr je modul volitelný. Exportovat?"
        )
    } else {
        format!(
            "Pro tento výběr se nepodařilo přiřadit samostatné tvary v budově.\n\n{check}\n\nPro tento výběr je modul volitelný. Exportovat?"
        )
    };
    if !file_dialogs::confirm("Export VISE", &question) {
        return Ok(None);
    }
    let Some(parent) = file_dialogs::ask("Kam vytvořit složku InteriorObjRemove?", |dialog| {
        dialog.set_directory(home()).pick_folder()
    }) else {
        return Ok(None);
    };
    let lib = studio()?.join("VISE/scripts/lib/interior_obj_remove.luau");
    collision::bundle(&parent, plan, analysis, replacement, &lib).map(Some)
}

fn confirm_discard() -> bool {
    file_dialogs::confirm("Motion Studio", "Zahodit neuložené změny interiéru?")
}

#[test]
fn motion_confirmation_never_consumes_the_scripted_project_path() {
    let path = PathBuf::from("sample.motionroom");
    file_dialogs::answer_next(path.clone());
    let lines = crate::platform::tests::said(|| {
        assert!(!confirm_discard());
        assert_eq!(project_file(None), Some(path));
        assert_eq!(project_file(Some("next.motionroom")), None);
    });
    assert!(
        lines
            .iter()
            .any(|s| s.contains("declined") && s.contains("Motion Studio"))
    );
    assert!(lines.iter().any(|s| s.contains("sample.motionroom")));
}

fn scene() -> Option<Bodies> {
    viewer().world().map(|world| world.bodies())
}

impl Editor {
    fn scan(&mut self, node: Node) {
        // A late result for another building cannot replace the current associations.
        self.physics = None;
        self.scan_error = None;
        self.scanning = None;
        let Some(bodies) = scene() else { return };
        let (tx, rx) = mpsc::channel();
        self.scanning = Some(rx);
        std::thread::spawn(move || {
            let inspect = || {
                let game = std::env::var_os("MOTION_GAME").ok_or("Chybí cesta ke hře.")?;
                let reader = studio()?.join("Engine/index.exe");
                collision::Analysis::inspect(&bodies, node, &PathBuf::from(game), &reader)
            };
            let _ = tx.send(inspect());
        });
    }

    fn poll_scan(&mut self, ctx: &egui::Context) {
        let Some(rx) = &self.scanning else { return };
        match rx.try_recv() {
            Err(TryRecvError::Empty) => {
                ctx.request_repaint_after(std::time::Duration::from_millis(100));
                return;
            }
            Ok(Ok(data)) => {
                self.labels.extend(data.labels.clone());
                self.physics = Some(data);
            }
            Ok(Err(e)) => self.scan_error = Some(e),
            Err(TryRecvError::Disconnected) => {
                self.scan_error = Some("Analýzu kolizí se nepodařilo dokončit.".into())
            }
        }
        self.scanning = None;
    }
    fn sync(&self) {
        match &self.plan {
            Some(plan) => plan.show(self.selected, self.original),
            None => motion_rooms::clear(),
        }
    }

    fn task(
        &mut self,
        ctx: &egui::Context,
        read: impl FnOnce() -> Result<Loaded, String> + Send + 'static,
    ) {
        let (tx, rx) = mpsc::channel();
        // Replacing the receiver discards an older click even if its archive loads last.
        self.pending = Some(rx);
        self.selected = None;
        self.sync();
        self.message = "Načítám výběr…".into();
        let ctx = ctx.clone();
        std::thread::spawn(move || {
            let _ = tx.send(read());
            ctx.request_repaint();
        });
    }

    fn poll(&mut self) {
        let Some(rx) = self.pending.as_ref() else {
            return;
        };
        let answer = match rx.try_recv() {
            Ok(answer) => answer,
            Err(TryRecvError::Empty) => return,
            Err(TryRecvError::Disconnected) => Err("Chyba při čtení mapy.".into()),
        };
        self.pending = None;
        let result = answer.and_then(|loaded| {
            let plan = loaded
                .plan
                .as_ref()
                .or(self.plan.as_ref())
                .ok_or("Chybí interiér.")?;
            let slot = loaded
                .click
                .as_ref()
                .map(|pick| plan.hit(pick))
                .transpose()?;
            if let Some(plan) = loaded.plan {
                if self.plan.as_ref().is_some_and(Plan::dirty) && !confirm_discard() {
                    return Err("Původní projekt zůstal otevřený.".into());
                }
                let names = crate::state::gta6_names::vocabulary();
                self.labels.clear();
                for child in &plan.building.children {
                    self.labels.entry(child.word).or_insert_with(|| {
                        names
                            .name64(child.word)
                            .map(str::to_owned)
                            .unwrap_or_else(|| format!("{:016X}", child.word))
                    });
                }
                self.scan(plan.node);
                self.plan = Some(plan);
                self.original = false;
            }
            self.query.clear();
            self.room = None;
            self.removed_only = false;
            self.selected = slot;
            self.scroll = slot.is_some();
            if loaded.focus {
                self.focus();
            }
            Ok(())
        });
        self.message = result.err().unwrap_or_default();
        self.sync();
    }

    fn focus(&self) {
        let Some(p) = &self.plan else {
            return;
        };
        let mut v = viewer();
        let cam = &mut v.camera;
        cam.pitch = -0.15;
        cam.speed = 3.0;
        cam.position = match self.selected.and_then(|s| p.child(s)) {
            Some(c) => c.centre - cam.forward() * (c.radius * 2.5).clamp(1.0, 6.0),
            None => p.building.centre,
        };
        v.cuts += 1;
    }

    fn open(&mut self, ctx: &egui::Context, bodies: Bodies, node: Option<Node>) {
        let path = match node {
            Some(_) => None,
            None => match project_file(None) {
                Some(path) => Some(path),
                None => return,
            },
        };
        self.task(ctx, move || {
            let plan = if let Some(path) = path {
                if fs::metadata(&path).map_err(|e| e.to_string())?.len() > 1024 * 1024 {
                    return Err("Soubor je příliš velký.".into());
                }
                let project = Project::parse(&fs::read(path).map_err(|e| e.to_string())?)?;
                Plan::read(&bodies, project.node)?.load(project)?
            } else {
                Plan::read(&bodies, node.ok_or("Není vybraná budova.")?)?
            };
            Ok(Loaded {
                plan: Some(plan),
                click: None,
                focus: node.is_none(),
            })
        });
    }

    fn write(&mut self, script: bool) {
        let Some(plan) = self.plan.as_mut() else {
            return;
        };
        let result = if script {
            export(plan, self.physics.as_ref())
        } else {
            save(plan)
        };
        self.message = match result {
            Ok(None) => return,
            Ok(Some(path)) => {
                if !script {
                    plan.mark_saved();
                }
                format!(
                    "Uloženo • {}",
                    path.file_name().unwrap_or_default().to_string_lossy()
                )
            }
            Err(e) => e,
        };
    }

    fn set(&mut self, remove: bool) {
        let Some(plan) = self.plan.as_mut() else {
            return;
        };
        if let Some(slot) = self.selected {
            self.message = match plan.change(&[slot], remove) {
                Ok(()) => {
                    self.original = false;
                    String::new()
                }
                Err(reason) => reason,
            };
            self.sync();
        }
    }

    fn history(&mut self, redo: bool) {
        if let Some(p) = self.plan.as_mut() {
            p.history(redo);
            self.message.clear();
            self.original = false;
            self.sync();
        }
    }

    fn header(&mut self, ui: &mut egui::Ui) {
        ui.heading(RichText::new("Interiéry").color(MINT));
        let Some(bodies) = scene() else {
            ui.label("Čekám na index světa…");
            return;
        };
        ui.horizontal_wrapped(|ui| {
            if ui.button("Otevřít…").clicked() {
                self.open(ui.ctx(), bodies.clone(), None);
            }
            ui.menu_button("V okolí", |ui| {
                let latest = viewer().world().map(|w| w.latest());
                if let Some(frame) = latest {
                    let mut nodes: Vec<_> = frame.rooms_seen.keys().copied().collect();
                    nodes.sort_unstable();
                    if nodes.is_empty() {
                        ui.label("Přibliž se k budově.");
                    }
                    egui::ScrollArea::vertical()
                        .max_height(280.)
                        .show(ui, |ui| {
                            for node in nodes {
                                if ui
                                    .button(format!("{:08X}  /  {}", node.0, node.1))
                                    .clicked()
                                {
                                    self.open(ui.ctx(), bodies.clone(), Some(node));
                                    ui.close();
                                }
                            }
                        });
                }
            });
        });
        if !self.message.is_empty() {
            ui.colored_label(GOLD, &self.message);
        }
        if self.plan.is_none() {
            ui.separator();
            ui.label(
                "Klikni na vybavení uvnitř budovy nebo vyber načtený interiér v nabídce V okolí.",
            );
            ui.small("Tažením se rozhlížej. WASD pro pohyb, E nahoru, C dolů. Kolečkem upravíš rychlost.");
        }
    }

    fn controls(&mut self, ui: &mut egui::Ui) {
        let Some(plan) = self.plan.as_ref() else {
            return;
        };
        let node = plan.node;
        let dirty = plan.dirty();
        let count = plan.count();
        let undo = plan.can_undo();
        let redo = plan.can_redo();
        let typing = ui
            .ctx()
            .memory(|m| m.focused())
            .is_some_and(|id| egui::TextEdit::load_state(ui.ctx(), id).is_some());
        let keys = !typing
            && !egui::Popup::is_any_open(ui.ctx())
            && ui.ctx().memory(|m| m.top_modal_layer().is_none());
        let key = |k, ctrl| {
            keys && ui.input(|i| {
                i.modifiers.command == ctrl
                    && !i.modifiers.alt
                    && !i.modifiers.shift
                    && i.key_pressed(k)
            })
        };
        let (del, z, y, s) = (
            key(Key::Delete, false),
            key(Key::Z, true),
            key(Key::Y, true),
            key(Key::S, true),
        );
        ui.separator();
        ui.label(format!(
            "{:08X} / {}   •   Odebráno {count}{}",
            node.0,
            node.1,
            if dirty { " *" } else { "" }
        ));
        ui.horizontal_wrapped(|ui| {
            if ui.button("Uložit…").on_hover_text("Ctrl+S").clicked() || s {
                self.write(false);
            }
            if ui
                .add_enabled(
                    self.scanning.is_none() && count != 0,
                    egui::Button::new("Export VISE…"),
                )
                .on_hover_text(
                    "Přibalí skript, knihovnu, modul VFS pro VISE 0.9.7 a případný soubor kolizí.",
                )
                .clicked()
            {
                self.write(true);
            }
        });
        ui.horizontal_wrapped(|ui| {
            if ui
                .add_enabled(undo, egui::Button::new("Zpět"))
                .on_hover_text("Ctrl+Z")
                .clicked()
                || z
            {
                self.history(false);
            }
            if ui
                .add_enabled(redo, egui::Button::new("Znovu"))
                .on_hover_text("Ctrl+Y")
                .clicked()
                || y
            {
                self.history(true);
            }
            if ui.checkbox(&mut self.original, "Původní").changed() {
                self.sync();
            }
        });
        if let Some(slot) = self.selected {
            let plan = self.plan.as_ref().unwrap();
            let c = *plan.child(slot).unwrap();
            let hidden = plan.removed(slot);
            let reason = plan.blocked(&c);
            ui.separator();
            ui.colored_label(GOLD, format!("#{}  •  {}", slot, self.labels[&c.word]));
            ui.small(format!(
                "Místnost {}    {:.2}   {:.2}   {:.2}",
                c.room, c.rows[0][3], c.rows[1][3], c.rows[2][3]
            ));
            if let Some(reason) = reason {
                ui.label(reason);
            }
            ui.horizontal_wrapped(|ui| {
                if ui.button("Zaměřit").clicked() {
                    self.focus();
                }
                let text = if hidden { "Obnovit" } else { "Odebrat   Del" };
                if ui
                    .add_enabled(reason.is_none(), egui::Button::new(text))
                    .clicked()
                    || (del && !hidden)
                {
                    self.set(!hidden);
                }
            });
        } else {
            ui.label("Vyber objekt ze seznamu nebo ve 3D.");
        }
        if self.scanning.is_some() {
            ui.horizontal(|ui| {
                ui.spinner();
                ui.label("Hledám kolize budovy…");
            });
        } else if let Some(data) = &self.physics {
            let plan = self.plan.as_ref().unwrap();
            if data.shared() {
                ui.small("Sdílený interiér. Pevné kolize se upraví jen pro tuto budovu.");
            }
            if let Some(slot) = self.selected {
                match data.count(slot) {
                    0 => {
                        ui.small(
                            "Bez pevného tvaru. VISE při neúspěšné kontrole objekt znovu zobrazí.",
                        );
                    }
                    n if data.shared() => {
                        ui.colored_label(MINT, format!("Pevné tvary: {n} • pouze tato budova"));
                    }
                    n => {
                        ui.colored_label(MINT, format!("Navržené pevné tvary: {n}"));
                        if data.authored(slot) {
                            ui.small("Shoda rozměrů celé skupiny. Ověř ve hře.");
                        }
                    }
                }
            }
            let n = data.pieces(plan).len();
            if n > 0 {
                ui.colored_label(GOLD, format!("Odebrané tvary: {n} • VFS a restart hry"));
            }
        } else if let Some(reason) = &self.scan_error {
            ui.colored_label(GOLD, reason);
            ui.small("Skript může ověřit kolize i bez souboru budovy. Potřebuje čitelný tvar každého modelu.");
        }
        ui.separator();
        let plan = self.plan.as_ref().unwrap();
        let items = &plan.building.children;
        ui.horizontal_wrapped(|ui| {
            let title = self
                .room
                .map_or_else(|| "Všechny místnosti".into(), |n| format!("Místnost {n}"));
            egui::ComboBox::from_id_salt("room")
                .selected_text(title)
                .show_ui(ui, |ui| {
                    ui.selectable_value(&mut self.room, None, "Všechny místnosti");
                    for room in items.iter().map(|c| c.room).collect::<BTreeSet<_>>() {
                        ui.selectable_value(&mut self.room, Some(room), format!("Místnost {room}"));
                    }
                });
            ui.checkbox(&mut self.removed_only, "Odebrané");
        });
        ui.add(
            egui::TextEdit::singleline(&mut self.query)
                .hint_text("Název, model nebo číslo objektu")
                .desired_width(f32::INFINITY),
        );
        let search = self.query.trim().to_lowercase();
        let mut chosen = None;
        let filtered: Vec<_> = items
            .iter()
            .filter(|c| {
                self.room.is_none_or(|room| room == c.room)
                    && (!self.removed_only || plan.removed(c.slot))
                    && (search.is_empty()
                        || format!("#{} {} {:016x}", c.slot, self.labels[&c.word], c.word)
                            .to_lowercase()
                            .contains(&search))
            })
            .collect();
        ui.small(format!("{} z {} objektů", filtered.len(), items.len()));
        egui::ScrollArea::vertical()
            .id_salt("props")
            .auto_shrink([false, false])
            .max_height(ui.available_height().max(110.))
            .show(ui, |ui| {
                for c in filtered {
                    let selected = self.selected == Some(c.slot);
                    let name = format!("#{}  {}", c.slot, self.labels[&c.word]);
                    let label = if plan.removed(c.slot) {
                        RichText::new(format!("− {name}")).color(GOLD)
                    } else {
                        RichText::new(name)
                    };
                    let row = ui
                        .selectable_label(selected, label)
                        .on_hover_text(format!("Místnost {} • 0x{:016X}", c.room, c.word));
                    if row.clicked() {
                        chosen = Some((c.slot, row.double_clicked()));
                    }
                    if selected && self.scroll {
                        row.scroll_to_me(Some(egui::Align::Center));
                    }
                }
            });
        self.scroll = false;
        if let Some((slot, focus)) = chosen {
            self.message.clear();
            self.selected = Some(slot);
            self.sync();
            if focus {
                self.focus();
            }
        }
    }
}

pub fn panel(ui: &mut egui::Ui, clean: bool) -> bool {
    REVEAL.store(false, Ordering::Release);
    let open = is_open();
    EDITOR.with_borrow_mut(|editor| {
        if editor.showing != open {
            editor.showing = open;
            if open {
                editor.sync();
            } else {
                editor.pending = None;
                editor.message.clear();
                motion_rooms::clear();
            }
        }
        if open && !clean {
            editor.poll();
            editor.poll_scan(ui.ctx());
            egui::Panel::left("motion_interiors")
                .exact_size(286.)
                .resizable(false)
                .show_inside(ui, |ui| {
                    egui::ScrollArea::vertical()
                        .id_salt("editor")
                        .show(ui, |ui| {
                            editor.header(ui);
                            if editor.pending.is_none() {
                                editor.controls(ui);
                            }
                            UNSAVED.store(
                                editor.plan.as_ref().is_some_and(Plan::dirty),
                                Ordering::Release,
                            );
                        });
                });
        }
    });
    PANEL_VISIBLE.store(open && !clean, Ordering::Release);
    open
}

pub fn click(ctx: &egui::Context, ray: Ray) {
    EDITOR.with_borrow_mut(|editor| {
        let (standing, bodies) = {
            let v = viewer();
            let Some(world) = v.world() else {
                return;
            };
            (v.pick_standing(), world.bodies())
        };
        let current = editor.plan.as_ref().map(|p| p.node);
        editor.task(ctx, move || {
            let hit = standing
                .ok_or("Scéna není připravená.")?
                .pick(&ray, &|_| None)
                .map_err(|e| e.to_string())?
                .filter(|f| f.kind == Kind::Interior)
                .ok_or("Zde není samostatný objekt interiéru.")?;
            let node = hit.tinted.node;
            let plan = if current == Some(node) {
                None
            } else {
                Some(Plan::read(&bodies, node)?)
            };
            Ok(Loaded {
                plan,
                click: Some(hit.tinted),
                focus: false,
            })
        });
    });
}

#[test]
#[ignore = "run real_interior first with MOTION_CHECK and MOTION_GAME"]
fn motion_interiors_panel_edits_real_placement() {
    use glam::Vec3Swizzles;
    use or_job::{Cancel, Progress};
    use or_world_gta6::index;
    let game = PathBuf::from(std::env::var_os("MOTION_GAME").unwrap());
    let out = PathBuf::from(std::env::var_os("MOTION_CHECK").unwrap());
    let data = Project::parse(&fs::read(out.join("example.motionroom")).unwrap()).unwrap();
    let index = index::open(
        &game,
        Some(&out),
        None,
        false,
        &Cancel::new(),
        &Progress::new(),
    )
    .unwrap()
    .unwrap()
    .index;
    let bodies = Bodies::of(index.clone());
    let p = Plan::read(&bodies, data.node).unwrap();
    let c = p
        .building
        .children
        .iter()
        .find(|c| p.blocked(c).is_none())
        .unwrap();
    // Load the target's actual triangles. Keep other models off the simulated device.
    let shape = crate::state::gta6_world::worldview::motion_shape(&index, c.model).unwrap();
    let shapes = HashMap::from([(c.model, shape)]);
    let mut stream = or_world_gta6::stream::Streamer::new(index);
    let view = or_world::streaming::View::at(c.centre, 1.);
    let start = std::time::Instant::now();
    let frame = loop {
        stream.stream(&view);
        let frame = stream.select(&view, &|_| Some(true));
        if frame
            .instances
            .iter()
            .any(|i| i.node == p.node && i.rows == c.rows)
        {
            break frame;
        }
        assert!(start.elapsed().as_secs() < 45);
        std::thread::sleep(std::time::Duration::from_millis(50));
    };
    let mut picked = None;
    'scan: for axis in [glam::Vec3::X, glam::Vec3::Y, glam::Vec3::Z] {
        for i in -8..=8 {
            for j in -8..=8 {
                let offset = (axis.zxy() * i as f32 + axis.yzx() * j as f32) * c.radius / 8.;
                let ray = Ray::along(c.centre + offset + axis * (c.radius + 0.5), -axis).unwrap();
                let hit = or_world_gta6::stream::pick::pick(
                    &ray,
                    &frame,
                    &shapes,
                    &|m| m == c.model,
                    &bodies,
                    &|_| None,
                )
                .unwrap();
                if let Some(hit) =
                    hit.filter(|h| h.kind == Kind::Interior && p.hit(&h.tinted) == Ok(c.slot))
                {
                    picked = Some(hit.tinted);
                    break 'scan;
                }
            }
        }
    }
    let click = picked.expect("No triangle led to the selected child");
    let mut editor = Editor::default();
    let (tx, rx) = mpsc::channel();
    editor.pending = Some(rx);
    tx.send(Ok(Loaded {
        plan: Some(p),
        click: Some(click),
        focus: false,
    }))
    .unwrap();
    editor.poll();
    assert!(editor.selected.is_some());
    let ctx = egui::Context::default();
    for (key, n) in [(Key::Delete, 1), (Key::Z, 0), (Key::Y, 1)] {
        let mut input = egui::RawInput::default();
        input.modifiers.command = key != Key::Delete;
        input.modifiers.ctrl = input.modifiers.command;
        input.events.push(egui::Event::Key {
            key,
            physical_key: Some(key),
            pressed: true,
            modifiers: input.modifiers,
            repeat: false,
        });
        let _ = ctx.run_ui(input, |ui| editor.controls(ui));
        assert_eq!(editor.plan.as_ref().unwrap().count(), n);
    }
    assert_eq!(
        editor.plan.unwrap().script().unwrap(),
        fs::read_to_string(out.join("InteriorObjRemove.luau")).unwrap()
    );
    motion_rooms::clear();
}
