"""Synthetic in-memory VODKA byte streams. No screenshots or game dependencies."""
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
import zlib

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import local_scene as scene


def chunk(kind, data=b""):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def fixture(left=25, right=225, *, size=(16, 9), filter_byte=0, compressed=None):
    header = struct.pack(">IIBBBBB", *size, 8, 2, 0, 0, 0)
    if compressed is None:
        row = bytes([filter_byte] + [left] * 24 + [right] * 24)
        compressed = zlib.compress(row * 9)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", compressed[:2])
            + chunk(b"IDAT", compressed[2:]) + chunk(b"IEND"))


class SceneTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.run = root / "PRIVATE"
        self.folder = self.run / "frames"
        self.folder.mkdir(parents=True)
        self.initial = self.folder / "frame-7.png"
        self.final = self.folder / "frame-10.png"
        self.known = root / "PRIVATE-reference.png"
        self.frames = {self.initial: fixture(225, 25), self.final: fixture(), self.known: fixture(26, 226)}
        for marker in self.frames:
            marker.touch()
        self.session = dict(schema="gtamods.play.v1", captures=True)
        self.result = dict(schema="gtamods.result.v1", status="passed", evidence={"passed": True},
                           original_files_unchanged=True, initial_frame=self.initial.name,
                           final_frame=self.final.name, private="PRIVATE")

    def inspect(self, reference=None, *, passed=False):
        for name, value in (("session", self.session), ("result", self.result)):
            (self.run / f"{name}.json").write_text(json.dumps(value), encoding="utf-8")
        # Empty markers exercise real path checks. The synthetic bytes stay in memory.
        with patch.object(scene, "_read", side_effect=self.frames.__getitem__):
            report = scene.inspect_scene(self.run, reference)
        self.assertNotIn("PRIVATE", json.dumps(report, allow_nan=False))
        self.assertEqual(report["passed"], passed, report)
        self.assertEqual(report["status"], "passed" if passed else "failed")
        self.assertEqual(not report["reasons"], passed)
        self.assertFalse(report["gameplay_inputs_verified"])
        self.assertFalse(report["hud_visibility_verified"])
        return report

    def test_scoped_success_uses_recorded_frames_and_does_not_change_results(self):
        (self.folder / "frame-11.png").touch()
        result = self.inspect(passed=True)
        self.assertEqual(result["initial_source"], "recorded")
        self.assertEqual((result["initial_frame"], result["final_frame"]), (7, 10))
        self.assertIsNone(result["reference_similar"])
        self.assertAlmostEqual(result["change_mae"], 200 / 255, places=6)
        self.assertAlmostEqual(result["final"]["contrast"], 100 / 255, places=6)
        self.assertEqual(json.loads((self.run / "result.json").read_text(encoding="utf-8")), self.result)

    def test_reference_match_and_mismatch(self):
        matched = self.inspect(self.known, passed=True)
        self.assertTrue(matched["reference_similar"])
        self.assertAlmostEqual(matched["reference_mae"], 1 / 255, places=6)
        self.frames[self.known] = self.frames[self.initial]
        mismatch = self.inspect(self.known)
        self.assertFalse(mismatch["reference_similar"])
        self.assertGreater(mismatch["reference_mae"], mismatch["thresholds"]["max_reference_mae"])

    def test_reference_must_be_separate_readable_and_nonblank(self):
        self.inspect(self.final)
        self.inspect(self.run / "missing-PRIVATE.png")
        for data in (fixture(0, 0), b"PRIVATE"):
            self.frames[self.known] = data
            self.inspect(self.known)

    def test_reference_cannot_rescue_static_or_nearly_static_captures(self):
        for value in (25, 26):
            self.frames[self.initial] = fixture(value, 225)
            report = self.inspect(self.known)
            self.assertTrue(report["reference_similar"])
            self.assertLess(report["change_mae"], report["thresholds"]["min_change_mae"])

    def test_blank_or_low_contrast_endpoints_fail(self):
        for path in (self.initial, self.final):
            original = self.frames[path]
            for value in (0, 128, 255):
                self.frames[path] = fixture(value, min(value + 1, 255))
                self.assertIn("contrast", self.inspect()["reasons"][0])
            self.frames[path] = original

    def test_missing_and_malformed_capture_data(self):
        good = fixture()
        corrupt = good[:29] + bytes([good[29] ^ 1]) + good[30:]
        for data in (b"", good[:-1], good[:-12], good + b"PRIVATE", corrupt, fixture(filter_byte=1),
                     fixture(size=(0, 9)), fixture(size=(8192, 8192)), fixture(compressed=b"PRIVATE"),
                     fixture(compressed=zlib.compress(bytes(441))[:-1]),
                     fixture(compressed=zlib.compress(bytes(441)) + b"extra"),
                     fixture(compressed=zlib.compress(bytes(10_000)))):
            self.frames[self.final] = data
            self.assertIn("final", self.inspect()["reasons"][0])
        self.final.unlink()
        self.assertIn("missing", self.inspect()["reasons"][0])

    def test_no_fallback_to_unrecorded_final_or_invalid_initial(self):
        for key in ("initial_frame", "final_frame"):
            for bad in (None, {}, "PRIVATE", "../frame-7.png", "frame-10.png:ads", "frame-9.png"):
                with self.subTest(key=key, bad=bad):
                    saved = self.result[key]
                    self.result[key] = bad
                    self.inspect()
                    self.result[key] = saved
        self.result["initial_frame"] = self.final.name
        self.inspect()

    def test_legacy_initial_excludes_automatic_and_later_frames(self):
        del self.result["initial_frame"]
        for name in ("frame-1.png", "frame-8.png", "frame-12.png"):
            (self.folder / name).touch()
        self.assertEqual(self.inspect(passed=True)["initial_source"], "inferred")
        (self.folder / "frame-9.png").touch()
        self.inspect()

    def test_automatic_frames_alone_cannot_establish_change(self):
        del self.result["initial_frame"]
        self.initial.unlink()
        (self.folder / "frame-8.png").touch()
        self.assertIn("earlier", self.inspect()["reasons"][0])

    def test_missing_and_unreadable_metadata_are_private(self):
        self.assertIn("missing", scene.inspect_scene(self.run)["reasons"][0])
        (self.run / "session.json").write_text("PRIVATE", encoding="utf-8")
        report = scene.inspect_scene(self.run)
        self.assertFalse(report["passed"])
        self.assertNotIn("PRIVATE", json.dumps(report))

    def test_cannot_promote_failed_timeout_or_missing_evidence(self):
        for fields in (dict(status="timeout"), dict(status="failed"), dict(original_files_unchanged=False), dict(exit_code=1),
                       dict(schema="PRIVATE"), dict(evidence=None), dict(evidence={"passed": False})):
            with self.subTest(fields=fields), patch.dict(self.result, fields):
                self.inspect()
        self.session["captures"] = False
        self.inspect()


if __name__ == "__main__":
    unittest.main()
