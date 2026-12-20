"""Synthetic telemetry and input text only. No runner, save, game or device access."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gtamods import VISE_VERSION
import local_movement as walk


BOOT = f"[INFO] vise_core bootstrap started; version={VISE_VERSION}; root=PRIVATE\n"
OFFSET = 7312


def samples():
    rows = []
    for seq, age in enumerate(range(100250, 111250, 1000), 1):
        x = 0 if age < 105000 else 0.1 if age < 106000 else 1.2 if age < 107000 else 1.8
        rows.append(dict(schema=1, event="sample", seq=seq, ms=age - OFFSET, player=True, car=False,
                         ticks=25 * seq, hud_draws=45 * seq, errors=0, pos=[12345 + x, -9876, 20]))
    return rows


def lines(rows):
    return "".join("[INFO] [GtaModsDev] " + json.dumps(row) + "\n" for row in rows)


class MovementTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.vise = Path(tmp.name) / "vise.log"

    def check(self, status, rows, *, prefix=BOOT, suffix="", offset=OFFSET):
        self.vise.write_text(prefix + lines(rows) + suffix, encoding="utf-8-sig")
        report = walk.evaluate(self.vise, clock_offset_ms=offset)
        self.assertEqual(report["status"], status, report)
        self.assertEqual(report["passed"], status == "passed")
        self.assertEqual(report["passed"], not report["reasons"])
        self.assertNotRegex(json.dumps(report, allow_nan=False), r'PRIVATE|"pos"|12345|-9876')
        return report

    def test_bounded_stick_sequence(self):
        text = walk.script_text(False)
        self.assertEqual(walk.script_text(True), "f720 press A 150\n" + text)
        self.assertTrue(text.endswith("\n"))
        steps = [line.split() for line in text.splitlines()]
        self.assertEqual(len(steps), walk.STICK_STEPS)
        self.assertEqual([s[0] for s in steps], ["105.0s", "105.1s", "105.2s", "106.3s", "106.4s", "106.5s"])
        self.assertTrue(all(s[1:4] == ["stick", "l", "0"] and len(s) == 5 for s in steps))
        self.assertEqual([float(s[4]) for s in steps], [0.22, 0.45, 0.65, 0.45, 0.22, 0])

    def test_process_age_and_summary(self):
        report = self.check("passed", samples())
        self.assertEqual(report["clock_offset_ms"], OFFSET)
        self.assertEqual(report["displacement"], 1.8)
        self.assertEqual(report["response"], 1.8)
        for key, count, first, last in (("pre", 5, 100250, 104250), ("motion", 3, 105250, 107250),
                                        ("post", 3, 108250, 110250)):
            self.assertEqual(report[key]["samples"], count)
            self.assertEqual(report[key]["first_ms"], first)
            self.assertEqual(report[key]["last_ms"], last)
        self.check("waiting", samples(), offset=0)

    def test_loading_before_baseline_and_irregular_cadence(self):
        data = samples()
        loading = dict(data[0], player=False, ms=97000 - OFFSET, hud_draws=0)
        prefix = BOOT + lines([loading]) + "[INFO] Nightshift 0.4 | player and save ready\n"
        for i, row in enumerate(data):
            row["seq"] += 1
            row["ms"] += i * 31
        data[1]["pos"][1] += 0.03
        data[-1]["pos"][2] += 0.02
        report = self.check("passed", data, prefix=prefix)
        self.assertEqual(report["pre"]["max_from_first"], 0.03)
        self.assertEqual(report["post"]["max_from_first"], 0.02)

    def test_response_must_be_sampled_in_time(self):
        data = samples()
        data[4]["ms"] = 104950 - OFFSET
        del data[5]
        for row in data[5:]:
            row["seq"] -= 1
            row["ms"] += 300
        # A 1.6 s gap can hide the entire action, even with no sequence loss.
        self.assertIn("No sample during stick input", self.check("failed", data)["reasons"])
        self.check("failed", samples(), offset=OFFSET + 2000)

    def test_partial_live_records(self):
        self.assertEqual(walk.evaluate(self.vise, clock_offset_ms=OFFSET)["status"], "waiting")
        for count in (0, 4, 6, 8, 10):
            with self.subTest(count=count):
                self.check("waiting", samples()[:count])
        self.check("waiting", samples(), prefix="")
        partial = '[INFO] [GtaModsDev] {"extra":"PRIVATE"'
        self.check("waiting", samples(), suffix=partial)
        self.check("failed", samples(), suffix=partial + "\n")

    def test_reloads_and_session_boundaries(self):
        for marker in (BOOT, "[INFO] Luau scripts reloaded\n", "[INFO] unloaded plugin 'vise-luau.asi'\n",
                       "[INFO] Reloading GtaModsDevTools.luau\n",
                       "[INFO] Nightshift 0.4 | save unavailable: PRIVATE\n",
                       "[INFO] Nightshift 0.4 | player and save ready\n",
                       "[INFO] vise_core shutdown\n", lines(samples()[:1])):
            with self.subTest(marker=marker[:16]):
                self.check("failed", samples(), suffix=marker)

    def test_stale_or_missing_samples(self):
        for key, value in (("seq", 6), ("ms", 105250 - OFFSET), ("ticks", 150), ("hud_draws", 270),
                           ("ms", None), ("ms", 2.5), ("ticks", None), ("pos", None), ("car", None),
                           ("pos", [1, 2, float("inf")]), ("loading", True), ("player", False),
                           ("native", False), ("car", True), ("errors", 1)):
            with self.subTest(key=key, value=value):
                data = samples()
                data[6][key] = value
                self.check("failed", data)
        data = samples()
        for row in data[6:]:
            row["ms"] += 1000
        self.check("failed", data)
        self.check("failed", samples()[3:])
        self.check("failed", samples()[8:])
        for offset in (-1, True, 110000, 0.5):
            self.check("failed", samples(), offset=offset)

    def test_stationary_vertical_delayed_or_unsettled_motion(self):
        for kind in ("stationary", "vertical", "late", "early", "jump", "unsettled"):
            with self.subTest(kind=kind):
                data = samples()
                if kind in ("stationary", "late", "vertical"):
                    for row in data[:8] if kind == "late" else data:
                        if kind == "vertical":
                            row["pos"][2] += row["pos"][0] - 12345
                        row["pos"][0] = 12345
                else:
                    index = {"early": 1, "jump": 6, "unsettled": -1}[kind]
                    data[index]["pos"][1] += 10 if kind == "jump" else 0.4
                self.check("failed", data)


if __name__ == "__main__":
    unittest.main()
