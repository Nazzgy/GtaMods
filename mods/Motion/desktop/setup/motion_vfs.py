"""Prepare Motion's private VFS payload for embedding in an external Atlas build."""
import argparse
import hashlib
import mmap
from pathlib import Path
import struct
import subprocess
import tempfile
import zipfile


HERE = Path(__file__).resolve().parent
UPSTREAM = "https://github.com/letilav0/VISE.git"
REVISION = "55d46f99bba3b9fd47bdf99e0f54cf17b2fecd41"
PATCH = HERE / "motion-vfs.patch"
VERSION = "0.9.7"
# Only this exact patch and binary pair may skip recompilation.
TESTED_PATCH = "03d9faeed28c0f2d1062d4bdf5db2e1f92a90dfbd39a2f6a75577d101adbebf3"
TESTED_PLUGIN = "95ab24a728a3af62b4f796f80d9674dc01cd8b40f5e140436b9d3705e46bc1f1"
PLUGIN = "vise-vfs.asi"
NOTICE = "Motion-VFS.txt"


def source_tree(work, vise):
    """Use only the pinned Git object. The contributor's checkout stays untouched."""
    if vise is None:
        vise = work / "upstream"
        subprocess.check_call(["git", "init", "-q", vise])
        subprocess.check_call(["git", "-C", vise, "fetch", "--quiet", "--no-tags",
                               "--depth=1", UPSTREAM, REVISION])
    archive = work / "source.zip"
    # The top-level CMake file configures SDK and console targets too. Exclude
    # the menu and Luau trees so a VFS-only build needs no FetchContent downloads.
    subprocess.check_call([
        "git", "--no-replace-objects", "-C", vise, "archive", "--format=zip", "-o", archive,
        REVISION, "--", "CMakeLists.txt", "LICENSE", "cmake", "sdk", "core/include",
        "core/src/call_hook.cpp", "core/src/hook_memory.cpp", "core/src/hook_memory.hpp",
        "core/src/thread_suspend.cpp", "core/src/native_registry.cpp", "plugins/CMakeLists.txt",
        "plugins/vise-console", "plugins/vise-vfs",
    ])
    src = work / "src"
    with zipfile.ZipFile(archive) as source:
        source.extractall(src)
    if (src / "LICENSE").read_text(encoding="utf8") != (HERE.parent / "VISE.txt").read_text(encoding="utf8"):
        raise ValueError("Check the Motion VFS license against the pinned source")
    subprocess.check_call(["git", "apply", "--whitespace=error", PATCH], cwd=src)
    return src


def build(work, vise):
    src = source_tree(work, vise)
    build_dir = work / "build"
    subprocess.check_call([
        "cmake", "-S", src, "-B", build_dir, "-G", "Ninja Multi-Config",
        "-DCMAKE_COMPILE_WARNING_AS_ERROR=ON", "-DFETCHCONTENT_FULLY_DISCONNECTED=ON",
        "-DVISE_BUILD_PLUGINS=ON", "-DBUILD_TESTING=ON", "-DVISE_BUILD_MENU_PLUGIN=OFF",
        "-DVISE_BUILD_TEXTURES_PLUGIN=OFF", "-DVISE_BUILD_MNK_PLUGIN=OFF",
    ])
    subprocess.check_call(["cmake", "--build", build_dir, "--config", "Release", "--parallel", "4",
                           "--target", "vise_vfs_asi", "vise_vfs_tests"])
    binaries = build_dir / "plugins/vise-vfs/Release"
    subprocess.check_call([binaries / "vise_vfs_tests.exe"], cwd=build_dir)
    return (binaries / PLUGIN).read_bytes()


def notice(binary):
    if len(binary) < 64 or binary[:2] != b"MZ":
        raise ValueError("Motion VFS is not a Windows plugin")
    offset, = struct.unpack_from("<I", binary, 60)
    if (binary[offset:offset + 6] != b"PE\0\0\x64\x86" or offset + 26 > len(binary)
            or not binary[offset + 23] & 0x20 or binary[offset + 24:offset + 26] != b"\x0b\x02"):
        raise ValueError("Expected a Windows x64 DLL for Motion VFS")
    license_text = (HERE.parent / "VISE.txt").read_text(encoding="utf8")
    return (
        f"Motion Studio | Per-placement collision module for VISE {VERSION} | Windows x64\n"
        f"Base revision {REVISION}\n"
        f"Motion patch SHA-256 {hashlib.sha256(PATCH.read_bytes()).hexdigest()}\n"
        f"plugins/{PLUGIN} SHA-256 {hashlib.sha256(binary).hexdigest()}\n\n"
        "Offline story mode only. Stop the game before installing or removing files.\n"
        "Use one copy of vise-vfs.asi. A script-only export can run without this plugin.\n"
        "For .zbn files enable stream overrides in vise-vfs.ini and restart. Keep the\n"
        "exported scripts and collision file together. Preserve your original settings.\n\n"
        + license_text
    ).encode("utf8")


def prepare(atlas, vise=None, tested_vfs=None):
    folder = atlas / "src/motion_vfs"
    if atlas.is_relative_to(HERE.parents[3]) or not (atlas / "src").is_dir():
        raise ValueError("Use an external Atlas source directory")
    if tested_vfs is not None:
        binary = tested_vfs.read_bytes()
        if (hashlib.sha256(PATCH.read_bytes()).hexdigest() != TESTED_PATCH
                or hashlib.sha256(binary).hexdigest() != TESTED_PLUGIN):
            raise ValueError("The supplied plugin is not the tested Motion VFS build for this patch")
    else:
        with tempfile.TemporaryDirectory(dir=atlas.parent) as temp:
            binary = build(Path(temp), vise)
    info = notice(binary)
    folder.mkdir(exist_ok=True)
    (folder / PLUGIN).write_bytes(binary)
    (folder / NOTICE).write_bytes(info)
    print(f"Motion VFS {VERSION} | {hashlib.sha256(binary).hexdigest()}")


def verify_embedded(atlas, dll):
    """Refuse to package a previous DLL or a module from another release."""
    folder = atlas / "src/motion_vfs"
    binary = (folder / PLUGIN).read_bytes()
    info = notice(binary)
    with dll.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
        if data.find(binary) < 0 or data.find(info) < 0:
            raise ValueError("Rebuild motion_atlas.dll with this version of Motion VFS")


def arguments(parser):
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--vise", type=Path, help="Local Git repository containing the pinned VISE revision")
    group.add_argument("--tested-vfs", type=Path, help="Reuse the exact, hash-checked Motion VFS build")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("atlas", type=Path)
    arguments(cli)
    args = cli.parse_args()
    prepare(args.atlas.resolve(strict=True), args.vise, args.tested_vfs)
