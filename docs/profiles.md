# Isolated VODKA playtests

These commands target Windows x64, VODKA 0.8.1, VISE 0.9.0 and GTA VI 1.0.2.1 offline story mode. They require a configured Windows launcher and a working local game. Use them for an authorized live check. The [offline suite](development.md) runs independently.

## Prepare a profile

Keep the tool home outside the checkout, VODKA, game, cache and save directories. By default, the sibling `GtaMods.local` holds all generated files. Finish [VISE setup](development.md#first-setup) and obtain the official [Windows release ZIP](https://github.com/skuza-oss/vodka/releases/tag/v0.8.1). Set `$zip` to your copy. Run from the repository root.

```powershell
$zip = "$HOME\Downloads\vodka-win64.zip"
python -I -B tools\gtamods.py doctor --vodka-zip $zip
python -I -B tools\gtamods.py profile development --vodka-zip $zip
python -I -B tools\gtamods.py profile clean
python -I -B tools\gtamods.py profile regression
```

`doctor` checks the VISE packages, CMake/CTest discovery, runner and launcher hashes, game profile, local runtimes, save selection and disk space. It does not start the game. If several title profiles exist, set `$env:GTAMODS_PROFILE` to the eight-character hexadecimal folder name. The first `profile` command caches the pinned ZIP. Existing profiles are checked in place.

| Profile | Purpose |
| --- | --- |
| `clean` | Stock VODKA and selected local runtime files. No VISE or mod deployment. Tests host startup and progressing frame reports. |
| `development` | VISE with the Luau plugin and HUD enabled. Install tested DevTools and the mod under development here. |
| `regression` | Separate VISE profile with independent deployment history. Use for a known working version or rollback checks. |

The launcher can still point at the normal installation. A VISE doctor warning that the test directory differs from the launcher's saved path is expected in that case. Use `launch` below to start the disposable copy. The launcher Play button starts the normal installation.

## Build and preview

```powershell
python -I -B tools\gtamods.py build DevTools
python -I -B tools\gtamods.py build NightshiftLab
```

Each successful command prints a new run path under `runs`. Store those exact paths in `$dev` and `$lab` respectively. Each path must point to the directory containing `tested.json`. The receipt covers the actual staged files. A changed, partial or failed stage must be rebuilt. Use only your own trusted local build outputs.

```powershell
python -I -B tools\gtamods.py deploy development $dev $lab
```

Review additions, replacements and preserved files. The command above only produces a plan. The following command writes to the selected test profile.

```powershell
python -I -B tools\gtamods.py deploy development $dev $lab --apply
```

A deployment adds or updates the selected files. Other deployed mods remain present. A journal under `profiles/<name>/deployments` stores prior contents and hashes. An existing private seed is preserved. The runner must match its baseline and deployment history before launch. A manual change outside the journal can therefore block launch. Preserve the changed file for review. Avoid installing other software into a managed profile.

## Run and inspect

Close any existing game session first. Never run two GPU tests concurrently. The example below requests an isolated HUD test and a normal close of the owned child. It opens the actual game and does not send movement or menu input. Use `--frames` only if private scene captures are needed.

```powershell
python -I -B tools\gtamods.py launch development --hud-dx12 --hold 35 --timeout 210 --frames --close
```

- A new folder under `private/runs` holds a complete copy of the test runner, saves, storage, settings, bindings and logs. Progress stays in that copy. The original game files and compatible shader cache are reused. The cache can warm up during the test.
- The CLI reads the launcher's `--playtest-plan` and uses the saved console and graphics choices. It selects the copied data, runtime and shader paths, suppresses the native mods folder and clears inherited scripted input and capture overrides.
- `--hud-dx12` sets `frame_gen_compat = off` only in the disposable VISE configuration. It can affect frame generation. In automatic mode VISE can skip the in-process overlay and leave the HUD counter at zero. Keep the two modes separate when interpreting performance.
- For an unattended copy that waits at the title, `--title-a` opts in to one virtual A press at frame 720 for 150 ms. VODKA reads this through its own gamepad source. The option does not detect the menu or send OS input. Use it only when the expected startup sequence is known. A different sequence can receive the press in another screen. No input script is active by default.
- `--frames` requests images from VODKA near initial readiness and after the hold. A post-hold capture must finish before the timeout. The program checks file completion. Review the content separately. A ready player can already exist behind a loading screen.
- `--hold` counts seconds of sustained evidence. The timeout includes loading. Without `--close` the game stays open. With it, the tool checks the launched child and executable path, requests a normal window close and waits for exit. A refused close, a timeout or changed original profile files fails the test. The tool never force kills a game.
- The clean baseline uses `python -I -B tools\gtamods.py launch clean --close`. A clean pass covers host startup only.

Use the exact isolated playtest path as `$live`. It differs from the build directories. Run `monitor` in a second shell to sample current logs. Use `report` after the session finishes.

```powershell
python -I -B tools\gtamods.py monitor $live
python -I -B tools\gtamods.py report $live
```

For a [controlled walk](movement.md), build and deploy [Interaction](../examples/Interaction/README.md) alongside DevTools before using `--ack-marker axis`. A shared module with the same digest can appear in both stages. Use `scene` to [inspect the two captures](scene.md) and `regress` to [compare two independent runs](regression.md) with matching inputs. The session records digests of the copied profile and scripted input. Keep the records private.

`session.json` records the source revision, local-edit state, hardware, selected options and hashes. `result.json` captures the decision and shutdown status. `report.json` summarizes the saved result, excluding raw lines, paths, coordinates and save data. A later log read can say `ended` for a successfully closed session. Host FPS statistics include loading and menu intervals and do not establish gameplay performance.

[DevTools](../DevTools/README.md) provides the player and HUD evidence. Nightshift also needs the Pocket plugin, script, current player/save readiness and its five contacts, phone, wallet and map flags. A renderer capture precedes the final VISE overlay. Neither a capture nor a rising callback count proves that the UI was visible and usable. Complete the [gameplay checklist](live-verification.md#gameplay-checklist) separately.

## Restore an isolated profile

```powershell
python -I -B tools\gtamods.py rollback development
python -I -B tools\gtamods.py rollback development --apply
```

The first command previews the changes. Each applied rollback undoes one nonempty transaction. An interrupted write blocks launch until rollback recovers that transaction. Unrecognized manual edits are preserved and reported. Never remove the journal to work around a refusal. A new external home provides a clean start without deleting old evidence. Test runs contain private data and can consume hundreds of MiB each. Archive or remove only completed runs you own after the child exits.

## Packaging

```powershell
python -I -B tools\gtamods.py package $lab
python -I -B tools\gtamods.py package $dev
```

Each ZIP under `packages` is an incremental add-on for an existing VISE installation. The name includes a content hash. The same tested bytes reproduce the same package. Native rebuilds may produce new bytes. The Nightshift allowlist includes the plugin, scripts, licenses and install note. A changed default inventory must be reviewed before packaging. The DevTools package is for local diagnostics and logs private world coordinates. No command publishes or shares the ZIP.
