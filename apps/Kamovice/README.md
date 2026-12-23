# Kamovice (Motion Studio)

Kamovice combines the world viewer, the prop editor and collision export, effects, wardrobe and animations in one application. Use the matching executable, DLL, tools and scripts from the same build.

## Install, update or repair

[Download Kamovice Preview 3.3 for Windows x64](https://github.com/Nazzgy/GtaMods/releases/tag/kamovice-preview-3.3). This release replaces the installer and keeps the Preview 3.2 application. The separate [Lucie preset](LuciaPreset/README.md) and [Lucia partner plugin](LuciaPreset/Lucia/README.md) are optional.

1. Close Kamovice and run `Kamovice-Setup-x64.exe`. The Czech wizard installs for the current Windows user. No separate Inno Setup installation is needed.
2. **Fresh install.** Keep the suggested location under `%LOCALAPPDATA%\Programs\Kamovice`, enter a new path or select an empty writable folder. This is the actual destination. An existing empty folder named Kamovice is valid.
3. **Update or repair.** Select the existing installation or its `Studio` subfolder. The parent of an existing Kamovice installation also works. If you renamed the installation, select it directly. The wizard remembers the location after the first registered install.
4. Review the destination and operation before selecting **Instalovat**. The wizard verifies the package in temporary storage. For an update, it makes a complete sibling copy in `Kamovice-backup-*` before replacing bundled files. Allow space for both copies and the temporary files.
5. Launch Kamovice from the Start menu or the optional desktop shortcut. Check your projects, settings, favorites and any custom files. Keep the backup until you have recovered any edits to bundled files.

To uninstall a registered copy use **Windows Settings → Apps → Installed apps**. Added files such as projects and local settings remain. To recover an earlier portable installation, close the app and open `Studio/Kamovice.exe` in the backup. VISE scripts installed separately must be updated separately.

If setup fails, check the most recent `Setup Log*.txt` under `%TEMP%`. Keep logs private because they contain local paths. For an unrelated nonempty directory, select a new subfolder instead.

## Using Kamovice

Start `Kamovice/Studio/Kamovice.exe`. The app uses .NET Framework 4.8 and a local game installation. If automatic detection fails, select `packs.rpf`. Only live features require VODKA. Blender is optional. The installer does not change game files or activate scripts.

- **Svět** opens the world viewer. Use the menu for editor tools, the cube for objects and the pin for interiors. Click the scene to use WASD, E and C. Press V to toggle the Leonida map. Zoom with the wheel and click to move the camera. Locations are approximate.
- **Efekty** previews local particle textures on the last character from **Šatník**. Use **Změnit postavu**, choose an outfit and return to **Efekty**. Filter by category, search with Ctrl+K, click a texture and drag on the stage or select a body point. Pause, replay and adjust the scale below the preview. Motion and placement are illustrative. **Katalog** includes shaders and entries without pictures. Ctrl+N opens another catalog window.
- **Šatník** combines character selection, clothing and outfits. Material quality depends on available data. **Animace** includes animation previews, sequences and optional live monitoring.
- The first world and effects loads build local indexes under `Studio/Local`. Keep the Studio folder together. Old projects can be copied into the adjacent Projects folder.

## Garage

Use **Garáž → Dílna** to search the local vehicle index. **Moje auto** selects the body. **Zdroj dílů** changes the parts browser without replacing the body. Click a marker around the model to open a matching category, or select **Všechny díly**. Use **Skrýt ikony** for an unobstructed view. Click a part for a preview, right-click it to detach it. The wheel category also lists shared rims and tyres. The preview places them on four known hubs when available. Their size is estimated from the axle width. Drag to orbit and scroll to zoom. Parts without a recognized mount open separately. A mounted mesh overlays the base body. This is a fit study and does not establish a game item ID.

**Obchod** groups equipment by category, including **Performance**, **Wheels**, **Front** and **Rear & Exhaust**. Pick a preset or open **Specials**. Left-click to add and right-click to remove, up to 16 game items. A 3D card has a matched model. Some items only appear in the game. Check your basket under **Výběr** before spawning. Bikes are preview-only and their wheel sizes are approximate.

For paint use **Paint → Načíst ze hry** with the game and VISE running. Verified RGB samples are cached under Local/Garage by catalog and game archive timestamp. Filter by primary, secondary or pearlescent. English colour descriptions are approximate when the game supplies only a numbered ID. **Zkusit barvu** offers local samples only. The desktop preview shows primary paint and simplified materials. **Uložit** and **Otevřít** save and load a local `.garage` design. Only the separate game configuration is sent. Reload paint samples after changing game versions.

Stand on foot off the road near an empty street in offline story mode, outside missions. **Vytvořit ve hře** requests a new vehicle. Check the result before repeating a timed-out request. The game does not confirm the appearance of a preset. This action does not register ownership or save the vehicle. Some presets have no local name. Three known incomplete presets are excluded.

**Živě ve hře** reads the parked donor, then the parked destination with you in the driver's seat. Copy one supported part between matching models, or select the Hellfire police template. Remove optional equipment or undo the last verified edit while the target remains unchanged. See [Motion](../../mods/Motion/README.md#garage) for the live checks. With the game closed, copy both `VISE/scripts/KamoviceGarage.luau` and `VISE/scripts/lib/kamovice_spawn.luau` to the corresponding runner script paths. Keep the existing VISE helper library and configuration.

Muscle and the other catalog classes come from the local data. Lowrider and Luxury are overlapping browsing collections. Audio lists model-specific speaker entries across kits. They do not prove a separate subwoofer or a particular kit's fit.

## Wardrobe and Live on main

The Preview 3.3 installer above predates these source changes. Build the current desktop app and readers together. Keep the matching [Motion add-on](../../mods/Motion/README.md) for Live.

1. In **Šatník** use the person icon to choose an actor or a Jason / Lucia shortcut. Try the **Strip club** filter in the character or outfit list. Outfits can load their associated actor. Available previews depend on the local cast and LooksHD files.
2. Select a body icon, then a category. Drag a panel by its handle and resize from the corner. Several panels can stay open. The grid adjusts to the available space. Left-click a compatible garment to equip it and right-click to remove it. Use **Na postavě** to inspect the current layers. Zoom with the wheel and drag to inspect the fit. Use the animation control for a moving preview.
3. In **Tetování**, filter by body area or search by name or ID. Left-click a design to apply its catalog placement. Use **Přesunout** and drag over exposed skin or Shift-drag. **Původní místo** resets that design. Right-click removes it. Ctrl+right-click copies the ID.
4. Open **Attachmenty** for equipment. In **Tašky** click a bag to see its variants. Choose a texture to remember it locally or right-click the selected variant to restore the first one. This preview does not edit the player's stash.
5. For a live NPC open **Animace → Live** and use **Num \*** in offline gameplay. See [Live controls and restore](../../mods/Motion/README.md#live-editor). Wardrobe previews alone do not modify game saves.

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

Look for `[InteriorObjRemove] blocked slot=` in the VISE log to identify a rejected placement. The summary distinguishes active checks, accepted hides, blocked placements and outstanding restores. These are script observations. Individual line tests can miss thin features between samples, and the engine's model-hide natives do not confirm what is drawn. Check actual walking routes before using a location. See the [warehouse and missing override checks](../../docs/knowledge.md#motion-130-collision-checks).

For a furnished counter, select the counter and any equipment that would remain in the walkway. A monitor, a cabinet or a refrigerator can be a separate object. Removing the supporting desk alone can leave those items floating or cause them to fall. The [live reception test](../../docs/knowledge.md#motion-121-airport-reception) covers one example.

- **Individual objects.** Within 80 m of any probe volume centre, VISE requests a model hide excluding script objects. The radius is 2–10 cm depending on available space. Lookup uses the same radius around the original pivot and verifies the 64-bit model and static state. The script disables that object's collision when enabled, skipping attached, mission and current-script objects. It rechecks identity before restoring its own changes beyond 100 m, on disable or on reload. The game's visual hide uses spatial bounds and may miss the prop or affect a neighbour. Avoid overlapping rules from other mods.
- **Shared interiors.** For named instanced resources with matched static shapes, the export dialog says **Pouze tato budova**. Motion writes the edited bounds under `mods/stream/InteriorObjRemove/addon/mlo_<model>_<x>_<y>_<z>.zbn`. The name encodes the original MLO's 64-bit key and the three binary32 world coordinates of the building origin. Keep the name and folder intact. The original shared resource, map and archetype stay unchanged. The script waits for the expected interior at the prop and checks for remaining obstacles. See the [six-shop comparison](../../docs/knowledge.md#motion-150-per-placement-interior-collision).
- **Baked collision.** The reader checks the named unique interior's archive entry, both model hashes and the RSC8 descriptors. The editor proposes isolated boxes from a geometry with a bounding volume hierarchy. It compares corners in model space. For bespoke meshes at the building origin it also checks the extents of a dedicated box group within 5 mm. These are geometric estimates. The exporter leaves triangles, uncertain matches and other primitive types in place. It rereads the replacement and compares remaining geometry, transforms, materials and flags before writing the bundle.
- **Detailed boxes.** For a dedicated group, the exporter also looks for finer boxes in other geometries. Their corners must fit the union of the coarse boxes, and together they must reproduce the group's extents within 5 mm. A competing match, a gap in an L-shaped counter or a thin floor plate must not become a new removal by proximity. For a building-origin prop, the visual hide can target a point in the coarse box while the original pivot remains the identity check for the object's handle.
- **VFS and restart.** Private bounds require the per-placement build of `vise-vfs.asi` on VISE 0.9.7. The stock 0.9.7 release lacks that feature. Enable `enable_stream_overrides = true` in the isolated runner's `vise-vfs.ini`. Check the VISE log for `using private bounds for one interior placement`. An ordinary stock-name replacement can affect every use of that resource. Stop the game before changing files. Restart after installing or removing the entire bundle. Undo affects the next export. Disabling a script alone cannot restore mounted physics.
- **Limits.** Merged walls, floor geometry, unnamed bounds, repeated interior templates and other unsupported collisions can remain solid. An object without a handle or a matching box may only disappear visually. Verify the walking route, stairs, doors and neighbouring props in game before furnishing a Nightshift location.

## VISE scripts

The [Motion integration](../../mods/Motion/README.md) provides four live control scripts and the Garage spawn helper. [InteriorObjRemove](../../mods/InteriorObjRemove/README.md) owns the prop removal runtime and collision checks. Each works independently. The desktop build stages the Motion scripts, spawn helper and interior library in `Studio/VISE/scripts`. **Export VISE…** generates `InteriorObjRemove.luau` for the selected project. The installer leaves activation to the user.

Open existing `.motionroom` files normally. When switching to a new export, replace the previous entry, library and associated collision files as a set. See [upgrading from Motion](../../mods/InteriorObjRemove/README.md#upgrading-from-motion).

## Source layout

| Area | Start here |
| --- | --- |
| Startup | [Program.cs](desktop/Program.cs) selects interactive or diagnostic mode. [Studio.cs](desktop/Studio.cs) creates the controllers and routes menu commands, shortcuts and requests between features. |
| Window and navigation | [PageHost.cs](desktop/PageHost.cs) owns the WPF tree, active page and cleanup callback. [ViewResources.cs](desktop/ViewResources.cs) loads XAML and shared styles. [StudioPaths.cs](desktop/StudioPaths.cs) handles local paths and settings. |
| Library | [Catalog.cs](desktop/Library/Catalog.cs) builds the model and clip tables. [Item.cs](desktop/Library/Item.cs) reads them and links animation roles. [LibrarySession.cs](desktop/Library/LibrarySession.cs) publishes both lists together and lets callers retry a failed load. |
| Desktop features | [AnimationController](desktop/Animation/Viewer.cs) handles playback and sequences. [WardrobeController](desktop/Wardrobe/Cast.cs) owns the cast, outfits and clothing index. [WorldWorkspace](desktop/World/Atlas.cs) hosts Atlas and the object and effects browsers. [LiveMonitor](desktop/LiveMonitor.cs) manages live window thumbnails. |
| Shared previews | [Asset.cs](desktop/Asset.cs) reads the preview streams. [RigGeometry.cs](desktop/RigGeometry.cs) builds the skeleton shared by animation and wardrobe views. |
| Native tools | [src](src) contains the Rust readers built into `Studio/Engine`. [interiors](interiors) contains Rust modules added to the separate Atlas build by [prepare_atlas.py](setup/prepare_atlas.py). |
| Optional data and integrations | [catalog](catalog) contains the cast and clothing importers. [Blender](Blender) contains the export and live scripts. [Motion](../../mods/Motion) and [InteriorObjRemove](../../mods/InteriorObjRemove) own the VISE scripts. |
| Build and verification | [build.py](build.py) assembles Studio. [setup](setup) contains the Atlas patches, installer and offline regression tests. [DesktopChecks.cs](desktop/DesktopChecks.cs) runs the desktop checks. |

The WPF application is one assembly. Keep desktop C# and XAML under `desktop/`. The compiler embeds each XAML file by its filename, so names must be unique across subdirectories. Keep the installer and the [optional preset](LuciaPreset/README.md) outside this tree.

Keep a feature's state in its own controller. Use `PageHost.Show` to attach a page and register its cleanup. On exit, the host releases the page once and removes it, or hides it for reuse if it owns a native viewport. Route cross-feature requests through callbacks in `Studio`. For example, the wardrobe can request a live view and return to the selected character without holding a reference to the monitor. The [component checks](setup/test_components.py) compile each feature without `Studio` or the other controllers and exercise the shared library without WPF.

## Build the desktop app

Before compiling, obtain the Atlas source referenced [below](#build-atlas-and-the-installer) for its BCpack table. Use a matching external lookup directory for the game build. These generated inputs stay outside Git and are required for a full build. The Preview 3.3 installer alone does not supply them.

| Input files in the lookup directory | Used by |
| --- | --- |
| LiveLooks.tsv, LivePieces.tsv | Live actor looks and layers |
| Attachments.jsonl, BagCatalog.tsv | Equipment tiles and bag variants |
| bag_materials.txt, bag_decals.txt, gear_styles.txt | Rust preview reader, paired with BagCatalog.tsv |
| Tattoos.tsv, StripClub.tsv | Studio Library, staged with Engine/inkreader.exe |

Supply Kamovice.png, Kamovice.ico, Club.jpg and ClubWide.png in an external artwork directory. Use Windows x64, Python 3.10+, .NET Framework 4.8 with WPF, Rust MSVC with the C++ build tools and Git. The interior editor was built with Rust 1.100.0. Blender is optional for export. Build into a fresh folder outside the checkout. The commands below use the game directory containing packs.rpf and anim.rpf.

```powershell
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory $work | Out-Null
git clone https://github.com/Two-Play/openRAGE.git "$work/openRAGE"
git -C "$work/openRAGE" checkout --detach a16a3c2ebc31978b2ba536ac0e879c124cc44ebe
Invoke-WebRequest https://raw.githubusercontent.com/letilav0/VISE/v0.9.5/scripts/stream-anim/zcd_write.py -OutFile "$work/zcd_write.py"
$art = Read-Host "Local artwork directory"
$env:CARGO_ENCODED_RUSTFLAGS = @(
    "--remap-path-prefix=$HOME=local", "--remap-path-prefix=$($HOME.Replace('\','/'))=local",
    "--remap-path-prefix=$work=work", "--remap-path-prefix=$($work.Replace('\','/'))=work"
) -join [char]31
$game = Read-Host "Game archive directory"
$catalogs = Read-Host "Wardrobe and Live lookup directory"
$tables = Read-Host "Full path to Atlas crates/io/or-io/data/bcpack-tables.bin"
python -I -B apps/Kamovice/build.py "$work/build" "$work/openRAGE" "$work/zcd_write.py" --game "$game" --art "$art" --tables "$tables" --catalogs "$catalogs"
if ($LASTEXITCODE) { throw 'Kamovice build failed' }
```

Map both the home and build directories before compiling. The Rust readers can embed the path to the disposable openRAGE copy, including when the build runs outside the user profile. The installer rejects binaries containing private paths.

Keep the resulting Studio directory together. Move it to a permanent writable location before using it. Start Kamovice.exe and select vodka.exe, packs.rpf and blender.exe if automatic discovery misses them. The UI is in Czech. The build verifies the animation writer and compiles the [shared movement source](../../mods/Handcuffs/original/hc_motion85.vanim.json) into the local library. No game installation files are modified.

For a rebuild replace `--game` with `--indexes` pointing to previously extracted levels.rpf.tsv, packs.rpf.tsv, data.rpf.tsv, anim.rpf.tsv and raw cliplist.tsv, or `--library` pointing to an existing Motion Studio Library. The game archive layout is version specific. The desktop tools and generated indexes stay outside Git.

The builder runs the headless `Kamovice.exe --catalog` command with either `--game` or `--indexes`. This uses the same generation and validation code as recovery of missing files at startup. The raw clip index has six tab-separated fields. The finished catalog has a seventh field for the category. Input indexes are read only. The `--library` option reuses finished files directly.

## Optional cast and wardrobe

A clean archive build includes the animation and model browsers. The cast and wardrobe tabs require local metadata. Reuse an existing Library or import the following from the Library directory, with the path to the checkout stored in $repo.

- Run `python -I -B "$repo/apps/Kamovice/catalog/wardrobe.py" <recipe>` with a Wardrobe Studio recipe containing text and price directories.
- Put local ped-look JSON files named by model in LooksHD. Run `python -I -B "$repo/apps/Kamovice/catalog/cast.py" <characters.json> <peds.txt>` with the SixNG character index and Kerosene ped list. An optional final argument pointing to sixng.exe requests missing looks using an already configured SixNG environment. This may take a long time. Without a matching outfit the entry remains searchable without a preview.

The importers replace the corresponding TSV files. Materials, hair, lighting and outfit matches are approximate. These external programs are unnecessary at runtime.

## Build Atlas and the installer

The [Windows wizard](setup/Kamovice.iss) requires [Inno Setup 7](https://jrsoftware.org/inno-setup/downloads) with the Czech language file. The build looks for `KAMOVICE_ISCC` (absolute path to `ISCC.exe`), the compiler on PATH, standard installations and the portable compiler under the external tool home. The [Windows CI workflow](../../.github/workflows/offline.yml) shows the pinned 7.1.1 portable setup and SHA-256 check. The [support helper](setup/Setup.cs) runs from temporary storage and checks the chosen folder, manifest, backup and recovery.

Start with the [desktop build](#build-the-desktop-app). Keep the two upstream projects separate. Use the clean [Atlas source](https://github.com/openragee/openrage/tree/f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c) at this revision with LF line endings. Run in an x64 MSVC developer shell with CMake 3.24 or newer and Ninja on PATH. In PowerShell from the checkout root, with the same $work, run

```powershell
git -c core.autocrlf=false clone https://github.com/openragee/openrage.git "$work/atlas"
git -C "$work/atlas" -c core.autocrlf=false checkout --detach f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c
python -I -B apps/Kamovice/setup/prepare_atlas.py "$work/atlas" --art "$art"
if ($LASTEXITCODE) { throw 'Atlas patch failed' }
$env:CARGO_PROFILE_DEV_DEBUG = '0'
cargo build --lib --locked --manifest-path "$work/atlas/Cargo.toml" --target-dir "$work/target" --config 'profile.dev.package."*".opt-level=0' --config 'profile.dev.opt-level=0'
if ($LASTEXITCODE) { throw 'Atlas build failed' }
Copy-Item "$work/target/debug/motion_atlas.dll" "$work/build/Studio"
$base = Read-Host "Clean Preview 2 runtime containing Studio and Licenses"
python -I -B apps/Kamovice/setup/build.py "$work/Kamovice-Setup-x64.exe" "$work/check" --root "$base" --stage "$work/build" --atlas "$work/atlas"
if ($LASTEXITCODE) { throw 'Packaging failed' }
```

The [VFS build](setup/motion_vfs.py) runs during Atlas preparation. It extracts the pinned VISE 0.9.7 sources, applies the [Motion-owned patch](setup/motion-vfs.patch), builds the x64 plugin and runs the VFS unit tests. Use `--vise <local-vise-repository>` on the preparation command to build offline from the pinned Git object. The working tree and branch are ignored. Alternatively `--tested-vfs <path-to-asi>` accepts only the recorded binary and patch digests. The installer checks for the exact embedded binary and notice before packaging. When updating VISE, review the profile and patch, rebuild the module and repeat the six-shop test before recording a new tested pair. Run `python -I -B apps/Kamovice/setup/test_motion_vfs.py` for the packaging guards.

The [packager](setup/build.py) uses the current build for executables, scripts, compiled movement, models and clips. It reads the supplemental catalogs, referenced looks, approved Leonida tiles, dictionaries and notices from a clean Preview 2 runtime. Use a fresh extraction of the published installer with `--extract <empty-parent>` and select its Kamovice folder. Keep personal settings and projects separate. The build rejects embedded personal paths and requires all 993 tiles. It reopens a fresh extraction, checks the file set and hashes, and verifies the embedded VFS again. The desktop executable can run without Atlas for animation work.

## Offline checks

Check the two VISE integrations separately with `python -I -B tools/gtamods.py test Motion` and `python -I -B tools/gtamods.py test InteriorObjRemove`.

Run `python -I -B -X utf8 -m unittest discover -s apps/Kamovice/setup -q` from the repository root. The [catalog tests](setup/test_catalog.py) compile the WPF sources without private artwork and run the headless command against synthetic indexes. They require neither game archives nor a running desktop session.

For unattended checks use `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /PORTABLE=1` with `/DIR="<exact destination>"`. Portable mode skips shortcuts, Windows registration and the uninstaller. The older `--extract <parent>` creates a fresh `Kamovice` subfolder and refuses any existing destination. `--update <folder>` requires a recognized installation and creates a backup. Both legacy modes are portable. Use the normal wizard for registered installations. Run `python -I -B apps/Kamovice/setup/test_setup.py -q` for disposable installation and recovery tests on Windows.

### Atlas test binaries

The [Atlas checker](setup/check_atlas.py) runs the full library suite, the world tests for rooms and the extra cases individually. Use a fresh output directory and the same Studio build for the reader, scripts and DLL. Run from the GtaMods root. The outer build uses stable Cargo. The plugin tests build their own WASM guests from the Atlas workspace, which requires the matching nightly Cargo, rustc and WASM standard library. The following PowerShell setup keeps that toolchain in the external work directory.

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
python -I -B apps/Kamovice/setup/check_atlas.py --atlas "$atlas" --viewer "$viewer" --world "$world" --studio "$work/build/Studio" --game "$game" --output "$work/atlas-check" --rustup-home "$guest"
if ($LASTEXITCODE) { throw 'See the individual logs in atlas-check' }
```

Add `--extras-only` to omit the ordinary viewer suite on a repeat run. Add `--gpu` to request device tests, one process at a time with a 120-second limit. Each named case must run exactly once. A device, installation or corpus skip can return zero from libtest. The checker reports that case as incomplete and returns 2 if there were no failures. The full suite reports runtime skip notices separately from Rust's totals. Keep the output private. A missing Legacy shader pack is independent of the two synthetic GTA VI renderer cases.

### Individual checks

In the prepared Atlas checkout run `cargo test --locked -p or-world-gta6 --lib motion_rooms` and `cargo test --locked --lib motion_starts_on_the_hosts_world`. For an archive-backed test set `MOTION_GAME` to the game directory and `MOTION_CHECK` to a fresh external output directory. Run `cargo test --locked -p or-world-gta6 --lib real_interior -- --ignored` followed by `cargo test --locked --lib motion_interiors_panel -- --ignored`. These checks produce a private example project and script and exercise the panel without desktop input.

For the collision round trip, use the same output directory. Set `MOTION_READER` to the newly built `Studio/Engine/index.exe` and `MOTION_LIB` to `Studio/VISE/scripts/lib/interior_obj_remove.luau`. Run `cargo test --locked --lib motion_collision_round_trip -- --ignored`. Run `cargo test --locked --lib motion_instance_collision_round_trip -- --ignored` for the six-shop case. The archive sample needs a supported group of boxes. Keep the resulting project and local collision data private. The desktop builder exposes the resource descriptors in a disposable copy of the pinned reader using [bound_metadata.rs](setup/bound_metadata.rs).

In Studio run Kamovice.exe separately with `--test`, `--library`, `--duo-test` and `--mix-test`. Wait for exit code zero each time. Use `--parts` with the full reference cast and outfit data. The ordinary `--test` and `--library` checks also support empty optional catalogs. The tests write reports and example sequences beside the executable. Blender/Sequence.py accepts an exported sequence after the Blender argument separator in background mode. With the matching DLL and a configured archive directory, run `Kamovice.exe --atlas-check` in a disposable build. It opens the embedded view off screen, waits for a camera move, then checks that the renderer acknowledges opening and closing the interior panel. Check the process exit code and the new `Local/Atlas/atlas-internal-check.txt`. This does not verify rendered pixels or gameplay. Live gameplay requires separate verification.

The Rust readers adapt [openRAGE](https://github.com/Two-Play/openRAGE/tree/a16a3c2ebc31978b2ba536ac0e879c124cc44ebe) under [GPL-3.0-only](GPL-3.txt). Hair and mover handling draw on SixNG v0.53.2. See the [VISE license](VISE.txt).
