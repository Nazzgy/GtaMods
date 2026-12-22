"""Add Motion Studio's embedded world and interior editor to a clean Atlas checkout."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import motion_vfs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("atlas", type=Path)
    parser.add_argument("--art", type=Path, required=True, help="Same artwork directory as the desktop build")
    motion_vfs.arguments(parser)
    args = parser.parse_args()
    setup = Path(__file__).resolve().parent
    atlas = args.atlas.resolve(strict=True)
    if atlas.is_relative_to(setup.parents[2]):
        parser.error("Use an external Atlas checkout")
    git = ["git", "-C", str(atlas), "-c", "core.autocrlf=false"]
    head = subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip()
    if head != "f7a4f55d7b23fc8cbb2afb95111d8f51b38d564c":
        parser.error("Wrong Atlas revision, see the Kamovice README")
    if subprocess.check_output([*git, "status", "--porcelain"]):
        parser.error("Start from a clean checkout of Atlas with LF line endings")
    logo = (args.art / "Kamovice.png").resolve(strict=True)
    motion_vfs.prepare(atlas, args.vise, args.tested_vfs)
    shutil.copyfile(logo, atlas / "assets/brand/kamovice.png")
    for patch in ("atlas.patch", "atlas-start.patch", "interiors.patch",
                  "atlas-dialogs.patch", "atlas-ui.patch"):
        subprocess.run([*git, "apply", "--whitespace=error", setup / patch], check=True)
    source = setup.parent / "interiors"
    world = atlas / "crates/domain/or-world-gta6/src"
    (world / "motion_rooms").mkdir()
    shutil.copyfile(source / "motion_rooms.rs", world / "motion_rooms.rs")
    shutil.copyfile(source / "tests.rs", world / "motion_rooms/tests.rs")
    for name in ("rooms_ui.rs", "room_collision.rs", "room_collision_geometry.rs",
                 "room_collision_tests.rs", "instance.rs"):
        shutil.copyfile(source / name, atlas / "src" / name)


if __name__ == "__main__":
    main()
