# Handcuffs 1.1.3

Detain pedestrians, escort them and transport them in offline story mode. The default installation targets Windows x64, game build 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. It uses stock VISE libraries. Motion Studio, Blender and radio mods are unnecessary.

## Where the files go

Use an isolated offline VISE profile. Close the game before replacing scripts and back up your saves. Reloading the main script releases active detainees. Start at the **profile folder containing vodka.exe**. The resulting layout is:

```text
vodka.exe
scripts/
  Handcuffs.luau
  HandcuffsWindows.luau
  HandcuffsSirens.luau
  HandcuffsCabin.luau
  HandcuffsLoadout.luau
  HandcuffsSpawn.luau
  lib/
    vise_helpers.luau
    body_prop.luau
    ui_kit_draw.luau
    ui_kit_font.luau
```

For manual installation in a separate unmanaged offline profile with VISE 0.9.5 already installed:

1. Check that the four matching VISE libraries above are present in `scripts/lib/`. They come from VISE or the verified stage. Keep the existing launcher settings.
2. Copy [Handcuffs.luau](scripts/Handcuffs.luau) into `scripts/`. Add the optional files below as desired. Keep filenames unchanged and only one copy of each entry script. When upgrading, replace the previous file even if its capitalization differs.
3. Start offline story mode. Aim at an eligible pedestrian within three metres. Look for **STOP** and **CUFF** above the minimap. If missing, check the profile's `vise.log` for `HUD05 Align01 ready`, `HUD=true` and script errors.
4. To uninstall, close the game and remove only the entry scripts you installed. Keep shared libraries. For CLI-managed profiles use the [deployment and rollback workflow](../../docs/profiles.md).

| Optional script | Purpose |
| --- | --- |
| [HandcuffsCabin.luau](scripts/HandcuffsCabin.luau) | Press F7 in a car to toggle the cockpit. Look around with I/J/K/L or the look stick. Leaving the car releases the camera. On foot VODKA retains its original F7 shortcut. |
| [HandcuffsSirens.luau](scripts/HandcuffsSirens.luau) | Police Siren integration and HUD. Requires vise_helpers and the Kerosene binding below for installation. |
| [HandcuffsWindows.luau](scripts/HandcuffsWindows.luau) | Driver window controls. Use vise_helpers plus ui_kit_draw and ui_kit_font for the HUD. |
| [HandcuffsLoadout.luau](scripts/HandcuffsLoadout.luau) | Restores equipment separately for the protagonists and adds a starter kit including an ES9, a stun gun and explosives. Changes inventory. |
| [HandcuffsSpawn.luau](scripts/HandcuffsSpawn.luau) | With HandcuffsLoadout, selects the ES9 for Lucia on eligible story loads. Preserves the game's spawn position. |

For the original movement variant and the two optional animation dictionaries see the [source build and compatibility warning](original/README.md). Install only one movement variant. The default version uses entity-relative navigation to avoid a flagged packed argument and omits the constant-false arrest query.

## Controls

| Input | Action |
| --- | --- |
| Aim + T | Order a stop. For a driver, wait for the vehicle to stop and the driver to step out. |
| 1 | Cuff a nearby target or release a detainee. A stopped pedestrian can be cuffed up close without aiming again. Aim at an unloaded body within 4 m and press 1 to return it to game control. |
| 2 | Cancel a passenger's walk to the door or trunk while **CANCEL WALK** is visible. No aiming required. Otherwise toggle follow and wait. Followers aim to keep at least 2.5 m of space when navigation allows. |
| F | Use the indicated door during an escort. After boarding, the passenger's own door remains available. The driver's door keeps normal entry. |
| 3 | Open a passenger door with F first, then aim at the follower and press 3 to board. |
| 4 | Park, get out, open the passenger's door with F, aim at the car or passenger and press 4. The reminder stays visible while seated. |
| 5 | Open the trunk, stand to one side, aim at the follower and press 5 to load. Park, open the trunk, aim at the vehicle and press 5 to unload a passenger or body. |
| Tap left Ctrl | Toggle the driver's window while driving a car. |
| Hold left Ctrl for 0.5 seconds | Toggle all side windows once. Releasing the key does not trigger a tap. |

During a traffic stop the mod interrupts a driver's attempt to re-enter the original vehicle while still outside. If the approach fails and the driver is still eligible, move within 3 m and press 1 again before the stop expires. The mod leaves a seated driver alone until a new stop.

If the standing arrest approach stalls after a retry, a visible target within 1.85 m and with clear line of sight can be cuffed without the paired animation. At a car, the native entry task can take over the last stretch on the selected side. The passenger must still reach the open trunk before climbing in. Cargo movement leaves aiming and interaction available. Cancelling a walk restores the previous follow or wait order.

If the direct walk to the trunk stalls, the passenger can try one side approach behind the bumper. A stationary passenger centred behind the opening can start turning up to 44 cm short of the walking target. The animation uses the actual starting position. A timeout alone never starts loading.

When restraint completes or a detainee begins climbing into the trunk, they can respond immediately. A busy speaker can retry for up to five seconds outside missions. The 28–55 second delay applies to idle dialogue only.

### Undercover Gauntlet

