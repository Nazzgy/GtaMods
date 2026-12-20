"""Create independent VODKA test runners from a pinned release and local runtimes."""
from contextlib import redirect_stdout
import csv
import hashlib
from io import BytesIO
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import zipfile

from gtamods import (BUNDLE, PACKAGES, ROOT, RUNNER_ZIP, SDK, VISE_VERSION,
                     cmake_tools, configured_path, dependencies, digest, require)

NAMES = ("clean", "authoring", "development", "regression")
PROFILE_SCHEMA = "gtamods.profile.v1"
ARCHIVE = "vodka-win64-v0.8.1.zip"
ARCHIVE_SHA = "e12bd35aa927ef22825e6ae130b85f83de66baf06bf6e869c755f0d3662de040"
RUNNER_SHA = "f48d913f99a127c7f398f8f8f375a77fc6ed1d9192754c05b188052cdefda0a5"
LAUNCHER_SHA = "e19ab28e4c6035aedc94e34177e5b3942f42fd02e014e3c7add87a5321c63d20"
GAME_EXE = "game_scarlett_master.exe"
RUNTIMES = (
    "SDL3.dll", "D3D12/D3D12Core.dll", "D3D12/LICENSE.txt",
    "dlss/nvngx_dlss.dll", "dlss/nvngx_dlssd.dll", "dlss/nvngx_latewarp.dll",
    "streamline/nvngx_dlssg.dll", "streamline/sl.common.dll", "streamline/sl.dlss_g.dll",
    "streamline/sl.interposer.dll", "streamline/sl.pcl.dll", "streamline/sl.reflex.dll",
)
VISE = ("xinput1_4.dll", "vise_core.dll", "vise-bundle.json", "profiles/1.0.2.1.json",
        "profiles/natives.1.0.2.1.json", "plugins/vise-luau.asi", "licenses/VISE.txt",
        "licenses/Luau.txt")
INI = """[vise]
enable_overlay = true
tick_hz = 60
game_tick = frame
log_level = info
enable_luau_watch = true

[luau]
max_scripts = 32
"""


