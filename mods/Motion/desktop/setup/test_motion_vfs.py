"""Offline guard checks using a synthetic PE header and no executable code."""
import hashlib
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import motion_vfs as vfs


class MotionVfsTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
