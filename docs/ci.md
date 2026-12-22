# Offline CI

The [Windows x64 workflow](../.github/workflows/offline.yml) checks repository hygiene and runs the Python unit tests before downloading the public [VISE 0.9.5](https://github.com/letilav0/VISE/releases/tag/v0.9.5) Developer SDK and Runner Bundle. It reads the release version and archive names from `VISE_VERSION` and `PACKAGES` in [the CLI](../tools/gtamods.py). The CLI verifies both archives against their pinned SHA-256 hashes before extraction.

## Project selection

Run `python -I -B -X utf8 tools/gtamods.py discover --json` without the SDK to list short project IDs in a JSON array. Discovery checks every immediate directory under [mods/](../mods/README.md), including DevTools and NightshiftLab. A malformed project fails discovery. New projects need no workflow edits. The workflow adds Hello, Interaction and PhoneNotes by their explicit example paths. Archived projects stay outside this set.

| Trigger | Offline coverage |
| --- | --- |
| Pull request or manual run outside `main` | Check project layouts, then build and package Luau projects including a fresh Luau template. The log identifies deferred native projects. |
| Push to `main` or manual run on `main` | Also generate [C++ and hybrid templates](native.md) in the disposable checkout and test every native project. NightshiftLab uses its dedicated CTest and staging procedure. |

Trusted runs on `main` also provision the SHA-256-pinned, portable Inno Setup 7 compiler in runner temp and run `python -I -B -X utf8 -m unittest discover -s apps/Kamovice/setup -q`. The [component checks](../apps/Kamovice/setup/test_components.py) compile each desktop feature separately and exercise a library retry without WPF. The suite also compiles Kamovice and tests headless catalog generation with synthetic indexes. [Installer tests](../apps/Kamovice/setup/test_setup.py) exercise the native wizard, backup, repair, recovery and uninstall with synthetic files. The shortcut test redirects links into a temporary directory and disables Windows registration. The release installer and real archive checks remain separate.

Review native sources and build scripts before merging into `main`. CMake and the SDK host execute project code. A pull request pass leaves native builds and their ZIPs unverified. The job runs on a GitHub-hosted runner with read-only repository access, no persisted checkout credentials and no project secrets. It uploads no artifacts and never starts the game.

## Reproduce the trusted checks

Use a reviewed, disposable checkout. Follow [first setup](development.md#first-setup) with a short external `GTAMODS_HOME` to leave room for MSVC paths. Save the following as a PowerShell 7 script outside the checkout and run it from the checkout root. The three `new` calls create projects under `mods/`.

```powershell
python -I -B -X utf8 tools/check_tree.py
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
python -I -B -X utf8 -m unittest discover -s tools/tests -q
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
foreach ($kind in 'luau', 'cpp', 'hybrid') {
    python -I -B -X utf8 tools/gtamods.py new "CiDemo_$kind" --kind $kind
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
$catalog = python -I -B -X utf8 tools/gtamods.py discover --json
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$examples = @('examples/Hello', 'examples/Interaction', 'examples/PhoneNotes')
foreach ($project in $examples + @($catalog | ConvertFrom-Json)) {
    $result = python -I -B -X utf8 tools/gtamods.py build $project --json
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $run = ($result | ConvertFrom-Json -AsHashtable).projects[$project].run
    if (!$run) { throw "Missing tested run for $project" }
    python -I -B -X utf8 tools/gtamods.py package "$run"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
```

Each build creates a fresh run. The workflow passes that exact run to `package`, which checks the extracted ZIP with minimal test support. A failed build or ZIP check stops the sequence and preserves the command's exit code. The default `test` command still runs the four platform projects for quick local checks.
