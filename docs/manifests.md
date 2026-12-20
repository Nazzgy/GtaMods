# Project manifests and ZIPs

Create a project with `python -I -B tools/gtamods.py new Counter --author "Example team" --version 0.1.0`. The generator writes `mods/Counter/gtamods.json`. Set a public author credit and a three-part numeric version. The default credit is `GtaMods contributors`. Keep the directory name and `name` identical.

## Add a dependency and a setting

For a Luau counter that calls `require("math_helpers")` and ships a default setting, create `mods/Counter/scripts/assets/Counter/settings.json` with `{"enabled":true}`. Use this manifest.

```json
{
  "schema": "gtamods.project.v2",
  "name": "Counter",
  "kind": "luau",
  "version": "0.1.0",
  "author": "Example team",
  "compatibility": {
    "game": "1.0.2.1",
    "vodka": "0.8.1",
    "vise": "0.9.1"
  },
  "dependencies": {
    "shared": [],
    "vise": ["math_helpers"]
  },
  "files": [
    "scripts/Counter.luau",
    "scripts/assets/Counter/settings.json"
  ]
}
```

```powershell
$build = python -I -B -X utf8 tools/gtamods.py build Counter --json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
$run = $build.projects.Counter.run
(Get-Content -Raw "$run/tested.json" | ConvertFrom-Json).manifest
python -I -B -X utf8 tools/gtamods.py package "$run"
```

The CLI copies the declared library from the verified VISE 0.9.1 bundle and includes its VISE and Luau licenses. The isolated profile already owns those licenses. The asset is a packaged default. Your code still needs to read it using a supported runtime API. Verify actual rendering, playback or configuration changes separately.

## Choose what ships

| Input | Rule |
| --- | --- |
| `scripts/*.luau` | The generator's only wildcard selects immediate entry scripts. Replace it with exact file names to lock the entry list. |
| `scripts/lib/helper.luau` | List each project library explicitly in `files`. Use a project-specific prefix to avoid collisions. |
| `dependencies.shared` | List [shared modules](../shared/README.md) by name, e.g. `"gm_snapshot"`. An optional `shared.txt` adds names, one per line. Declare each dependency only once, including dependencies of other modules. |
| `dependencies.vise` | List required flat Luau libraries from the pinned bundle without extensions. Include transitive dependencies. No downloads occur during resolution. |
| `scripts/assets/Counter/` | List each public JSON, PNG, WAV or TTF file under this project's own directory. The CLI parses UTF-8 JSON and checks binary signatures. Verify the content, distribution rights and runtime support yourself. |
| `plugins/Counter.asi` | Required for `cpp` and `hybrid`. Build from [reviewed native sources](native.md). A pure C++ project ships only its own plugin. |
| `tests/` | Test files stay outside the runtime tree. Keep `vise_test` imports here. |

Use literal module names in `require("name")`. Runtime imports must resolve inside the package, including imports in libraries. Aliases, dynamic module names and imports of the test harness are rejected by the static checks. Avoid constructing imports indirectly. Exercise optional code paths in tests.

Keep personal configuration, test modules, logs, screenshots, saved state and experimental files out of `scripts/`. Unexpected paths, ignored inputs and conflicting names stop a build. See the [Git checks](../tools/check_tree.py). The DevTools probe, Interaction entry, Nightshift entry, default seed and companion plugin have reserved owners.

## What a successful package proves

1. `build` validates the stage with a real `scripts/lib/` directory even when empty. The only extra Luau module available to tests is `vise_test`. The CLI compares file hashes before validation, after validation and after the host returns.
2. `tested.json` records the resolved manifest, exact staged file hashes and test inventory. Keep the complete run in the current tool home's `runs/`. Rebuild when sources or tests change.
3. `package` checks the receipt, creates deterministic ZIP bytes, extracts them in a fresh directory, checks every member and reruns the hosts before saving the ZIP. A native package runs code again. Only package trusted projects. Nightshift uses its own CTest build and allowlist, then retests the extracted Luau files. Its companion plugin has a separate integration contract.
4. `deploy` selects the tested runtime files and records every owner, including consumers of already installed libraries. See [conflicts, updates and rollback](profiles.md#build-and-preview). Use [offline CI](ci.md) to reproduce project discovery.

The manifest and tests stay with the sources and local receipt. The ZIP contains the runtime add-on. Changes to metadata alone can update deployment history while leaving the ZIP identical.

## Existing projects

For VISE 0.9.1 set `compatibility.vise` to `"0.9.1"` and rebuild. Keep the project's own `version` independent of the runtime version. Old test receipts with a different target fail the manifest check.

### Package formats in VISE 0.9.1

GtaMods continues to produce add-ons with runtime-relative `scripts/`, `plugins/` and license paths. Existing mods share `scripts/lib/`, and deployment verifies each consumer's hashes. The local `gtamods.json` is a build manifest.

[VISE 0.9.1](https://github.com/letilav0/VISE/releases/tag/v0.9.1) also introduces a separate one-folder format under `packages/<id>/vise.mod.json`. Its schema is `vise.mod.v1`. A single entry script uses `require("@/core")` for a package-local module. Bare imports still resolve the shared library directory. Packaged assets use `@/assets/...`. The upstream SDK README describes discovery and storage identity. Avoid installing both layouts for the same project. Moving an existing ZIP under `packages/` would leave imports, entry selection and storage unchecked. The current GtaMods validator, installer and ZIP tests cover the existing flat layout.

Markerless Luau projects and `gtamods.project.v1` native markers retain their legacy script layout. They cannot opt into assets by dropping a file into the tree. For migration, copy the generated structure above, list the local runtime files, and use `kind` and the named ASI appropriate to the project. A native folder requires an explicit native kind. Rebuild older runs before packaging so they include the test inventory. [Earlier profile journals](profiles.md#migrate-an-older-profile) require a separate ownership check.
