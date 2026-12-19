"""GtaMods offline checks and isolated VODKA playtests for Windows x64."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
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
SDK = "VISE-Offline-Luau-0.1.0-windows-x64"
BUNDLE = "VISE-Runner-Bundle-0.9.0-windows-x64"
RUNNER_ZIP = BUNDLE + ".zip"
PACKAGES = {
    "VISE-Developer-SDK-0.9.0-windows-x64.zip":
        ("73152866cdb28d1845d303e8c92a604b04324360e3615a33dac24361ce1b7007", SDK),
    RUNNER_ZIP: ("267dc614118ade7307a99246eaee01c975920d6eba5134f08eb2efddff7bce6d", BUNDLE),
}
PY = [sys.executable, "-I", "-B"]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def external(path):
    path = Path(path).expanduser().resolve()
    require(not path.is_relative_to(ROOT), f"Choose a location outside the checkout: {path}")
    return path


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def dependencies(home, source=None):
    """Use only the two pinned VISE archives. Never overwrite an existing installation."""
    for name, (expected, folder) in PACKAGES.items():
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
            if source is not None and not dest.exists():
                vendor.mkdir(parents=True, exist_ok=True)
                with tempfile.TemporaryDirectory(dir=vendor) as tmp:
                    z.extractall(tmp)
                    (Path(tmp) / folder).rename(dest)
            known = set()
            for item in z.infolist():
                if item.is_dir():
                    continue
                actual = vendor / item.filename
                require(actual.resolve().is_relative_to(dest), f"Unexpected path: {actual}")
                require(actual.read_bytes() == z.read(item), f"Changed VISE file: {actual}")
                known.add(actual)
            for path in dest.rglob("*"):
                require(not path.is_symlink() and (path.is_dir() or path in known),
                        f"Unexpected VISE file: {path}")
    print(f"VISE 0.9.0 verified | {home}", flush=True)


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
    cmake, ctest = cmake_tools()
    sdk = home / "vendor" / SDK
    build = work / "build"
    run([cmake, "-S", LAB / "native", "-B", build, "-A", "x64", "-DBUILD_TESTING=ON",
         f"-DVISE_SDK={sdk}", f"-DVISE_INCLUDE={sdk / 'include'}"], work / "configure.log")
    run([cmake, "--build", build, "--config", "Release", "--parallel", "2"], work / "build.log")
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


def stage_shared(mod, scripts):
    manifest = mod / "shared.txt"
    if not manifest.exists():
        return
    from local_profiles import plain, child
    for line in plain(manifest).read_text(encoding="utf-8-sig").splitlines():
        name = line.strip()
        if not name or name.startswith("#"):
            continue
        require(re.fullmatch(r"gm_[a-z0-9_]+", name), f"Invalid shared module name: {name}")
        source = plain(child(ROOT, "shared", "luau", name + ".luau"))
        target = scripts / "lib" / source.name
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("xb") as out:
            out.write(source.read_bytes())


def _test_luau(home, mod, work):
    sdk = home / "vendor" / SDK
    kit = home / "vendor" / BUNDLE
    natives = kit / "profiles/natives.1.0.2.1.json"
    if mod == LAB:
        scripts = build_stage(home, work)
    else:
        from local_profiles import tree
        scripts = work / "stage" / "scripts"
        for src in tree(mod / "scripts"):
            if src.suffix == ".luau":
                target = scripts / src.relative_to(mod / "scripts")
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, target)
        stage_shared(mod, scripts)
    run([*PY, kit / "tools/validate-luau-scripts.py", "--natives", natives,
         "--patches", kit / "tools/ragetools-pr-patches.json", "--strict", "--check", scripts],
        work / "validate.log")
    print((work / "validate.log").read_text(encoding="utf-8", errors="replace").strip(), flush=True)
    report = work / "luau.json"
    run([sdk / "bin/vise-mod-test.exe", scripts, "--tests", mod / "tests",
         "--lib", kit / "scripts/lib", "--natives", natives, "--plugin", kit / "plugins/vise-luau.asi",
         "--seconds", "6", "--json", report], work / "test.log")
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
    import local_native
    from local_profiles import inventory, save
    kind = local_native.project_kind(mod) if mod != LAB else None
    run_root = external(home / "runs")
    run_root.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=mod.name + "-", dir=run_root))
    print(f"{mod.name} | {work}", flush=True)
    record = {
        "schema": "gtamods.test.v1", "mod": project_id(mod),
        "passed": 0,
    }
    if kind:
        plugin = local_native.build_native(home, mod, work)
        record.update(kind=kind, native_sha256=digest(plugin), passed=1)
    if kind != "cpp":
        record["passed"] += _test_luau(home, mod, work)
    record["files"] = inventory(work / "stage")
    if mod != LAB:
        from local_package import _members
        _members(record)
    save(work / "tested.json", record)
    return work


def resolve_mod(name):
    from local_native import project_kind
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
    kind = project_kind(mod) if mod != LAB else None
    if kind:
        require((mod / "native/CMakeLists.txt").is_file(), f"Missing native project in {mod}")
    if kind != "cpp":
        require(any((mod / "scripts").glob("*.luau")) and any((mod / "tests").rglob("*.test.luau")),
                f"Missing scripts or tests in {mod}")
    return mod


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
    """Compare required files only. Do not copy, print private content or replace config."""
    require((target / "vodka.exe").is_file(), "Expected the folder containing vodka.exe")
    require(not stage.samefile(target), "The staging tree and runner must be different")
    if home is not None and (stage.parent / "tested.json").exists():
        from foundation_cli import receipt
        from local_package import _members
        verified, record = receipt(home, stage.parent)
        require(verified.samefile(stage), "Select the stage belonging to this test run")
        names = stage_files(stage) if record["mod"] == "NightshiftLab" else sorted(_members(record))
    else:
        # Support the standalone Nightshift staging script, which predates receipts.
        require((stage / "plugins/NightshiftPocket.asi").is_file(), "Expected a tested stage directory")
        names = stage_files(stage)
    issues = {}
    checked = 0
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
        "vise": "bootstrap started; version=0.9.0;",
        "target": "matched target image: build='1.0.2.1'",
        "luau": "[INFO] loaded plugin 'vise-luau.asi'",
        "pocket": "Nightshift Pocket 0.4.1 ready",
        "entry": "Nightshift 0.4 | script loaded",
    }
    result = {k: v in current for k, v in fields.items()}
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
    home = external(os.environ.get("GTAMODS_HOME", ROOT.with_name(ROOT.name + ".local")))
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
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, zipfile.BadZipFile, subprocess.CalledProcessError) as err:
        print(f"Error: {err}", file=sys.stderr)
        sys.exit(2)
