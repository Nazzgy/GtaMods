"""Create independent VODKA test runners from a pinned release and local runtimes."""
import csv
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import zipfile

from gtamods import BUNDLE, ROOT, SDK, cmake_tools, dependencies, digest, external, require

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
    os.replace(out.name, path)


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


def configuration(home):
    settings = Path(os.environ["APPDATA"]) / "app.skuza.vodka"
    cfg = load(settings / "launcher-config.json")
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
    require(target.is_file() and digest(target) == ARCHIVE_SHA,
            f"Provide the original VODKA v0.8.1 vodka-win64.zip via --vodka-zip or {target}")
    return target


def check_profile(home, name):
    require(name in NAMES, "Unknown profile")
    profile = child(home, "profiles", name)
    info = load(plain(child(profile, "profile.json")))
    require(info["schema"] == PROFILE_SCHEMA and info["name"] == name, "Profile identity mismatch")
    runner = plain(child(profile, "runner"))
    require(digest(plain(runner / "vodka.exe")) == RUNNER_SHA, "Changed test runner")
    for rel, expected in info["files"].items():
        file = child(runner, rel)
        require(digest(plain(file)) == expected, f"Changed baseline file: {rel}")
    return profile


def doctor(home, source):
    dependencies(home)
    _, cfg, launcher = configuration(home)
    saves = save_source(cfg)
    cmake, ctest = cmake_tools()
    if source:
        require(digest(source) == ARCHIVE_SHA, "VODKA ZIP mismatch")
    else:
        archive(home)
    for dep in RUNTIMES[:2]:
        require((launcher.parent / dep).is_file(), f"Missing runtime: {dep}")
    print(json.dumps({"vodka": "0.8.1", "vise": "0.9.0", "game": "1.0.2.1",
                      "console": cfg["launch"]["console"], "resolution": cfg["launch"]["resolution"],
                      "saves": sum(1 for _ in tree(saves / "saves")),
                      "cmake": cmake.name, "ctest": ctest.name, "sdk": (home / "vendor" / SDK).is_dir(),
                      "free_gib": round(shutil.disk_usage(home).free / 2**30, 2),
                      "profiles": [n for n in NAMES if (home / "profiles" / n).exists()]}, indent=2))


def create(home, name, source=None):
    require(name in NAMES, "Unknown profile")
    dependencies(home)
    _, _, launcher = configuration(home)
    release = archive(home, source)
    dest = child(home, "profiles", name)
    if dest.exists():
        print(f"Verified existing profile: {check_profile(home, name)}")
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
        save(base / "profile.json", {"schema": PROFILE_SCHEMA, "name": name, "files": files})
        base.rename(dest)
    print(f"Created: {check_profile(home, name)}")
