"""GtaMods offline checks and isolated VODKA playtests for Windows x64."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import zipfile

# Local helpers must remain importable with Python's isolated (-I) mode.
sys.path.insert(0, str(Path(__file__).resolve().parent))
if __name__ == "__main__":
    sys.modules["gtamods"] = sys.modules[__name__]

ROOT = Path(__file__).resolve().parents[1]
LAB = ROOT / "mods" / "NightshiftLab"
PLATFORM_PROJECTS = ("examples/Hello", "DevTools", "examples/Interaction", "examples/PhoneNotes")
VISE_VERSION = "0.9.1"
# The upstream SDK keeps the same internal directory across releases.
# Give each verified extraction its own path so upgrades never mix toolchains.
SDK_ROOT = "VISE-Offline-Luau-0.1.0-windows-x64"
SDK = f"VISE-Developer-SDK-{VISE_VERSION}-windows-x64"
BUNDLE = f"VISE-Runner-Bundle-{VISE_VERSION}-windows-x64"
RUNNER_ZIP = BUNDLE + ".zip"
PACKAGES = {
    SDK + ".zip": ("5412384cb9d5873837d8aa7b6e533c3eb73e2d8c6ee9ea43adc5b8ba2566965a", SDK),
    RUNNER_ZIP: ("22237d6acde43eb4e04fc2fcad8d23ce2191569620d764fead37f52ffe84a0b9", BUNDLE),
}
PY = [sys.executable, "-I", "-B", "-X", "utf8"]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def external(path):
    path = Path(path).expanduser().resolve()
    require(not path.is_relative_to(ROOT), f"Choose a location outside the checkout: {path}")
    return path


def configured_path(value):
    """Resolve environment overrides from this checkout, independent of the caller's cwd."""
    path = Path(value).expanduser()
    require(not path.anchor or path.is_absolute(), "Use a full path or a checkout-relative path")
    return (ROOT / path).resolve()


def tool_home():
    override = os.environ.get("GTAMODS_HOME")
    return external(configured_path(override) if override else ROOT.with_name(ROOT.name + ".local"))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def dependencies(home, source=None):
    """Use only the two pinned VISE archives. Never overwrite an existing installation."""
    for name, (expected, folder) in PACKAGES.items():
        archive_root = SDK_ROOT if folder == SDK else folder
        archive = external(home / "downloads" / name)
        vendor = external(home / "vendor")
        dest = external(vendor / folder)
        require(dest.parent == vendor, "Unexpected dependency directory link")
        if source is not None and not archive.exists():
            src = source / name
            require(digest(src) == expected, f"Unexpected SHA-256: {src}")
            archive.parent.mkdir(parents=True, exist_ok=True)
            with archive.open("xb") as out, src.open("rb") as inp:
                shutil.copyfileobj(inp, out)
        require(archive.is_file(), f"Missing {archive}. Run setup --from-dir <ZIP directory>.")
        require(digest(archive) == expected, f"Unexpected SHA-256: {archive}")
        with zipfile.ZipFile(archive) as z:
            require(all(item.filename.startswith(archive_root + "/") and
                        ".." not in Path(item.filename).parts for item in z.infolist()),
                    f"Unexpected archive layout: {archive}")
            if source is not None and not dest.exists():
                vendor.mkdir(parents=True, exist_ok=True)
                with tempfile.TemporaryDirectory(dir=vendor) as tmp:
                    z.extractall(tmp)
                    (Path(tmp) / archive_root).rename(dest)
            known = set()
            for item in z.infolist():
                if item.is_dir():
                    continue
                actual = dest / item.filename.removeprefix(archive_root + "/")
                require(actual.resolve().is_relative_to(dest), f"Unexpected path: {actual}")
                require(actual.read_bytes() == z.read(item), f"Changed VISE file: {actual}")
                known.add(actual)
            for path in dest.rglob("*"):
                require(not path.is_symlink() and (path.is_dir() or path in known),
                        f"Unexpected VISE file: {path}")
    print(f"VISE {VISE_VERSION} verified | {home}", flush=True)


def cmake_tools():
    """Prefer the CMake shipped with the installed VS, including VS 2026."""
    vswhere = Path(os.environ.get("ProgramFiles(x86)", "")) / "Microsoft Visual Studio/Installer/vswhere.exe"
    candidates = []
    if vswhere.is_file():
        paths = subprocess.check_output([
            vswhere, "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
            "-find", r"Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe",
            "-utf8"], encoding="utf-8-sig")
        candidates.extend(Path(p) for p in paths.splitlines() if p)
    if fallback := shutil.which("cmake"):
        candidates.append(Path(fallback))
    for cmake in candidates:
        ctest = cmake.with_name("ctest.exe")
        if cmake.is_file() and ctest.is_file():
            return cmake, ctest
    raise ValueError("Install Visual Studio x64 C++ tools, a Windows SDK and CMake with CTest.")


