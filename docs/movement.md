# Isolated walk check

Use this check only for an authorized offline story-mode session with [a disposable profile](profiles.md) and [DevTools](../mods/DevTools/README.md) deployed. First confirm that this save and title sequence reliably reach a stationary player on foot, on a clear path, well before 100 seconds. Keep the controller and keyboard idle. Leave other game sessions closed.

```powershell
python -I -B tools\gtamods.py launch development --scenario walk --title-a --hud-dx12 --frames --close --timeout 200 --hold 20
```

The CLI requires a mod profile, `--title-a`, `--close` and a timeout of at least 120 seconds. It checks the deployed DevTools files against the profile's ownership records. The [fixed script](../tools/local_movement.py) uses VODKA's own `LARP_INPUT_SCRIPT` pad source. It requests one 150 ms A press at frame 720. At process age 105.0 s, the left stick ramps forward through 0.22, 0.45 and 0.65 over 200 ms. It ramps down at 106.3 s and hands control back to the host at 106.5 s. The walk uses no buttons, camera movement, desktop events or direct game-state writes.

## Starting in an idle pose

When a saved character starts leaning against a car, the first stick movement can end the pose before the player starts walking. Confirm that there is room to move to the right and forward. For that case only, add `--release-idle` to the walk command. The runner requests a rightward left-stick movement at 96.6 seconds (X 0.65, Y 0) and neutral at 96.8 seconds. These two steps precede the stationary baseline. All timing, distance, HUD and confirmation checks stay in force. A standard walk has no preparatory movement.

Use the same option in both runs of a comparison. The input hash changes, and `session.json` and `report.json` record `release_idle`. Put a failure of the original walk and a later prepared walk in separate results.

## Optional interaction

Build and deploy [Interaction](../examples/Interaction/README.md) to the same isolated profile. Both `--ack-marker` options require verified ownership of its files. The evaluator accepts exactly one timed action followed by exactly one `Marker acknowledged` message in the same VISE startup. Events before bootstrap cannot satisfy the check. Without either option, the launcher evaluates movement only.

- `--ack-marker axis` keeps the same controller sequence. The example requires a neutral sample followed by a sustained vertical hold in range. The evaluator requires `held_ms` of 300 to 1,700 ms on the acknowledgment. Subtracting this duration from the calibrated action time must put the start at or after 104.5 s, and the action must finish by 107.5 s. Earlier movement and the `Axis significant` diagnostic do not contribute to the duration. Older logs without `held_ms` cannot pass this check.
- `--ack-marker r3` requests a separate 350 ms right-stick click at 101 s. The acknowledgment must fall between 100.0 and 102.5 s. It failed to register on the tested Standard layout. Keep that failure separate from the axis scenario.

The latest VODKA startup must confirm exactly one pad 0 plan with the expected step count. A release build does not provide per-step execution logs. The launcher estimates the offset between process time and VISE uptime from recent live samples before the baseline. It polls every 80 ms from 90 to 100 seconds to avoid aligning one-second polling with one-second telemetry. A time match is evidence of correlation. The script does not identify which device produced a reading.

VODKA schedules the frame and time triggers independently. Slow loading can put either input on the wrong screen. The script cannot wait for telemetry or detect obstacles. The host can still supply input. Run this only when the startup sequence and surroundings are known. Check the final capture separately.

## What counts as a match

The [evaluator](../tools/local_movement.py) adds the estimated process age at VISE bootstrap (`clock_offset_ms`) to each DevTools uptime. The following thresholds are heuristics for this short test. All distances use game world units.

| Process age | Required observation |
| --- | --- |
| 100.0 s to just before 105.0 s | At least three samples spanning 1.8 s or more, each within 0.15 units of the first position. |
| 105.0 s to just before 108.0 s | At least one sample before the 106.5 s release. The horizontal distance from the last baseline position must reach 0.25 units by 107.5 s. |
| From 108.0 s | Horizontal displacement of 0.5 to 5 units between the last baseline and first settled sample. At least three samples spanning 1.8 s or more, each within 0.20 units of the first settled position. |

The check requires one VISE session, consecutive sample numbers and increasing uptime. From 100 s onward it also requires a valid player, an explicit vehicle flag of `false`, a position, no reported loading or read failure, and advancing tick and HUD counters. Gaps over 1.75 s, position jumps over 3 units between samples, reloads and loss of player or save readiness invalidate the check. The launcher checks session readiness and live progress separately.

The summary gives sample counts, first and last process times in milliseconds and maximum 3D distance from each interval's first sample. `response` is the maximum horizontal change from baseline through 107.5 s. `displacement` compares the last baseline sample with the first settled one. Keep the raw logs, saves and images private.

A pass records movement near the scheduled input and a subsequent stop. It cannot establish the cause, direction, gait, visible UI or control after a Nightshift interaction. A failed check can also reflect clock uncertainty, an obstacle or a slow startup. Use the [gameplay checklist](live-verification.md) for interaction-specific claims.

Run the [synthetic tests](../tools/tests/test_movement.py) without starting the game.

```powershell
python -I -B tools\tests\test_movement.py -q
```
