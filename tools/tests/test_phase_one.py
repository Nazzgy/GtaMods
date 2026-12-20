import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import phase_one as pad
import lab_capacity as lab


class PadTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.run = self.home / "private/runs/sample"
        self.runner = self.run / "runner"
        (self.runner / "plugins").mkdir(parents=True)
        (self.runner / pad.PLUGIN).write_bytes(b"fixture")
        self.receipt = self.run / "session.json"
        self.receipt.write_text(json.dumps({
            "schema": "gtamods.play.v1", "profile": "development",
            "builds": {pad.PLUGIN: hashlib.sha256(b"fixture").hexdigest()}}))

    def test_only_exact_isolated_runner_accepts_commands(self):
        for folder in (self.home, self.runner, self.home / "profiles/development"):
            with self.assertRaises((OSError, ValueError)):
                pad.send(self.home, folder, ["y"])
        (self.runner / pad.PLUGIN).write_bytes(b"changed")
        with self.assertRaises(ValueError):
            pad.send(self.home, self.run, ["y"])
        self.assertFalse((self.runner / pad.CONTROL).exists())

    def test_enable_is_neutral_and_chords_are_bounded(self):
        path = self.runner / pad.CONTROL
        pad.send(self.home, self.run, [])
        self.assertEqual(path.read_text().strip(), "0 0")
        pad.send(self.home, self.run, ["a+right:150", "wait:500", "left"])
        lines = path.read_text().splitlines()
        self.assertEqual(lines[0].split()[1], "3")
        self.assertEqual(lines[1], "150 16385 0 0 0 0")
        self.assertEqual(lines[2], "500 0 0 0 0 0")
        self.assertEqual(lines[3].split()[1], "8192")

    def test_invalid_steps_never_reach_the_game(self):
        for steps in (["y"] * 33, ["y:0"], ["a:7000"], ["unknown"], ["stick:10:0:1:2:3"],
                      ["stick:150:-40000:0:0:0"], ["menu:-1"]):
            with self.assertRaises(ValueError):
                pad.send(self.home, self.run, steps)
        self.assertFalse((self.runner / pad.CONTROL).exists())

    def test_triggers_can_stay_held_during_a_button_press_and_release(self):
        steps = ["lt:850", "lt+ls:600", "lt:200", "wait:170", "rt:250", "lt+rt"]
        pad.send(self.home, self.run, steps)
        lines = (self.runner / pad.CONTROL).read_text().splitlines()[1:]
        self.assertEqual([int(line.split()[1]) for line in lines],
                         [32768, 32768 + 128, 32768, 0, 65536, 98304])

    def test_capacity_needs_a_fresh_uninterrupted_sample(self):
        sample = "[INFO] NSQA gen=8 actor=1 d=3.35 v=0.25 phone=false inside=true bricks=16"
        self.assertTrue(lab.at(lab.sample(sample), lab.BENCH))
        for data in ("", sample + "\nNSQA stop", sample + "\nNSQA error: unavailable",
                     sample.replace("inside=true", "inside=false"),
                     sample.replace("phone=false", "phone=true")):
            with self.assertRaises(ValueError):
                lab.sample(data)

    def test_full_inventory_is_inconclusive_without_the_game_prompt(self):
        before = {"bricks": "16"}
        after = {"bricks": "16", "ready": "100"}
        self.assertEqual(lab.outcome(before, after), "inspect")
        after["ready"] = "nil"
        with self.assertRaises(ValueError):
            lab.outcome(before, after)
        after["bricks"] = "17"
        self.assertEqual(lab.outcome(before, after), "collected")
        after["bricks"] = "18"
        with self.assertRaises(ValueError):
            lab.outcome(before, after)