In the driver seat of your civilian Gauntlet Hellfire, press Ctrl+8 on the top row once and stay in the seat for two seconds. This action is independent of the Kerosene binding below. It targets the current vehicle only. The game must confirm the main cabin, both interior parts, the radio, siren sound, lighting, Sirens 4, interior sirens, front frame and frame lights before the HUD reports 10/10. The kit skips police cars and leaves conflicting equipment in any of the ten positions untouched. It also checks the exhaust, both bumpers, engine and tune, manifold, performance exhaust, transmission and spoiler before and between steps. A change outside the package stops the remaining steps. It cannot reconstruct an unknown previous appearance.

The script never applies a preset or requests a roof bar, plate, paint, glass, ownership or armour change. It checks selected trim slots between steps. A failed fit can leave some equipment installed. Vehicle ownership and persistence remain up to the game or garage. Reapply after a respawn if needed. The game determines which lights render and whether vehicles stop. On the equipped Hellfire, T toggles lights without sound. N uses the original game horn for both taps and holds. B requests one police siren blip per press. Shift cycles four requested siren states during audible operation. The actual tones depend on the game. Any of these keys reconnects to a fully equipped Hellfire after a reload. Left Ctrl suppresses the vehicle horn action while driving to avoid the stick-click binding. The stop command on foot is unchanged. With the siren active it tries the police tag on that entity and checks the game's law-enforcement result for the vehicle. These tags may use separate sets. An unrecognised tag is removed immediately and the script tries the siren event instead. The HUD shows the game's vehicle classification. The script leaves pre-existing tags alone and clears its own change on siren off, exit or unload. The effect on traffic needs gameplay verification. Only a B press searches for a car ahead.


B also signals the closest car up to 32 m ahead in the same lane and direction. The driver stays inside. If a right shoulder is available the driver is asked to pull over, otherwise the mod requests a stop in the lane. Mission vehicles and player drivers are excluded. Follow the car and stop within 26 m behind it with T lights or the audible siren on to keep it stopped. Switching the lights off, passing, leaving or changing vehicles releases it. Without lights the stop lasts about three seconds. Only the selected car is tracked during the stop.

The driver of a civilian Hellfire with the verified ten-part kit gets a 5× deformation resistance request. The script compensates 80% of newly observed body and engine health losses while driving. It samples those values about six times per second. It does not repair prior damage, restore destroyed parts or revive destroyed vehicles. The visual effect and NPC pathfinding depend on the game.

### Optional police siren

With the game closed, back up Kerosene/settings.ini and add this line with an unused keybind number. It uses Kerosene 0.14.2 on game build 1.0.2.1.

```ini
keybind.1=Ctrl+9|none|0|1|vehicle_mods|Police Siren|Vehicle Modifications
```

As the driver, press Ctrl+9 (top row) once to request the Police Siren action for the current vehicle. Kerosene installs the parts. The action alone adds no visible roof bar and does not guarantee police classification. The binding is shared, so use it only in the intended vehicle. Handcuffs rechecks the same driver and car after three seconds. Once all four base items are confirmed it requests lights in empty interior and exterior siren slots only. It checks the destination of every candidate with the game, skips the roof and verifies the result. Physical placement and visibility depend on the model. N (horn in this layout) uses the game's controls. Handcuffs reports the resulting siren state and leaves Shift and traffic behavior alone. A slow fit can finish after the check. The Kerosene notification gives the final installation result.

Use N for the horn in the launcher bindings if left Ctrl also honks. Check for duplicate bindings. The window script hides its hints in non-driving views and ignores frozen shop previews. It supports the optional cabin camera. The window script remembers its own commands. Operating glass through the game's menu can put the next toggle out of sync. The HUD shows boarding and trunk loading hints during an escort. Mint text explains the next step.

## Custody and death

The mod requests temporary script ownership of each eligible restrained pedestrian. Damage still applies. Death in the trunk keeps the same body attached until unloading. The closed lid hides the body, and opening it restores visibility. On foot and in normal seats the game controls the body's physics. Release with 1 or unload the script to end retention. Persistence does not extend across sessions. The mod cannot recover a pedestrian the engine has already removed.

In `vise.log`, `Death in trunk` records a death check. `Ped handle missing` records a failed lookup lasting at least one second. `Ped retention not confirmed` means the script could not verify ownership.

## Build and verify from the repository

Complete [first setup](../../docs/development.md#first-setup). From the repository root run:

```powershell
python -I -B tools/gtamods.py build Handcuffs --json
if ($LASTEXITCODE) { throw 'Handcuffs build failed' }
$run = Read-Host 'Paste the Handcuffs run directory printed above'
python -I -B tools/gtamods.py package $run
if ($LASTEXITCODE) { throw 'Package verification failed' }
python -I -B tools/gtamods.py deploy authoring $run
```

The last command previews the full installation including the inventory scripts. Review it before using `--apply` as described in the [profile guide](../../docs/profiles.md). Avoid mixing manual and managed installs.

Run `python -I -B tools/gtamods.py test Handcuffs` for offline startup, arrest recovery, passenger approach, cancellation, door input and window checks. In a separate offline session check standing arrest alignment from several directions, escort spacing, passenger door selection, the persistent exit hint, trunk access and equipment across story loads. Host tests cannot establish visual quality or save restoration.
