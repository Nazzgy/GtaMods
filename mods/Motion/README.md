# Motion Studio

Preview local animation clips, combine roles, build sequences and send reference rigs to Blender. The Windows desktop app reads the user's archives locally. The two optional VISE scripts provide live poses and a pair of scene references. Neither requires Handcuffs to be installed.

## Standalone Lucie preset

[Kamovice Lucie](desktop/LuciaPreset/README.md) applies or restores eleven Kerosene Body Shape values for Lucia. It runs separately from the desktop app and requires no VISE scripts.

## Windows preview and Atlas

Download **MotionStudio-Setup-x64.exe** from [Motion Studio preview 1](https://github.com/Nazzgy/GtaMods/releases/tag/motion-studio-preview-1). Choose a writable parent folder without an existing Motion subfolder. The installer creates Motion/Studio and offers to launch it. No administrator access or source checkout is required. Keep the application open while the first local catalog is generated. This can take several minutes. Cast and wardrobe data remain optional.

Choose **Svět**, click the view and use WASD. Scroll over the Leonida map to zoom, click to reposition the camera and press V to toggle the full map. Coordinates are approximate. Local projects go in Motion/Projects. Map images are separate from the software licenses.

### Build the optional world module and installer

Start with the desktop build above. Keep the two upstream projects separate. Use the clean [Atlas source](https://github.com/openragee/openrage/tree/f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c) at this revision with LF line endings. In PowerShell from the checkout root, with the same $work as above, run

```powershell
$patch = (Resolve-Path mods/Motion/desktop/setup/atlas.patch).Path
git -c core.autocrlf=false clone https://github.com/openragee/openrage.git "$work/atlas"
git -C "$work/atlas" -c core.autocrlf=false checkout --detach f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c
git -C "$work/atlas" apply $patch
if ($LASTEXITCODE) { throw 'Atlas patch failed' }
$env:CARGO_PROFILE_DEV_DEBUG = '0'
cargo +1.99.1 build --lib --locked --manifest-path "$work/atlas/Cargo.toml" --target-dir "$work/target" --config 'profile.dev.package."*".opt-level=0' --config 'profile.dev.opt-level=0'
if ($LASTEXITCODE) { throw 'Atlas build failed' }
Copy-Item "$work/target/debug/motion_atlas.dll" "$work/build/Studio"
$tiles = Read-Host "Approved Leonida tile directory"
python -I -B mods/Motion/desktop/setup/build.py "$work/build/Studio" "$work/atlas" "$work/openRAGE" $tiles "$work/MotionStudio-Setup-x64.exe"
```

The installer selects runtime files by name. It excludes personal settings, local catalogs, projects and game files. Supply a north-up 11738 × 16384 map with the same alignment as the preview. Scale to heights 512, 1024, 2048, 4096, 8192 and 16384 with respective widths 367, 734, 1467, 2935, 5869 and 11738. Split each level into 512-pixel JPEG tiles from the top left, clipping edge tiles. Name them level-x-y.jpg with all indices starting at zero. Without tiles the viewer falls back to the basic overview. To test extraction without launching the UI, pass `--extract` and a fresh parent path to the installer. Run the offline desktop checks in the resulting Studio directory.

## VISE scripts

From the checkout root run `python -I -B tools/gtamods.py build Motion --json`, then `python -I -B tools/gtamods.py package <run>` with the exact returned run directory. The package contains only the VISE stage. For installation use the [isolated profile workflow](../../docs/profiles.md). Keep a single copy of each script.

| Shortcut | Effect in offline story mode |
| --- | --- |
| Ctrl+Shift+F8 | Toggle sampling of 11 player joints into local VISE storage |
| Ctrl+Shift+F9 | Spawn or remove the two scene references while on foot |
| Ctrl+Shift+J | Move the player to the selected waypoint and activate the pair on success |

The scripts use vise_helpers, npc_director and world_nav from VISE 0.9.1. The desktop app reads MotionStudioPose.json and MotionStudioPair.json from the configured runner's scripts/.data directory. Select the matching VODKA installation in Settings. The live preview uses Windows thumbnail composition.

## Build the desktop app

Use Windows x64, Python 3.10+, .NET Framework 4.8 with WPF, Rust MSVC with the C++ build tools and Git. Rust 1.99.1 was used for development. Blender is optional for export. Build into a fresh folder outside the checkout. The commands below use the game directory containing packs.rpf and anim.rpf.

```powershell
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory $work | Out-Null
git clone https://github.com/Two-Play/openRAGE.git "$work/openRAGE"
git -C "$work/openRAGE" checkout --detach a16a3c2ebc31978b2ba536ac0e879c124cc44ebe
Invoke-WebRequest https://raw.githubusercontent.com/letilav0/VISE/v0.9.1/scripts/stream-anim/zcd_write.py -OutFile "$work/zcd_write.py"
$game = Read-Host "Game archive directory"
python -I -B mods/Motion/desktop/build.py "$work/build" "$work/openRAGE" "$work/zcd_write.py" --game "$game"
if ($LASTEXITCODE) { throw 'Motion build failed' }
```

Keep the resulting Studio directory together. Move it to a permanent writable location before using it. Start MotionStudio.exe and select vodka.exe, packs.rpf and blender.exe if automatic discovery misses them. The UI is in Czech. The build verifies the animation writer and compiles the [shared movement source](../Handcuffs/original/hc_motion85.vanim.json) into the local library. No game installation files are modified.

For a rebuild replace `--game` with `--indexes` pointing to previously extracted levels.rpf.tsv, packs.rpf.tsv, data.rpf.tsv, anim.rpf.tsv and raw cliplist.tsv, or `--library` pointing to an existing Motion Studio Library. The game archive layout is version specific. The desktop tools and generated indexes stay outside Git.

## Optional cast and wardrobe

A clean archive build includes the animation and model browsers. The cast and wardrobe tabs require local metadata. Reuse an existing Library or import the following from the Library directory, with the path to the checkout stored in $repo.

- Run `python -I -B "$repo/mods/Motion/desktop/catalog/wardrobe.py" <recipe>` with a Wardrobe Studio recipe containing text and price directories.
- Put local ped-look JSON files named by model in LooksHD. Run `python -I -B "$repo/mods/Motion/desktop/catalog/cast.py" <characters.json> <peds.txt>` with the SixNG character index and Kerosene ped list. An optional final argument pointing to sixng.exe requests missing looks using an already configured SixNG environment. This may take a long time. Without a matching outfit the entry remains searchable without a preview.

The importers replace the corresponding TSV files. Materials, hair, lighting and outfit matches are approximate. These external programs are unnecessary at runtime.

## Offline checks

In Studio run MotionStudio.exe separately with `--test`, `--library`, `--duo-test` and `--mix-test`. Wait for exit code zero each time. Use `--parts` with the full reference cast and outfit data. The tests write reports and example sequences beside the executable. Blender/Sequence.py accepts an exported sequence after the Blender argument separator in background mode. Live gameplay requires separate verification.

The Rust readers adapt [openRAGE](https://github.com/Two-Play/openRAGE/tree/a16a3c2ebc31978b2ba536ac0e879c124cc44ebe) under [GPL-3.0-only](desktop/GPL-3.txt). Hair and mover handling draw on SixNG v0.53.2. See the [VISE license](desktop/VISE.txt).
