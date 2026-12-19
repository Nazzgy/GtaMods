"""Generate and test trusted Windows x64 VISE plugins with the offline SDK."""
from pathlib import Path

import gtamods as gm
import local_package
from local_profiles import child, load, plain, save


SCHEMA = "gtamods.project.v1"
KINDS = ("cpp", "hybrid")
TEMPLATES = Path(__file__).resolve().parent / "templates" / "native"


def check_name(name: str):
    local_package._check_name(name)
    gm.require(name.casefold() not in ("vise-luau", "nightshiftpocket", "nightshiftlab"),
               f"Reserved native project name: {name}")


def project_kind(mod: Path) -> str | None:
    """Only explicit projects opt in to CMake and native code execution."""
    try:
        marker = plain(mod / "gtamods.json")
    except FileNotFoundError:
        return None
    data = load(marker)
    gm.require(isinstance(data, dict) and set(data) == {"schema", "kind"}
               and data["schema"] == SCHEMA and data["kind"] in KINDS,
               f"Invalid native project marker: {marker}")
    check_name(mod.name)
    return data["kind"]


def new_project(root: Path, name: str, kind: str) -> Path:
    gm.require(kind in KINDS, f"Unknown native project kind: {kind}")
    check_name(name)
    if kind == "hybrid":
        project = local_package.new_mod(root, name)
    else:
        gm.require(all(p.name.casefold() != name.casefold() for p in root.iterdir()),
                   f"Project path already exists: {name}")
        project = root / name
        project.mkdir()
    native = project / "native"
    native.mkdir()
    for file in ("CMakeLists.txt", "plugin.cpp"):
        source = (TEMPLATES / (file + ".in")).read_text(encoding="utf-8")
        with (native / file).open("x", encoding="utf-8", newline="\n") as out:
            out.write(source.replace("@NAME@", name))
    with (project / "README.md").open("a", encoding="utf-8", newline="\n") as out:
        out.write("\n## Native plugin\n" if kind == "hybrid" else f"# {name}\n")
        out.write(f"""
The [C++20 plugin](native/plugin.cpp) logs startup, two ticks and shutdown.
It targets VISE 0.9.0, GTA VI 1.0.2.1 offline story mode and Windows x64.
See [native development](../docs/native.md) for prerequisites and test limits.
Run `python -I -B tools/gtamods.py test {name}` from the repository root.
""")
    save(project / "gtamods.json", {"schema": SCHEMA, "kind": kind})
    return project


def build_native(home: Path, mod: Path, work: Path) -> Path:
    """Use the verified SDK and a fresh external run directory supplied by the CLI."""
    gm.require(project_kind(mod) in KINDS, f"Missing native project marker in {mod}")
    native = plain(child(mod, "native"))
    plain(child(native, "CMakeLists.txt"))
    sdk = home / "vendor" / gm.SDK
    work = gm.external(work)
    build = work / "build"
    build.mkdir()
    cmake, _ = gm.cmake_tools()
    gm.run([cmake, "-S", native, "-B", build, "-A", "x64", f"-DVISE_SDK={sdk}"],
           work / "configure.log")
    gm.run([cmake, "--build", build, "--config", "Release", "--parallel", "1"], work / "build.log")

    filename = mod.name + ".asi"
    binary = plain(child(build, "Release", filename))
    gm.require(binary.stat().st_size, f"Empty native plugin: {binary}")
    plugins = child(work, "stage", "plugins")
    plugins.mkdir(parents=True)
    staged = plugins / filename
    with staged.open("xb") as out:
        out.write(binary.read_bytes())
    expected = gm.digest(staged)
    log = work / "native.log"
    gm.run([sdk / "bin/vise-sdk-host.exe", staged], log)
    gm.require(gm.digest(plain(staged)) == expected, "Native plugin changed during the host test")
    _check_host(log, mod.name)
    print(f"{mod.name} | VISE SDK host passed", flush=True)
    return staged


def _check_host(log: Path, name: str):
    messages = log.read_text(encoding="utf-8-sig", errors="replace").splitlines()
    prefix = f"[{name}] native "
    events = [line.removeprefix(prefix) for line in messages if line.startswith(prefix)]
    gm.require(events == ["init", "tick", "tick", "shutdown"]
               and messages[-1] == "VISE SDK host finished.", f"Unexpected native lifecycle: {log}")
