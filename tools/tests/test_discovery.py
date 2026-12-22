"""Discover active projects without a VISE installation or running native code."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import stat
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gtamods as gm
from local_discovery import discover
import local_native
import local_package


class DiscoveryTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve() / "source tree"
        self.root.mkdir()

    def test_existing_mods_are_included_once_without_apps_examples_or_legacy(self):
        with patch.object(gm, "run", side_effect=AssertionError("unexpected execution")):
            names = discover(gm.ROOT)
        self.assertIn("DevTools", names)
        self.assertIn("Motion", names)
        self.assertIn("NightshiftLab", names)
        folders = (p.name for p in (gm.ROOT / "mods").iterdir() if p.is_dir())
        self.assertEqual(names, sorted(folders, key=str.casefold))

    def test_cli_finds_new_luau_native_and_hybrid_projects_without_the_sdk(self):
        local_package.new_mod(self.root, "Zebra")
        local_native.new_project(self.root, "alpha", "cpp")
        local_native.new_project(self.root, "Bravo", "hybrid")
        (self.root / "mods/README.md").touch()
        (self.root / "apps/DesktopTool").mkdir(parents=True)
        (self.root / "examples/Demo").mkdir(parents=True)
        output = io.StringIO()
        with (
            patch.object(gm, "ROOT", self.root),
            patch.object(sys, "argv", ["gtamods.py", "discover", "--json"]),
            patch.object(gm, "dependencies", side_effect=AssertionError("unexpected SDK access")),
            patch.object(gm, "cmake_tools", side_effect=AssertionError("unexpected native build")),
            redirect_stdout(output),
        ):
            gm.main()
        self.assertEqual(json.loads(output.getvalue()), ["alpha", "Bravo", "Zebra"])

    def test_unrecognized_directory_is_reported_instead_of_skipped(self):
        local_package.new_mod(self.root, "Good")
        (self.root / "mods/Unfinished").mkdir()
        with self.assertRaisesRegex(ValueError, "mods/Unfinished"):
            discover(self.root)

    def test_project_id_must_be_a_safe_cli_name(self):
        (self.root / "mods/--help").mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "mods/--help"):
            discover(self.root)

    def test_unmarked_native_sources_cannot_be_mistaken_for_a_luau_project(self):
        project = local_package.new_mod(self.root, "Mixed")
        (project / "gtamods.json").unlink(missing_ok=True)
        (project / "native").mkdir()
        (project / "native/CMakeLists.txt").touch()
        with self.assertRaisesRegex(ValueError, "mods/Mixed"):
            discover(self.root)

    def test_incomplete_native_projects_fail_before_the_trust_decision(self):
        project = local_native.new_project(self.root, "Incomplete", "cpp")
        (project / "native/CMakeLists.txt").unlink()
        with self.assertRaisesRegex(ValueError, "mods/Incomplete"):
            discover(self.root)

    def test_existing_v1_marker_is_supported_but_unknown_kinds_fail(self):
        project = local_native.new_project(self.root, "Existing", "cpp")
        marker = project / "gtamods.json"
        marker.write_text('{"schema":"gtamods.project.v1","kind":"cpp"}', encoding="utf-8")
        self.assertEqual(discover(self.root), ["Existing"])
        marker.write_text('{"schema":"gtamods.project.v1","kind":"other"}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "mods/Existing"):
            discover(self.root)

    def test_native_directory_cannot_be_a_windows_junction(self):
        project = local_native.new_project(self.root, "Alias", "cpp")
        real = Path.lstat

        def junction(path):
            info = real(path)
            if path == project / "native":
                return SimpleNamespace(st_mode=info.st_mode, st_file_attributes=stat.FILE_ATTRIBUTE_REPARSE_POINT)
            return info

        with patch.object(Path, "lstat", junction), self.assertRaisesRegex(ValueError, "mods/Alias"):
            discover(self.root)


if __name__ == "__main__":
    unittest.main()
