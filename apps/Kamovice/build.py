"""Build the portable desktop app outside the repository on Windows."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

src = Path(__file__).resolve().parent
repo = src.parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("output", type=Path)
parser.add_argument("openrage", type=Path)
parser.add_argument("writer", type=Path)
parser.add_argument("--art", type=Path, required=True, help="Local Kamovice branding and wardrobe backgrounds")
inputs = parser.add_mutually_exclusive_group(required=True)
inputs.add_argument("--game", type=Path)
inputs.add_argument("--library", type=Path)
inputs.add_argument("--indexes", type=Path)
args = parser.parse_args()
out = args.output.resolve()
if out.is_relative_to(repo):
    parser.error("Choose an output outside the checkout")
if hashlib.sha256(args.writer.read_bytes()).hexdigest() != "e93331e3460a3da0f24e27ce698ab135048f1853f923ef2ee1176d6a883b7c5d":
    parser.error("Expected the VISE 0.9.5 animation writer")
studio = out / "Studio"
engine = studio / "Engine"
lib = studio / "Library"
work = out / "work"
rust = out / "rust"
for folder in (studio, engine, work):
    folder.mkdir(parents=True)
shutil.copytree(src / "Blender", studio / "Blender")
shutil.copytree(repo / "mods/Motion/scripts", studio / "VISE/scripts")
shutil.copytree(src / "src", rust / "src", dirs_exist_ok=True)
shutil.copyfile(src / "Cargo.lock", rust / "Cargo.lock")
manifest = (src / "Cargo.toml").read_text(encoding="utf8")
# The public resource_parts() masks off the version and allocation flags.
# Extend only the disposable copy used for this build.
readers = out / "readers"
shutil.copytree(args.openrage / "crates", readers / "crates", ignore=shutil.ignore_patterns("target"))
shutil.copyfile(args.openrage / "Cargo.toml", readers / "Cargo.toml")
with (readers / "crates/rage-rpf/src/rpf9/mod.rs").open("a", encoding="utf8") as module:
    module.write("\n" + (src / "setup/bound_metadata.rs").read_text(encoding="utf8"))
root = readers.as_posix()
(rust / "Cargo.toml").write_text(manifest.replace("openRAGE/", root + "/"), encoding="utf8")
run = subprocess.check_call
run(["cargo", "build", "--release", "--locked", "--bins", "--target-dir", rust / "target"], cwd=rust)
bins = rust / "target/release"
for name in ("motionreader.exe", "motionparts.exe", "index.exe", "clips.exe"):
    shutil.copyfile(bins / name, engine / name)
fw = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319"
exe = studio / "Kamovice.exe"
art = args.art.resolve()
resources = ["Kamovice.png", "Kamovice.ico", "Club.jpg", "ClubWide.png"]
shutil.copyfile(art / "Kamovice.ico", studio / "Kamovice.ico")
refs = ["WPF/PresentationFramework", "WPF/PresentationCore", "WPF/WindowsBase", "System.Xaml", "System.Web.Extensions"]
run([fw / "csc.exe", "/nologo", "/target:winexe", "/platform:x64", "/optimize+", "/codepage:65001",
     "/out:" + str(exe), "/resource:Cast.xaml,Cast.xaml", *["/r:" + str(fw / (r + ".dll")) for r in refs],
     "/win32icon:" + str(art / "Kamovice.ico"),
     *["/resource:" + str(art / name) + "," + name for name in resources],
     *sorted(src.glob("*.cs"))], cwd=src)
if args.library:
    shutil.copytree(args.library, lib)
else:
    lib.mkdir()
    archives = ["levels.rpf", "packs.rpf", "data.rpf", "anim.rpf"]
    if args.game:
        run([bins / "index.exe", args.game, work, *archives])
        run([bins / "clips.exe", args.game / "anim.rpf", work / "cliplist.tsv"])
    else:
        for name in [a + ".tsv" for a in archives] + ["cliplist.tsv"]:
            shutil.copyfile(args.indexes / name, work / name)
    run([sys.executable, "-I", "-B", src / "catalog/catalog.py"], cwd=work)
    run([exe, "--catalog"], cwd=work)
    run([sys.executable, "-I", "-B", src / "catalog/prepare.py"], cwd=work)
    for name in ("cliplist.tsv", "models.tsv"):
        shutil.copyfile(work / name, lib / name)
    for name in ("wardrobe.tsv", "cast.tsv", "outfits.tsv"):
        (lib / name).touch()
    (lib / "LooksHD").mkdir()
spec = repo / "mods/Handcuffs/original/hc_motion85.vanim.json"
run([sys.executable, "-I", "-B", args.writer.resolve(), "--spec", spec, "--out", work], cwd=work)
clip, = work.rglob("hc_motion85.zcd")
shutil.copyfile(clip, lib / clip.name)
print(exe)
