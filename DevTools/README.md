# DevTools

[GtaModsDevTools.luau](scripts/GtaModsDevTools.luau) is a read-only VISE probe for offline story mode on Windows x64. It targets GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.0. It runs independently of Nightshift. It reads game state and logs samples without drawing an overlay, sending input or writing saves.

## Check the probe offline

The probe opts in to [gm_snapshot](../shared/README.md) through [shared.txt](shared.txt). Use the tested stage or package so the module is present in `scripts/lib`.

After [dependency setup](../docs/development.md#first-setup), run these commands from the checkout root.

```powershell
python -I -B tools\gtamods.py test DevTools
python -I -B tools\tests\test_telemetry.py -q
```

The [lifecycle tests](tests/lifecycle.test.luau) cover missing, stale and disappearing player handles. The [sample tests](tests/sample.test.luau) cover field values, read frequency and recovery from an invalid clock. The [Python tests](../tools/tests/test_telemetry.py) feed synthetic logs to the reader. These checks require no game session.

## Telemetry schema 1

On each tick the probe accumulates `dt`. When it reaches one second, the probe resets the accumulator and emits one sample through `vise.log`. A stall never creates a burst of catch-up samples. Each message starts with `[GtaModsDev] ` followed by one JSON object. Here is a synthetic heartbeat with no player.

```text
[GtaModsDev] {"schema":1,"event":"sample","seq":1,"player":false,"hud_draws":0,"errors":0}
```

| Always emitted | Meaning |
| --- | --- |
| `schema`, `event` | Integer `1` and string `"sample"`. |
| `seq` | Integer starting at 1 for each script instance. Increments once per sample. |
| `player` | Boolean. True when the current player handle is valid and the entity exists. The probe does not test save readiness or control. |
| `hud_draws` | Cumulative count of `vise.ui.on_hud` callbacks for this instance. Stays at zero if the hook is unavailable or never fires. |
| `errors` | Number of failed read checks in this sample. A missing player can be normal and yield zero. The reader defaults an absent counter to zero. |

| Optional | Meaning |
| --- | --- |
| `ms`, `ticks` | Whole milliseconds of VISE uptime and tick count from `vise.stats()`. |
| `native` | The probe emits `false` when native calls are unavailable. |
| `pos`, `heading` | World coordinates `[x,y,z]` to two decimals and raw heading to three decimals. The script assumes radians. |
| `car`, `hp`, `int` | In any vehicle (boolean), entity health and interior ID (integers). |
| `clock` | Game time as `[hour,minute]` in the ranges 0–23 and 0–59. |
| `wx` | Previous weather hash, read as an unsigned 32-bit integer from the first output of `GET_CURR_WEATHER_STATE`. It cannot identify the blended sky. |

The probe skips player and world reads when the player check fails. It builds each sample from scratch and skips whole optional fields that would exceed 255 bytes including the marker. Treat missing values as unknown. Zero and `false` are valid readings. The [reader](../tools/local_telemetry.py) also recognizes a boolean `loading` flag, which this probe does not emit.

## Interpret a run

For an [authorized isolated session](../docs/live-verification.md), use the exact playtest directory printed by `launch` as `$run`.

```powershell
python -I -B tools\gtamods.py monitor "$run"
python -I -B tools\gtamods.py report "$run"
```

`monitor` reads current logs alongside the saved result. `report` summarizes the saved result. Keep the run private, including coordinates, raw logs and any captures.

For a profile with DevTools, the reader checks the latest VISE and VODKA startups, host FPS and three consecutive player samples with increasing HUD counts. A gap in `seq`, a stalled counter or player loss breaks the streak. With Nightshift deployed, the reader also requires the companion plugin, entry script and a fresh player/save ready marker before counting samples. A malformed complete record fails the check. Individual read failures accumulate in `vise.read_errors` and can coexist with a pass.

The [launcher](../tools/local_play.py) separately checks process survival and sample progress during the hold interval. With Nightshift it also checks the latest phone, five contacts, wallet and map flags. The clean profile checks VODKA alone. HUD callbacks cannot establish visible pixels, accepted input or a playable scene. See the [evidence register](../docs/knowledge.md#evidence-register) for the limits of each check.
