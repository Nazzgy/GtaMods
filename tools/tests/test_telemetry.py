"""Synthetic log checks. No SDK, process launch, screen access or real game data."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gtamods import VISE_VERSION
from local_telemetry import analyze


START = f"""[INFO] vise_core bootstrap started; version={VISE_VERSION}; root=PRIVATE
[INFO] matched target image: build='1.0.2.1'
[INFO] loaded plugin 'vise-luau.asi'
"""
READY = "[INFO] Nightshift 0.4 | player and save ready\n"
LAB = START + """[INFO] Nightshift Pocket 0.4.1 ready
[INFO] Nightshift 0.4 | script loaded
""" + READY
BUILD = '2026-01-01T10:00:00Z  INFO vodka: vodka build version="0.8.1" build="PRIVATE"\n'
HOST = BUILD + """2026-01-01T10:00:05Z  INFO larp_gpu::host: 21.3 fps, 46.9 ms/frame
2026-01-01T10:00:10Z  INFO larp_gpu::host: 28.7 fps, 34.8 ms/frame
"""


def sample(index, **fields):
    data = dict(schema=1, event="sample", seq=index, player=True, hud_draws=20 * index, errors=0)
    return "[INFO] [GtaModsDev] " + json.dumps({**data, **fields}) + "\n"


THREE = sample(1) + sample(2) + sample(3)


class TelemetryTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vise = Path(tmp.name) / "vise.log"
        self.vodka = Path(tmp.name) / "vodka.log"

    def check_logs(self, text, host=HOST, **options):
        self.vise.write_text(text, encoding="utf-8-sig")
        self.vodka.write_text(host, encoding="utf-8")
        report = analyze(self.vise, self.vodka, **options)
        self.assertNotIn("PRIVATE", json.dumps(report, allow_nan=False))
        self.assertEqual(report["passed"], report["status"] == "passed")
        self.assertEqual(report["passed"], not report["reasons"])
        return report

    def test_success_and_sanitized_diagnostics(self):
        last = sample(4, errors=1, ms=4000, pos=[1, 2.5, 3], car=False,
                      extra="PRIVATE", hp="PRIVATE", wx=float("inf"))
        result = self.check_logs(LAB + THREE + last)
        self.assertTrue(result["passed"])
        self.assertEqual(result["consecutive"], 4)
        self.assertEqual(result["vise"]["read_errors"], 1)
        self.assertEqual(result["latest"]["pos"], [1, 2.5, 3])
        self.assertNotIn("wx", result["latest"])
        self.assertEqual(result["fps"], dict(count=2, min=21.3, max=28.7, mean=25.0, latest=28.7))

    def test_missing_logs_and_partial_writes(self):
        self.assertEqual(analyze(self.vise, self.vodka)["status"], "waiting")
        self.assertEqual(self.check_logs(LAB + THREE, BUILD)["status"], "waiting")
        self.assertEqual(self.check_logs(LAB + THREE, HOST + BUILD.split("0.8")[0])["status"], "waiting")
        self.assertEqual(self.check_logs(LAB + THREE + START.split(VISE_VERSION)[0])["status"], "waiting")
        partial = LAB + THREE + '[INFO] [GtaModsDev] {"event":'
        self.assertEqual(self.check_logs(partial)["status"], "waiting")
        self.assertEqual(self.check_logs(partial + "\n")["status"], "failed")

    def test_partial_diagnostics_never_certify_readiness(self):
        diag = ('[INFO] [GtaModsDiag] {"event":"diag","schema":1,"seq":1,"model":"banshee",'
                '"errors":0,"native":true,"ui":false,"perf":true}')
        for line in (diag[:25], diag, sample(4).rstrip()):
            result = self.check_logs(LAB + THREE + line)
            self.assertEqual(result["status"], "waiting")
            self.assertTrue(result["vise"]["incomplete"])
            self.assertFalse(result["vise"]["passed"])
        self.assertTrue(self.check_logs(LAB + THREE + diag + "\n")["passed"])
        self.assertEqual(self.check_logs(LAB + THREE + diag[:25] + "\n")["status"], "failed")
        self.assertEqual(self.check_logs(LAB + THREE + "[INFO] [GtaModsDiag]\n")["status"], "failed")

    def test_optional_status_and_clock_fields_are_typed_when_present(self):
        for key in ("native", "car", "loading", "ticks", "ms"):
            bad = (0, 1, None, "false") if key in ("native", "car", "loading") else (False, None, -1, 0.1)
            for value in bad:
                with self.subTest(key=key, value=value):
                    result = self.check_logs(LAB + THREE + sample(4, **{key: value}))
                    self.assertEqual(result["status"], "failed")
                    self.assertEqual(result["vise"]["malformed"], 1)

    def test_required_versions_and_plugins(self):
        for marker in (VISE_VERSION, "1.0.2.1", "vise-luau.asi", "Pocket 0.4.1", "script loaded"):
            with self.subTest(marker=marker):
                self.assertFalse(self.check_logs(LAB.replace(marker, "unknown") + THREE)["passed"])
        self.assertFalse(self.check_logs(LAB + THREE, HOST.replace("0.8.1", "0.8.10"))["passed"])
        self.assertTrue(self.check_logs(START + THREE, nightshift=False)["passed"])
        unloaded = "[INFO] unloaded plugin 'vise-luau.asi'\n"
        self.assertFalse(self.check_logs(LAB + THREE + unloaded + THREE)["passed"])

    def test_payload_cannot_supply_startup_evidence(self):
        incomplete = LAB.replace("Nightshift Pocket 0.4.1 ready", "")
        forged = sample(4, extra="Nightshift Pocket 0.4.1 ready")
        self.assertFalse(self.check_logs(incomplete + THREE + forged)["passed"])

    def test_latest_boot_only(self):
        old = LAB + THREE + "[ERROR] PRIVATE\n"
        self.assertFalse(self.check_logs(old + START)["passed"])
        self.assertTrue(self.check_logs(old + LAB + THREE, HOST + "ERROR PRIVATE\n" + HOST)["passed"])
        self.assertFalse(self.check_logs(LAB + THREE, HOST + BUILD)["passed"])

    def test_latest_boot_requires_exact_vise_version(self):
        healthy = LAB + THREE
        for version in ("0.9.0", "0.9.1", VISE_VERSION + "0"):
            with self.subTest(version=version):
                other = healthy.replace(VISE_VERSION, version)
                result = self.check_logs(healthy + other)
                self.assertEqual(result["status"], "failed")
                self.assertIn(f"Expected VISE {VISE_VERSION}", result["reasons"])
                self.assertTrue(self.check_logs(other + healthy)["passed"])

    def test_player_change_and_reload_reset_samples(self):
        for marker in ("waiting for player", "save unavailable: PRIVATE", "script loaded"):
            text = LAB + THREE + "[INFO] Nightshift 0.4 | " + marker + "\n"
            self.assertFalse(self.check_logs(text + THREE)["passed"])
            self.assertFalse(self.check_logs(text + READY + sample(4))["passed"])
            self.assertTrue(self.check_logs(text + READY + THREE)["passed"])
        reloaded = LAB + THREE + "[INFO] Luau scripts reloaded\n"
        self.assertFalse(self.check_logs(reloaded + THREE)["passed"])
        fresh = reloaded + "[INFO] Nightshift 0.4 | script loaded\n" + READY + THREE
        self.assertTrue(self.check_logs(fresh)["passed"])

    def test_streak_must_be_current(self):
        for data in (sample(4, player=False), sample(4, loading=True), sample(1), sample(5),
                     sample(4, hud_draws=60), sample(4, hud_draws=1)):
            self.assertFalse(self.check_logs(LAB + THREE + data)["passed"])
        static = "".join(sample(i, hud_draws=0) for i in range(1, 4))
        self.assertFalse(self.check_logs(LAB + static)["passed"])
        self.assertTrue(self.check_logs(LAB + static, require_hud=False)["passed"])

    def test_unloaded_plugins_invalidate_prior_ready_markers(self):
        for plugin in ("vise-luau.asi", "NightshiftPocket.asi"):
            broken = LAB + f"[INFO] unloaded plugin '{plugin}'\n"
            self.assertFalse(self.check_logs(broken + THREE)["passed"])
            self.assertFalse(self.check_logs(broken + f"[INFO] loaded plugin '{plugin}'\n" + THREE)["passed"])

    def test_diagnostics_and_hud_policy(self):
        diag = "[INFO] Nightshift 0.4 | phone=true contacts=5 wallet=true map=true\n"
        flags = self.check_logs(LAB + diag + THREE)["vise"]
        self.assertEqual(flags["services"], dict(phone=True, contacts=5, wallet=True, map=True))
        flags = self.check_logs(LAB + diag + LAB + THREE)["vise"]
        self.assertIsNone(flags["services"])
        safe = self.check_logs(LAB + "[INFO] Frame generation safe mode: skipped\n")
        self.assertTrue(safe["vise"]["fg_safe_mode"])
        self.assertFalse(safe["passed"])

    def test_invalid_records_are_not_evidence(self):
        for data in (sample(4, schema=True), sample(4, player=1), sample(4, seq=-1),
                     sample(4, hud_draws=False), sample(4, event="PRIVATE"), sample(4, extra="x" * 4096)):
            self.assertEqual(self.check_logs(LAB + THREE + data)["status"], "failed")

    def test_faults_and_end_of_session(self):
        for error in ("[ERROR] PRIVATE", "[FATAL] PRIVATE", "[INFO] Nightshift 0.4 | tick error: PRIVATE"):
            self.assertEqual(self.check_logs(LAB + THREE + error)["status"], "failed")
        for error in ("2026-01-01T10:01:00Z ERROR vodka: PRIVATE", "thread 'PRIVATE' panicked"):
            self.assertEqual(self.check_logs(LAB + THREE, HOST + error)["status"], "failed")
        self.assertEqual(self.check_logs(LAB + THREE, HOST + "title: ending (PRIVATE)")["status"], "ended")
        self.assertEqual(self.check_logs(LAB + THREE + "[INFO] vise_core shutdown\n")["status"], "ended")


if __name__ == "__main__":
    unittest.main()
