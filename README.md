# GTA Mods

[**Nightshift Lab 0.4**](NightshiftLab/README.md) is a single-player garage business for GTA VI 1.0.2.1 on Windows x64. Open Nightshift on the in-game phone and drive to the Abandoned Garage near VCIA. At the workbench, take a whole brick in the character's Stash Bag or split it into pocket items. The story-mode Fence handles brick sales and sets the price.

The mod requires VISE 0.9.0, the Luau entry point [NightshiftLab.luau](NightshiftLab/scripts/NightshiftLab.luau) and the [NightshiftPocket native plugin](NightshiftLab/native/CMakeLists.txt). See the [build and installation guide](NightshiftLab/README.md#build-and-stage) and [behavior specification](NightshiftLab/SPEC.md).

The standalone Windows panel is archived under `legacy/NightshiftLab-0.1`. Leave its DLL switched off. Keep game files, SDK binaries, generated packages and private profiles outside the repository.

## Local development

Start with the [offline development guide](docs/development.md). The [test runner](tools/gtamods.py) verifies the two VISE release archives, builds the native plugin, runs CTest, stages Nightshift in a fresh external directory and runs the Luau suite. With the dependencies configured, the full command from the repository root is

```powershell
python -I -B tools\gtamods.py test
```

The [Hello example](examples/Hello/scripts/hello_vodka.luau) is a small standalone Luau project for testing a new environment. See also [Codex instructions](AGENTS.md) and [live verification](docs/live-verification.md).

## Development tools

[Issue #1](https://github.com/Nazzgy/GtaMods/issues/1) tracks verified platform milestones and remaining story-mode checks. Keep offline checks, live diagnostics and observed gameplay outcomes separate.

| Goal | Start here |
| --- | --- |
| Create a mod with a test | `python -I -B tools/gtamods.py new MyMod` and [shared Luau modules](shared/README.md) |
| Inspect player and world state | [DevTools and telemetry](DevTools/README.md) |
| Test without installing into the normal game | [Profiles, deployment, rollback, playtests and ZIPs](docs/profiles.md) |
| Check what is known to work | [Evidence register](docs/knowledge.md) and [offline CI](docs/ci.md) |
| Create a C++ or hybrid plugin | [Native development](docs/native.md) |
| Test a short movement, inspect captured scenes and compare runs | [Walk scenario](docs/movement.md), [scene checks](docs/scene.md) and [regressions](docs/regression.md) |
