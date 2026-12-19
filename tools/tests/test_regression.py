"""Synthetic, independent playtests for the offline regression command."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import local_profiles as profiles
from local_regression import compare_runs


def session(index):
    files = ("vise.ini", "vise_core.dll", "plugins/vise-luau.asi", "plugins/NightshiftPocket.asi",
             "scripts/GtaModsDevTools.luau", "scripts/NightshiftLab.luau", "scripts/PRIVATE.luau")
    return dict(schema="gtamods.play.v1", profile="regression" if index == 1 else "development",
                started_utc=f"2026-01-0{index}T10:00:00+00:00", scenario="startup", title_a=True,
                captures=True, hold=12, timeout=160, input_sha256="a" * 64, save_sha256="b" * 64,
                adapter="PRIVATE", resolution="auto", rt=None, console="series-x", frame_gen_compat="off",
                nightshift=True, builds={"vodka.exe": profiles.RUNNER_SHA, **dict.fromkeys(files, "c" * 64)})


def result():
    latest = dict(schema=1, event="sample", seq=24, hud_draws=500, player=True, errors=0, pos=[98765.4, 9, 3])
    services = dict(phone=True, contacts=5, map=True, wallet=True)
    vise = dict(passed=True, vise=True, luau=True, target=True, entry=True, pocket=True, player_ready=True,
                services=services, errors=0, read_errors=0, tick_errors=0, malformed=0, incomplete=False, ended=False)
    vodka = dict(started=True, version=True, crashed=False, ended=False, errors=0)
    evidence = dict(status="passed", passed=True, latest=latest, samples=16, consecutive=15, vise=vise,
                    vodka=vodka, fps=dict(count=12, mean=98765.4), reasons=[])
    return dict(schema="gtamods.result.v1", status="passed", elapsed_seconds=97.5, evidence=evidence,
                shutdown="closed", exit_code=0, original_files_unchanged=True, final_frame="frame-PRIVATE.png")


class RegressionTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.runs = [Path(tmp.name) / f"PRIVATE-{i}" for i in (1, 2)]
        for run in self.runs:
            run.mkdir()

    def compare(self, expected, *, old=None, new=None, baseline=None, candidate=None):
        for run, meta, outcome in zip(self.runs, (old or session(1), new or session(2)),
                                      (baseline or result(), candidate or result())):
            profiles.save(run / "session.json", meta)
            profiles.save(run / "result.json", outcome)
        before = {p: p.read_bytes() for run in self.runs for p in run.iterdir()}
        report = compare_runs(*self.runs)
        self.assertEqual(before, {p: p.read_bytes() for run in self.runs for p in run.iterdir()})
        self.assertEqual(report["status"], expected, report)
        self.assertIs(report["passed"], expected == "stable")
        self.assertEqual(bool(report["reasons"]), not report["passed"])
        self.assertNotRegex(json.dumps(report, allow_nan=False), r"PRIVATE|98765|[a-f0-9]{64}")
        return report

    def test_compare_profiles_and_different_mod_builds(self):
        old, new = session(1), session(2)
        pocket = "plugins/NightshiftPocket.asi"
        old["deployed_plugins"] = {pocket: old["builds"][pocket]}
        new["builds"]["scripts/NightshiftLab.luau"] = "d" * 64
        new["builds"][pocket] = "e" * 64
        new["deployed_plugins"] = {pocket: new["builds"][pocket]}
        candidate = result()
        candidate["evidence"]["fps"]["mean"] = 1
        candidate["evidence"]["latest"]["hud_draws"] = 480
        report = self.compare("stable", old=old, new=new, candidate=candidate)
        self.assertEqual(report["delta"]["hud_callbacks"], -20)

    def test_only_the_same_deployed_native_plugin_may_change(self):
        plugin = "plugins/PRIVATE-Mod_1.asi"
        old, new = session(1), session(2)
        for meta, digest in ((old, "a" * 64), (new, "b" * 64)):
            meta["nightshift"] = False
            del meta["builds"]["scripts/NightshiftLab.luau"], meta["builds"]["plugins/NightshiftPocket.asi"]
            meta["builds"][plugin] = digest
            meta["deployed_plugins"] = {plugin: digest}
        self.compare("stable", old=old, new=new)
        for path in ("plugins/vise-luau.asi", "plugins/ThirdParty.asi", "SDL3.dll", "vise.ini"):
            with self.subTest(path=path):
                old["builds"][path], new["builds"][path] = "c" * 64, "d" * 64
                self.compare("incompatible", old=old, new=new)
                new["builds"][path] = old["builds"][path]
        new["deployed_plugins"] = {}
        self.compare("incompatible", old=old, new=new)
        new["builds"][plugin] = old["builds"][plugin]
        self.compare("incompatible", old=old, new=new)
        del new["builds"][plugin]
        self.compare("incompatible", old=old, new=new)

    def test_legacy_sessions_require_identical_native_hashes(self):
        pocket = "plugins/NightshiftPocket.asi"
        old, new = session(1), session(2)
        self.compare("stable", old=old, new=new)
        new["builds"][pocket] = "d" * 64
        self.compare("incompatible", old=old, new=new)
        new["deployed_plugins"] = {pocket: new["builds"][pocket]}
        self.compare("incompatible", old=old, new=new)
        self.compare("incompatible", old=new, new=old)
        old["builds"][pocket] = new["builds"][pocket]
        self.compare("stable", old=old, new=new)

    def test_invalid_plugin_evidence_is_inconclusive(self):
        for path in ("vodka.exe", "vise.ini", "vise_core.dll", "plugins/vise-luau.asi",
                     "plugins/ViSe-LuAu.asi", "plugins/PRIVATE.dll", "PRIVATE.asi",
                     "plugins/../PRIVATE.asi", "plugins/sub/PRIVATE.asi", "scripts/PRIVATE.luau"):
            with self.subTest(path=path):
                new = session(2)
                new["builds"].setdefault(path, "c" * 64)
                new["deployed_plugins"] = {path: new["builds"][path]}
                self.compare("inconclusive", new=new)
        for data in ([], None, {"plugins/PRIVATE-Mod.asi": "c" * 64}, {"plugins/NightshiftPocket.asi": "d" * 64}):
            with self.subTest(data=data):
                self.compare("inconclusive", new=dict(session(2), deployed_plugins=data))
        alias = session(2)
        alias["builds"]["plugins/Mod.asi"] = alias["builds"]["plugins/mod.asi"] = "e" * 64
        alias["deployed_plugins"] = {"plugins/Mod.asi": "e" * 64}
        self.compare("inconclusive", new=alias)

    def test_post_exit_log_check_when_recorded(self):
        for status, expected in (("passed", "stable"), ("ended", "stable"), ("failed", "regression"),
                                 ("waiting", "regression"), ("PRIVATE", "inconclusive")):
            with self.subTest(status=status):
                outcome = dict(result(), final_logs={"status": status, "reasons": ["PRIVATE"]})
                self.compare(expected, candidate=outcome)
                if expected == "regression":
                    self.compare("inconclusive", baseline=outcome)

    def test_independent_runs_required(self):
        self.compare("inconclusive", new=session(1))
        self.assertFalse(compare_runs(self.runs[0], self.runs[0])["passed"])

    def test_diagnostic_coverage_and_error_delta(self):
        baseline, candidate = result(), result()
        baseline["evidence"]["vise"].update(diagnostic_errors=0, diagnostic_samples=3)
        self.compare("inconclusive", baseline=baseline)
        candidate["evidence"]["vise"].update(diagnostic_errors=1, diagnostic_samples=3)
        self.compare("regression", baseline=baseline, candidate=candidate)
        candidate["evidence"]["vise"].update(diagnostic_errors=0, diagnostic_samples=0)
        self.compare("regression", baseline=baseline, candidate=candidate)

    def test_settings_and_inputs_must_match(self):
        for field, value in dict(adapter="other", console="series-s", resolution="1920x1080", rt="off",
                                 hold=8, timeout=200, frame_gen_compat="auto", captures=False,
                                 input_sha256="d" * 64, save_sha256="e" * 64).items():
            with self.subTest(field=field):
                self.compare("incompatible", new={**session(2), field: value})
        new = session(2)
        new["builds"]["vise_core.dll"] = "d" * 64
        self.compare("incompatible", new=new)
        self.compare("incompatible", new=dict(session(2), title_a=False, input_sha256=None))

    def test_pinned_runner_and_script_only_runs(self):
        old, new = session(1), session(2)
        for meta in (old, new):
            meta["nightshift"] = False
            del meta["builds"]["scripts/NightshiftLab.luau"], meta["builds"]["plugins/NightshiftPocket.asi"]
        script = result()
        script["evidence"]["vise"].update(pocket=False, entry=False, player_ready=False, services=None)
        self.compare("stable", old=old, new=new, baseline=script, candidate=script)
        new["builds"]["vodka.exe"] = "d" * 64
        self.compare("incompatible", old=old, new=new)
        old["builds"]["vodka.exe"] = "d" * 64
        self.compare("inconclusive", old=old, new=new)

    def test_walk_requires_motion_and_matching_scenario(self):
        old, new = (dict(session(i), scenario="walk") for i in (1, 2))
        good = dict(result(), movement={"passed": True, "pos": [98765.4]})
        self.compare("incompatible", new=new, candidate=good)
        self.compare("stable", old=old, new=new, baseline=good, candidate=good)
        self.compare("inconclusive", old=old, new=new, baseline=good)
        self.compare("regression", old=old, new=new, baseline=good, candidate=dict(result(), movement={"passed": False}))

    def test_clean_is_host_only(self):
        old, new = (dict(session(i), profile="clean", frame_gen_compat="auto", nightshift=False,
                         builds={"vodka.exe": profiles.RUNNER_SHA}, title_a=False, input_sha256=None) for i in (1, 2))
        clean = result()
        clean["evidence"].update(vise={}, latest=None, consecutive=0, samples=0)
        self.assertNotIn("delta", self.compare("stable", old=old, new=new, baseline=clean, candidate=clean))
        self.compare("incompatible", new=new, candidate=clean)
        clean["evidence"]["fps"]["count"] = 1
        self.compare("regression", old=old, new=new, candidate=clean)
        new["builds"]["plugins/Mod.asi"] = "c" * 64
        new["deployed_plugins"] = {"plugins/Mod.asi": "c" * 64}
        self.compare("inconclusive", old=old, new=new, baseline=clean, candidate=clean)

    def test_genuine_failures_and_bad_baseline(self):
        for changes in (dict(status="timeout"), dict(exit_code=1), dict(original_files_unchanged=False),
                        dict(status="failed", shutdown="close-refused", exit_code=None)):
            with self.subTest(changes=changes):
                bad = dict(result(), **changes)
                bad["evidence"]["reasons"] = ["PRIVATE"]
                self.compare("regression", candidate=bad)
                self.compare("inconclusive", baseline=bad)
        candidate = result()
        candidate["evidence"]["vodka"]["crashed"] = True
        self.compare("regression", candidate=candidate)

    def test_telemetry_and_services_even_if_status_says_passed(self):
        for changes in (dict(services=None), dict(player_ready=False), dict(tick_errors=1), dict(malformed=1),
                        dict(errors=1), dict(read_errors=1), dict(luau=False)):
            with self.subTest(changes=changes):
                bad = result()
                bad["evidence"]["vise"].update(changes)
                self.compare("regression", candidate=bad)
        bad = result()
        bad["evidence"]["vise"]["services"]["contacts"] = 4
        self.compare("regression", candidate=bad)
        for changes in (dict(player=False), dict(hud_draws=0), dict(loading=True), dict(native=False)):
            bad = result()
            bad["evidence"]["latest"].update(changes)
            self.compare("regression", candidate=bad)
        bad = result()
        bad["evidence"].update(samples=0, consecutive=0, latest=None)
        self.compare("regression", candidate=bad)

    def test_large_counter_drops_need_a_repeat(self):
        bad = result()
        bad["evidence"]["latest"]["hud_draws"] = 250
        self.compare("inconclusive", candidate=bad)
        bad = result()
        bad["evidence"].update(samples=8, consecutive=8)
        self.compare("inconclusive", candidate=bad)
        bad = result()
        bad["evidence"]["consecutive"] = 7
        self.compare("inconclusive", candidate=bad)

    def test_missing_legacy_or_broken_input(self):
        self.assertEqual(compare_runs(*self.runs)["status"], "inconclusive")
        for field in ("input_sha256", "save_sha256", "title_a", "timeout", "scenario", "builds"):
            new = session(2)
            del new[field]
            self.compare("inconclusive", new=new)
        for field, value in (("schema", "PRIVATE"), ("hold", True), ("adapter", {}), ("save_sha256", None)):
            self.compare("inconclusive", new={**session(2), field: value})
        for changes in (dict(status="waiting"), dict(status="PRIVATE"), dict(exit_code=False),
                        dict(shutdown="not-requested", exit_code=None), dict(evidence={}),
                        dict(elapsed_seconds=1), dict(final_frame=None)):
            self.compare("inconclusive", candidate=dict(result(), **changes))
        bad = result()
        bad["evidence"]["latest"]["hud_draws"] = "PRIVATE"
        self.compare("inconclusive", candidate=bad)
        for raw in ("{", "null", "[]", '{"schema":"PRIVATE"}', '{"schema":NaN}'):
            (self.runs[1] / "result.json").write_text(raw, encoding="utf-8")
            report = compare_runs(*self.runs)
            self.assertEqual(report["status"], "inconclusive")
            self.assertNotIn("PRIVATE", json.dumps(report))


if __name__ == "__main__":
    unittest.main()
