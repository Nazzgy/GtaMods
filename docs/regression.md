# Compare two playtests offline

Use the exact paths printed by two [isolated launches](profiles.md#run-and-inspect). Choose a known working run as `$baseline` and the run under test as `$candidate`. Both require a recorded shutdown attempt with `--close`. Keep the original run folders private.

```powershell
python -I -B tools/gtamods.py regress "$baseline" "$candidate"
```

This command reads only `session.json` and `result.json` in each selected folder. It prints JSON to standard output. It does not start the game, send input, use the desktop, or modify either run. A build folder with `tested.json` cannot serve as a playtest.

## Choose comparable runs

- Match the scenario, title button option, input script hash, save snapshot hash, requested captures, hold and timeout. Match the graphics adapter, console, resolution, RT setting and frame generation compatibility mode.
- Compare `clean` against `clean` for host startup only. The `regression` and `development` profiles can be compared with each other. Keep Nightshift enabled in both or disabled in both.
- The recorded runtime and configuration hashes must match, including VISE, `vise-luau.asi` and the copied runtime libraries. Both runners must match the pinned VODKA 0.8.1 executable. Deployed Luau sources may change.
- To compare native builds, deploy the same plugin paths in both profiles. Each session records the verified paths and SHA-256 values in `deployed_plugins`. Each value must match that session's `builds` entry. Only these plugins may change between runs. This also applies to Nightshift Pocket. If either session predates this record, all native paths and hashes must match.
- Use two independent launches. A copy of the same session has the same start time. Older runs that lack input identity cannot establish a baseline.

## Read the decision

| Status | Exit | Meaning |
| --- | --- | --- |
| `stable` | 0 | Both snapshots pass the checks below. |
| `regression` | 1 | The working baseline passed and the candidate failed a check or recorded more probe read errors. |
| `incompatible` | 1 | Recorded launch settings, inputs, host builds or deployed plugin sets differ. |
| `inconclusive` | 1 | A record is missing, incomplete or invalid, the baseline failed, the runs are duplicates, or telemetry needs a repeat. |

Only `stable` sets `passed` to true. A command usage error returns 2. Check `reasons` first. The summaries omit raw log messages, paths, coordinates, input hashes and save data.

Both runs must finish their hold, report VODKA startup with host intervals, preserve the original profile and close normally with exit code zero. When recorded, the post-exit log check must report `passed` or `ended`. Requested captures require a final frame record. A walk requires a passing movement check.

The comparison trusts the saved observations and deployment records. It cannot verify the original files again, independently verify gameplay or identify which change caused a failure.

For [DevTools](../mods/DevTools/README.md#interpret-a-run), the tool checks VISE startup, script and telemetry errors, the current player, three consecutive samples and HUD activity. Nightshift also requires Pocket, the entry script, player/save readiness, phone, five contacts, wallet and map.

The `delta` fields show candidate counts minus baseline counts. Newly failing diagnostic reads or a missing diagnostic stream also count as regressions. Match the marker mode when comparing walks. A drop of at least half in total samples, consecutive samples or HUD callbacks with otherwise healthy evidence warrants another run. Counts can vary with startup timing, so this threshold is a diagnostic heuristic. Elapsed time includes loading. These checks do not measure gameplay FPS, verify visible UI or establish a performance gain.

Run the [synthetic regression tests](../tools/tests/test_regression.py) with `python -I -B tools/tests/test_regression.py -q`.
