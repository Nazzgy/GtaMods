# LabDebug

Use this optional development add-on with Nightshift Lab and VISE 0.9.5 in a separate offline story save. A debug move can trigger autosaves and encounters. The regular Nightshift build excludes both debug files.

| Keyboard | Destination |
| --- | --- |
| Ctrl + 1 | Outside the side door |
| Ctrl + 2 | Supply cooler |
| Ctrl + 3 | Workbench |
| Ctrl + 4 | Upper walkway outside Tyrone's apartment |

Wait for normal gameplay, close the phone and stand on foot. Each request checks the same living character, asks for collision data and checks the floor twice. Distant targets allow up to 12 seconds for streaming. A ground-level hit below Tyrone's walkway cancels the move if the correct floor never loads. The door is outside the apartment and the shortcut cannot unlock a buyer who is unavailable in this story slot. The script never opens doors, disables NPCs or transfers items.

## Test and deploy

Follow the [setup guide](../../docs/development.md#first-setup) and [isolated profile workflow](../../docs/profiles.md). With Nightshift already staged for the same profile, run these commands from the repository root.

```powershell
$test = python -I -B tools/gtamods.py build LabDebug --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'LabDebug checks failed' }
python -I -B tools/gtamods.py deploy development $test.projects.LabDebug.run
```

Review the preview before repeating the deployment with `--apply`. The [manifest](gtamods.json) uses the [same coordinates as Nightshift](../NightshiftLab/scripts/lib/ns_garage.luau) and the pinned VISE helpers. Rebuild both projects together if either library changes. Only `scripts/NightshiftDebug.luau` and `scripts/lib/lab_debug.luau` are specific to this add-on. Disable the debug entry point to turn off the shortcuts.

An isolated test script can request the same positions with `vise.events.emit("nightshift.debug.goto.v1", id)` for numeric IDs 1 through 4. Check the subsequent log for `landed`, `blocked`, `missed` or `failed`. A successful debug move establishes position only. Test normal access, walking and the phone separately.
