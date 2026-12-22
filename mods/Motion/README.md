# Kamovice (Motion Studio)

Kamovice combines the world viewer, Motion's prop editor and collision export, effects, wardrobe and animations in one application. Use the matching executable, DLL, tools and scripts from the same build.

## Install, update or repair

[Download Kamovice Preview 3.1 for Windows x64](https://github.com/Nazzgy/GtaMods/releases/tag/kamovice-preview-3.1). The installer contains the complete Preview 3 application. The separate [Lucie preset](desktop/LuciaPreset/README.md) is optional.

1. Close Kamovice. Run `Kamovice-Setup-x64.exe` from outside the installation. For a fresh install choose a writable parent folder.
2. To update Preview 2 or reinstall Preview 3, choose the existing Kamovice folder, its parent or its Studio subfolder. Check the displayed destination and confirm. If you renamed the installation, select it directly.
3. The installer checks the package, stages the new version and copies projects, settings, favorites and other files absent from the package. Bundled files, including catalogs and map tiles, are replaced. The complete old installation remains alongside it in `Kamovice-backup-*`. Allow space for both copies. Keep the backup until you have checked your projects and any custom changes to bundled files.
4. To roll back, close the application, move the new installation aside and rename the backup to the original folder name. If you installed Live scripts separately, replace them separately too. Preview 2 shared Ctrl+Shift+F8 for camera and pose capture.

## Using Kamovice

Start `Kamovice/Studio/Kamovice.exe`. The app uses .NET Framework 4.8 and a local game installation. If automatic detection fails, select `packs.rpf`. Only live features require VODKA. Blender is optional. The installer does not change game files or activate scripts.

- **Svět** opens the world viewer. Use the menu for editor tools, the cube for objects and the pin for interiors. Click the scene to use WASD, E and C. Press V to toggle the Leonida map. Zoom with the wheel and click to move the camera. Locations are approximate.
- **Efekty** displays particle textures and shader metadata. Textures are static previews. Ctrl+N opens another object or effects browser and Ctrl+K focuses search.
- **Šatník** combines character selection, clothing and outfits. Material quality depends on available data. **Animace** includes animation previews, sequences and optional live monitoring.
- The first world and effects loads build local indexes under `Studio/Local`. Keep the Studio folder together. Old projects can be copied into the adjacent Projects folder.

## Remove an interior prop

Use **Svět → Upravit vybavení** or select an interior under **Projekty** and choose **Upravit vybavení**. The map and placement list remain available outside the prop editor.

1. Fly inside a building with the prop editor open. Click a prop in the 3D view or choose a loaded building under **V okolí**. The list includes drawable children of the interior's default entity sets. Filter by room, name, model hash or slot. Double-click a row to focus it.
2. Press **Delete** or choose **Odebrat**. **Odebrané** lists removed items. Select one and use **Obnovit** to restore it. **Ctrl+Z** and **Ctrl+Y** undo and redo changes. **Původní** temporarily shows the original layout. Closing the panel keeps the project in memory and clears the preview.
3. Use **Uložit…** to save a `.motionroom` project. **Otevřít…** checks the original map, instance, interior and each selected child's slot, room, model and transform against the local archives. A mismatched project is rejected. Existing `.motionworld` point lists still work under **Moje místa**.
4. Wait for the background collision scan. **Export VISE…** displays the proposed static shapes and the number of script-only objects. Review the list and choose a parent directory. Each export writes a new folder containing the entry script, library, Motion's VFS module and license. Matched shapes also produce a loose `.zbn`. Keep the folder outside the game until a separate [isolated profile test](../../docs/profiles.md). The library alone does nothing. Studio can stay closed.

### Motion-managed VFS

Kamovice embeds its VFS module in `motion_atlas.dll`. Every **Export VISE…** in the interior editor writes `plugins/vise-vfs.asi` and `licenses/Motion-VFS.txt` from that DLL. No network connection, VISE checkout or installed plugin is needed to export. The text file identifies the VISE revision, Motion patch and module SHA-256. A VISE update cannot silently change the module inside Studio.

For private bounds use VISE 0.9.7 with the exported module. Stop the game first. Keep only one `vise-vfs.asi` at the runner's standard plugin path. Preserve the existing `vise.ini` and `vise-vfs.ini`. The export contains neither configuration file. A script-only project can omit the plugin at installation. The regular Luau package built by `gtamods.py` and Blender animation exports are separate from the interior editor.

The editor skips portal attachments, flagged doors, invalid geometry, bounds with a radius above 5 m and near-coincident copies of the same model. Combined meshes cannot be split. A project can hide up to 256 props. The original archives stay unchanged.

### Collision and restoration

**Re-export older projects with the current build.** The project file is unchanged. Each export checks the original placement, the hide point and any alternative against other copies of the same model in the building, including unselected copies. It rejects a selection if it cannot isolate a slot. The message lists the affected slots. Keep the matching entry and library together. Existing entries without probe volumes cannot start with this library. Remove any previous mounted replacement before testing a script-only bundle.

The runtime checks loading and reads back the collision state of matching objects. Each attempted hide is followed in the same tick by five line tests along each of three axes per volume. The script rechecks the area while nearby. It withdraws the hide and tries to restore its own collision change on an unresolved hit, an invalid probe, loss of collision readiness or a failed setter. After restoration it checks the visible prop again, increasing the interval up to five seconds for persistent obstructions. A confirmed hit on the target can trigger a second hide point approved during export. The restored prop may appear in its own retry check, but its collision must disappear in the post-hide test. The editor refuses to export an object without a usable volume.

The script distinguishes the selected placement from visible neighbours by validating the hit handle, model and position. It repeats the line behind a neighbour without switching off that neighbour's physics. For named unique and instanced interiors the export can include nearby retained floors, walls, stair surfaces and rails. A world contact must match the bounded surface within 6 mm and have a matching normal. The probe then continues past the surface. Unknown contacts, people, vehicles and inconclusive measurements still block the edit. The original slot and its pivot remain the identity used to disable or restore an entity's own collision. See the [ID19 comparison](../../docs/knowledge.md#motion-131-warehouse-prop-collisions).

For furniture that intersects another fixture, the editor can use the other fixture's single stock box only when all eight corners match that model within 5 mm and the solid extends beyond the target. For a small box seated on a floor it only exports top triangles also present in an opaque, unskinned structural mesh. Selecting the supporting object for removal withdraws this evidence on the next export. The checks are local to the building and cannot account for another mod changing the same surfaces.

Look for `[MotionInterior] blocked slot=` in the VISE log to identify a rejected placement. The summary distinguishes active checks, accepted hides, blocked placements and outstanding restores. These are script observations. Individual line tests can miss thin features between samples, and the engine's model-hide natives do not confirm what is drawn. Check actual walking routes before using a location. See the [warehouse and missing override checks](../../docs/knowledge.md#motion-130-collision-checks).

For a furnished counter, select the counter and any equipment that would remain in the walkway. A monitor, a cabinet or a refrigerator can be a separate object. Removing the supporting desk alone can leave those items floating or cause them to fall. The [live reception test](../../docs/knowledge.md#motion-121-airport-reception) covers one example.

- **Individual objects.** Within 80 m of any probe volume centre, VISE requests a model hide excluding script objects. The radius is 2–10 cm depending on available space. Lookup uses the same radius around the original pivot and verifies the 64-bit model and static state. The script disables that object's collision when enabled, skipping attached, mission and current-script objects. It rechecks identity before restoring its own changes beyond 100 m, on disable or on reload. The game's visual hide uses spatial bounds and may miss the prop or affect a neighbour. Avoid overlapping rules from other mods.
- **Shared interiors.** For named instanced resources with matched static shapes, the export dialog says **Pouze tato budova**. Motion writes the edited bounds under `mods/stream/MotionInterior/addon/mlo_<model>_<x>_<y>_<z>.zbn`. The name encodes the original MLO's 64-bit key and the three binary32 world coordinates of the building origin. Keep the name and folder intact. The original shared resource, map and archetype stay unchanged. The script waits for the expected interior at the prop and checks for remaining obstacles. See the [six-shop comparison](../../docs/knowledge.md#motion-150-per-placement-interior-collision).
- **Baked collision.** The reader checks the named unique interior's archive entry, both model hashes and the RSC8 descriptors. The editor proposes isolated boxes from a geometry with a bounding volume hierarchy. It compares corners in model space. For bespoke meshes at the building origin it also checks the extents of a dedicated box group within 5 mm. These are geometric estimates. The exporter leaves triangles, uncertain matches and other primitive types in place. It rereads the replacement and compares remaining geometry, transforms, materials and flags before writing the bundle.
- **Detailed boxes.** For a dedicated group, the exporter also looks for finer boxes in other geometries. Their corners must fit the union of the coarse boxes, and together they must reproduce the group's extents within 5 mm. A competing match, a gap in an L-shaped counter or a thin floor plate must not become a new removal by proximity. For a building-origin prop, the visual hide can target a point in the coarse box while the original pivot remains the identity check for the object's handle.
- **VFS and restart.** Private bounds require the per-placement build of `vise-vfs.asi` on VISE 0.9.7. The stock 0.9.7 release lacks that feature. Enable `enable_stream_overrides = true` in the isolated runner's `vise-vfs.ini`. Check the VISE log for `using private bounds for one interior placement`. An ordinary stock-name replacement can affect every use of that resource. Stop the game before changing files. Restart after installing or removing the entire bundle. Undo affects the next export. Disabling a script alone cannot restore mounted physics.
- **Limits.** Merged walls, floor geometry, unnamed bounds, repeated interior templates and other unsupported collisions can remain solid. An object without a handle or a matching box may only disappear visually. Verify the walking route, stairs, doors and neighbouring props in game before furnishing a Nightshift location.

## VISE scripts

From the checkout root run `python -I -B tools/gtamods.py build Motion --json`, then `python -I -B tools/gtamods.py package <run>` with the exact returned run directory. The package contains only the VISE stage. For installation use the [isolated profile workflow](../../docs/profiles.md). Keep a single copy of each script.

| Shortcut | Effect in offline story mode |
| --- | --- |
| Ctrl+Shift+F7 | Select an NPC near the centre of the view |
| Ctrl+Shift+F6 | Cycle the camera for the selected NPC |
| Ctrl+Shift+F10 | Stop live tracking and release the camera |
| Ctrl+Shift+F8 | Toggle sampling of 11 player joints into local VISE storage |
| Ctrl+Shift+F9 | Spawn or remove the two scene references while on foot |
| Ctrl+Shift+J | Move the player to the selected waypoint and activate the pair on success |
| Ctrl+Shift+I | Toggle a script-only interior. A static override disables this shortcut until the bundle is removed and the game restarted |

The installer supplies inactive copies under `Studio/VISE`. Replace the old Live script together with the desktop application. The scripts use vise_helpers, npc_director and world_nav from VISE 0.9.5. The desktop app reads KamoviceLive.json, MotionStudioPose.json and MotionStudioPair.json from the configured runner's scripts/.data directory. Select the matching VODKA installation in Settings. The live preview uses Windows thumbnail composition.

## Build the desktop app

Supply Kamovice.png, Kamovice.ico, Club.jpg and ClubWide.png in an external artwork directory. Use Windows x64, Python 3.10+, .NET Framework 4.8 with WPF, Rust MSVC with the C++ build tools and Git. The interior editor was built with Rust 1.100.0. Blender is optional for export. Build into a fresh folder outside the checkout. The commands below use the game directory containing packs.rpf and anim.rpf.

```powershell
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory $work | Out-Null
git clone https://github.com/Two-Play/openRAGE.git "$work/openRAGE"
git -C "$work/openRAGE" checkout --detach a16a3c2ebc31978b2ba536ac0e879c124cc44ebe
Invoke-WebRequest https://raw.githubusercontent.com/letilav0/VISE/v0.9.5/scripts/stream-anim/zcd_write.py -OutFile "$work/zcd_write.py"
$art = Read-Host "Local artwork directory"
$env:RUSTFLAGS = "--remap-path-prefix=$HOME=local --remap-path-prefix=$($HOME.Replace('\','/'))=local"
$game = Read-Host "Game archive directory"
python -I -B mods/Motion/desktop/build.py "$work/build" "$work/openRAGE" "$work/zcd_write.py" --game "$game" --art "$art"
if ($LASTEXITCODE) { throw 'Motion build failed' }
```

Keep the resulting Studio directory together. Move it to a permanent writable location before using it. Start Kamovice.exe and select vodka.exe, packs.rpf and blender.exe if automatic discovery misses them. The UI is in Czech. The build verifies the animation writer and compiles the [shared movement source](../Handcuffs/original/hc_motion85.vanim.json) into the local library. No game installation files are modified.

For a rebuild replace `--game` with `--indexes` pointing to previously extracted levels.rpf.tsv, packs.rpf.tsv, data.rpf.tsv, anim.rpf.tsv and raw cliplist.tsv, or `--library` pointing to an existing Motion Studio Library. The game archive layout is version specific. The desktop tools and generated indexes stay outside Git.

## Optional cast and wardrobe

A clean archive build includes the animation and model browsers. The cast and wardrobe tabs require local metadata. Reuse an existing Library or import the following from the Library directory, with the path to the checkout stored in $repo.

- Run `python -I -B "$repo/mods/Motion/desktop/catalog/wardrobe.py" <recipe>` with a Wardrobe Studio recipe containing text and price directories.
- Put local ped-look JSON files named by model in LooksHD. Run `python -I -B "$repo/mods/Motion/desktop/catalog/cast.py" <characters.json> <peds.txt>` with the SixNG character index and Kerosene ped list. An optional final argument pointing to sixng.exe requests missing looks using an already configured SixNG environment. This may take a long time. Without a matching outfit the entry remains searchable without a preview.

The importers replace the corresponding TSV files. Materials, hair, lighting and outfit matches are approximate. These external programs are unnecessary at runtime.

## Build Atlas and the installer

Start with the [desktop build](#build-the-desktop-app). Keep the two upstream projects separate. Use the clean [Atlas source](https://github.com/openragee/openrage/tree/f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c) at this revision with LF line endings. Run in an x64 MSVC developer shell with CMake 3.24 or newer and Ninja on PATH. In PowerShell from the checkout root, with the same $work, run

```powershell
git -c core.autocrlf=false clone https://github.com/openragee/openrage.git "$work/atlas"
git -C "$work/atlas" -c core.autocrlf=false checkout --detach f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c
python -I -B mods/Motion/desktop/setup/prepare_atlas.py "$work/atlas" --art "$art"
if ($LASTEXITCODE) { throw 'Atlas patch failed' }
$env:CARGO_PROFILE_DEV_DEBUG = '0'
cargo build --lib --locked --manifest-path "$work/atlas/Cargo.toml" --target-dir "$work/target" --config 'profile.dev.package."*".opt-level=0' --config 'profile.dev.opt-level=0'
if ($LASTEXITCODE) { throw 'Atlas build failed' }
Copy-Item "$work/target/debug/motion_atlas.dll" "$work/build/Studio"
$base = Read-Host "Clean Preview 2 runtime containing Studio and Licenses"
python -I -B mods/Motion/desktop/setup/build.py "$work/Kamovice-Setup-x64.exe" "$work/check" --root "$base" --stage "$work/build" --atlas "$work/atlas"
if ($LASTEXITCODE) { throw 'Packaging failed' }
```

The [VFS build](desktop/setup/motion_vfs.py) runs during Atlas preparation. It extracts the pinned VISE 0.9.7 sources, applies the [Motion-owned patch](desktop/setup/motion-vfs.patch), builds the x64 plugin and runs the VFS unit tests. Use `--vise <local-vise-repository>` on the preparation command to build offline from the pinned Git object. The working tree and branch are ignored. Alternatively `--tested-vfs <path-to-asi>` accepts only the recorded binary and patch digests. The installer checks for the exact embedded binary and notice before packaging. When updating VISE, review the profile and patch, rebuild the module and repeat the six-shop test before recording a new tested pair. Run `python -I -B mods/Motion/desktop/setup/test_motion_vfs.py` for the packaging guards.

The [packager](desktop/setup/build.py) uses the current build for executables, scripts, compiled movement, models and clips. It reads the supplemental catalogs, referenced looks, approved Leonida tiles, dictionaries and notices from a clean Preview 2 runtime. Use a fresh extraction of the published installer with `--extract <empty-parent>` and select its Kamovice folder. Keep personal settings and projects separate. The build rejects embedded personal paths and requires all 993 tiles. It reopens a fresh extraction, checks the file set and hashes, and verifies the embedded VFS again. The desktop executable can run without Atlas for animation work.

## Offline checks

Use `--extract <parent>` only for a new extraction. It refuses to overwrite an existing destination. `--update <folder>` updates a recognized installation without prompting or launching the application. It creates the same backup as the interactive installer. Both commands return a nonzero exit code on failure. Run `python -I -B mods/Motion/desktop/setup/test_setup.py -q` for disposable installation and recovery tests on Windows.

### Atlas test binaries

The [Atlas checker](desktop/setup/check_atlas.py) runs the full library suite, the world tests for rooms and the extra cases individually. Use a fresh output directory and the same Studio build for the reader, scripts and DLL. Run from the GtaMods root. The outer build uses stable Cargo. The plugin tests build their own WASM guests from the Atlas workspace, which requires the matching nightly Cargo, rustc and WASM standard library. The following PowerShell setup keeps that toolchain in the external work directory.

```powershell
$atlas = Join-Path $work 'atlas'
$guest = Join-Path $work 'guest-rustup'
$pin = 'nightly-2026-10-08'
& {
    $previous = $env:RUSTUP_HOME
    try {
        $env:RUSTUP_HOME = $guest
        rustup toolchain install $pin --profile minimal --target wasm32-unknown-unknown --no-self-update
        if ($LASTEXITCODE) { throw 'Guest toolchain installation failed' }
        cargo "+$pin" fetch --locked --manifest-path "$atlas/plugins/Cargo.toml" --target wasm32-unknown-unknown
        if ($LASTEXITCODE) { throw 'Guest dependency fetch failed' }
    } finally { $env:RUSTUP_HOME = $previous }
}
$env:CARGO_PROFILE_DEV_DEBUG = '0'
$bins = cargo +stable test --locked --no-run --lib -p openrage -p or-world-gta6 --manifest-path "$atlas/Cargo.toml" --target-dir "$work/test-target" --config 'profile.dev.package."*".opt-level=0' --config 'profile.dev.opt-level=0' --message-format json-render-diagnostics
if ($LASTEXITCODE) { throw 'Test build failed' }
$tests = $bins | ForEach-Object { $_ | ConvertFrom-Json } | Where-Object { $_.profile.test -and $_.executable }
$viewer = ($tests | Where-Object { $_.target.name -eq 'motion_atlas' }).executable
$world = ($tests | Where-Object { $_.target.name -eq 'or_world_gta6' }).executable
python -I -B mods/Motion/desktop/setup/check_atlas.py --atlas "$atlas" --viewer "$viewer" --world "$world" --studio "$work/build/Studio" --game "$game" --output "$work/atlas-check" --rustup-home "$guest"
if ($LASTEXITCODE) { throw 'See the individual logs in atlas-check' }
```

Add `--extras-only` to omit the ordinary viewer suite on a repeat run. Add `--gpu` to request device tests, one process at a time with a 120-second limit. Each named case must run exactly once. A device, installation or corpus skip can return zero from libtest. The checker reports that case as incomplete and returns 2 if there were no failures. The full suite reports runtime skip notices separately from Rust's totals. Keep the output private. A missing Legacy shader pack is independent of the two synthetic GTA VI renderer cases.

### Individual checks

In the prepared Atlas checkout run `cargo test --locked -p or-world-gta6 --lib motion_rooms` and `cargo test --locked --lib motion_starts_on_the_hosts_world`. For an archive-backed test set `MOTION_GAME` to the game directory and `MOTION_CHECK` to a fresh external output directory. Run `cargo test --locked -p or-world-gta6 --lib real_interior -- --ignored` followed by `cargo test --locked --lib motion_interiors_panel -- --ignored`. These checks produce a private example project and script and exercise the panel without desktop input.

For the collision round trip, use the same output directory. Set `MOTION_READER` to the newly built `Studio/Engine/index.exe` and `MOTION_LIB` to `Studio/VISE/scripts/lib/motion_interior.luau`. Run `cargo test --locked --lib motion_collision_round_trip -- --ignored`. Run `cargo test --locked --lib motion_instance_collision_round_trip -- --ignored` for the six-shop case. The archive sample needs a supported group of boxes. Keep the resulting project and local collision data private. The desktop builder exposes the resource descriptors in a disposable copy of the pinned reader using [bound_metadata.rs](desktop/setup/bound_metadata.rs).

In Studio run Kamovice.exe separately with `--test`, `--library`, `--duo-test` and `--mix-test`. Wait for exit code zero each time. Use `--parts` with the full reference cast and outfit data. The ordinary `--test` and `--library` checks also support empty optional catalogs. The tests write reports and example sequences beside the executable. Blender/Sequence.py accepts an exported sequence after the Blender argument separator in background mode. With the matching DLL and a configured archive directory, run `Kamovice.exe --atlas-check` in a disposable build. It opens the embedded view off screen, waits for a camera move, then checks that the renderer acknowledges opening and closing the interior panel. Check the process exit code and the new `Local/Atlas/atlas-internal-check.txt`. This does not verify rendered pixels or gameplay. Live gameplay requires separate verification.

The Rust readers adapt [openRAGE](https://github.com/Two-Play/openRAGE/tree/a16a3c2ebc31978b2ba536ac0e879c124cc44ebe) under [GPL-3.0-only](desktop/GPL-3.txt). Hair and mover handling draw on SixNG v0.53.2. See the [VISE license](desktop/VISE.txt).
