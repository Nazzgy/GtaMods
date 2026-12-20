# PhaseOnePad

Use this optional Windows x64 test plugin in a disposable VODKA session. The [C++20 plugin](native/plugin.cpp) registers a virtual gamepad with VODKA's existing SDL 3.4.20 instance. It sends no desktop keys. The game handles the button presses, so the active screen determines their effect. Stay at the controls and confirm the screen before each action.

## Set up the test profile

Follow [native setup](../../docs/native.md) and create an [isolated development profile](../../docs/profiles.md) with DevTools and Nightshift Lab. Close the game before adding a native plugin. From the repository root, run the following in PowerShell.

```powershell
python -I -B -X utf8 tools/check_phase_one_pad.py
if ($LASTEXITCODE -ne 0) { throw 'SDL check failed' }
$build = python -I -B -X utf8 tools/gtamods.py build PhaseOnePad --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Pad build failed' }
$pad = $build.projects.PhaseOnePad.run
python -I -B -X utf8 tools/gtamods.py deploy development $pad
```

Review the preview, repeat the deployment with `--apply`, then use a supervised `launch development` without `--close`. The [standalone test](native/pad_check.cpp) checks actual SDL axis values and button overlap in a separate process. It cannot verify a particular in-game binding.

## Send one sequence

Set `$live` to the exact isolated run path printed by the launcher. Use the same tool home in the terminal running these commands. The [command sender](../../tools/phase_one.py) checks the session type, location and plugin digest. Start with a neutral command and check for `[PhaseOnePad] SDL ready` in the session's VISE log.

```powershell
python -I -B tools/phase_one.py "$live"
python -I -B tools/phase_one.py "$live" up:180
```

| Input | Meaning |
| --- | --- |
| `a`, `b`, `x`, `y`, `menu`, `back`, `guide` | Face or menu button |
| `up`, `down`, `left`, `right` | D-pad |
| `lb`, `rb`, `ls`, `rs`, `lt`, `rt` | Bumpers, stick clicks and full triggers |
| `stick:300:0:-16000:0:0` | Left X, left Y, right X, right Y in SDL coordinates. Negative Y moves forward. |
| `wait:250` | Neutral state for 250 ms |

Each step specifies the full pad state for 30 to 6500 ms. Buttons default to 160 ms. Use a neutral gap between repeated presses. Up to 32 steps are accepted. To replace a running sequence with neutral input, send `wait:100`. A successful command only confirms the input file was written.

For example, `lt:850 lt+ls:600 lt:200 wait:170` holds LT through a left-stick click, then releases it. Use this only when the intended interaction is visible. Check the actual result before trying another input. A physical controller and a virtual one can occupy different slots.

## Nightshift checks

For a supervised run with the game loaded, copy the [read-only inventory probe](../NightshiftLab/tools/LabInventoryProbe.luau) into the disposable runner only. It samples the wallet, bank, carried bags, pocket, lab and in-game position. Keep the log private.

```powershell
Copy-Item -LiteralPath 'mods/NightshiftLab/tools/LabInventoryProbe.luau' -Destination "$live/runner/scripts/LabInventoryProbe.luau"
```

At the idle workbench or cooler, with no pending request, threat or crew shift, [lab_capacity.py](../../tools/lab_capacity.py) exercises one batch. It consumes one kit and attempts a whole-brick pickup. Add `--buy-one` only if you intend to buy a missing kit for $80 in this test copy.

```powershell
python -I -B tools/lab_capacity.py "$live"
```

The helper briefly stages a [movement script](../NightshiftLab/tools/BenchWalk.luau.in) to walk between stations. It stops on missing confirmation. If the brick remains, check for **Cocaine (Full)** and the actual inventory counts. A competing Examine prompt, a resident or a menu can also stop collection. Do not retry an uncertain payment. See [live verification](../../docs/live-verification.md) for normal save and reload checks.
