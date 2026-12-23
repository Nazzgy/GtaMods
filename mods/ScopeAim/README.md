# ScopeAim

Reduce mouse sensitivity in narrow first-person aiming views in offline story mode.

## Install

Use an isolated Windows x64 profile for game build 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. Follow [first setup](../../docs/development.md#first-setup) and run from the repository root

```powershell
$build = python -I -B tools/gtamods.py build ScopeAim --json | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Build failed' }
python -I -B tools/gtamods.py package $build.projects.ScopeAim.run
```

With the game closed, use the [profile installation and rollback guide](../../docs/profiles.md#build-and-preview) for this same build. Keep one copy of the entry script. Preserve your existing configuration and shared libraries. Roll back this mod in the same profile to uninstall.

## Play

Set the normal aim sensitivity in VODKA, for example **0.0010**. Hold **right mouse** and aim through a magnified sight. The script requests 40% of normal sensitivity (0.0004 for that example) below 32 degrees of field of view. Release aim or zoom back out to at least 34 degrees to restore scale 1.0.

This is a camera heuristic. Wide sights can stay at normal speed and a narrow non-scope view can also trigger it. Check the effect on your mouse in game. The mod leaves the launcher setting intact.
