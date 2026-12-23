"""Build the portable desktop app outside the repository on Windows."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

SRC = Path(__file__).resolve().parent
REPO = SRC.parents[1]


def stage_vise_scripts(studio):
    """Keep live controls and the export library separate at the source."""
    scripts = studio / "VISE/scripts"
    shutil.copytree(REPO / "mods/Motion/scripts", scripts)
    # Kamovice generates the project entry at export time. Shipping the
    # empty standalone entry here could overwrite a user's active selection.
    library = REPO / "mods/InteriorObjRemove/scripts/lib/interior_obj_remove.luau"
    (scripts / "lib").mkdir(exist_ok=True)
    with (scripts / "lib" / library.name).open("xb") as target:
        target.write(library.read_bytes())


def build_readers(out, openrage, engine, tables, catalogs):
    """Compile both preview formats against one matching set of external tables."""
    if hashlib.sha256(tables.read_bytes()).hexdigest() != "1f1d4760419202bb5672f0c428ce51e456b5d08fbaec8f371d043fd94e01c36b":
        raise ValueError("Unexpected Atlas BCpack tables")
    rust = out / "rust"
    shutil.copytree(SRC / "src", rust / "src")
    shutil.copyfile(SRC / "Cargo.lock", rust / "Cargo.lock")
    manifest = (SRC / "Cargo.toml").read_text(encoding="utf8")
    # The public resource_parts() masks off the version and allocation flags.
    # Extend only the disposable copy used for this build.
    readers = out / "readers"
    shutil.copytree(openrage / "crates", readers / "crates", ignore=shutil.ignore_patterns("target"))
    shutil.copyfile(openrage / "Cargo.toml", readers / "Cargo.toml")
    with (readers / "crates/rage-rpf/src/rpf9/mod.rs").open("a", encoding="utf8") as module:
        module.write("\n" + (SRC / "setup/bound_metadata.rs").read_text(encoding="utf8"))
    texture = readers / "crates/rage-formats/src/texture"
    pool = rust / "src/ttpf"
    pool.mkdir()
    shutil.copyfile(texture / "ttpf.rs", pool / "mod.rs")
    shutil.copyfile(texture / "ttpf/layout.rs", pool / "layout.rs")
    shutil.copyfile(tables, rust / "src/bcpack-tables.bin")
    for name in ("bag_decals.txt", "bag_materials.txt", "gear_styles.txt", "BagCatalog.tsv"):
        shutil.copyfile(catalogs / name, rust / "src" / name)
    root = readers.as_posix()
    (rust / "Cargo.toml").write_text(manifest.replace("openRAGE/", root + "/"), encoding="utf8")
    subprocess.check_call(["cargo", "build", "--release", "--locked", "--bins", "--target-dir", rust / "target"], cwd=rust)
    bins = rust / "target/release"
    for name in ("motionreader.exe", "motionparts.exe", "inkreader.exe", "index.exe", "clips.exe"):
        shutil.copyfile(bins / name, engine / name)


def desktop_compiler():
    """Use the same .NET Framework compiler and references for the app and component checks."""
    fw = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319"
    refs = ["WPF/PresentationFramework", "WPF/PresentationCore", "WPF/WindowsBase", "System.Xaml", "System.Web.Extensions"]
    return [fw / "csc.exe", "/nologo", "/platform:x64", "/optimize+", "/codepage:65001",
            *["/r:" + str(fw / (r + ".dll")) for r in refs]]


def compile_desktop(studio, art=None, catalogs=None):
    """Compile the WPF sources. Headless catalog tests need no private artwork."""
    desktop = SRC / "desktop"
    exe = studio / "Kamovice.exe"
    resources = [f"/resource:{p.relative_to(desktop)},{p.name}" for p in sorted(desktop.rglob("*.xaml"))]
    for name in ("LiveLooks.tsv", "LivePieces.tsv", "Attachments.jsonl", "BagCatalog.tsv"):
        resource = (catalogs or studio).resolve() / name
        if catalogs is None:
            # Headless checks compile without private lookup data.
            resource.touch(exist_ok=True)
        resources.append(f"/resource:{resource},{name}")
    if art is not None:
        art = art.resolve()
        shutil.copyfile(art / "Kamovice.ico", studio / "Kamovice.ico")
        resources.append("/win32icon:" + str(art / "Kamovice.ico"))
        for name in ("Kamovice.png", "Kamovice.ico", "Club.jpg", "ClubWide.png"):
            resources.append(f"/resource:{art / name},{name}")
    subprocess.check_call([*desktop_compiler(), "/target:winexe", "/out:" + str(exe),
                           *resources, *sorted(desktop.rglob("*.cs"))], cwd=desktop)
    return exe


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("openrage", type=Path)
    parser.add_argument("writer", type=Path)
    parser.add_argument("--art", type=Path, required=True, help="Local Kamovice branding and wardrobe backgrounds")
    parser.add_argument("--catalogs", type=Path, required=True, help="Local wardrobe and Live lookup files")
    parser.add_argument("--tables", type=Path, required=True, help="Atlas bcpack-tables.bin")
    inputs = parser.add_mutually_exclusive_group(required=True)
    inputs.add_argument("--game", type=Path)
    inputs.add_argument("--library", type=Path)
    inputs.add_argument("--indexes", type=Path)
    args = parser.parse_args()
    out = args.output.resolve()
    if out.is_relative_to(REPO):
        parser.error("Choose an output outside the checkout")
    if hashlib.sha256(args.writer.read_bytes()).hexdigest() != "e93331e3460a3da0f24e27ce698ab135048f1853f923ef2ee1176d6a883b7c5d":
        parser.error("Expected the VISE 0.9.5 animation writer")

    studio = out / "Studio"
    engine = studio / "Engine"
    lib = studio / "Library"
    work = out / "work"
    for folder in (studio, engine, work):
        folder.mkdir(parents=True)
    shutil.copytree(SRC / "Blender", studio / "Blender")
    stage_vise_scripts(studio)
    build_readers(out, args.openrage, engine, args.tables, args.catalogs)
    exe = compile_desktop(studio, args.art, args.catalogs)
    if args.library:
        shutil.copytree(args.library, lib)
    else:
        source = "--game" if args.game else "--indexes"
        subprocess.check_call([exe, "--catalog", source, (args.game or args.indexes).resolve()], cwd=work)
        for name in ("wardrobe.tsv", "cast.tsv", "outfits.tsv"):
            (lib / name).touch()
        (lib / "LooksHD").mkdir()
    for name in ("StripClub.tsv", "Tattoos.tsv"):
        source = args.catalogs / name
        if source.resolve() != (lib / name).resolve():
            shutil.copyfile(source, lib / name)
    spec = REPO / "mods/Handcuffs/original/hc_motion85.vanim.json"
    subprocess.check_call([sys.executable, "-I", "-B", args.writer.resolve(), "--spec", spec, "--out", work], cwd=work)
    clip, = work.rglob("hc_motion85.zcd")
    shutil.copyfile(clip, lib / clip.name)
    print(exe)


if __name__ == "__main__":
    main()
