# Motion game integration

Motion provides vehicle customization, live tracking, camera controls, pose capture and scene references for [Kamovice](../../apps/Kamovice/README.md) in offline GTA VI 1.0.2.1 story mode. [InteriorObjRemove](../InteriorObjRemove/README.md) handles prop removal and collision exports independently.

## VISE scripts

| Source | Purpose |
| --- | --- |
| [KamoviceGarage.luau](scripts/KamoviceGarage.luau) | Edit a parked car or request a new one with a variant, paint and parts |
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

### Garage

Install the matching Motion 1.9.0 package with the game closed. Use one offline story profile for both Kamovice and VISE. Select the same VODKA folder in the app. Back up your save and try a spare car before editing a saved vehicle.

1. Park the source car, stay in the driver's seat and capture it as the donor. Take the wheel of a different civilian car of the same model, park and read it as the target. Each capture keeps the other selection.
2. Select one occupied donor position to copy. The donor remains unchanged. The game decides whether the target's kit accepts the part. Use the removal control only on optional accessories. A new copy can replace the selected target part.
3. For a civilian Gauntlet Hellfire the ten measured undercover parts are also available without a donor. Fit the cabin before its two interior inserts and the front frame before its lights. Template actions require a free position. To take off the frame remove the lights first.
4. Wait for the game to report the result. Undo reverses the last confirmed edit on the same unchanged car. Re-read the car after a change outside Garage. Leaving the session or reloading the script discards stored selections and undo.

The script considers 62 part positions, including 22 removable accessory positions, and checks 59 additional positions for unexpected changes. It never requests a full preset, a kit swap or an ownership change. Edits to existing cars require normal driving view, a stopped car, a known inactive mission flag and a non-mission civilian vehicle. Scripted cameras, shops and police vehicles can prevent editing. Readback checks part IDs only. It cannot verify appearance, all dependencies or persistence after a save. If any monitored side effect is detected, inspect the car before saving. Undo is unavailable after a conflict. Profile rollback removes the script and does not restore changed vehicles.

The desktop writes a temporary `KamoviceGarageCommand.luau` command to the runner. `KamoviceGarage.luau` responds via the `garage` field in `scripts/.data/KamoviceGarage.json`. Keep both local files out of shared builds. No polling of vehicle parts occurs between commands.

#### Create a separate car

Keep [the spawn helper](scripts/lib/kamovice_spawn.luau) under `scripts/lib` beside the Garage installation. Kamovice reads the local Kerosene catalogs `vehicles.txt`, `vehicle_parts.txt` and `vehicle_model_parts.txt` for model-specific options. Use the same game build and catalogs as the running profile.

1. Stand on foot beside a clear road in story mode, outside missions, with normal game camera and controls.
2. Select a car and a variant. Use **Ověřit díly** to inspect the visible items without changing anything. Use **Paint → Načíst ze hry** to import in-game colours. **Zkusit barvu** is for local previews only. Add at most 16 parts, one per position. A part from a different kit of the same model can still fail to fit.
3. Choose **Vytvořit ve hře** once. Stay on foot while the model loads. Check the nearby road before repeating any request that times out. The mod does not put you in the car, transfer ownership or change the current target, donor or undo selection.
4. Check the result in game. VISE queues a new car without returning a handle. The helper looks for an empty, stationary car of the expected model at the previously vacant road point and heading. It skips uncertain matches and the last player vehicle. An unverified result can leave a stock car nearby. A partial result means at least one requested part could not be confirmed.

The preset native does not report success. A sent preset requires visual confirmation. Three known incomplete-body presets for Stockade and Tempesta are blocked. Undo applies only to individual edits of an existing parked car. It cannot remove a new car. No vehicle is deleted and no new car is guaranteed to persist after a reload.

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
