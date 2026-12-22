# Motion game integration

Motion provides the optional VISE scripts for [Kamovice](../../apps/Kamovice/README.md) in offline GTA VI 1.0.2.1 story mode. For the Windows application, [install or update Kamovice](../../apps/Kamovice/README.md#install-update-or-repair).

## VISE scripts

| Source | Purpose |
| --- | --- |
| [KamoviceLive.luau](scripts/KamoviceLive.luau) | Track an NPC and control the live camera |
| [MotionStudioPose.luau](scripts/MotionStudioPose.luau) | Sample 11 player joints for live pose previews |
| [MotionStudioPair.luau](scripts/MotionStudioPair.luau) | Place or remove scene references and report their positions |
| [motion_interior.luau](scripts/lib/motion_interior.luau) | Apply a project exported from Kamovice when loaded by its entry script |

Kamovice reads `KamoviceLive.json`, `MotionStudioPose.json` and `MotionStudioPair.json` in the configured runner's `scripts/.data` directory. Select the same VODKA installation in Kamovice settings. The live preview uses Windows thumbnail composition.

## Controls

| Shortcut | Effect in offline story mode |
| --- | --- |
| Ctrl+Shift+F7 | Select an NPC near the centre of the view |
| Ctrl+Shift+F6 | Cycle the camera for the selected NPC |
| Ctrl+Shift+F10 | Stop live tracking and release the camera |
| Ctrl+Shift+F8 | Toggle sampling of 11 player joints into local VISE storage |
| Ctrl+Shift+F9 | Spawn or remove the two scene references while on foot |
| Ctrl+Shift+J | Move the player to the selected waypoint and activate the pair on success |
| Ctrl+Shift+I | Toggle a script-only interior. A static override disables this shortcut until the bundle is removed and the game restarted |

Replace the old Live script when upgrading from Preview 2, which shared Ctrl+Shift+F8 with pose capture. The desktop installer supplies inactive copies under `Studio/VISE/scripts`. Keep one copy of each script in the runner.

## Test and package

The [manifest](gtamods.json) targets VODKA 0.8.1 and VISE 0.9.5. The CLI includes `vise_helpers`, `npc_director` and `world_nav` from the pinned VISE bundle. Follow [first setup](../../docs/development.md#first-setup), then run these commands from the checkout root.

```powershell
$build = python -I -B tools/gtamods.py build Motion --json | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Motion build failed' }
python -I -B tools/gtamods.py package $build.projects.Motion.run
if ($LASTEXITCODE) { throw 'Motion package failed' }
```

The ZIP contains the VISE add-on. Use the [isolated profile workflow](../../docs/profiles.md) to test it in game. Run `python -I -B tools/gtamods.py test Motion` for the [offline tests](tests). The [Kamovice desktop build](../../apps/Kamovice/README.md#build-the-desktop-app) and installer have separate checks.

## Interior exports

Use [Kamovice's prop editor](../../apps/Kamovice/README.md#remove-an-interior-prop) to generate a matching entry script and library. The library alone does nothing. Keep the files together and remove old replacements before testing another export. You can close the desktop application after exporting.

Private collision resources require VISE 0.9.7 with the [Motion VFS module supplied by the editor](../../apps/Kamovice/README.md#motion-managed-vfs). Preserve the runner's configuration files. Restart the game after adding or removing static overrides. See [collision and restoration](../../apps/Kamovice/README.md#collision-and-restoration) for supported shapes, recovery behavior and gameplay checks.
