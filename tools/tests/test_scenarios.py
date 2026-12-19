"""Synthetic tests for the playtest evidence boundary, without VODKA or input."""
from pathlib import Path
import tempfile
import sys
import json
from types import SimpleNamespace
from contextlib import redirect_stdout
from io import StringIO
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import local_play as play
import local_telemetry as logs


class ScenarioTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "runner").mkdir()
        self.vise = self.root / "runner/vise.log"
        self.host = self.root / "vodka.log"
        self.host.write_text("input script: played on pad slot 0, test steps=8 process_age_s=1.5\n")
        self.vise.write_text("[INFO] [Interaction] R3 acknowledged ms=95000\n"
                             "[INFO] [Interaction] Marker acknowledged\n")

    def walk(self, **changes):
        evidence = {"passed": True, "latest": {"ms": 105000, "car": False}}
        evidence.update(changes)
        with patch.object(play.local_movement, "evaluate", return_value={"passed": True, "status": "passed"}):
            return play.check_walk(self.root, 111, {"ack_marker": True}, evidence, {1: 6110, 2: 6000, 3: 6300})

    def test_one_marker_with_time_and_outcome(self):
        self.assertTrue(self.walk()["interaction"]["passed"])
        original = self.vise.read_text()
        for bad in (original * 2, original.replace("95000", "85000"),
                    original.splitlines()[0], original.splitlines()[1]):
            self.vise.write_text(bad)
            self.assertFalse(self.walk()["passed"])

    def test_incomplete_or_stale_pad_evidence(self):
        self.assertFalse(self.walk(passed=False)["passed"])
        self.assertFalse(self.walk(latest={"ms": 93000, "car": False})["passed"])
        self.assertFalse(self.walk(latest={"ms": 105000, "car": True})["passed"])
        self.host.write_text("input script: not read, none is played")
        self.assertFalse(self.walk()["passed"])

    def test_axis_acknowledgment_needs_a_real_hold_and_outcome(self):
        self.host.write_text("input script: played on pad slot 0, test steps=7 process_age_s=1.5\n")
        text = ("[INFO] [Interaction] Axis significant ms=99100\n"
                "[INFO] [Interaction] Axis acknowledged ms=99460\n"
                "[INFO] [Interaction] Marker acknowledged\n")
        evidence = {"passed": True, "latest": {"ms": 105000, "car": False}}
        for sample in (text, text.replace("99100", "99459"), text.splitlines()[1], text * 2):
            self.vise.write_text(sample)
            with patch.object(play.local_movement, "evaluate", return_value={"passed": True, "status": "passed"}):
                result = play.check_walk(self.root, 111, {"ack_marker": "axis"}, evidence, {1: 6110, 2: 6000, 3: 6300})
            self.assertEqual(result["passed"], sample == text)

    def test_virtual_input_is_fixed_and_local(self):
        env = play.environment({"env": {}}, self.root, False, True, "walk", True)
        script = Path(env["LARP_INPUT_SCRIPT"])
        self.assertEqual(script.parent, self.root)
        steps = script.read_bytes().decode("ascii").splitlines()
        self.assertEqual(steps[:2], ["f720 press A 150", "101s press RIGHT_STICK 350"])
        self.assertEqual(steps[-1], "106.5s stick l 0 0")
        self.assertEqual(len(steps), 8)

    def test_partial_sample_only_retries_while_fresh(self):
        evidence = {"passed": False, "latest": {"ms": 104000}, "vise": {"incomplete": True}}
        self.assertEqual(play.check_walk(self.root, 111, {}, evidence, {1: 6000})["status"], "waiting")
        self.assertEqual(play.check_walk(self.root, 116, {}, evidence, {1: 6000})["status"], "failed")

    def test_clock_calibration_does_not_alias_one_second_game_samples(self):
        offsets = {}
        meta = {"scenario": "walk"}
        t = 90.0
        while t < 100:
            i = int((t - 0.23) // 1.03)
            uptime = round((i * 1.03 + 0.23 - 5.9) * 1000)
            evidence = {"passed": True, "latest": {"ms": uptime, "car": False, "seq": i}}
            play.check_walk(self.root, t, {"ack_marker": False}, evidence, offsets)
            t += play.poll_seconds(meta, t)
        self.assertGreaterEqual(len(offsets), 9)
        self.assertTrue(5899 <= min(offsets.values()) <= 5981)
        self.assertEqual(play.poll_seconds({"scenario": "startup"}, 95), 1)
        self.assertEqual(play.poll_seconds(meta, 105), 1)

    def test_loss_of_readiness_restarts_the_capture_pair(self):
        frames = self.root / "frames"
        frames.mkdir()
        def capture(folder, excluded):
            (folder / "now").unlink()
            n = len(list(folder.glob("*.png"))) + 1
            (folder / f"frame-{n}.png").touch()
            return f"frame-{n}.png"
        evidence = [dict(passed=i != 2, status="waiting" if i == 2 else "passed", reasons=[],
                         latest={"seq": i}) for i in range(10)]
        args = SimpleNamespace(hold=2, timeout=9, frames=True)
        proc = SimpleNamespace(pid=123, poll=lambda: None)
        with (patch.object(play, "observe", side_effect=evidence), patch.object(play, "final_capture", capture),
              patch.object(play.time, "monotonic", side_effect=[0, *range(10)]),
              patch.object(play.time, "sleep"), redirect_stdout(StringIO())):
            result = play.await_ready(self.root, proc, {"profile": "development"}, args)
        self.assertEqual(result["initial_frame"], "frame-2.png")
        self.assertEqual(result["final_frame"], "frame-3.png")

    def test_timing_and_model_diagnostics(self):
        data = {"schema": 1, "event": "diag", "seq": 7, "native": True, "ui": False, "perf": True,
                "errors": 0, "model": "banshee", "valid": True, "loaded": False, "avg_us": 0, "max_us": 3,
                "ped": "0x000000000000ABC0", "ignore": "PRIVATE"}
        def record(**changes):
            return json.dumps({**data, **changes}, separators=(",", ":"))
        diag = logs._diagnostic(record())
        self.assertEqual(diag["avg_us"], 0)
        self.assertIs(diag["loaded"], False)
        self.assertNotIn("PRIVATE", str(diag))
        for bad in (dict(seq=0), dict(seq=True), dict(loaded=1), dict(ped="private"), dict(mps=-2),
                    dict(max_us=-1), dict(model="other"), dict(extra="x" * 250)):
            with self.assertRaises(ValueError):
                logs._diagnostic(record(**bad))

    def test_identical_shared_modules_only(self):
        import foundation_cli as cli
        import local_profiles as profiles
        home = self.root.resolve()
        runs = [home / "runs" / name for name in ("One", "Two")]
        name = "scripts/lib/gm_example.luau"
        for folder in runs:
            path = folder / "stage" / name
            path.parent.mkdir(parents=True)
            path.write_bytes(b"return {}")
            (folder / "stage/scripts" / (folder.name + ".luau")).write_bytes(b"return")
            profiles.save(folder / "tested.json", {"schema": "gtamods.test.v1", "passed": 1,
                          "mod": folder.name, "files": profiles.inventory(folder / "stage")})
        files, _ = cli.sources(home, runs)
        self.assertEqual(len(files), 3)
        (runs[1] / "stage" / name).write_bytes(b"return nil")
        info = profiles.load(runs[1] / "tested.json")
        info["files"] = profiles.inventory(runs[1] / "stage")
        profiles.save(runs[1] / "tested.json", info)
        with self.assertRaisesRegex(ValueError, "conflicting"):
            cli.sources(home, runs)

    def test_native_deploy_is_bound_to_named_binary(self):
        import foundation_cli as cli
        import local_profiles as profiles
        work = self.root.resolve() / "runs/sample"
        plugin = work / "stage/plugins/Counter.asi"
        plugin.parent.mkdir(parents=True)
        plugin.write_bytes(b"synthetic module")
        hashes = profiles.inventory(work / "stage")
        receipt = {"schema": "gtamods.test.v1", "passed": 1, "kind": "cpp", "mod": "Counter",
                   "native_sha256": next(iter(hashes.values())), "files": hashes}
        profiles.save(work / "tested.json", receipt)
        files, digests = cli.sources(self.root.resolve(), [work])
        self.assertEqual(digests, hashes)
        self.assertIn("plugins/Counter.asi", files)
        profiles.save(work / "tested.json", {**receipt, "native_sha256": "0" * 64})
        with self.assertRaises(ValueError):
            cli.sources(self.root.resolve(), [work])


if __name__ == "__main__":
    unittest.main()