def run(command, log):
    with log.open("wb") as out:
        proc = subprocess.run(command, cwd=ROOT, stdout=out, stderr=subprocess.STDOUT)
    if proc.returncode:
        print(log.read_text(encoding="utf-8", errors="replace")[-2000:], file=sys.stderr)
        print(f"Failed ({proc.returncode}): {log}", file=sys.stderr)
        if (log.parent / "luau.json").is_file():
            print(f"Test details: {log.parent / 'luau.json'}", file=sys.stderr)
        raise SystemExit(proc.returncode)


def build_stage(home, work):
    from local_windows import native_build
    with native_build(work) as build:
        return _build_stage(home, work, build)


def _build_stage(home, work, build):
    cmake, ctest = cmake_tools()
    sdk = home / "vendor" / SDK
    run([cmake, "-S", LAB / "native", "-B", build, "-A", "x64", "-DBUILD_TESTING=ON",
         f"-DVISE_SDK={sdk}", f"-DVISE_INCLUDE={sdk / 'include'}"], work / "configure.log")
    # Match the template build. Additional MSBuild workers can stall in isolated Windows sessions.
    run([cmake, "--build", build, "--config", "Release", "--parallel", "1"], work / "build.log")
    run([ctest, "--test-dir", build, "-C", "Release", "--output-on-failure", "--no-tests=error"],
        work / "ctest.log")
    print("NightshiftPocket | CTest passed", flush=True)
    stage = work / "stage"
    run([*PY, LAB / "tools/stage.py", home / "downloads" / RUNNER_ZIP, stage,
         "--pocket", build / "Release/NightshiftPocket.asi"], work / "stage.log")
    stage_files(stage)
    require({p.name for p in (stage / "plugins").glob("*.asi")} ==
            {"NightshiftPocket.asi", "vise-luau.asi"}, "Unexpected staged plugins")
    require([p.name for p in (stage / "scripts").glob("*.luau")] == ["NightshiftLab.luau"],
            "Unexpected staged entry point")
    return stage / "scripts"


def check_luau(home, mod, work):
    """Run the same minimal host on a build stage and a fresh ZIP extraction."""
    from local_profiles import inventory
    sdk = home / "vendor" / SDK
    kit = home / "vendor" / BUNDLE
    natives = kit / "profiles/natives.1.0.2.1.json"
    stage = work / "stage"
    scripts = stage / "scripts"
    # The VISE validator only checks missing imports when this directory exists.
    (scripts / "lib").mkdir(exist_ok=True)
    before = inventory(stage)
    support = work / "harness"
    support.mkdir()
    shutil.copyfile(kit / "scripts/lib/vise_test.luau", support / "vise_test.luau")
    from local_manifest import check_imports
    validator = kit / "tools/validate-luau-scripts.py"
    check_imports(scripts, validator)
    run([*PY, validator, "--natives", natives,
         "--patches", kit / "tools/ragetools-pr-patches.json", "--strict", "--check", scripts],
        work / "validate.log")
    print((work / "validate.log").read_text(encoding="utf-8", errors="replace").strip(), flush=True)
    require(inventory(stage) == before, "Staged files changed during validation")
    report = work / "luau.json"
    run([sdk / "bin/vise-mod-test.exe", scripts, "--tests", mod / "tests",
         "--lib", support, "--natives", natives, "--plugin", kit / "plugins/vise-luau.asi",
         "--seconds", "6", "--json", report], work / "test.log")
    require(inventory(stage) == before, "Staged files changed during the host test")
    result = json.loads(report.read_text(encoding="utf-8-sig"))
    require(result["schema"] == "vise.mod_test_report.v1" and result["failed"] == 0
            and result["passed"] > 0, f"Missing or failed Luau tests: {report}")
    expected = {p.resolve() for p in (mod / "tests").rglob("*.test.luau")}
    actual = {Path(f["file"]).resolve() for f in result["files"] if f["passed"] > 0}
    require(expected == actual, f"Test discovery mismatch: {expected ^ actual}")
    print(f'{mod.name} | {result["passed"]} passed, 0 failed | test files: {len(actual)}', flush=True)
    return result["passed"]


