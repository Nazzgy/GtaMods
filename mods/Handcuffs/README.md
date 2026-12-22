# Handcuffs 1.1.3

Detain pedestrians, escort them and transport them in offline story mode. The default installation targets Windows x64, game build 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. It uses stock VISE libraries. Motion Studio, Blender and radio mods are unnecessary.

## Where the files go

Use an isolated offline VISE profile. Close the game before replacing scripts and back up your saves. Reloading the main script releases active detainees. Start at the **profile folder containing vodka.exe**. The resulting layout is:

```text
vodka.exe
scripts/
  Handcuffs.luau
  HandcuffsWindows.luau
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
3. Start offline story mode. Aim at an eligible pedestrian within three metres. Look for **STOP** and **CUFF** above the minimap. If missing, check the profile's `vise.log` for `HUD03 Align01 ready`, `HUD=true` and script errors.
4. To uninstall, close the game and remove only the entry scripts you installed. Keep shared libraries. For CLI-managed profiles use the [deployment and rollback workflow](../../docs/profiles.md).

| Optional script | Purpose |
| --- | --- |
| [HandcuffsWindows.luau](scripts/HandcuffsWindows.luau) | Driver window controls. Can be installed independently with vise_helpers. |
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
| Tap left Alt | Toggle the driver's window while driving a car. |
| Hold left Alt for 0.5 seconds | Toggle all side windows once. Releasing the key does not trigger a tap. |

During a traffic stop the mod interrupts a driver's attempt to re-enter the original vehicle while still outside. If the approach fails and the driver is still eligible, move within 3 m and press 1 again before the stop expires. The mod leaves a seated driver alone until a new stop.

If the standing arrest approach stalls after a retry, a visible target within 1.85 m and with clear line of sight can be cuffed without the paired animation. At a car, the native entry task can take over the last stretch on the selected side. The passenger must still reach the open trunk before climbing in. Cargo movement leaves aiming and interaction available. Cancelling a walk restores the previous follow or wait order.

If the direct walk to the trunk stalls, the passenger can try one side approach behind the bumper. A stationary passenger centred behind the opening can start turning up to 44 cm short of the walking target. The animation uses the actual starting position. A timeout alone never starts loading.

The window script remembers its own commands. Operating glass through the game's menu can put the next toggle out of sync. The HUD shows boarding and trunk loading hints during an escort. Mint text explains the next step.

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
