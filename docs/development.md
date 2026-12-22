# Local development and offline tests

Read the [analysis guide](analysis.md) for the required Graphify workflow and when to use REA. See [the mod layout](../mods/README.md) for folder conventions and the difference between source and installed files.

Standalone tools live in [apps/](../apps/README.md). Follow the [Kamovice build guide](../apps/Kamovice/README.md#build-the-desktop-app) for the Windows application. Test and package [Motion](../mods/Motion/README.md) for live controls and [InteriorObjRemove](../mods/InteriorObjRemove/README.md) for prop removal independently.

Run these commands from the checkout root in PowerShell. No game installation, desktop control, administrator rights or network access are needed for the offline suite once the two archives and build tools are present.

## Local paths

Use the checkout containing `tools/gtamods.py`. Its directory name and drive are arbitrary. No shared configuration file needs personal paths. Check the detected locations with `python -I -B -X utf8 tools/gtamods.py paths`. The offline command works before setup and creates no files. Add `--json` to read the locations in scripts.

| Optional environment variable | Default and purpose |
| --- | --- |
| `GTAMODS_HOME` | A sibling of the checkout named by appending `.local` to its directory name. Holds verified dependencies, builds, profiles and private results. Keep it outside the repository and game directories. |
| `GTAMODS_BUILD_ROOT` | Native builds use their run directory or a short temporary directory. To override this, choose an existing short directory outside the checkout. |
| `GTAMODS_VODKA_SETTINGS` | The launcher's settings directory under the current user's roaming application data. To use a different installation, point this variable to the folder containing its `launcher-config.json`. |

Set overrides in the local shell only. Absolute paths and paths relative to the checkout root work even when a script invokes the CLI from another directory. To reuse an existing tool home after moving or renaming a clone, set `GTAMODS_HOME` to that home before running setup. To use independent profiles for a second checkout, leave the default in place.

After setup, `python -I -B -X utf8 tools/gtamods.py paths --live --json` also verifies the launcher and game and reports their configured locations. The runner, game, player data and shader cache come from `larpExe`, `gameDir`, `dataDir` and `cacheDir` respectively. Configure these in VODKA. Keep the output private.

Use `python -I -B tools/check_tree.py` before sharing changes. It flags machine-specific path literals in active code, templates, configuration and documentation. Use repository-relative links in Markdown, OS-provided paths for installed tools and the paths reported by the CLI in automation. Generated local reports can include absolute paths and must stay outside Git.

## First setup

Use Python 3.10 or newer. The four default Luau projects use VISE's prebuilt Windows x64 host. C++ and hybrid mods also need Visual Studio with the MSVC x64 C++ tools, a Windows SDK and CMake support. The runner prefers the CMake and CTest packaged with Visual Studio. If they are absent, it searches PATH. CMake must support the installed Visual Studio version and use a Visual Studio generator.

Download both Windows x64 ZIPs from [VISE 0.9.5](https://github.com/letilav0/VISE/releases/tag/v0.9.5). Keep the original filenames.

- `VISE-Developer-SDK-0.9.5-windows-x64.zip`
- `VISE-Runner-Bundle-0.9.5-windows-x64.zip`

```powershell
$archives = Read-Host 'Directory containing both VISE ZIP files'
python -I -B tools\gtamods.py setup --from-dir "$archives"
python -I -B tools\gtamods.py verify
python -I -B tools\gtamods.py test
```

For unattended setup pass the directory directly to `--from-dir`. The CLI verifies the release SHA-256 values pinned in [gtamods.py](../tools/gtamods.py), caches both archives in `downloads` and extracts them into `vendor`. The SDK still has `VISE-Offline-Luau-0.1.0-windows-x64` inside its ZIP. Setup assigns it the versioned directory `VISE-Developer-SDK-0.9.5-windows-x64` alongside `VISE-Runner-Bundle-0.9.5-windows-x64`. This keeps older SDKs intact.

`verify` compares the installed files to the two pinned archives and rejects extra files. Use `doctor --mode luau` for a script-only check and `doctor --mode native` for the C++ toolchain. Setup preserves existing installations. If verification fails, inspect the reported path or select a fresh home and repeat setup with known-good archives. Mod profiles need a [separate version upgrade](profiles.md#upgrade-vise-profiles). Previous test reports describe their original toolchains.

## Routine checks

The default `test` command covers Hello, DevTools, Interaction and PhoneNotes. `build` requires a project name. If an older script relied on the implicit Nightshift build, use `test NightshiftLab` or `build NightshiftLab` explicitly.

For automation, append `--json` to either command. Progress goes to stderr. On success stdout contains one `gtamods.tests.v1` object. Its `passed` value is the total test count. Each project maps to its own `passed` count and absolute `run` path. Check the process exit code before using it.

```powershell
$checks = python -I -B tools/gtamods.py test --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Platform checks failed' }
$dev = $checks.projects.DevTools.run
$demo = $checks.projects.'examples/Hello'.run
python -I -B tools/gtamods.py package $demo
```

| Task | Command |
| --- | --- |
| Check Git-visible files, private inventory and links | `python -I -B tools\check_tree.py` |
| Check only the Luau dependencies | `python -I -B tools\gtamods.py doctor --mode luau` |
| Compile a C++20 x64 probe and check CTest | `python -I -B tools\gtamods.py doctor --mode native` |
| Verify VODKA, game build and existing profile contents | `python -I -B tools\gtamods.py doctor --mode live` |
| List projects selected from `mods/` | `python -I -B tools\gtamods.py discover --json` |
| Test all tooling with synthetic inputs, no SDK | `python -I -B -m unittest discover -s tools/tests -q` |
| Check the read-only player probe and shared module | `python -I -B tools\gtamods.py test DevTools` |
| Test prompt and input handling | `python -I -B tools\gtamods.py test examples/Interaction` |
| Test the phone and script preferences | `python -I -B tools\gtamods.py test examples/PhoneNotes` |
| Compile Kamovice and test components, catalogs and the [Windows installer with Inno Setup 7](../apps/Kamovice/README.md#build-atlas-and-the-installer) | `python -I -B -X utf8 -m unittest discover -s apps/Kamovice/setup -q` |
| Test the embedded Atlas viewer, WASM guests and optional renderer cases | [Kamovice Atlas test binaries](../apps/Kamovice/README.md#atlas-test-binaries) and `python -I -B apps/Kamovice/setup/test_check_atlas.py -q` |
| Check an isolated Luau project | `python -I -B tools\gtamods.py test examples/Hello` |
| Run the platform suite without the game | `python -I -B tools\gtamods.py test` |
| Check a specific mod, for example Nightshift | `python -I -B tools\gtamods.py test NightshiftLab` |
| Check [LabDebug](../mods/LabDebug/README.md) separately with Nightshift's garage coordinates and VISE helpers | `python -I -B tools\gtamods.py test LabDebug` |
| Check [PhaseOnePad](../mods/PhaseOnePad/README.md) with the SDK host | `python -I -B tools\gtamods.py test PhaseOnePad` |
| Verify SDL trigger values with an existing development profile | `python -I -B tools\check_phase_one_pad.py` |
| Look up a game function offline | `python -I -B tools\gtamods.py find PLAYER_PED_ID` |
| Show the available commands | `python -I -B tools\gtamods.py --help` |

Each project gets a **fresh output directory** under `runs`. Luau scripts run against a simulated game through the real plugin. Native templates run in the VISE SDK host. Hybrid projects use both. A passing run records SHA-256 values in `tested.json` for [deployment and packaging](profiles.md). Keep tests outside `scripts`. The automatic path never imports legacy saves.

The first failure stops the sequence. External program failures keep the program's exit code. Tool usage or prerequisite errors return 2. A positive mismatch from a read-only comparison or log check returns 1. PowerShell exposes the exit code in `$LASTEXITCODE`.

| File in the printed run directory | What to check |
| --- | --- |
| `configure.log`, `build.log` | Selected compiler and SDK. For CMake failures check the installed VS components and generator. |
| `ctest.log` | The native `guarded_grant` test must actually run. An empty CTest suite fails. |
| `stage/`, `tested.json` | Staged files and successful test receipt. Use the containing run directory for deployment and packaging. |
| `native.log` | C++ and hybrid templates must finish the offline SDK lifecycle. |
| `stage.log` | Nightshift uses a dedicated staging script with its own license and helper checks. |
| `validate.log` | Strict static checks with the 1.0.2.1 catalog and the ABI adjustments shipped under `tools` in the Runner Bundle. |
| `test.log`, `luau.json` | Luau runner output and the machine-readable per-case report. The runner checks discovery against the expected test files. |

For a live setup start with the [authoring profile](profiles.md). The [manual Nightshift build](../mods/NightshiftLab/README.md#build-and-stage) and [gameplay checks](live-verification.md) are specific to that project.

## NPC trial

Use the [CarryLab procedure](../mods/CarryLab/README.md) for a timed test with one civilian. The `carry` scenario and the [vehicle trials](../mods/CarryLab/README.md#vehicle-trials) require a verified CarryLab deployment in `authoring`, DevTools, frame capture and automatic shutdown. [The observer](../tools/local_carry.py) summarizes a single sequence and rejects missing phases. Review both actors in the captured frames before reporting gameplay results.

On Windows the live snapshot writer briefly retries a sharing or access error during replacement of `result.json`. A persistent lock still fails the run. The [profile tests](../tools/tests/test_profiles.py) check that the previous snapshot survives and other profile files are unaffected.

## Extending the local tools

When a task needs evidence that the CLI cannot provide, Codex can add the smallest useful check and run it as part of the task. First inspect `python -I -B tools\gtamods.py --help` and the existing mod tools. Keep a one-off check local if the existing commands already cover normal use.

1. **Define the decision.** Identify the input, the expected result and a case that would incorrectly pass. For example, an earlier ready message in `vise.log` must stop counting after a script reload or a save change.
2. **Choose the right place.** Put reusable checks in [tools/gtamods.py](../tools/gtamods.py) or a small helper in `tools/`. Keep mod-specific packaging with the mod. Store private experiments and machine-specific helpers in `<tool home>\tools` and generated results in `<tool home>\runs`. Leave the verified SDK and installed game untouched.
3. **Support unattended runs.** Accept paths as arguments, keep reads separate from writes and return a nonzero exit code for a failed check or missing evidence. Preserve subprocess failures. For a log parser, return flags and counts and keep raw lines private.
4. **Verify the change.** Add a passing example and a failing or stale example to [the tool tests](../tools/tests/test_gtamods.py) with synthetic data. Run `python -I -B tools\tests\test_gtamods.py -q` and exercise the changed command. Run the full Nightshift suite when the change affects its build, staging or test execution.
5. **Leave a reproducible procedure.** Update CLI help and the relevant guide with the invocation, outputs and limits. Use the improved tool on the original task and report what it established. If the remaining question requires a live observation, record that gap separately.

## Start a Luau-only mod

Choose the version, author, libraries and public assets in [`gtamods.json`](manifests.md). The default entry wildcard covers only top-level Luau files. List local modules individually. The offline host supplies only the test harness. Packaging validates a clean extraction against the same tests. For PowerShell automation, keep stdout separate from diagnostic output and check `$LASTEXITCODE` before using each result.

Run `python -I -B tools\gtamods.py new MyMod` to create `mods/MyMod/`. The command refuses to overwrite an existing project. Put runtime scripts in `scripts/`, reusable modules under `scripts/lib/` and tests in `tests/*.test.luau`. Select [shared modules](../shared/README.md) in `shared.txt`. Run `python -I -B tools\gtamods.py test MyMod`. Keep tests and unrequested diagnostics out of the game's watched directory.

Keep game calls in the VISE script tick and use `vise.log` for short, recognizable diagnostics. Configure fake responses inside a test case and check the number of game calls before relying on an inventory change. The VISE [mod testing guide](https://github.com/letilav0/VISE/blob/v0.9.5/docs/mod-testing.md) explains the fake inputs, native responses and assertions.

## Additional workflows

- For a [walk from an idle pose](movement.md#starting-in-an-idle-pose), use `--release-idle` only after confirming the player starts safely on foot. It adds a fixed horizontal input before the standard walk measurement.

- [C++ and hybrid templates](native.md) opt in to CMake, plugin execution in the SDK host, and packaging. Review third-party source before building it. The offline host runs native code.
- [Movement](movement.md), [renderer checks](scene.md) and [regression comparisons](regression.md) use the explicit private output paths from [isolated playtests](profiles.md).
- Shared modules declared by several tested mods are deployed once when their hashes match. A conflicting version fails the whole plan before any writes.
