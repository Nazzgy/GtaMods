# Kamovice (Motion Studio)

[Download Kamovice-Setup-x64.exe](https://github.com/Nazzgy/GtaMods/releases/download/kamovice-preview-2/Kamovice-Setup-x64.exe) from [Windows preview 2](https://github.com/Nazzgy/GtaMods/releases/tag/kamovice-preview-2). This is the full Czech desktop application. The separate [Lucie preset](desktop/LuciaPreset/README.md) is optional.

Choose a writable parent folder without an existing Kamovice subfolder. Start `Kamovice/Studio/Kamovice.exe`. The app uses .NET Framework 4.8 and a local game installation. If automatic detection fails, select `packs.rpf`. Only live features require VODKA. Blender is optional. No game archives, saves, personal projects or precomputed world indexes are installed.

- **Svět** opens the world viewer. Use the menu for editor tools, the cube for objects and the pin for interiors. Click the scene to use WASD, E and C. Press V to toggle the Leonida map. Zoom with the wheel and click to move the camera. Locations are approximate.
- **Efekty** displays particle textures and shader metadata. Textures are static previews. Ctrl+N opens another object or effects browser and Ctrl+K focuses search.
- **Šatník** combines character selection, clothing and outfits. Material quality depends on available data. **Animace** includes animation previews, sequences and optional live monitoring.
- The first world and effects loads build local indexes under `Studio/Local`. Keep the Studio folder together. Old projects can be copied into the adjacent Projects folder.

## VISE scripts

From the checkout root run `python -I -B tools/gtamods.py build Motion --json`, then `python -I -B tools/gtamods.py package <run>` with the exact returned run directory. The package contains only the VISE stage. For installation use the [isolated profile workflow](../../docs/profiles.md). Keep a single copy of each script.

| Shortcut | Effect in offline story mode |
| --- | --- |
| Ctrl+Shift+F7 | Select an NPC for Kamovice Live |
| Ctrl+Shift+F8 | Cycle the live camera when tracking an NPC and toggle pose capture if MotionStudioPose is enabled |
| Ctrl+Shift+F10 | Stop live tracking and release the camera |
| Ctrl+Shift+F9 | Spawn or remove the two scene references while on foot |
| Ctrl+Shift+J | Move the player to the selected waypoint and activate the pair on success |

The desktop installer supplies copies under Studio/VISE without activating them. Enable only the desired scripts to avoid sharing Ctrl+Shift+F8 between the two features. The scripts use vise_helpers, npc_director and world_nav from VISE 0.9.1. The desktop app reads MotionStudioPose.json and MotionStudioPair.json from the configured runner's scripts/.data directory. Select the matching VODKA installation in Settings. The live preview uses Windows thumbnail composition.

## Build the desktop app

Supply local artwork named Kamovice.png, Kamovice.ico, Club.jpg and ClubWide.png. These graphics stay outside Git. Use Windows x64, Python 3.10+, .NET Framework 4.8 with WPF, Rust MSVC with the C++ build tools and Git. Rust 1.99.1 was used for development. Blender is optional for export. Build into a fresh folder outside the checkout. The commands below use the game directory containing packs.rpf and anim.rpf.

```powershell
$work = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
New-Item -ItemType Directory $work | Out-Null
git clone https://github.com/Two-Play/openRAGE.git "$work/openRAGE"
git -C "$work/openRAGE" checkout --detach a16a3c2ebc31978b2ba536ac0e879c124cc44ebe
Invoke-WebRequest https://raw.githubusercontent.com/letilav0/VISE/v0.9.1/scripts/stream-anim/zcd_write.py -OutFile "$work/zcd_write.py"
$art = Read-Host "Local artwork directory"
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

Start with the desktop build above. Keep the two upstream projects separate. Use the clean [Atlas source](https://github.com/openragee/openrage/tree/f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c) at this revision with LF line endings. In PowerShell from the checkout root, with the same $work as above, run

```powershell
$patch = (Resolve-Path mods/Motion/desktop/setup/atlas.patch).Path
git -c core.autocrlf=false clone https://github.com/openragee/openrage.git "$work/atlas"
git -C "$work/atlas" -c core.autocrlf=false checkout --detach f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c
git -C "$work/atlas" -c core.autocrlf=false apply $patch
if ($LASTEXITCODE) { throw 'Atlas patch failed' }
Copy-Item "$art/Kamovice.png" "$work/atlas/assets/brand/kamovice.png"
$env:CARGO_PROFILE_DEV_DEBUG = '0'
cargo +1.99.1 build --lib --locked --manifest-path "$work/atlas/Cargo.toml" --target-dir "$work/target" --config 'profile.dev.package."*".opt-level=0' --config 'profile.dev.opt-level=0'
if ($LASTEXITCODE) { throw 'Atlas build failed' }
Copy-Item "$work/target/debug/motion_atlas.dll" "$work/build/Studio"
```

For a complete installer, supply a clean runtime root with the Studio and Licenses folders. Use a fresh extraction of preview 2 or provide the library, Leonida tiles, dictionaries, licenses and artwork listed in [the packaging manifest](desktop/setup/build.py). The optional stage replaces the desktop EXE, two readers and Atlas DLL with your builds. Supply matching branding and catalogs in the runtime root. The packager verifies the extracted file set and hashes. Use a fresh output and extraction directory outside the checkout.

```powershell
$installer = Read-Host "Path to the preview 2 installer"
$process = Start-Process -FilePath $installer -ArgumentList '--extract', ('"' + $work + '/base"') -WindowStyle Hidden -Wait -PassThru
if ($process.ExitCode) { throw 'Extraction failed' }
python -I -B mods/Motion/desktop/setup/build.py "$work/Kamovice-Setup-x64.exe" "$work/check" --root "$work/base/Kamovice" --stage "$work/build"
if ($LASTEXITCODE) { throw 'Packaging failed' }
```

## Offline checks

In Studio run Kamovice.exe separately with `--test`, `--library`, `--duo-test` and `--mix-test`. Wait for exit code zero each time. Use `--parts` with the full reference cast and outfit data. The tests write reports and example sequences beside the executable. Blender/Sequence.py accepts an exported sequence after the Blender argument separator in background mode. Live gameplay requires separate verification.

The Rust readers adapt [openRAGE](https://github.com/Two-Play/openRAGE/tree/a16a3c2ebc31978b2ba536ac0e879c124cc44ebe) under [GPL-3.0-only](desktop/GPL-3.txt). Hair and mover handling draw on SixNG v0.53.2. See the [VISE license](desktop/VISE.txt).