def project_id(mod):
    """Keep receipt IDs, JSON keys and existing packages independent of the source layout."""
    relative = mod.relative_to(ROOT)
    if len(relative.parts) == 2 and relative.parts[0] == "mods":
        return relative.name
    return relative.as_posix()


def test_mod(home, mod):
    import local_manifest
    import local_native
    from local_package import _members
    from local_profiles import inventory, save
    validate_project(mod)
    kind = local_native.project_kind(mod) if mod != LAB else None
    manifest = (local_manifest.nightshift() if mod == LAB
                else local_manifest.resolve(mod, kind or "luau"))
    run_root = external(home / "runs")
    run_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=mod.name + "-", dir=run_root))
    print(f"{mod.name} | {work}", flush=True)
    record = {"schema": "gtamods.test.v1", "mod": project_id(mod), "manifest": manifest, "passed": 0}
    if kind:
        plugin = local_native.build_native(home, mod, work)
        record.update(kind=kind, native_sha256=digest(plugin), passed=1)
    stage = work / "stage"
    if mod == LAB:
        build_stage(home, work)
    else:
        local_manifest.stage(home, mod, stage, manifest)
    record["files"] = inventory(stage)
    if kind != "cpp":
        record["tests"] = inventory(mod / "tests")
        record["passed"] += check_luau(home, mod, work)
        require(inventory(mod / "tests") == record["tests"], "Test files changed during the run")
    _members(record)
    require(inventory(stage) == record["files"], "Staged files changed during testing")
    save(work / "tested.json", record)
    return work


def resolve_mod(name):
    from local_profiles import child
    path = Path(name)
    if path.is_absolute():
        path = path.relative_to(ROOT)
    if len(path.parts) == 1:
        path = Path("mods") / path
    require(len(path.parts) == 2 and path.parts[0] in ("mods", "examples")
            and ".." not in path.parts and not path.anchor,
            "Choose a mod name, mods/<name> or examples/<name>")
    mod = child(ROOT, *path.parts).resolve()
    validate_project(mod)
    return mod


def validate_project(mod: Path):
    from local_native import project_kind
    kind = project_kind(mod) if mod != LAB else None
    require(mod == LAB or kind or not (mod / "native").exists(),
            f"Native sources require a C++ or hybrid project manifest: {mod}")
    if kind or mod == LAB:
        require((mod / "native/CMakeLists.txt").is_file(), f"Missing native project in {mod}")
    if kind != "cpp":
        require(any((mod / "scripts").glob("*.luau")) and any((mod / "tests").rglob("*.test.luau")),
                f"Missing scripts or tests in {mod}")


def required_files():
    """Derive the expected inventory from the same checkout as the staging tool."""
    bundled = runpy.run_path(str(LAB / "tools/stage.py"))["FILES"]
    required = {*bundled, "plugins/NightshiftPocket.asi", "licenses/KEROSENE-LICENSE.txt",
                "scripts/NightshiftLab.luau", "scripts/lib/ns_seed.luau", "vise.ini"}
    required.update(p.relative_to(LAB).as_posix() for p in (LAB / "scripts/lib").glob("ns_*.luau"))
    return required


def stage_files(stage):
    required = required_files()
    for path in sorted(required):
        require((stage / path).is_file() and (stage / path).stat().st_size,
                f"Incomplete stage: missing or empty {path}")
    return sorted(required - {"vise.ini"})


def compare_stage(stage, target, home=None):
    """Include obsolete paths only when the managed runner has ownership history."""
    obsolete = set()
    require((target / "vodka.exe").is_file(), "Expected the folder containing vodka.exe")
    require(not stage.samefile(target), "The staging tree and runner must be different")
    if home is not None and (stage.parent / "tested.json").exists():
        from foundation_cli import receipt
        from local_package import _members
        verified, record = receipt(home, stage.parent)
        require(verified.samefile(stage), "Select the stage belonging to this test run")
        names = stage_files(stage) if record["mod"] == "NightshiftLab" else sorted(_members(record))
        profile = target.resolve().parent
        if target.name == "runner" and profile.parent == home / "profiles":
            from local_deploy import deployed_projects
            active = deployed_projects(profile).get(record["mod"], {})
            obsolete = active.keys() - set(names)
    else:
        # Support the standalone Nightshift staging script, which predates receipts.
        require((stage / "plugins/NightshiftPocket.asi").is_file(), "Expected a tested stage directory")
        names = stage_files(stage)
    issues = {name: "obsolete" for name in sorted(obsolete)}
    checked = len(obsolete)
    for name in names:
        original, rel = stage / name, Path(name)
        live = target / rel
        if not live.is_file():
            parked = [live.parent / ".disabled" / live.name, Path(str(live) + ".off"),
                      Path(str(live) + ".disabled")]
            issues[rel.as_posix()] = "disabled" if any(p.is_file() for p in parked) else "missing"
        elif rel.as_posix() != "scripts/lib/ns_seed.luau" and digest(original) != digest(live):
            issues[rel.as_posix()] = "different"
        checked += 1
    return {"checked": checked, "issues": issues}


