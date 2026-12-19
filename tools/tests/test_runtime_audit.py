"""Verify session boundaries and launch decisions with synthetic logs only."""
from contextlib import nullcontext, redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import local_play as play
from test_telemetry import HOST, START, THREE, sample


class RuntimeAuditTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.run = self.home / "private/runs/fixture"
        (self.run / "runner").mkdir(parents=True)
        self.host = self.run / "vodka.log"
        self.vise = self.run / "runner/vise.log"
        self.host.write_text(HOST)
        self.vise.write_text(START + THREE)
        self.meta = {"schema": "gtamods.play.v1", "nightshift": False, "profile": "authoring"}

    def test_monitor_requires_consistent_saved_and_current_results(self):
        play.profiles.save(self.run / "session.json", self.meta)
        args = SimpleNamespace(action="monitor", run=self.run)
        for saved, tail, current, expected in (
                ("passed", "", "passed", 0), ("failed", "", "passed", 1),
                ("passed", "title: ending\n", "ended", 0),
                ("passed", "title: ending\nERROR test\n", "failed", 1),
                ("passed", "ERROR test\n", "failed", 1)):
            with self.subTest(saved=saved, current=current):
                result = {"status": saved, "shutdown": "closed", "exit_code": 0}
                play.profiles.save(self.run / "result.json", result)
                self.host.write_text(HOST + tail)
                with redirect_stdout(StringIO()) as output:
                    self.assertEqual(play.review(self.home, args), expected)
                self.assertEqual(json.loads(output.getvalue())["current_logs"]["status"], current)
                self.assertEqual(play.profiles.load(self.run / "result.json"), result)

    def test_hold_and_both_frames_restart_across_discontinuities(self):
        frames = self.run / "frames"
        frames.mkdir()
        proc = SimpleNamespace(pid=42, poll=lambda: None)
        args = SimpleNamespace(hold=2, timeout=20, frames=True)
        observe = play.observe

        def capture(folder, excluded):
            (folder / "now").unlink()
            name = f"frame-{len(excluded) + 1}.png"
            (folder / name).touch()
            return name

        for case in ("sequence reset", "reload", "new VISE", "new VODKA", "poll gap"):
            times = [0, 1, 7, 8, 9, 10] if case == "poll gap" else list(range(6))
            steps = iter(range(len(times)))
            before = START + THREE + sample(4)

            def read(folder, meta):
                i = next(steps)
                restarted = i >= 2
                self.host.write_text(HOST * (2 if restarted and case == "new VODKA" else 1))
                prefix = START
                if restarted and case == "reload":
                    prefix = before + "[INFO] Luau scripts reloaded\n"
                if restarted and case == "new VISE":
                    prefix = before + START
                seq = 3 + times[i] - (2 if restarted and case == "sequence reset" else 0)
                self.vise.write_text(prefix + "".join(sample(j) for j in range(1, seq + 1)))
                return observe(folder, meta)

            count = len(list(frames.glob("*.png")))
            with (self.subTest(case=case), patch.object(play, "observe", side_effect=read),
                  patch.object(play, "final_capture", side_effect=capture),
                  patch.object(play.time, "monotonic", side_effect=[0, *times]),
                  patch.object(play.time, "sleep"), redirect_stdout(StringIO())):
                result = play.await_ready(self.run, proc, self.meta, args)
                self.assertEqual(result["status"], "passed")
                self.assertEqual(result["elapsed_seconds"], times[-1])
                self.assertEqual(result["initial_frame"], f"frame-{count + 2}.png")
                self.assertEqual(result["final_frame"], f"frame-{count + 3}.png")

    def test_close_rechecks_logs_after_zero_exit(self):
        source = self.home / "source"
        (source / "saves").mkdir(parents=True)
        (source / "storage").mkdir()
        (source / "settings.ini").write_bytes(b"fixture")
        args = SimpleNamespace(profile="clean", close=True, timeout=5, hold=0, frames=False,
                               hud_dx12=False, title_a=False)
        cfg = {"launch": {"console": "fixture"}}
        warm = {"args": [], "env": {}}
        proc = SimpleNamespace(pid=42, poll=lambda: proc.code)

        def spawn(*args, cwd, **kwargs):
            proc.run, proc.code = cwd.parent, None
            (proc.run / "vodka.log").write_text(HOST)
            return proc

        def close(child, exe):
            (child.run / "vodka.log").write_text(HOST + "title: ending\n" + tail)
            child.code = 0
            return "closed"

        with (patch.object(play, "dependencies"), patch.object(play, "version", return_value={}),
              patch.object(play, "session_lock", return_value=nullcontext()),
              patch.object(play, "read_plan", return_value=("fixture", warm)),
              patch.object(play, "copy_runner", return_value={}),
              patch.object(play.profiles, "configuration", return_value=(None, cfg, None)),
              patch.object(play.profiles, "save_source", return_value=source),
              patch.object(play.profiles, "check_profile"), patch.object(play.profiles, "idle"),
              patch.object(play.shutil, "disk_usage", return_value=SimpleNamespace(free=2**31)),
              patch.object(play.subprocess, "CREATE_NO_WINDOW", 0, create=True),
              patch.object(play.subprocess, "Popen", side_effect=spawn),
              patch.object(play, "close_owned", side_effect=close), redirect_stdout(StringIO())):
            for tail, status in (("", "ended"), ("ERROR private\n", "failed")):
                with self.subTest(status=status):
                    self.assertEqual(play.launch(self.home, args), int(status == "failed"))
                    result = play.profiles.load(proc.run / "result.json")
                    self.assertEqual(result["evidence"]["status"], "passed")
                    self.assertEqual(result["final_logs"]["status"], status)
                    self.assertEqual(result["status"], "failed" if tail else "passed")
                    self.assertNotIn("private", json.dumps(result["final_logs"]))

    def test_shutdown_checks_reject_partial_or_missing_logs(self):
        before = play.observe(self.run, self.meta)
        self.host.write_text(HOST + "title: ending\n")
        for suffix in ("[INFO] vise_core shutdown\n", "[INFO] [GtaModsDiag] {", "[ERROR] fixture\n"):
            self.vise.write_text(START + THREE + suffix)
            final = play.final_log_check(play.observe(self.run, self.meta), before)
            self.assertEqual(final["status"], "ended" if "shutdown" in suffix else "failed")
        self.vise.unlink()
        final = play.final_log_check(play.observe(self.run, self.meta), before)
        self.assertEqual(final["status"], "failed")

    def test_probe_and_plugins_must_match_their_deployed_owners(self):
        probe, marker, plugin = "scripts/GtaModsDevTools.luau", "scripts/Interaction.luau", "plugins/Own.asi"
        files = {probe: "1" * 64, marker: "2" * 64, plugin: "3" * 64}
        owners = {"DevTools": {probe: files[probe]}, "examples/Interaction": {marker: files[marker]}}
        plugins = {plugin: files[plugin]}
        with (patch.object(play.local_deploy, "deployed_projects", return_value=owners),
              patch.object(play.local_deploy, "deployed_plugins", return_value=plugins)):
            self.assertEqual(play.deployment_provenance(self.home, files, "axis"), plugins)
            for key in files:
                with self.subTest(key=key), self.assertRaises(ValueError):
                    play.deployment_provenance(self.home, {**files, key: "4" * 64}, "axis")
            owners["Impostor"] = owners.pop("DevTools")
            with self.assertRaisesRegex(ValueError, "DevTools"):
                play.deployment_provenance(self.home, files, False)


if __name__ == "__main__":
    unittest.main()
