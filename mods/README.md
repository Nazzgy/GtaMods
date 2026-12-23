# Mod projects

Each active mod lives in its own directory. Work from the repository root when invoking the CLI.

| Project | Role |
| --- | --- |
| [CokeRefill](CokeRefill/README.md) | Num + pocket refill with Nightshift Pocket |
| [Dron](Dron/README.md) | Num / FPV drone, return flight and rotor sound |
| [Lucia](../apps/Kamovice/LuciaPreset/Lucia/README.md) | Standalone ViceHook partner preset for Jason's companion |
| [ScopeAim](ScopeAim/README.md) | Mouse aiming scale for magnified views |
| [DevTools](DevTools/README.md) | Read-only instrumentation for isolated test sessions |
| [CarryLab](CarryLab/README.md) | Isolated NPC knockout, recovery and carry experiment |
| [Handcuffs](Handcuffs/README.md) | NPC custody, escort, vehicle transport and optional story equipment |
| [InteriorObjRemove](InteriorObjRemove/README.md) | Standalone removal of interior props and supported collisions from Kamovice projects |
| [LabDebug](LabDebug/README.md) | Optional test positions for Nightshift Lab |
| [Motion](Motion/README.md) | Live tracking, pose capture and scene references for [Kamovice](../apps/Kamovice/README.md) |
| [Nightshift Lab](NightshiftLab/README.md) | Optional native and Luau integration project |
| [PhaseOnePad](PhaseOnePad/README.md) | Isolated virtual SDL gamepad for supervised test sessions |

## Create a project

```powershell
python -I -B tools/gtamods.py new MyMod
python -I -B tools/gtamods.py test MyMod
```

Pass `--kind cpp` or `--kind hybrid` to `new` for a native plugin. The name is a single directory name. The generator creates the following files as appropriate to the selected template.

```text
mods/MyMod/
  README.md
  scripts/MyMod.luau
  scripts/lib/             declared runtime modules
  scripts/assets/MyMod/    declared public JSON, PNG, WAV and TTF assets
  tests/MyMod.test.luau
  shared.txt               optional shared module list
  native/CMakeLists.txt    C++ or hybrid
  native/plugin.cpp        C++ or hybrid
  gtamods.json             version, author, kind, compatibility, dependencies and files
```

The CLI accepts `MyMod` and `mods/MyMod`. The project ID remains `MyMod` in JSON output and `tested.json`. Pre-move test receipts keep their original names. Rebuild whenever the tested source has changed. Refer to examples by their explicit path such as `examples/Hello`. See the [development guide](../docs/development.md) and [native templates](../docs/native.md).

## Installation layout

Follow [the manifest guide](../docs/manifests.md) to select package members. Run `python -I -B tools/gtamods.py discover --json` to check that the project appears in the CI catalog. Keep unfinished experiments outside `mods/` until they have the required build and test files.

The repository's `mods/` is a collection of source projects. VODKA also has a folder named `mods` for standalone native libraries. Never copy the repository folder into the game. Use a tested stage or package to put the required files in VISE's `scripts/` and `plugins/` directories. The project folder name is not an extra layer inside the ZIP. Keep generated outputs, SDK archives and private profiles outside Git. See [profiles and packaging](../docs/profiles.md).
