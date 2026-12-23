# Dron

Fly a short-range FPV drone in offline story mode.

## Install

Use an isolated Windows x64 profile for game build 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. Follow [first setup](../../docs/development.md#first-setup) and run from the repository root

```powershell
$build = python -I -B tools/gtamods.py build Dron --json | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Build failed' }
python -I -B tools/gtamods.py package $build.projects.Dron.run
```

With the game closed, use the [profile installation and rollback guide](../../docs/profiles.md#build-and-preview) for this same build. Keep one copy of the entry script. Preserve your existing configuration and shared libraries. Roll back this mod in the same profile to uninstall.

## Play

Start on foot, standing still outside missions and other scripted cameras. Press **Num /** to launch. Press it again to end flight. Stay within 500 m. Use **R** to return along the recorded path. Check for obstacles before flying.

| Control | Action |
| --- | --- |
| WASD | Move |
| Shift / Ctrl | Climb / descend |
| Q / E | Turn left / right |
| IJKL or arrows | Look around |
| Space | Boost |
| Num + / Num − | Zoom |
| H | Toggle hints |

Keep the two original synthetic rotor tracks under `scripts/assets/Dron/` in the profile. To reproduce them run [make_rotors.py](make_rotors.py) with Python and NumPy in an empty scratch directory. The script writes hover.wav and power.wav there. If flight is silent check those paths and VISE audio support. End flight before removing scripts.
