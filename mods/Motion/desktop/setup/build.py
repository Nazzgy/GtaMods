"""Bundle only redistributable runtime files from a desktop build."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

src = Path(__file__).resolve().parent
sys.path.insert(0, str(src))
import motion_vfs
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("studio", type=Path)
parser.add_argument("atlas", type=Path, help="Patched OpenRage source directory")
parser.add_argument("readers", type=Path, help="Pinned openRAGE reader source")
parser.add_argument("tiles", type=Path, help="Approved Leonida tiles, six levels")
parser.add_argument("output", type=Path)
args = parser.parse_args()
out = args.output.resolve()
if out.exists() or out.is_relative_to(src.parents[3]):
    parser.error("Choose a new installer outside the repository")
motion_vfs.verify_embedded(args.atlas, args.studio / "motion_atlas.dll")
fw = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319"
with tempfile.TemporaryDirectory(dir=out.parent) as temp:
    payload = Path(temp) / "payload.bin"
    with zipfile.ZipFile(payload, "w", zipfile.ZIP_DEFLATED, compresslevel=5) as z:
        for path in ("MotionStudio.exe", "motion_atlas.dll", "Library/hc_motion85.zcd",
                     "Engine/index.exe", "Engine/clips.exe", "Engine/motionreader.exe",
                     "Engine/motionparts.exe", "Blender/Sequence.py", "Blender/ViseLive.py",
                     "VISE/scripts/MotionStudioPair.luau", "VISE/scripts/MotionStudioPose.luau",
                     "VISE/scripts/lib/motion_interior.luau"):
            z.write(args.studio / path, "Studio/" + path)
        for name in ("cast", "wardrobe", "outfits"):
            z.writestr(f"Studio/Library/{name}.tsv", b"")
        for level, columns in enumerate((1, 2, 3, 6, 12, 23)):
            for x in range(columns):
                for y in range(1 << level):
                    tile = f"{level}-{x}-{y}.jpg"
                    z.write(args.tiles / tile, "Studio/Local/Atlas/Leonida/" + tile)
        for name in ("VISE.txt", "GPL-3.txt"):
            z.write(src.parent / name, "Licenses/" + name)
        for name in ("LICENSE", "NOTICE.md", "THIRD_PARTY_LICENSES.md"):
            z.write(args.readers / name, "Licenses/Readers/" + name)
        for name in ("LICENSE", "LICENSE-third-party.md"):
            z.write(args.atlas / name, "Licenses/Atlas/" + name)
        z.write(src / "README.txt", "README.txt")
    subprocess.run([fw / "csc.exe", "/nologo", "/target:winexe", "/platform:x64",
                    "/optimize+", "/codepage:65001", "/out:" + str(out),
                    "/resource:" + str(payload) + ",Payload",
                    "/r:System.Windows.Forms.dll", "/r:System.IO.Compression.dll",
                    src / "Setup.cs"], check=True)
