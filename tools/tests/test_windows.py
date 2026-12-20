"""Check Windows path handling without invoking Visual Studio."""
import io
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gtamods as gm
import local_windows as windows


@patch.dict(os.environ, {"GTAMODS_BUILD_ROOT": ""})
class WindowsTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.work = self.root / "run"
        self.work.mkdir()
        # Allow for long temporary paths on the test machine.
        n = len(str(self.root).encode("utf-16-le")) // 2
        limit = patch.object(windows, "BUILD_PATH_BUDGET", max(windows.BUILD_PATH_BUDGET, n + 16))
        limit.start()
        self.addCleanup(limit.stop)
        self.long_work = self.root / ("x" * max(1, 141 - n)) / "runs" / "Demo-12345678"

    def test_short_build_is_retained_and_never_reused(self):
        with windows.native_build(self.work) as build:
            self.assertEqual(build, self.work / "build")
            (build / "keep").touch()
        with self.assertRaises(FileExistsError), windows.native_build(self.work):
            self.fail("Reused an existing build")
        self.assertTrue((build / "keep").is_file())

    def test_long_build_uses_unique_temp_and_preserves_run(self):
        self.long_work.mkdir(parents=True)
        with patch.object(tempfile, "gettempdir", return_value=str(self.root)), \
                windows.native_build(self.long_work) as first:
            self.assertEqual(first.parent, self.root)
            (first / "cache").touch()
            with windows.native_build(self.long_work) as second:
                self.assertNotEqual(first, second)
                self.assertTrue(second.is_dir())
            self.assertFalse(second.exists())
            self.assertTrue((first / "cache").exists())
        self.assertFalse(first.exists())
        self.assertEqual(list(self.long_work.iterdir()), [])

    def test_relative_override_follows_checkout(self):
        checkout = self.root / "checkout"
        scratch = self.root / "b"
        scratch.mkdir()
        os.environ["GTAMODS_BUILD_ROOT"] = "../b"
        with patch.object(gm, "ROOT", checkout), windows.native_build(self.work) as build:
            self.assertEqual(build.parent, scratch)

    def test_override_cleans_only_scratch_on_failure(self):
        os.environ["GTAMODS_BUILD_ROOT"] = str(self.root)
        log = self.work / "configure.log"
        with self.assertRaises(SystemExit) as exc:
            with windows.native_build(self.work) as build:
                self.assertEqual(build.parent, self.root)
                log.write_bytes(b"failure")
                raise SystemExit(7)
        self.assertEqual(exc.exception.code, 7)
        self.assertFalse(build.exists())
        self.assertEqual(log.read_bytes(), b"failure")

    def test_missing_unsafe_or_long_root_explains_override(self):
        source = self.root / "src"
        source.mkdir()
        self.long_work.mkdir(parents=True)
        for root in (self.root / "missing", source, self.long_work):
            os.environ["GTAMODS_BUILD_ROOT"] = str(root)
            with self.subTest(root=root), patch.object(gm, "ROOT", source), \
                    self.assertRaisesRegex(ValueError, "GTAMODS_BUILD_ROOT"), \
                    windows.native_build(self.work):
                self.fail("Accepted an unusable build path")
        self.assertEqual(list(self.long_work.iterdir()), [])

    def test_redirected_streams_use_utf8(self):
        out = io.TextIOWrapper(io.BytesIO(), encoding="cp1250")
        err = io.TextIOWrapper(io.BytesIO(), encoding="cp1250")
        with out, err, patch.object(sys, "stdout", out), patch.object(sys, "stderr", err):
            windows.configure_stdio()
            for stream in (out, err):
                stream.write("東京")
                stream.flush()
                self.assertEqual(stream.buffer.getvalue(), "東京".encode("utf-8"))


if __name__ == "__main__":
    unittest.main()
