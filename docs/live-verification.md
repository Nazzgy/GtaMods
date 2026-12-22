# Nightshift live verification

This optional checklist is for Nightshift Lab contributors. For a new mod, use the [authoring profile](profiles.md) and define acceptance checks specific to that mod.

Use the [isolated runner workflow](profiles.md) for repeatable automated startup checks without desktop input. The following comparison also supports an existing VISE installation. Check the [evidence register](knowledge.md) before extending a claim beyond its original scenario.

Run live checks only when requested. Use offline story mode, a separate backed-up story save, and one game process. Keep the original game data and user settings intact. Verify the [target build and mod versions](../mods/NightshiftLab/README.md) before launching.

## Check files without changing the runner

Use the stage produced by the most recent successful test of the desired source. Set `$run` to the exact output path printed by `test` in the same PowerShell session. For an unattended check, pass that path directly. Selecting the newest directory can pick a failed or unrelated build. The example reads the active runner path from VODKA's launcher configuration.

```powershell
$paths = python -I -B -X utf8 tools/gtamods.py paths --live --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Check the launcher configuration' }
$runner = $paths.runner
if (-not $run) { throw 'Set $run to the verified Nightshift output directory.' }
python -I -B tools\gtamods.py compare "$run\stage" $runner
```

The comparison reports missing, disabled or different required files using relative paths. It assumes the standard `scripts` and `plugins` folders. It checks the presence of `ns_seed.luau` without comparing its private contents and skips `vise.ini`. A rebuilt native plugin can differ byte-for-byte even for the same source. Review provenance before replacing any file. The tool never installs, enables, copies or deletes runner files.

**Existing VISE installation.** The clean stage sets `enable_overlay = false`. Overwriting an existing configuration can hide another mod's HUD. Keep the current loader, settings, unrelated plugins and private seed. For a requested deployment follow the [installation instructions](../mods/NightshiftLab/README.md#installation) with the game closed. Do not enable the archived panel. A VISE plugin belongs in `plugins`, with the Luau entry in `scripts`. The VODKA native mod switch is separate from VISE.

## Inspect a run without Computer Use

```powershell
python -I -B tools\gtamods.py check-log "$runner\vise.log"
```

The command reads only the given file and prints marker flags and error counts. It uses the last VISE bootstrap boundary. Check the log timestamp against the launch you intend to examine. A file can contain a successful earlier session. The checker expects VISE 0.9.5, game 1.0.2.1, the Luau plugin, Nightshift Pocket 0.4.1, the Nightshift 0.4 entry message and a ready player/save. Missing markers, an error line or a Nightshift tick failure give a nonzero result. After a script reload or a save change, the checker requires a fresh ready message. If the player is still loading, wait for the story scene and check again.

For an [isolated launch](profiles.md#run-and-inspect), use [`monitor` and `report`](../mods/DevTools/README.md#interpret-a-run) with the exact run directory. The single-file check cannot verify a continuous hold, process exit or original save hashes. For unattended acceptance require a passed result, `shutdown = closed`, exit code zero, unchanged original files and a `final_logs` status of `passed` or `ended`. A readiness snapshot alone cannot rule out shutdown errors.

[Readiness.luau](../mods/NightshiftLab/tools/Readiness.luau) is an optional diagnostic for model availability, route, proximity and native availability. It is intentionally excluded from the clean stage. Do not deploy it unless the current test calls for it.

## Gameplay checklist

Use the [specification](../mods/NightshiftLab/SPEC.md) for acceptance. Keep Escape available. If desktop automation is interrupted, stop sending inputs and record completed checks.

1. Verify the phone entry, waypoint and garage side entrance. Check that the player can walk immediately after the kit pickup.
2. Check the timing prompt at the bench. Test collecting a whole brick and splitting a different batch separately. Confirm no second collection, including after reload.
3. Exercise missing bag space and full pockets. Verify crew output and stop conditions.
4. Record the Fence offer, actual inventory removal and changes to both the bank and pocket cash separately. Do not retry an uncertain transfer. Reload the previous save.
5. Check persistence after a save and reload. Document what you actually saw. A green log check does not establish a visible HUD, a payout or a successful gameplay interaction.

For handoff include the source commit and local edits, versions, commands, test counts, verified scenario and limitations. Keep original logs, stages, private profiles and captures outside Git.

## Collecting the remaining evidence

Use the [open checklist](https://github.com/Nazzgy/GtaMods/issues/1). A short scripted walk from the current street save cannot reach the garage. For a supervised run start at the side entrance in a separate story save, or drive there manually in the disposable session. Omit `--close` when continuing after the startup check. Save the exact run directory. The automated result describes only the initial check. Changes made later stay in that disposable copy.

| Scenario | Record before and after the action |
| --- | --- |
| Navigation and entry | Select the tile, inspect the waypoint, use the side door and confirm each station prompt appears at floor level. Registration alone does not satisfy this check. |
| Supply pickup | Call Mia outside. Visit each stash house and verify a single accessible Burrito, the van marker and the return waypoint from the driver's seat. Try another vehicle, leave the van behind and retry. Record traffic conflicts and any van left after cancellation. |
| Supply delivery | Record journey time, kit counts and free space. Drive past, then stop in the marked van. Revisit and reload before and after delivery. Confirm a single credit, unchanged pocket and bank balances and a first batch using delivered stock. Repeat with insufficient room, then free space and retry. Keep the cooler fallback until both success and recovery are observed. |
| Pickup and timing | Walk immediately after pickup. Use separate batches to test the timing cue and the late action. Verify the resulting state rather than relying on the prompt. |
| Collection and capacity | Record the original quantity, actual carried bag or pocket count, and whether the same batch can be taken twice. Repeat with no space. |
| Crew | Record output and wages for a completed batch, then check interruption, full pockets and loss of supplies. |
| Sale | Record the offer, verify removal and read the bank and pocket cash independently after the HUD settles. Treat an uncertain transfer as unresolved. Do not retry it. |
| Persistence | Save normally and reload the specific slot in the same disposable session. Recheck quantities and the workbench. Starting a new test copies the original profile again and cannot prove persistence. |

Use synthetic tests for repeatability and gameplay evidence for the actual result. Keep private details out of GitHub. Do not teleport the player, grant items, edit a save or force a station state to satisfy an acceptance check.

For [Nightshift's gameplay checklist](https://github.com/Nazzgy/GtaMods/issues/2), check the door and resident after every reload. A cleared room may reset. If a carried bag vanishes, inspect the personal car's trunk before concluding it was lost. Record debug positioning, manual assistance and virtual inputs separately. The [supervised gamepad guide](../mods/PhaseOnePad/README.md) covers the optional test driver and inventory probe.
