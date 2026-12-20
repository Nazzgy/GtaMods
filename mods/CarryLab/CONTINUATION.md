# Continuing CarryLab

Start with [issue #3](https://github.com/Nazzgy/GtaMods/issues/3) and the [test instructions](README.md). The next question is whether a civilian who recovers during a drive leaves the trunk without help when the player parks and opens it. The driving and retrieval trials so far used separate sessions.

## What the tests established

The baseline is GTA VI 1.0.2.1 offline story mode, VODKA 0.8.1 and VISE 0.9.1 on Windows x64. The [evidence register](../../docs/knowledge.md#carrylab-closed-trunk-drive-and-recovery) identifies the tested builds and limitations.

| Existing scenario | Result to preserve |
| --- | --- |
| `carry` | One living ambient civilian survived a knockout and an explicit wake request. The game handled pickup, walking, turning and release after a second knockout. |
| `trunk`, `trunk-cycle` | A parked Stanier G2 supported **Open**, **Clear & Stow Body**, **Close**, reopening and **Remove Body**. The last action put the same NPC back on the player's shoulder. |
| `trunk-drive` | No spontaneous recovery occurred in 67.3 seconds of observation from first motion. |
| `drive-wake` | The KO flag cleared at 9.14 m/s and health rose from 10 to 75. All 112 samples over the next 57.7 seconds showed the NPC inside the moving car. No lid opening, detachment or fleeing was detected. |
| `front-seat`, `passenger` | At both right-side doors the player put the NPC down and entered alone. The transfer to a passenger seat remains open. |

The closed lid hides internal movement. The KO flag, health, attachment, lid angle and fleeing are independent observations. Keep the low-speed wake attempt separate from the confirmed moving wake.

## Next experiment: park and open the trunk

1. Keep the current driving tests as controls. Add a separate route that follows `drive-wake` through the first confirmed moving recovery. Reuse the stock interactions and the same NPC and vehicle handles throughout.
2. Keep sampling while the driver slows down, parks and leaves the vehicle. Record speed, health, KO, attachment, lid angle and NPC distance from the vehicle. Revalidate the handles and models before acting. Stop on identity loss.
3. Observe a stationary interval with the lid closed. Then open the lid using the stock prompt. Leave **Remove Body** untouched during the observation window. For an initial comparison, allow 15 seconds closed and 30 seconds open. Record the actual elapsed times.
4. Distinguish staying inside, an unaided exit, a fall or ejection, and an exit followed by running or fleeing. Check the renderer frames against the signals. Leave intent unresolved when evidence disagrees. A change of attachment alone cannot establish escape.
5. If the NPC stays inside, test manual retrieval separately. Verify that the same NPC is alive, can resume normal activity and leaves no duplicate, stale prompt or lingering attachment. Report the first failed transition. Keep the corresponding checklist item open until the complete sequence works in one run.

## Where to change the test

- [CarryLab.luau](scripts/CarryLab.luau) selects and validates the civilian. `prepareVehicle` stages the sedan. `driveSample`, `carSample` and `snap` produce the measurements. Extend the trial end time for the new observation windows.
- [local_carry.py](../../tools/local_carry.py) defines controller replay and interprets telemetry. Replay times start at process launch. Luau timestamps start at the activation pulse. Align them using the log before adjusting input timing.
- [foundation_cli.py](../../tools/foundation_cli.py) and [local_play.py](../../tools/local_play.py) register routes, guard the isolated profile, schedule captures and save the result. Extend the capture window, hold and timeout together.
- Add negative cases to [test_scenarios.py](../../tools/tests/test_scenarios.py) for a failed wake, early opening, replacement NPC, unintended detachment, manual retrieval and incomplete sampling. Keep [Luau tests](tests/CarryLab.test.luau) aligned with the entry script.

## Checks and handoff

Read [AGENTS.md](../../AGENTS.md) and check the checkout before editing. From the repository root, run these offline checks first. Stop at the first failure.

```powershell
python -I -B tools/check_tree.py
if ($LASTEXITCODE) { throw 'Tree check failed' }
python -I -B -m unittest discover -s tools/tests -p test_scenarios.py -q
if ($LASTEXITCODE) { throw 'Scenario checks failed' }
python -I -B tools/gtamods.py test CarryLab
if ($LASTEXITCODE) { throw 'CarryLab checks failed' }
python -I -B -m unittest discover -s tools/tests -q
if ($LASTEXITCODE) { throw 'Tool checks failed' }
```

For authorized gameplay tests follow [Repeat the test](README.md#repeat-the-test) and [Closed-trunk driving trials](README.md#closed-trunk-driving-trials). Use the disposable `authoring` copy with DevTools. Preview deployment of the exact tested build. Run one GPU session at a time and keep physical controls idle. The replay assumes a particular curb and camera. **Clear & Stow Body** can discard contents, so use the disposable test sedan.

Inspect the printed run directory, check exit code 0 and `original_files_unchanged`, and compare telemetry with the frames. Keep logs, coordinates, captures, saves and machine paths private. Record sanitized findings and limitations in the evidence register. Recheck [issue #3](https://github.com/Nazzgy/GtaMods/issues/3) before any authorized tracker update.