def inspect_log(path):
    """Report only known markers, never raw log lines or save data."""
    return inspect_log_text(path.read_text(encoding="utf-8-sig", errors="replace"))


def inspect_log_text(text):
    marker = "[INFO] vise_core bootstrap started;"
    current = text[text.rfind(marker):] if marker in text else ""
    fields = {
        "vise": f"bootstrap started; version={VISE_VERSION};",
        "target": "matched target image: build='1.0.2.1'",
        "luau": "[INFO] loaded plugin 'vise-luau.asi'",
        "pocket": "Nightshift Pocket 0.4.1 ready",
        "entry": "Nightshift 0.4 | script loaded",
    }
    result = {k: v in current for k, v in fields.items()}
    result["vise"] = current.startswith(f"{marker} version={VISE_VERSION};")
    luau_stop = current.rfind("unloaded plugin 'vise-luau.asi'")
    pocket_stop = current.rfind("unloaded plugin 'NightshiftPocket.asi'")
    result["luau"] = current.rfind(fields["luau"]) > luau_stop
    result["pocket"] = current.rfind(fields["pocket"]) > pocket_stop
    # A previous script instance or save must never satisfy this instance.
    last_entry = current.rfind(fields["entry"])
    result["entry"] = last_entry > max(luau_stop, pocket_stop)
    states = ("player and save ready", "waiting for player", "save unavailable:")
    ready, waiting, unavailable = (current.rfind("Nightshift 0.4 | " + s) for s in states)
    result["player_ready"] = ready > max(last_entry, waiting, unavailable) and result["entry"]
    result["tick_errors"] = current.count("Nightshift 0.4 | tick error:")
    result["errors"] = current.count("[ERROR]") + current.count("[FATAL]")
    result["passed"] = all(result[k] for k in fields) and result["player_ready"] and not (
        result["errors"] or result["tick_errors"])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("setup", help="Import verified local ZIPs").add_argument("--from-dir", type=Path, required=True)
    commands.add_parser("verify", help="Verify both ZIPs and extracted files")
    commands.add_parser("discover", help="List projects in mods/ without running them").add_argument(
        "--json", action="store_true", help="Return a JSON list of project names")
    commands.add_parser("find", help="Search the offline native catalog").add_argument("query")
    logs = commands.add_parser("check-log", help="Check a VISE startup log without launching a game")
    logs.add_argument("path", type=Path)
    logs.add_argument("--scope", choices=("luau", "nightshift"), default="nightshift",
                      help="Luau checks the VISE runtime only. Default: nightshift for compatibility")
    compare = commands.add_parser("compare", help="Compare a tested stage against a runner, read only")
    compare.add_argument("stage", type=Path)
    compare.add_argument("runner", type=Path)
    import foundation_cli
    foundation_cli.register(commands)
    args = parser.parse_args()
    if args.action == "discover":
        from local_discovery import discover
        names = discover(ROOT)
        print(json.dumps(names) if args.json else "\n".join(names))
        return 0
    home = tool_home()
    if args.action == "compare":
        info = compare_stage(args.stage.resolve(strict=True), args.runner, home)
        print(json.dumps(info, indent=2))
        return 1 if info["issues"] else 0
    if args.action == "check-log":
        status = inspect_log(args.path)
        if args.scope == "luau":
            status = {key: status[key] for key in ("vise", "target", "luau", "errors")}
            status["passed"] = all(status[k] for k in ("vise", "target", "luau")) and not status["errors"]
        print(json.dumps(status))
        return 0 if status["passed"] else 1

    if hasattr(args, "handler"):
        return args.handler(home, args)
    dependencies(home, args.from_dir if args.action == "setup" else None)
    if args.action == "find":
        bundle = home / "vendor" / BUNDLE
        return subprocess.run([*PY, bundle / "tools/vise-manage.py", "lookup", "--kind", "native",
                               "--repo", bundle, args.query]).returncode
    return 0


if __name__ == "__main__":
    from local_windows import configure_stdio
    configure_stdio()
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, zipfile.BadZipFile, subprocess.CalledProcessError) as err:
        print(f"Error: {err}", file=sys.stderr)
        sys.exit(2)
