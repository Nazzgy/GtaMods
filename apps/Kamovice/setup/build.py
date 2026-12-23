"""Build and verify a single Kamovice installer from the desktop stage and approved catalogs."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
sys.path.insert(0, str(HERE))
import motion_vfs


# Never substitute executables, scripts or generated clips from an older preview.
STAGED = (
    "Kamovice.exe", "Kamovice.ico", "motion_atlas.dll",
    "Engine/inkreader.exe", "Library/StripClub.tsv", "Library/Tattoos.tsv",
    "Engine/motionreader.exe", "Engine/motionparts.exe", "Engine/index.exe", "Engine/clips.exe",
    "Blender/Sequence.py", "Blender/ViseLive.py",
    "VISE/scripts/KamoviceLive.luau", "VISE/scripts/KamoviceGarage.luau", "VISE/scripts/lib/kamovice_spawn.luau", "VISE/scripts/MotionStudioPair.luau",
    "VISE/scripts/MotionStudioPose.luau", "VISE/scripts/lib/interior_obj_remove.luau",
    "Library/hc_motion85.zcd", "Library/cliplist.tsv", "Library/models.tsv",
)


def checked_file(path):
    if path.resolve() != path or path.is_symlink() or not path.is_file():
        raise ValueError(f"Missing or redirected installer input: {path}")
    return path


def manifest(root, stage, atlas):
    """Select the runtime files explicitly. Local settings and projects never belong here."""
    for name in STAGED:
        yield "Studio/" + name, stage / "Studio" / name
    yield "Navod.txt", HERE / "README.txt"
    for name in ("GPL-3.txt", "VISE.txt"):
        yield "Licenses/" + name, HERE.parent / name
    for name in ("LICENSE", "NOTICE.md", "third_party_licenses.json", "THIRD_PARTY_LICENSES.md"):
        path = "Licenses/OpenRAGE/" + name
        yield path, root / path
    for name in ("LICENSE", "LICENSE-third-party.md"):
        yield "Studio/Engine/OpenRage/" + name, atlas / name
    yield "Licenses/" + motion_vfs.NOTICE, atlas / "src/motion_vfs" / motion_vfs.NOTICE
    vocab = "Studio/Engine/OpenRage/gta6_names/vocabulary.txt"
    yield vocab, root / vocab
    for name in ("handlers.tsv", "names-fields.tsv", "names-methods.tsv", "names-native-hash-slots.tsv",
                 "names-programs.tsv", "names-text.tsv", "names-text64.tsv", "names-types.tsv",
                 "natives-gta6-labels.tsv", "natives-gta6-merged.json"):
        path = "Studio/Engine/OpenRage/gta6_script_names/" + name
        yield path, root / path
    for name in ("cast.tsv", "Interiors.tsv", "Leonida.jpg", "Materials.tsv", "Opal.jpg",
                 "outfits.tsv", "scenarios.tsv", "WardItems.jsonl", "wardrobe.tsv"):
        path = "Studio/Library/" + name
        yield path, root / path

    # Only import looks referenced by this catalog. Some Index entries have a partial look.
    catalog = checked_file(root / "Studio/Library/cast.tsv")
    looks = set()
    for row in catalog.read_text(encoding="utf-8-sig").splitlines():
        fields = row.split("\t")
        if len(fields) not in (6, 7) or not re.fullmatch(r"[a-zA-Z0-9_]{1,120}", fields[1]):
            raise ValueError("Invalid cast catalog entry")
        name = "Studio/Library/LooksHD/" + fields[1] + ".json"
        if fields[5] == "Local" or (root / name).is_file():
            looks.add(name)
    for name in sorted(looks):
        yield name, root / name
    for level, columns in enumerate((1, 2, 3, 6, 12, 23)):
        for x in range(columns):
            for y in range(1 << level):
                name = f"Studio/Local/Atlas/Leonida/{level}-{x}-{y}.jpg"
                yield name, root / name


def private_markers(*paths):
    # Match native paths, slash-separated compiler paths and escaped JSON strings.
    markers = {"github_pat_", "ghp_", ":/users/", "://users//"}
    for path in (Path.home(), REPO, *paths):
        text = path.as_posix().lower()
        markers.update((text, text.replace("/", "//")))
    return tuple(value.encode(codec) for value in markers for codec in ("utf-8", "utf-16-le"))


def check_payload(name, data, markers):
    if not data:
        raise ValueError("Empty file " + name)
    normalized = data.lower().replace(b"\\", b"/")
    if any(marker in normalized for marker in markers):
        raise ValueError("Local paths or secrets in " + name)


def find_iscc():
    configured = os.environ.get("KAMOVICE_ISCC") or shutil.which("ISCC.exe")
    if configured:
        return Path(configured).resolve(strict=True)
    for name in ("LOCALAPPDATA", "ProgramFiles", "ProgramFiles(x86)"):
        if name in os.environ:
            base = Path(os.environ[name])
            if name == "LOCALAPPDATA":
                base /= "Programs"
            compiler = base / "Inno Setup 7/ISCC.exe"
            if compiler.is_file():
                return compiler
    paths = subprocess.check_output([sys.executable, "-I", "-B", "-X", "utf8", "tools/gtamods.py", "paths", "--json"],
                                    cwd=REPO, text=True, encoding="utf-8")
    compiler = Path(json.loads(paths)["home"]) / "vendor/InnoSetup-7.1.1-x64/ISCC.exe"
    if not compiler.is_file():
        raise FileNotFoundError("Set KAMOVICE_ISCC to the Inno Setup 7 compiler (ISCC.exe)")
    return compiler


def compile_setup(work, hashes, *, icon=None, iscc=None):
    """Compile the native wizard from the allowlisted files in work/payload."""
    file_list = work / "files.tsv"
    file_list.write_text("".join(f"{digest.hex()}\t{name}\n" for name, digest in sorted(hashes.items())),
                         encoding="utf-8")
    compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    subprocess.run([compiler, "/nologo", "/platform:x64", "/optimize+", "/codepage:65001",
                    "/resource:files.tsv,Files", "/out:KamoviceSupport.exe", HERE / "Setup.cs"],
                   cwd=work, check=True, timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
    (work / "Kamovice.install").write_text("Kamovice-x64-v1\n", encoding="ascii")
    if icon:
        shutil.copyfile(icon, work / "art.ico")
    shutil.copyfile(HERE / "Kamovice.iss", work / "Kamovice.iss")
    subprocess.run([iscc or find_iscc(), "--quiet", "Kamovice.iss"], check=True, cwd=work, timeout=360,
                   creationflags=subprocess.CREATE_NO_WINDOW)
    return work / "Kamovice-Setup-x64.exe"


SILENT = ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-", "/NOICONS", "/PORTABLE=1"]


def prepare(root, stage, atlas, output, extract):
    if output.exists():
        raise FileExistsError(output)
    motion_vfs.verify_embedded(atlas, checked_file(stage / "Studio/motion_atlas.dll"))
    markers = private_markers(root, stage, atlas)
    output.parent.mkdir(exist_ok=True, parents=True)
    hashes = {}
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        work = Path(temp)
        for name, path in manifest(root, stage, atlas):
            data = checked_file(path).read_bytes()
            check_payload(name, data, markers)
            if name == "Licenses/" + motion_vfs.NOTICE:
                plugin = atlas / "src/motion_vfs" / motion_vfs.PLUGIN
                if data != motion_vfs.notice(plugin.read_bytes()):
                    raise ValueError("Outdated Motion VFS notice")
            hashes[name] = hashlib.sha256(data).digest()
            target = work / "payload" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open("xb") as file:
                file.write(data)
        binary = compile_setup(work, hashes, icon=stage / "Studio/Kamovice.ico")
        log = work / "verify.log"
        result = subprocess.run([binary, *SILENT, "--extract", extract, f"/LOG={log}"],
                                timeout=240, creationflags=subprocess.CREATE_NO_WINDOW)
        if result.returncode:
            detail = log.read_text(encoding="utf-8-sig", errors="replace")[-1500:] if log.exists() else ""
            raise RuntimeError(f"Installer verification failed ({result.returncode})\n{detail}")
        dest = extract / "Kamovice"
        unpacked = {p.relative_to(dest).as_posix(): p for p in dest.rglob("*") if p.is_file()}
        if unpacked.keys() != hashes.keys():
            raise ValueError("Installed paths mismatch")
        for name, path in unpacked.items():
            if hashlib.sha256(path.read_bytes()).digest() != hashes[name]:
                raise ValueError("Checksum mismatch " + name)
        motion_vfs.verify_embedded(atlas, dest / "Studio/motion_atlas.dll")
        binary.rename(output)
        print("Verified", len(hashes), "files. Installer", output.stat().st_size,
              "installed", sum(f.stat().st_size for f in unpacked.values()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("extract", type=Path)
    parser.add_argument("--root", type=Path, required=True, help="Clean preview runtime with Studio and Licenses")
    parser.add_argument("--stage", type=Path, required=True, help="Current desktop build containing Studio")
    parser.add_argument("--atlas", type=Path, required=True, help="Patched Atlas source used for motion_atlas.dll")
    args = parser.parse_args()
    if any(p.resolve().is_relative_to(REPO) for p in (args.output, args.extract)):
        parser.error("Keep build outputs outside the checkout")
    prepare(args.root.resolve(), args.stage.resolve(), args.atlas.resolve(), args.output.resolve(), args.extract.resolve())
