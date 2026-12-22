# Nightshift Lab 0.4.5

Nightshift Lab is the first step toward building a criminal empire in GTA VI story mode. Make your first batch by hand and decide whether to take a whole brick to a Fence or split it into baggies for your own use. Spend your earnings on better equipment, more storage and a crew.

**Version 0.4.5 has one lab**, inside the Abandoned Garage near VCIA. The building can be occupied. Its side door may be locked and an occupant may react to your presence. See [supply runs](#supply-runs) for the two pickup locations.

**Requirements.** This version targets GTA VI **1.0.2.1** on Windows x64, VODKA 0.8.1 and [VISE 0.9.5](https://github.com/letilav0/VISE/releases/tag/v0.9.5). It requires both `vise-luau.asi` and the included `NightshiftPocket.asi` (0.4.1). Keep a separate story save before trying this build. Use it offline only.

## Where the mod is headed

The [current roadmap](https://github.com/Nazzgy/GtaMods/issues/2) focuses on growing the drug operation.

- **Story unlock.** The plan is to open Nightshift after the protagonists move to Vice City in the story. Early access stays available for testing.
- **Supply runs.** Retire the cooler purchase once a new player can complete a first batch from a van and recover from a failed run in story mode. See the [item and cargo asset guide](SUPPLY_ASSETS.md) for candidate models, sizes and the first proposed loadout.
- **Lab ownership.** Buy labs across multiple tiers in different types of buildings. Compare the price, storage capacity and room for equipment before buying.
- **Staffed workstations.** Install equipment and put hired workers at the benches while keeping the option to make batches yourself.

Longer term, the plan is to let you **take on hitman contracts**, **own a nightclub** and **fight rival gangs for territory**.

## Supply runs

1. Finish or cancel any pending order. Call **Mia outside** the garage. She marks a stash house and tells you what the van carries. The first run goes to La Perle. Subsequent calls alternate between loads that fit.
2. Approach the marker and look for the marked **Burrito** on a nearby road. Get into the driver's seat at the pickup. Selecting **Nightshift** during a run restores the current destination and shows kit storage.
3. Drive back to VCIA. Near the **Mala Fruit Farm** sign, look for the small white garage across the yard. The GPS can send you past the turn. Follow the marker off the road and stop **outside the garage shutter** for one second. The receipt shows elapsed time, kits delivered and remaining space. Walk in through the side door and take a kit from the cooler.

| Pickup | In-game cargo | Kit slots needed |
| --- | --- | --- |
| San4San stash house, La Perle | Flux cases | 2 |
| Kolt stash house, Port Gellhorn | Nyx drums | 4 |

The garage holds **4 kits**. Dani's upgrades raise that to **8** and **16**, independently of the baggie count. The load stays in the van if it no longer fits. Free space or expand storage, then return to the driver's seat. Cargo is tracked by the job and becomes regular kits at handoff.

You have 15 minutes of active play to reach the van and another 15 minutes to drive it back. Getting out and back in does not restart the timer. Call Mia again to cancel. A wrecked or abandoned van or a failed pickup ends the job. Call again outside to retry. Switching characters or reloading a save or script cancels the current run. Save normally after delivery to retain the kits. The $80 cooler purchase remains available even if a run fails.

## Your first batch

Open the in-game phone and select **Nightshift** to set a waypoint. Drive to the **Abandoned Garage near VCIA**, park outside and walk in through the side door. The garage shutter uses the game's own control inside. The mod never teleports you.

Close the phone and follow the interaction prompts on foot. Use the button shown by the game or its keyboard equivalent in your bindings.

1. Take a kit from the **supply cooler**. If the cooler is empty, the prompt offers one for $80.
2. Walk to the **workbench** with the kit in your right hand. The short pickup gesture stops as soon as you move. Place the kit, stay close and press the interaction button when **NOW!** appears. Timing affects how many baggies you get if you split the brick.
3. The finished brick appears on the **same workbench** beside the scale and test tubes. Choose how to collect it.

| At the workbench | Result |
| --- | --- |
| **Interact** at the game's **Cocaine** prompt | Let the game pick up the whole brick and put it in a Stash Bag. |
| **E** or **D-pad right** | Split the brick into **Coke Baggies**. Fill your pocket up to five and store the rest in the lab. |
| **Shift + E** or **A + D-pad right** | Split the brick and store the entire batch in the lab. |

Stand on the right side of the workbench, next to the finished package. If the game shows **Cocaine (Full)**, free space in your Stash Bags or split the brick. If there is too little space for the selected split, the brick stays on the bench.

## Lab storage

Select **Nightshift** on the phone to see pocket and lab counts. The lab starts with space for **8 baggies**. Dani's two storage upgrades increase that to **16** and **24**. The pocket limit stays at five.

Use **Take baggies** at the idle workbench to refill your pocket. Each press moves up to four baggies, limited by free space. If you have an active phone request, finish or cancel it first. You can store new output here, but the lab cannot take back items you already carry.

Older saves start with an empty lab stockpile and keep their existing progress. Keep a backup before updating. Once you save with the new storage format, use 0.4.3 or later for that slot.

## Selling a whole brick

Take your Stash Bag to a story-mode **Fence** who accepts **Narcotics**. Once Tyrone is available, find him on the map under **Robberies → Drop-offs – Goods**. Go upstairs and enter his apartment. Interact with Tyrone inside and review **Sell Stash**. The game sets the offer and handles the sale. In the verified sale the payment went to the bank, while pocket cash stayed unchanged. Pocket baggies are consumables for the item wheel.

If you reload and the bag is missing, check **Storage** in your personal vehicle's trunk. Take the Stash Bag out before approaching the buyer. An empty-handed character may see **No goods to sell** while the bag is in the car.

## Phone contacts

Station requests require confirmation in person. Select the same contact again to cancel. A request expires after 15 active minutes or when you switch characters. Cancel a pending request to bring back the usual station prompt.

| Contact | Request | Confirm at |
| --- | --- | --- |
| Mia outside | Start a supply run | Stop the marked van at the shutter |
| Mia inside, with no active run | Buy a kit for $80 | Supply cooler |
| Nico | Upgrade the workbench | Workbench |
| Dani | Expand kit and baggie storage and unlock a crew slot | Workbench |
| Nightshift Crew | Hire a worker | Workbench |
| Shift Manager | Start or stop a shift at $45 per completed batch | Workbench |

The crew produces **baggies** and sends any excess to the lab. Make a manual batch to collect a whole brick. One worker takes 60 seconds per batch, two take 30 seconds. Crew members are simulated. Manual work takes priority. Shifts stop if you leave, enter a vehicle, switch characters or lack supplies or space for a complete batch.

## Cash and saves

Cooler purchases, upgrades, hiring and wages use the active character's [pocket cash](https://github.com/letilav0/VISE/blob/v0.9.0/docs/luau-cookbook.md#money). Supply runs have no cash charge. Nightshift leaves bank funds alone.

The mod checks the inventory and wallet before reporting a completed transfer. The built-in money display can lag behind the inventory. The receipt shows the verified wallet balance. If the pocket changes before confirmation, review the new offer. **If a transfer is unconfirmed, do not repeat it.** Load the previous story save. Save the game after successful changes to retain your progress.

## Build and stage

After [toolkit setup](../../docs/development.md#first-setup), run `python -I -B tools/gtamods.py test NightshiftLab` from the repository root for the native build, CTest, staging and Luau checks.

For a manual build use CMake 3.21 or newer, Visual Studio with the x64 C++ tools and Windows SDK, and Python 3.10 or newer. The commands below use the verified SDK, Runner Bundle and ZIP from [toolkit setup](../../docs/development.md#first-setup).

Run the following in PowerShell from the `mods/NightshiftLab` folder. Use a short external tool home for MSBuild FileTracker. The [toolkit's automatic short path](../../docs/native.md#windows-paths) applies only to CLI builds.

```powershell
python -I -B -X utf8 ../../tools/gtamods.py verify
if ($LASTEXITCODE -ne 0) { throw 'Verify the VISE toolchain first' }
$paths = python -I -B -X utf8 ../../tools/gtamods.py paths --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Cannot locate the tool home' }
$zip = $paths.runner_zip
$sdk = $paths.sdk
$kit = $paths.bundle
$work = Join-Path $paths.home ([IO.Path]::GetRandomFileName())
$build = Join-Path $work 'build'
$stage = Join-Path $work 'stage'

cmake -S native -B $build -A x64 -DBUILD_TESTING=ON "-DVISE_SDK=$sdk" "-DVISE_INCLUDE=$sdk\include"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed' }
cmake --build $build --config Release
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
ctest --test-dir $build -C Release --output-on-failure --no-tests=error
if ($LASTEXITCODE -ne 0) { throw 'CTest failed' }
python -I -B -X utf8 tools\stage.py $zip $stage --pocket "$build\Release\NightshiftPocket.asi"
if ($LASTEXITCODE -ne 0) { throw 'Staging failed' }
```

Choose a **new staging directory** each time. The tool checks the runner archive digest and creates a minimal install tree. It includes the [Kerosene](https://github.com/ACDevkit/Kerosene) attribution from [KEROSENE-LICENSE.txt](native/KEROSENE-LICENSE.txt), the VISE and Luau licenses, and the two required plugins.

For a first migration only, append `--legacy <path-to-v0.1-save.txt>` to the staging command. The importer validates the inventory and excludes old mod dollars and active shifts. A seed is local initialization data, not a way to grant pocket items. Keep any imported `scripts/lib/ns_seed.luau` private and preserve it on later updates. Do not commit or distribute a personalized staging directory.

## Installation

1. Close the game. Disable the old `mods/NightshiftLab.dll` panel if installed.
2. For a clean installation, copy the **contents** of the staging directory beside `vodka.exe`. For an existing installation, use a matching VISE 0.9.5 loader, core, profiles and Luau plugin. Preserve your configuration, unrelated plugins and private seed. Merge only the required Nightshift files below.
3. Check that `plugins/vise-luau.asi` and `plugins/NightshiftPocket.asi` are enabled under VISE. Keep the attribution in `licenses/KEROSENE-LICENSE.txt`. The plugin belongs in `plugins`, outside the launcher's native `mods` folder.
4. Keep `scripts/NightshiftLab.luau` as the only Nightshift entry point. Copy its helpers to `scripts/lib`, including `vise_helpers`, `world_nav` and `prompt_helpers`. In VODKA, use **Mods → Scripts → NightshiftLab.luau** to switch gameplay on or off between sessions. There is no F4 panel.

## Verification

For isolated development sessions, [LabDebug](../LabDebug/README.md) provides four test positions and [PhaseOnePad](../PhaseOnePad/README.md) provides controller input. The standard Nightshift package excludes both.

For a manual build, run the offline checks from the same PowerShell session. Use a fresh support directory with only the test harness so a missing runtime library fails the test.

```powershell
$support = New-Item -ItemType Directory -Path "$stage-harness" -ErrorAction Stop
Copy-Item -LiteralPath "$kit\scripts\lib\vise_test.luau" -Destination $support.FullName -ErrorAction Stop
$natives = Join-Path $kit 'profiles\natives.1.0.2.1.json'
python -I -B -X utf8 "$kit\tools\validate-luau-scripts.py" --natives $natives --patches "$kit\tools\ragetools-pr-patches.json" --strict --check "$stage\scripts"
if ($LASTEXITCODE -ne 0) { throw 'Luau validation failed' }
& "$sdk\bin\vise-mod-test.exe" "$stage\scripts" --tests "$PWD\tests" --lib $support.FullName --natives $natives --plugin "$kit\plugins\vise-luau.asi" --seconds 6
if ($LASTEXITCODE -ne 0) { throw 'Luau tests failed' }
```

Check `vise.log` for script and plugin startup errors. After a hot reload, VISE can temporarily retain old contact rows. If fewer than five Nightshift contacts appear, close and reopen the phone. A clean game launch resets these registrations.

In a separate story save, check the waypoint, side entrance, station alignment and timing cue. Test each workbench action on a separate batch. Check the Stash Bag after taking a brick and the pocket count after splitting one. Verify the Fence offer, item removal, bank balance and pocket cash in the game, then save and reload. Offline tests alone cannot establish a Fence payout.

The [VISE garage catalog](https://github.com/letilav0/VISE/blob/v0.9.0/plugins/vise-menu/src/world_poi_catalog.hpp) and [RAGE Tools data](https://github.com/ragetools/vi-data) informed the site and object selection. Geometry, items and animation clips come from your installed game. The companion plugin is build-specific. Leave it disabled on other builds.
