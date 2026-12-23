# Motion game integration

Motion provides live tracking, camera controls, pose capture and scene references for [Kamovice](../../apps/Kamovice/README.md) in offline GTA VI 1.0.2.1 story mode. [InteriorObjRemove](../InteriorObjRemove/README.md) handles prop removal and collision exports independently.

## VISE scripts

| Source | Purpose |
| --- | --- |
| [KamoviceLive.luau](scripts/KamoviceLive.luau) | Track an NPC and control the live camera |
| [MotionStudioPose.luau](scripts/MotionStudioPose.luau) | Sample 11 player joints for live pose previews |
| [MotionStudioPair.luau](scripts/MotionStudioPair.luau) | Place or remove scene references and report their positions |

Kamovice reads `KamoviceLive.json`, `MotionStudioPose.json` and `MotionStudioPair.json` in the configured runner's `scripts/.data` directory. Select the same VODKA installation in Kamovice settings. The live preview uses Windows thumbnail composition.

## Controls

| Shortcut | Effect in offline story mode |
| --- | --- |
| Num * | Select an NPC near the centre of the view |
| Ctrl+Shift+F6 | Cycle the camera for the selected NPC |
| Ctrl+Shift+F10 | Stop live tracking and release the camera |
| Ctrl+Shift+F8 | Toggle sampling of 11 player joints into local VISE storage |
| Ctrl+Shift+F9 | Spawn or remove the two scene references while on foot |
| Ctrl+Shift+J | Move the player to the selected waypoint and activate the pair on success |

### Live editor

Use the matching source build of Kamovice. With the game closed, install the tested Motion package into the selected offline profile. Open **Animace → Live**, look at a nearby NPC outside missions and press **Num \*** in the game. Check the selected actor before applying a compatible look, removing a layer or playing an animation. Use Restore for the original look and Stop for the clip. Release the camera with Ctrl+Shift+F10 before switching characters or starting another camera. Availability depends on the actor and loaded assets.

The editor needs write access to the profile's scripts directory for its temporary `KamoviceLiveCommand.luau` bridge. Leave personal command files and the runtime storage out of installation packages. Close the game and use [profile rollback](../../docs/profiles.md) to uninstall.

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

Motion 1.6.0 no longer ships the interior library. For older managed deployments see [upgrading from Motion](../InteriorObjRemove/README.md#upgrading-from-motion).
