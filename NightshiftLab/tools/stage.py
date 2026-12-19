"""Build a minimal VODKA drop-in tree in a NEW staging directory. Never modify the runner."""
from pathlib import Path
import argparse
import hashlib
import shutil
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "VISE-Runner-Bundle-0.9.0-windows-x64"
DIGEST = "267dc614118ade7307a99246eaee01c975920d6eba5134f08eb2efddff7bce6d"
FILES = (
    "xinput1_4.dll", "vise_core.dll", "plugins/vise-luau.asi",
    "profiles/1.0.2.1.json", "profiles/natives.1.0.2.1.json",
    "scripts/lib/vise_helpers.luau", "scripts/lib/world_nav.luau",
    "scripts/lib/prompt_helpers.luau",
    "licenses/VISE.txt", "licenses/Luau.txt",
)

def inventory(path):
    body, check = path.read_text(encoding="ascii").strip().rsplit(" ", 1)
    hv = 2166136261
    for byte in body.encode("ascii"):
        hv = ((hv ^ byte) * 16777619) & 0xFFFFFFFF
    magic, *nums = body.split()
    if magic != "NSL1" or int(check) != hv or len(nums) != 10 or not all(n.isdigit() for n in nums):
        raise ValueError("Invalid 0.1 inventory, no import")
    _, kits, stock, quality, site, level, workers, _, batches, _ = map(int,nums)
    if not (site <= 2 and level <= min(2,site+1) and workers <= site and
            kits <= 4 * (2 ** site) and stock <= 8+site*8 and 40*stock <= quality <= 100*stock
            and batches <= 100000000):
        raise ValueError("Inventory outside limits")
    return ("-- Imported 0.1 inventory. No cash, no active shift.\n"
            f"return {{kits={kits},stock={stock},quality={quality},site={site},"
            f"level={level},workers={workers},batches={batches}}}\n")

def stage(archive, dest, pocket, legacy=None):
    if pocket.suffix.lower() != ".asi" or not pocket.is_file() or not pocket.stat().st_size:
        raise ValueError("Supply the built Windows x64 NightshiftPocket.asi via --pocket.")
    license_path = ROOT / "native" / "KEROSENE-LICENSE.txt"
    if not license_path.is_file():
        raise FileNotFoundError("Missing native/KEROSENE-LICENSE.txt")
    if hashlib.sha256(archive.read_bytes()).hexdigest() != DIGEST:
        raise ValueError("Unexpected VISE runner archive. Obtain the official 0.9.0 Windows x64 release.")
    seed = inventory(legacy) if legacy else None
    dest.mkdir(parents=True,exist_ok=False)
    with zipfile.ZipFile(archive) as z:
        for rel in FILES:
            target = dest / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(z.read(BUNDLE + "/" + rel))
    shutil.copyfile(pocket, dest / "plugins" / "NightshiftPocket.asi")
    shutil.copyfile(license_path, dest / "licenses" / "KEROSENE-LICENSE.txt")
    (dest/"vise.ini").write_text(
        "[vise]\ntick_hz = 60\ngame_tick = frame\nlog_level = info\nenable_overlay = false\nenable_luau_watch = true\n",
        encoding="ascii")
    # Keep local prototypes and diagnostic scripts out of the active scripts folder.
    for p in [ROOT/"scripts"/"NightshiftLab.luau", *(ROOT/"scripts/lib").glob("ns_*.luau")]:
        target = dest/p.relative_to(ROOT)
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(p,target)
    if seed:
        (dest/"scripts/lib/ns_seed.luau").write_text(seed,encoding="ascii")

if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("archive",type=Path)
    cli.add_argument("stage",type=Path)
    cli.add_argument("--pocket", type=Path, required=True, help="Built Windows x64 NightshiftPocket.asi")
    cli.add_argument("--legacy",type=Path)
    args=cli.parse_args()
    stage(args.archive,args.stage,args.pocket,args.legacy)
