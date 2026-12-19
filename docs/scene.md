# Check a recorded renderer scene offline

Use the exact isolated run printed by [launch](profiles.md) with `--frames` as `$live`. From the checkout root, read the saved run with

```powershell
python -I -B tools\gtamods.py scene $live
```

For comparison, set `$known` to an independently reviewed VODKA PNG from a known good run with the same camera, lighting, framing and game state. Keep both captures private. Supply the reference explicitly.

```powershell
python -I -B tools\gtamods.py scene $live --reference $known
```

The command reads local files and prints a JSON summary. It leaves the original session result and captures intact. Exit code 0 means the requested checks passed. A failed check returns 1 with a reason. The command needs no game, SDK, image library or desktop access.

## What counts as a pass

The run must have capture enabled, passed telemetry, a passed result and unchanged original profile files. The check uses the exact `final_frame` in `result.json` and an earlier `initial_frame`. Older results without the initial field can use a single earlier candidate after excluding VODKA's automatic power-of-two captures. The report labels this case `initial_source: inferred`. Missing or ambiguous evidence fails the check. A timeout stays a timeout even when earlier images exist.

The [launcher](profiles.md#run-and-inspect) requests a fresh pair when the readiness hold restarts. Earlier captures can remain on disk. The scene check reads the saved result and can pass while the game is still open. Check [shutdown evidence](../mods/DevTools/README.md#interpret-a-run) separately before claiming a clean exit.

The reader accepts the unfiltered, non-interlaced 8-bit RGB PNG layout used by VODKA 0.8.1. It checks chunk checksums, dimensions, compressed data and the final PNG marker. Each file is limited to 40 MiB, 8,192 pixels per axis and 9,437,184 pixels in total. Cropped, edited or re-encoded images can fail the format check.

For each frame the reader averages the red, green and blue values over a 16 by 9 grid and divides them by 255. It reports only aggregate statistics. All thresholds are heuristics.

| Metric | Pass condition | Interpretation |
| --- | --- | --- |
| `contrast` | At least 0.02 in each supplied frame | Largest spatial standard deviation across the three channels. Flags blank or low-contrast captures. |
| `change_mae` | At least 0.005 | Mean absolute difference between the two grids. Flags static or nearly static endpoints. |
| `reference_mae` | At most 0.08 when requested | Mean absolute difference between the final and known grids. A small value indicates similar coarse colors and layout. |

Without a reference, `reference_similar` is null. A passing pair can show a loading transition or an animated menu. A static camera, darkness or small local changes can fail the check. Different scenes can share coarse colors. Review the private captures when those distinctions matter.

VODKA captures precede the final VISE overlay. HUD visibility, player control and successful interaction still require the [gameplay checklist](live-verification.md#gameplay-checklist), even when a reference matches.
