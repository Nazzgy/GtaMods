# CokeRefill

Refill the active story character’s pocket up to five Coke Baggies in offline story mode.

## Install

Use an isolated Windows x64 profile for game build 1.0.2.1, VODKA 0.8.1 and VISE 0.9.5. Follow [first setup](../../docs/development.md#first-setup) and run from the repository root

```powershell
$build = python -I -B tools/gtamods.py build CokeRefill --json | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Build failed' }
python -I -B tools/gtamods.py package $build.projects.CokeRefill.run
```

With the game closed, use the [profile installation and rollback guide](../../docs/profiles.md#build-and-preview) for this same build. Keep one copy of the entry script. Preserve your existing configuration and shared libraries. Roll back this mod in the same profile to uninstall.

## Play

First install the matching [Nightshift Pocket native plugin](../NightshiftLab/README.md) in the same profile. This Luau package alone cannot grant items. Back up your save before changing inventory.

In normal gameplay with the item wheel closed press **Num +** once, then reopen the wheel. The target is **5/5**. The script checks the new count after each request. It can split an empty pocket into two grants. A full pocket stays full. The stash is separate. While flying the drone or using a scripted free camera, Num + belongs to that camera.

If the HUD reports a missing plugin, check the profile and restart after installing it. A rejected request or changing count stops the refill. Removing the script stops future refills and leaves existing items alone.
