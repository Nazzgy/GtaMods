"""Offline guard checks using a synthetic PE header and no executable code."""
import hashlib
import json
from pathlib import Path
import runpy
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build as installer
import motion_vfs as vfs


class MotionVfsTests(unittest.TestCase):
    def test_installer_uses_live_scripts_and_only_the_interior_library(self):
        self.assertEqual(installer.REPO / "apps/Kamovice/setup", installer.HERE)
        mods = installer.REPO / "mods"
        motion = mods / "Motion"
        interior = mods / "InteriorObjRemove"
        live_files = set(json.loads((motion / "gtamods.json").read_text(encoding="utf-8"))["files"])
        removal_files = set(json.loads((interior / "gtamods.json").read_text(encoding="utf-8"))["files"])
        library = "scripts/lib/interior_obj_remove.luau"
        self.assertEqual(removal_files, {"scripts/InteriorObjRemove.luau", library})
        self.assertTrue(live_files.isdisjoint(removal_files))
        scripts = {name.removeprefix("VISE/") for name in installer.STAGED if name.startswith("VISE/")}
        self.assertEqual(scripts, live_files | {library})
        studio = self.atlas / "Studio"
        runpy.run_path(str(installer.HERE.parent / "build.py"))["stage_vise_scripts"](studio)
        tree = studio / "VISE"
        self.assertEqual({p.relative_to(tree).as_posix() for p in tree.rglob("*") if p.is_file()}, scripts)
        for name in scripts:
            source = interior if name == library else motion
            self.assertEqual((tree / name).read_bytes(), (source / name).read_bytes(), name)

    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.atlas = Path(work.name).resolve()
        (self.atlas / "src").mkdir()
        self.plugin = self.atlas / vfs.PLUGIN
        self.dll = self.atlas / "motion_atlas.dll"
        data = bytearray(128)
        data[:2] = b"MZ"
        data[60] = 64
        data[64:70] = b"PE\0\0\x64\x86"
        data[87:90] = b"\x20\x0b\x02"
        self.payload = bytes(data)
        self.plugin.write_bytes(self.payload)

    def test_external_plugin_must_match_tested_binary_and_patch(self):
        with self.assertRaises(ValueError):
            vfs.prepare(self.atlas, tested_vfs=self.plugin)
        with mock.patch.object(vfs, "TESTED_PLUGIN", hashlib.sha256(self.payload).hexdigest()), \
                mock.patch.object(vfs, "TESTED_PATCH", "0" * 64):
            with self.assertRaises(ValueError):
                vfs.prepare(self.atlas, tested_vfs=self.plugin)
        self.assertFalse((self.atlas / "src/motion_vfs").exists())

    def test_only_a_windows_x64_dll_can_be_embedded(self):
        for data in (b"", b"MZ", self.payload[:65],
                     self.payload.replace(b"\x64\x86", b"\x4c\x01"),
                     self.payload.replace(b"\x20\x0b\x02", b"\x00\x0b\x02")):
            with self.assertRaises(ValueError):
                vfs.notice(data)

    def test_installer_rejects_stale_binary_and_missing_notice(self):
        with mock.patch.object(vfs, "build", return_value=self.payload):
            vfs.prepare(self.atlas)
        info = vfs.notice(self.payload)
        self.assertIn(hashlib.sha256(self.payload).hexdigest().encode(), info)
        self.assertIn(b"MIT License", info)
        for data in (b"old library", self.payload, info, info + self.payload[:-1]):
            self.dll.write_bytes(data)
            with self.assertRaises(ValueError):
                vfs.verify_embedded(self.atlas, self.dll)
        self.dll.write_bytes(b"fixture" + info + self.payload)
        vfs.verify_embedded(self.atlas, self.dll)

    def test_installer_rejects_stale_atlas_even_when_preview_contains_a_dll(self):
        stage = self.atlas / "stage"
        root = self.atlas / "preview"
        for folder in (stage, root):
            (folder / "Studio").mkdir(parents=True)
        with mock.patch.object(vfs, "build", return_value=self.payload):
            vfs.prepare(self.atlas)
        (root / "Studio/motion_atlas.dll").write_bytes(vfs.notice(self.payload) + self.payload)
        (stage / "Studio/motion_atlas.dll").write_bytes(b"old DLL")
        with self.assertRaisesRegex(ValueError, "Rebuild motion_atlas"):
            installer.prepare(root, stage, self.atlas, self.atlas / "setup.exe", self.atlas / "extract")

    def test_installer_uses_current_stage_and_exact_map_grid(self):
        stage = self.atlas / "stage"
        root = self.atlas / "preview"
        lib = root / "Studio/Library"
        (lib / "LooksHD").mkdir(parents=True)
        (lib / "cast.tsv").write_text("cs_mandy\tped_mandy\tStory\tMandy\t1\tLocal\n", encoding="utf8")
        (lib / "LooksHD/private.json").write_text("{}", encoding="utf8")
        tiles = root / "Studio/Local/Atlas/Leonida"
        tiles.mkdir(parents=True)
        (tiles / "5-999-999.jpg").write_bytes(b"extra")
        files = dict(installer.manifest(root, stage, self.atlas))
        for name in ("Kamovice.exe", "motion_atlas.dll", "Engine/index.exe", "Engine/clips.exe",
                     "VISE/scripts/KamoviceLive.luau", "VISE/scripts/KamoviceGarage.luau", "VISE/scripts/lib/kamovice_spawn.luau", "VISE/scripts/lib/interior_obj_remove.luau",
                     "Blender/Sequence.py", "Library/hc_motion85.zcd", "Engine/inkreader.exe",
                     "Library/Tattoos.tsv", "Library/StripClub.tsv"):
            self.assertEqual(files["Studio/" + name], stage / "Studio" / name)
        self.assertIn("Studio/Library/LooksHD/ped_mandy.json", files)
        self.assertNotIn("Studio/Library/LooksHD/private.json", files)
        self.assertEqual(sum(name.startswith("Studio/Local/Atlas/Leonida/") for name in files), 993)
        self.assertNotIn("Studio/Local/Atlas/Leonida/5-999-999.jpg", files)
        self.assertIn("Studio/Local/Atlas/Leonida/5-22-31.jpg", files)
        with self.assertRaisesRegex(ValueError, "0-0-0.jpg"):
            installer.checked_file(files["Studio/Local/Atlas/Leonida/0-0-0.jpg"])

    def test_installer_rejects_profile_paths_and_credentials(self):
        markers = installer.private_markers(self.atlas)
        profile = ("X:", "Users", "Example", "work")
        for text in ("\\".join(profile), "\\\\".join(profile).upper(), "/".join(profile),
                     "github_pat_example", "ghp_example", self.atlas.as_posix() + "/work"):
            for encoding in ("utf-8", "utf-16-le"):
                with self.assertRaisesRegex(ValueError, "Local paths"):
                    installer.check_payload("member", text.encode(encoding), markers)
        installer.check_payload("member", b"Studio/Library/cast.tsv", markers)


if __name__ == "__main__":
    unittest.main()
