# C++ and hybrid mods

Follow [first setup](development.md#first-setup) to verify both VISE 0.9.5 archives.
Install Visual Studio with MSVC for x64, the Windows SDK and CMake 3.24 or newer
with support for your Visual Studio version. The commands below run offline in
PowerShell at the repository root.

After an upgrade, run `setup` with both new archives and rebuild each plugin.
The CLI uses `vendor/VISE-Developer-SDK-0.9.5-windows-x64` under `GTAMODS_HOME`
for both CMake and the SDK host. Earlier SDK installations can stay in place.

## Windows paths

The CLI keeps CMake files in the run's `build/` directory when the path is
short. For long paths it uses a unique folder in the system temporary
directory to leave room for MSBuild FileTracker. It removes that folder
after staging or on failure. Logs and staged files stay in the run under
`GTAMODS_HOME`.

If the temporary path is also long or the build reports `FTK1011`, set
`GTAMODS_BUILD_ROOT` to an existing short, writable folder outside the
checkout. The CLI creates a fresh temporary subdirectory there for each
native build. Long SDK or source paths may still require a shorter
`GTAMODS_HOME` or checkout path.

The CLI writes redirected output and errors in UTF-8 so PowerShell 7 can
capture paths containing characters outside the Windows code page.

## Create and test a plugin

```powershell
python -I -B tools\gtamods.py new Counter --kind cpp
python -I -B tools\gtamods.py test Counter
```

Edit `mods/Counter/native/plugin.cpp` to change the plugin. The starter checks host
compatibility, registers a script tick, logs the first two ticks and unregisters
on shutdown. It makes no game calls. Its CMake project links the C++20 headers
from the verified SDK. Keep the output name equal to the project folder name.

## Add a Luau entry point

Create a separate project with both components in one stage.

```powershell
python -I -B tools\gtamods.py new CounterUI --kind hybrid
python -I -B tools\gtamods.py test CounterUI
```

Within `mods/CounterUI/`, the hybrid starter provides `native/`, `scripts/CounterUI.luau` and
`tests/CounterUI.test.luau`. Edit the script and its startup test together.
See [shared modules](../shared/README.md) to add reusable Luau code.
The native host and Luau runner exercise the two components independently.
The template does not connect the two runtimes or test in-game interactions.

## Read the results

Use Graphify to trace the build and host path. If plugin identity, loading or a crash remains unclear, follow the [optional REA investigation](analysis.md#when-to-use-rea) with the exact staged ASI.

Only test trusted sources. Both CMake and the resulting native plugin execute
locally with your user permissions. The generated `gtamods.json` declares
schema [`gtamods.project.v2`](manifests.md) and kind `cpp` or `hybrid`. This file opts the
project into the native build. A `CMakeLists.txt` alone does not. Nightshift
keeps its own [build and staging procedure](../mods/NightshiftLab/README.md#build-and-stage).

The generated manifest lists `plugins/<name>.asi`. A hybrid also lists Luau files. After a successful build, `package` extracts the ZIP and runs the SDK host again against that plugin. Keep the original sources and tests available.

Use the fresh run directory printed by `test` or `build`. Check `configure.log`
and `build.log` for the x64 Release build. The SDK host loads the copy in
`stage/plugins/<name>.asi`. The plugin hash must remain unchanged during the
test. For `Counter`, the required messages in `native.log` are

```text
[Counter] native init
[Counter] native tick
[Counter] native tick
[Counter] native shutdown
VISE SDK host finished.
```

Keep the four lifecycle markers when adding behavior. A missing, reordered or
extra lifecycle marker fails the check. For a hybrid mod, also inspect
`validate.log` and `luau.json` for the staged scripts. Use the complete
passing run with [packaging and isolated profiles](profiles.md). The offline
check does not install a plugin, launch the game or verify gameplay.