def load(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def save(path, data):
    with tempfile.NamedTemporaryFile("w", dir=path.parent, encoding="utf-8", delete=False) as out:
        json.dump(data, out, indent=2, ensure_ascii=False, allow_nan=False)
        out.write("\n")
    # A Windows monitor can briefly hold the live snapshot without delete sharing.
    try:
        for attempt in range(6):
            try:
                os.replace(out.name, path)
                return
            except PermissionError as exc:
                if Path(path).name != "result.json" or getattr(exc, "winerror", None) not in (5, 32) or attempt == 5:
                    raise
                time.sleep(0.02 * (attempt + 1))
    except OSError:
        Path(out.name).unlink(missing_ok=True)
        raise


def plain(path):
    """Refuse symlinks, junctions and files with aliases in mutable trees."""
    st = path.lstat()
    require(not stat.S_ISLNK(st.st_mode) and not getattr(st, "st_file_attributes", 0) &
            stat.FILE_ATTRIBUTE_REPARSE_POINT, f"Unexpected link: {path}")
    require(stat.S_ISDIR(st.st_mode) or (stat.S_ISREG(st.st_mode) and st.st_nlink == 1),
            f"Expected an ordinary file or directory: {path}")
    return path


def child(base, *parts):
    dest = base.joinpath(*parts)
    require(dest.is_relative_to(base) and ".." not in dest.parts and dest.resolve() == dest,
            f"Unexpected path: {dest}")
    return dest


def tree(root):
    plain(root)
    for path in root.iterdir():
        if plain(path).is_dir():
            yield from tree(path)
        else:
            yield path


def inventory(root):
    return {f.relative_to(root).as_posix(): digest(f) for f in tree(root)}


def idle():
    require(os.name == "nt", "Live profiles require Windows x64.")
    command = Path(os.environ["SystemRoot"]) / "System32/tasklist.exe"
    result = subprocess.run([command, "/FO", "CSV", "/NH"], capture_output=True, check=True)
    names = {row[0].lower() for row in csv.reader(result.stdout.decode("utf-8", "replace").splitlines())
             if len(row) >= 2 and row[1].isdigit()}
    require(bool(names), "Could not verify process list")
    active = names.intersection({"vodka.exe", GAME_EXE, "victory.exe", "larp.exe", "darner.exe"})
    require(not active, f"Game already running: {sorted(active)}")


def launcher_config():
    override = os.environ.get("GTAMODS_VODKA_SETTINGS")
    if override:
        settings = configured_path(override)
    else:
        appdata = os.environ.get("APPDATA")
        require(appdata and Path(appdata).is_absolute(),
                "Set GTAMODS_VODKA_SETTINGS to the folder containing launcher-config.json")
        settings = Path(appdata) / "app.skuza.vodka"
    return settings / "launcher-config.json"


def configuration(home):
    config = launcher_config()
    settings = config.parent
    require(config.is_file(), f"Missing {config}. Set GTAMODS_VODKA_SETTINGS to the launcher settings folder.")
    cfg = load(config)
    paths = cfg["paths"]
    exe = Path(paths["larpExe"])
    require(exe.is_absolute() and exe.name.lower() == "vodka.exe" and digest(exe) == RUNNER_SHA,
            "Expected the original Windows VODKA 0.8.1 runner")
    launcher = exe.with_name("vodka-launcher.exe")
    require(digest(launcher) == LAUNCHER_SHA, "VODKA launcher build mismatch")
    protected = [exe.parent, settings, *(Path(paths[k]) for k in ("dataDir", "gameDir", "cacheDir"))]
    for folder in protected:
        require(folder.is_absolute() and folder.is_dir(), f"Missing launcher directory: {folder}")
        require(not home.is_relative_to(folder.resolve()) and not folder.resolve().is_relative_to(home),
                "Use a separate tool home outside the runner, game, cache and data paths")
    require(not ROOT.is_relative_to(home), "The tool home cannot contain the checkout")
    game = Path(paths["gameDir"]) / GAME_EXE
    require(digest(game) == load(home / "vendor" / BUNDLE / "profiles/1.0.2.1.json")["sha256"],
            "Game does not match the VISE 1.0.2.1 profile")
    return settings, cfg, launcher


def save_source(cfg):
    data = Path(cfg["paths"]["dataDir"])
    selected = os.environ.get("GTAMODS_PROFILE", "").casefold()
    choices = [p for p in data.iterdir() if len(p.name) == 8 and
               all(c in "0123456789abcdef" for c in p.name.casefold()) and (p / "saves").is_dir()
               and (not selected or p.name.casefold() == selected)]
    require(len(choices) == 1, "Select a single save folder using GTAMODS_PROFILE (eight hex digits)")
    source = plain(choices[0])
    for part in ("saves", "storage", "settings.ini"):
        plain(source / part)
    return source


def archive(home, source=None):
    target = child(home, "downloads", ARCHIVE)
    if source and not target.exists():
        require(digest(source) == ARCHIVE_SHA, "Unexpected VODKA archive hash")
        with source.open("rb") as src, target.open("xb") as out:
            shutil.copyfileobj(src, out)
    require(target.is_file() and digest(plain(target)) == ARCHIVE_SHA,
            f"Provide the original VODKA v0.8.1 vodka-win64.zip via --vodka-zip or {target}")
    return target


def vise_hashes(home):
    """Derive expected files from the same ZIP bytes we verified, independently of vendor and profile."""
    data = plain(child(home, "downloads", RUNNER_ZIP)).read_bytes()
    require(hashlib.sha256(data).hexdigest() == PACKAGES[RUNNER_ZIP][0],
            f"Unexpected SHA-256 for {RUNNER_ZIP}")
    with zipfile.ZipFile(BytesIO(data)) as bundle:
        return {rel: hashlib.sha256(bundle.read(f"{BUNDLE}/{rel}")).hexdigest() for rel in VISE}


def _check_vise(home, files):
    for rel, expected in vise_hashes(home).items():
        require(files.get(rel) == expected, f"Profile requires VISE {VISE_VERSION}. Missing or mismatched {rel}")


def check_profile(home, name, *, verify_deployments=False, for_rollback=False):
    """Recovery still verifies the recorded baseline, even for an older or interrupted deployment."""
    require(name in NAMES, "Unknown profile")
    folder = plain(child(home, "profiles"))
    profile = plain(child(folder, name))
    info = load(plain(child(profile, "profile.json")))
    require(isinstance(info, dict) and info.get("schema") == PROFILE_SCHEMA and info.get("name") == name,
            "Profile identity mismatch")
    files = info.get("files")
    require(isinstance(files, dict) and files.get("vodka.exe") == RUNNER_SHA, "Invalid profile baseline")
    if name != "clean" and not for_rollback:
        _check_vise(home, files)
    runner = plain(child(profile, "runner"))
    if verify_deployments:
        import local_deploy
        deployed = local_deploy.expected_changes(profile)
        require(not set(map(str.casefold, files)).intersection(map(str.casefold, deployed)),
                "Deployment conflicts with profile baseline")
        actual = inventory(runner)
        expected = files | deployed
        for rel, checksum in expected.items():
            require(actual.get(rel) == checksum, f"Missing or modified profile file: {rel}")
        require(actual.keys() == expected.keys(), "Unexpected files in profile")
        local_deploy.check_pending(profile)
        return profile
    for rel, expected in files.items():
        file = child(runner, rel)
        require(digest(plain(file)) == expected, f"Changed baseline file: {rel}")
    return profile


def _native_tools(home):
    """Exercise the same x64 Visual Studio generator used for plugins, without building any mod."""
    from local_windows import native_build

    cmake, ctest = cmake_tools()
    with tempfile.TemporaryDirectory(dir=home) as tmp, native_build(Path(tmp)) as build:
        root = build / "src"
        root.mkdir()
        (root / "CMakeLists.txt").write_text("""cmake_minimum_required(VERSION 3.24)
project(Probe LANGUAGES CXX)
if(NOT MSVC OR NOT CMAKE_VS_PLATFORM_NAME STREQUAL "x64")
    message(FATAL_ERROR "Use Visual Studio with MSVC for Windows x64")
endif()
add_executable(probe probe.cpp)
target_compile_features(probe PRIVATE cxx_std_20)
""", encoding="ascii")
        (root / "probe.cpp").write_text("#include <windows.h>\nint main() { return 0; }\n", encoding="ascii")
        for command in ([ctest, "--version"], [cmake, "-S", "src", "-B", ".", "-A", "x64"],
                        [cmake, "--build", ".", "--config", "Release"]):
            subprocess.run(command, cwd=build, check=True, stdout=sys.stderr)
        probe = child(build, "Release", "probe.exe")
        require(probe.is_file() and plain(probe).stat().st_size, "Native compiler produced no valid probe")
    return {"cmake": cmake.name, "ctest": ctest.name, "compiler": "MSVC x64"}


def _live_checks(home, source):
    import local_deploy
    _, cfg, launcher = configuration(home)
    saves = save_source(cfg)
    if source:
        require(digest(plain(source)) == ARCHIVE_SHA, "VODKA ZIP mismatch")
    else:
        archive(home)
    for dep in RUNTIMES[:2]:
        require(plain(launcher.parent / dep).is_file(), f"Missing runtime: {dep}")
    status = dict.fromkeys(NAMES, "missing")
    ownership = {}
    errors = {}
    folder = child(home, "profiles")
    try:
        found = set(plain(folder).iterdir())
    except FileNotFoundError:
        found = set()  # The first doctor run can precede profile creation.
    for name in NAMES:
        if folder / name not in found:
            continue
        try:
            profile = check_profile(home, name, verify_deployments=True)
            ownership[name] = local_deploy.ownership_status(profile)
        except (OSError, ValueError, KeyError, TypeError) as exc:
            status[name] = "invalid"
            errors[name] = str(exc)
        else:
            status[name] = "verified"
    return {"vodka": "0.8.1", "game": "1.0.2.1",
            "console": cfg["launch"]["console"], "resolution": cfg["launch"]["resolution"],
            "saves": sum(1 for _ in tree(saves / "saves")),
            "profiles": [name for name in NAMES if status[name] == "verified"],
            "profile_status": status, "profile_errors": errors, "ownership": ownership}


def doctor(home, source=None, mode="live"):
    require(mode in ("luau", "native", "live"), "Unknown doctor mode")
    require(mode == "live" or source is None, "--vodka-zip is only used in live mode")
    with redirect_stdout(sys.stderr):
        dependencies(home)
    report = {"mode": mode, "vise": VISE_VERSION, "sdk": (home / "vendor" / SDK).is_dir(),
              "free_gib": round(shutil.disk_usage(home).free / 2**30, 2)}
    if mode == "native":
        report.update(_native_tools(home))
    elif mode == "live":
        report.update(_live_checks(home, source))
    print(json.dumps(report, indent=2))
    require(not report.get("profile_errors"), "Invalid profiles. See profile_errors for details.")


def create(home, name, source=None):
    require(name in NAMES, "Unknown profile")
    dependencies(home)
    _, _, launcher = configuration(home)
    release = archive(home, source)
    dest = child(home, "profiles", name)
    if dest.exists():
        print(f"Verified existing profile: {check_profile(home, name, verify_deployments=True)}")
        return
    require(shutil.disk_usage(home).free > 2**30, "Insufficient free space on the profile volume")
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        base = Path(tmp) / name
        runner = base / "runner"
        with zipfile.ZipFile(release) as z:
            z.extractall(runner)
        for rel in RUNTIMES:
            original = launcher.parent / rel
            if original.is_file():
                out = runner / rel
                out.parent.mkdir(exist_ok=True, parents=True)
                shutil.copyfile(plain(original), out)
        for rel in RUNTIMES[:2]:
            require((runner / rel).is_file(), f"Missing local runtime {rel}")
        if name != "clean":
            for rel in VISE:
                target = runner / rel
                target.parent.mkdir(exist_ok=True, parents=True)
                shutil.copyfile(home / "vendor" / BUNDLE / rel, target)
            (runner / "vise.ini").write_text(INI, encoding="ascii")
        files = inventory(runner)
        require(files["vodka.exe"] == RUNNER_SHA, "Unexpected runner")
        if name != "clean":
            _check_vise(home, files)
        save(base / "profile.json", {"schema": PROFILE_SCHEMA, "name": name, "files": files})
        base.rename(dest)
    print(f"Created: {check_profile(home, name)}")
