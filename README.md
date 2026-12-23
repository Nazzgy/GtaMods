# GTA Mods

Build, test and package Luau, C++20 and hybrid mods for GTA VI 1.0.2.1 offline story mode on Windows x64. The project targets VODKA 0.8.1 and VISE 0.9.5. You can develop with the offline VISE host before setting up the game.

Start with the [mod directory](mods/README.md) for individual install and rollback instructions. [Handcuffs](mods/Handcuffs/README.md) includes the undercover Hellfire, window controls and cockpit. [Dron](mods/Dron/README.md), [ScopeAim](mods/ScopeAim/README.md), [CokeRefill](mods/CokeRefill/README.md) and [Lucia](apps/Kamovice/LuciaPreset/Lucia/README.md) can be selected separately.

For the [Kamovice desktop application](apps/Kamovice/README.md), see the [installation and upgrade guide](apps/Kamovice/README.md#install-update-or-repair). Use [Motion](mods/Motion/README.md) for live controls and [InteriorObjRemove](mods/InteriorObjRemove/README.md) for prop and collision removal. Each mod works on its own.

For the single-player mod, see [Nightshift Lab](#nightshift-lab) and its [drug operation roadmap](https://github.com/Nazzgy/GtaMods/issues/2).

## First mod

Clone into any folder and run commands from its root. The CLI derives local paths from the checkout and your VODKA configuration. Use `python -I -B tools/gtamods.py paths` to see your tool directories and [configure other locations](docs/development.md#local-paths) if needed.

**Upgrading from VISE 0.9.0 or 0.9.1?** [Import the 0.9.5 SDK and runner](docs/development.md#first-setup), then [upgrade each existing VISE profile](docs/profiles.md#upgrade-vise-profiles). Each profile upgrade keeps a full backup. The `clean` profile uses stock VODKA.

Follow [first setup](docs/development.md#first-setup) once. Run these commands in PowerShell from the checkout root. The first command checks the platform with four independent projects. The rest create a new Luau project and package exactly what passed.

```powershell
python -I -B tools\gtamods.py test
if ($LASTEXITCODE -ne 0) { throw 'Platform checks failed' }
python -I -B tools\gtamods.py new MyMod
if ($LASTEXITCODE -ne 0) { throw 'Choose an unused project name' }
$result = python -I -B tools\gtamods.py build MyMod --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
python -I -B tools\gtamods.py package $result.projects.MyMod.run
```

Edit `mods/MyMod/scripts/MyMod.luau` and `mods/MyMod/tests/MyMod.test.luau` together, then repeat the build and package steps. Keep game data, SDKs, packages and private profiles outside the repository. See [Codex instructions](AGENTS.md) for unattended work.

Set the author and version in [the project manifest](docs/manifests.md). Declare any libraries and assets there before building. Packaging reruns the tests against a fresh extraction. Use `doctor --mode luau` for a script-only setup, `doctor --mode native` to check compilation and `doctor --mode live` to verify the configured installation and isolated profiles. [Migrate older deployments](docs/profiles.md#migrate-an-older-profile) before launching or updating an existing mod profile.

## Repository layout

Standalone Windows applications live under [apps/](apps/README.md). Their build and installer instructions are in each application's README.

Game mods live under [mods/](mods/README.md), including [DevTools](mods/DevTools/README.md) and [Nightshift Lab](mods/NightshiftLab/README.md). The generator puts Luau, C++ and hybrid projects in the same place. `build MyMod` and `build mods/MyMod` refer to the same project. Keep the `examples/` prefix for example projects.

For Codex development, **Graphify is required** to trace source relationships. **REA is used as needed** when a question depends on a binary or crash. Follow the [analysis guide](docs/analysis.md). These are development tools and are not shipped with mods.

## Development tools

[Issue #1](https://github.com/Nazzgy/GtaMods/issues/1) tracks the reusable environment. Keep offline checks, live diagnostics and observed gameplay outcomes separate.

| Goal | Start here |
| --- | --- |
| Create a mod with a test | `python -I -B tools/gtamods.py new MyMod` and [shared Luau modules](shared/README.md) |
| Configure dependencies, resources and ZIP contents | [Project manifests](docs/manifests.md) |
| Inspect player and world state | [DevTools and telemetry](mods/DevTools/README.md) |
| Test without installing into the normal game | [Profiles, deployment, rollback, playtests and ZIPs](docs/profiles.md) |
| Check what is known to work | [Evidence register](docs/knowledge.md) and [offline CI](docs/ci.md) |
| Create a C++ or hybrid plugin | [Native development](docs/native.md) |
| Test a short movement, inspect captured scenes and compare runs | [Walk scenario](docs/movement.md), [scene checks](docs/scene.md) and [regressions](docs/regression.md) |

## Examples

Start with [Hello](examples/Hello/scripts/hello_vodka.luau) for a minimal script, [Interaction](examples/Interaction/README.md) for prompts and input, or [PhoneNotes](examples/PhoneNotes/README.md) for a phone tile and script preferences.

## Nightshift Lab

[Nightshift Lab](mods/NightshiftLab/README.md) is the first part of a single-player GTA VI mod about building a criminal empire. In version 0.4.5, you run one starter lab inside the Abandoned Garage near VCIA. Call Mia outside to try [supply runs](mods/NightshiftLab/README.md#supply-runs), make batches by hand and invest your earnings in equipment, [lab storage](mods/NightshiftLab/README.md#lab-storage) and a crew.

The [drug operation roadmap](https://github.com/Nazzgy/GtaMods/issues/2) includes buying higher-tier labs in different types of buildings. The [longer-term plans](mods/NightshiftLab/README.md#where-the-mod-is-headed) include hitman contracts, nightclub ownership and gang wars over territory.

Nightshift Lab is an optional integration project with a companion native plugin. Use `python -I -B tools/gtamods.py test NightshiftLab` for its dedicated checks. Its [gameplay specification](mods/NightshiftLab/SPEC.md) and [acceptance checklist](docs/live-verification.md) apply only to that mod. The standalone panel in `legacy/NightshiftLab-0.1` is archived. Leave its DLL disabled.
