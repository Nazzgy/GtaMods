# DevTools

[GtaModsDevTools.luau](scripts/GtaModsDevTools.luau) is a read-only VISE probe for offline story mode on Windows x64. It targets GTA VI 1.0.2.1, VODKA 0.8.1 and VISE 0.9.0. It runs independently of Nightshift. It reads game state and logs samples without drawing an overlay, sending input or writing saves.

## Check the probe offline

The probe opts in to [gm_snapshot](../../shared/README.md), [gm_entities](../../shared/luau/gm_entities.luau) and [gm_vehicles](../../shared/luau/gm_vehicles.luau) through [shared.txt](shared.txt). Use the tested stage or package so the modules are present in `scripts/lib`.

After [dependency setup](../../docs/development.md#first-setup), run these commands from the checkout root.

```powershell
python -I -B tools\gtamods.py test DevTools
python -I -B tools\tests\test_telemetry.py -q
```

The [lifecycle tests](tests/lifecycle.test.luau) cover missing, stale and disappearing player handles. The [sample tests](tests/sample.test.luau) cover field values, read frequency and recovery from an invalid clock. The [Python tests](../../tools/tests/test_telemetry.py) feed synthetic logs to the reader. These checks require no game session.

The [entity tests](tests/entities.test.luau) exercise stale handles, invalid model hashes and disappearing vehicles. The [diagnostic tests](tests/diagnostics.test.luau) check the five-second schedule, script identity, profiler availability, rounded timings and the byte limit. The offline runner supplies simulated game data and measures its own script execution.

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

The probe skips player and world reads when the player check fails. It builds each sample from scratch and skips whole optional fields that would exceed 255 bytes including the marker. Treat missing values as unknown. Zero and `false` are valid readings for their respective types. The [reader](../../tools/local_telemetry.py) also recognizes a boolean `loading` flag, which this probe does not emit. When present, `loading`, `native` and `car` must be JSON booleans. The reader requires nonnegative integers for `ms` and `ticks`.

## Diagnostics schema 1

[dev_diagnostics](scripts/lib/dev_diagnostics.luau) emits a separate record after five accumulated seconds of tick time. Its counter starts at 1 per script instance. A stall produces at most one record. Sampling and diagnostics run independently, so their sequence numbers do not correspond. Both use a 255-byte limit including the marker. Here is a synthetic record.

```text
[GtaModsDiag] {"schema":1,"event":"diag","seq":1,"errors":0,"native":true,"ui":true,"perf":true,"model":"banshee","valid":true,"loaded":false,"ped":"0x000000000000007B","vehicle":"0x00000000000001C8","mps":10.25,"avg_us":4,"max_us":215}
```

| Always emitted | Meaning |
| --- | --- |
| `schema`, `event`, `seq` | Integer `1`, string `"diag"` and the diagnostic sequence number. |
| `errors` | Failed entity, vehicle or model reads for this record. An absent player or vehicle can yield zero. |
| `native`, `ui` | Whether VISE reports the native bridge and the overlay bridge available. |
| `perf` | Whether `vise.perf.stats()` supplied a script list. The DevTools row can still be absent. |
| `model` | The fixed test name `banshee` from the VISE 0.9.0 vehicle telemetry example. |

| Optional | Meaning |
| --- | --- |
| `valid`, `loaded` | Results of `IS_MODEL_VALID` and, for a valid model, `HAS_MODEL_LOADED` on `vise.mm3_64("banshee")`. These describe that asset only. |
| `ped`, `vehicle` | Player and current vehicle model hashes from `GET_ENTITY_MODEL`. Each is a lossless string with `0x` followed by 16 uppercase hex digits. Handles stay local to the tick. |
| `mps` | Current vehicle speed in metres per second, rounded to two decimals. |
| `avg_us`, `max_us` | Mean and peak tick execution times for the DevTools script, converted from the VISE profiler's `avg_ms` and `max_ms` to whole microseconds. The counters cover the profiler's current accumulation period. The probe never resets them. |

The probe checks handle validity and entity existence before reading a model or speed. An absent player skips vehicle and streaming reads. The streaming checks never request, spawn or release a model. Missing fields are unknown, including any optional field that would overflow the line. Zero and `false` are valid. Script timings cannot establish host FPS, scene readiness or game loading state.

## Interpret a run

For an [authorized isolated session](../../docs/live-verification.md), use the exact playtest directory printed by `launch` as `$run`.

```powershell
python -I -B tools\gtamods.py monitor "$run"
python -I -B tools\gtamods.py report "$run"
```

`monitor` reads current logs alongside the saved result. It returns zero only when the saved check passed and the current logs pass or show a normal end after a confirmed close with exit code zero. `report` summarizes the saved result without rereading the logs. Keep the run private, including coordinates, raw logs and any captures.

For a profile with DevTools, the reader checks the latest VISE and VODKA startups, host FPS and three consecutive player samples with increasing HUD counts. A gap in `seq`, a stalled counter or player loss breaks the streak. With Nightshift deployed, the reader also requires the companion plugin, entry script and a fresh player/save ready marker before counting samples. An unterminated sample or diagnostic waits for a line ending, even when its JSON parses. A malformed complete record fails the check. Individual read failures accumulate in `vise.read_errors` and can coexist with a startup pass.

The [launcher](../../tools/local_play.py) checks process survival and sample progress during the hold. A restart, broken readiness streak, clock discontinuity or polling gap over four seconds resets the hold and any requested [frame pair](../../docs/scene.md). A stalled stream can fail the run. With Nightshift the launcher also checks the latest phone, five contacts, wallet and map flags. The clean profile checks VODKA alone and uses a twelve-second gap limit.

In `result.json`, `evidence` records readiness. When the launcher observes process exit it rereads the logs and saves `final_logs`. A later error, changed startup count or unfinished telemetry record can fail the run even after a successful hold. Use the overall `status` for the decision. HUD callbacks cannot establish visible pixels, accepted input or a playable scene. See the [evidence register](../../docs/knowledge.md#evidence-register) for the limits of each check.
