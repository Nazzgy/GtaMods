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
sys.path.insert(0, str(Path(__file__).resolve().parent))
import local_play as play
import local_telemetry as logs
from test_telemetry import HOST, START
from test_movement import OFFSET, lines, samples


class ScenarioTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "runner").mkdir()
        self.vise = self.root / "runner/vise.log"
        self.host = self.root / "vodka.log"
        self.plan = "input script: played on pad slot 0, test steps=8 process_age_s=1.5\n"
        self.host.write_text(HOST + self.plan)
        self.telemetry = START + lines(dict(row, ms=row["ms"] + OFFSET - 6000) for row in samples())
        self.marker = ("[INFO] [Interaction] R3 acknowledged ms=95000\n"
                       "[INFO] [Interaction] Marker acknowledged\n")
        self.vise.write_text(self.telemetry + self.marker)

    def walk(self, ack=True, **changes):
        evidence = {"passed": True, "latest": {"ms": 105000, "car": False}}
        evidence.update(changes)
        return play.check_walk(self.root, 111, {"ack_marker": ack}, evidence, {1: 6110, 2: 6000, 3: 6300})

    def test_one_marker_with_time_and_outcome(self):
        self.assertTrue(self.walk()["interaction"]["passed"])
        original = self.marker
        for bad in (original * 2, original.replace("95000", "85000"),
                    original.splitlines(True)[0], original.splitlines(True)[1],
                    "".join(reversed(original.splitlines(True)))):
            self.vise.write_text(self.telemetry + bad)
            self.assertFalse(self.walk()["passed"])

    def test_input_and_outcome_must_belong_to_current_launch(self):
        for bad in (HOST + self.plan + "title: ending\n" + HOST, HOST + self.plan.rstrip(),
                    HOST + self.plan * 2, self.plan + HOST):
            self.host.write_text(bad)
            self.assertFalse(self.walk()["passed"])
        self.host.write_text(HOST + self.plan)
        self.vise.write_text(self.marker + self.telemetry)
        self.assertFalse(self.walk()["passed"])

    def test_incomplete_or_stale_pad_evidence(self):
        self.assertFalse(self.walk(passed=False)["passed"])
        self.assertFalse(self.walk(latest={"ms": 93000, "car": False})["passed"])
        self.assertFalse(self.walk(latest={"ms": 105000, "car": True})["passed"])
        self.host.write_text("input script: not read, none is played")
        self.assertFalse(self.walk()["passed"])

    def test_axis_acknowledgment_needs_a_real_hold_and_outcome(self):
        self.host.write_text(HOST + self.plan.replace("steps=8", "steps=7"))
        text = ("[INFO] [Interaction] Axis significant ms=91000\n"
                "[INFO] [Interaction] Axis acknowledged ms=99460 held_ms=360\n"
                "[INFO] [Interaction] Marker acknowledged\n")
        self.vise.write_text(self.telemetry + text)
        result = self.walk(ack="axis")
        self.assertTrue(result["passed"])
        self.assertEqual(result["interaction"]["held_ms"], 360)
        for bad in (text.replace("360", "299"), text.replace("360", "1701"),
                    text.replace(" held_ms=360", "").replace("91000", "99100"),
                    text.replace("99460", "95000"), text.splitlines(True)[1], text * 2):
            self.vise.write_text(self.telemetry + bad)
            self.assertFalse(self.walk(ack="axis")["passed"])
        self.vise.write_text(text + self.telemetry)
        self.assertFalse(self.walk(ack="axis")["passed"])

    def test_carry_input_is_scoped_and_ends_neutral(self):
        env = play.environment({"env": {}}, self.root, True, True, "carry")
        steps = Path(env["LARP_INPUT_SCRIPT"]).read_text().splitlines()
        self.assertIn("105s stick l -0.39 0.78", steps)
        self.assertEqual(steps[-2:], ["147s stick l 0 0", "149s press X 1500"])
        self.assertIn("136s press Y 1600", steps)
        args = SimpleNamespace(hold=110, timeout=225, scenario="carry", profile="development",
                               title_a=True, close=True, frames=True)
        with self.assertRaisesRegex(ValueError, "requires authoring"):
            play.launch(self.root, args)

    def test_carry_completion_requires_samples_and_one_startup(self):
        import local_carry
        prefix = local_carry.PREFIX
        events = ["armed", "start"]
        for i, phase in enumerate(local_carry.PHASES):
            events.append(f"t={i} {phase} hp=100 ko=false rag=false link=false xy=1,2 yaw=0 carrier=false held=false")
        events.append("end sequence complete")
        text = START + "".join(prefix + e + "\n" for e in events)
        actual = local_carry.inspect(text)
        self.assertEqual(actual["status"], "recorded")
        self.assertFalse(actual["ko_flag"])
        self.assertEqual(actual["linked_samples"], 0)
        self.assertEqual(actual["max_travel"], 0)
        self.assertFalse(actual["signals_passed"])
        for bad in (text.replace("t=1 ko", "t=1 release"), text.replace("yaw=0", "yaw=nan"),
                    text.replace("xy=1,2", "xy=1,inf"), text.replace("link=false", "link=unknown")):
            self.assertEqual(local_carry.inspect(bad)["status"], "incomplete")
        for bad in (text + text, text.replace("hp=100", "hp=0"), text.replace("xy=1,2", "xy=x"),
                    text.replace("end sequence complete", "end no civilian"), text.replace("t=2", "t=0")):
            self.assertNotEqual(local_carry.inspect(bad)["status"], "recorded")

    def test_carry_requires_motion_and_release(self):
        import local_carry
        events = ["armed", "start"]
        for phase in local_carry.PHASES:
            down = "true" if phase in ("ko", "second") else "false"
            link = "true" if phase == "carry" else "false"
            for j in range(6 if phase == "carry" else 1):
                events.append(f"t={len(events)} {phase} hp=75 ko={down} rag={down} "
                              f"link={link} xy={j},1 yaw={j / 5} carrier=false held=false")
        events.append("end sequence complete")
        text = START + "".join(local_carry.PREFIX + e + "\n" for e in events)
        self.assertTrue(local_carry.inspect(text)["signals_passed"])
        native = text.replace("link=true", "link=false")
        native = "".join(line.replace("held=false", "held=true") if " carry hp=" in line else line
                         for line in native.splitlines(True))
        self.assertTrue(local_carry.inspect(native)["signals_passed"])
        self.assertFalse(local_carry.inspect(text.replace("second hp=75 ko=true", "second hp=75 ko=false"))["signals_passed"])
        for bad in (text.replace("link=true", "link=false"), text.replace("link=false", "link=true"),
                    text.replace("ko=true", "ko=false"), text.replace("rag=true", "rag=false")):
            self.assertFalse(local_carry.inspect(bad)["signals_passed"])

    def test_vehicle_trial_needs_a_matching_npc_not_just_an_open_trunk(self):
        import local_carry
        for route in ("trunk", "passenger", "front-seat"):
            events = ["route " + route, "matched Stanier G2"]
            for i in range(3):
                events += [f"t={50+i} recovery link=false carrier=false held=false",
                           f"car t={50+i} npc=0,-1.7,0 seat=none attached=false parent=false "
                           "playerIn=true lid=1 front=0 rear=0"]
            def check(rows):
                return local_carry.vehicle_result(rows, route)["confirmed"]
            self.assertFalse(check(events))
            trunk = [e.replace("parent=false", "parent=true") for e in events]
            seat = [e.replace("seat=none", "seat=0") for e in events]
            self.assertEqual(check(trunk), route == "trunk")
            rear = [e.replace("seat=0", "seat=2") for e in seat]
            self.assertEqual(check(seat), route == "front-seat")
            self.assertEqual(check(rear), route == "passenger")
            confirmed = {"trunk": trunk, "passenger": rear, "front-seat": seat}[route]
            self.assertFalse(check(confirmed[1:]))
            self.assertFalse(check(confirmed[:-2]))
            self.assertFalse(check([e.replace("held=false", "held=true") for e in confirmed]))

    def test_routes_send_distinct_pulses_and_explicit_pickup(self):
        import local_carry
        for route, strength in (("trunk", "0.83"), ("passenger", "0.99"), ("front-seat", "0.75")):
            steps = local_carry.script_text(route).splitlines()
            self.assertEqual(steps[0], f"96.6s stick l {strength} 0")
            self.assertIn("137s press Y 1600", steps)
            if route == "trunk":
                self.assertEqual(steps[-2:], ["159s press Y 1600", "164s press X 180"])
            self.assertEqual([s for s in steps if "stick" in s][-1].split()[-2:], ["0", "0"])

    def test_cycle_requires_storage_close_reopen_then_retrieval(self):
        import local_carry
        cycle = local_carry.script_text("trunk-cycle")
        self.assertTrue(cycle.startswith(local_carry.script_text("trunk")))
        events = ["route trunk", "matched Stanier G2"]
        for i in range(9):
            held = "true" if i >= 6 else "false"
            attached = "false" if i >= 6 else "true"
            events += [f"t={60+i} recovery link={held} carrier={held} held={held}",
                       f"car t={60+i} npc=0,-2.5,0 seat=none attached={attached} parent=false "
                       f"playerIn=false lid={int(i != 4)} front=0 rear=0"]
        def check(rows):
            return local_carry.vehicle_result(rows, "trunk-cycle")["confirmed"]
        self.assertTrue(check(events))
        self.assertFalse(check(events[:-2]))
        self.assertFalse(check([row.replace("lid=0", "lid=1") for row in events]))
        self.assertFalse(check([row.replace("lid=1", "lid=0") for row in events]))

    def test_drive_script_preserves_trunk_setup_and_keeps_lid_closed(self):
        import local_carry
        for route in local_carry.DRIVES:
            replay = local_carry.script_text(route)
            self.assertTrue(replay.startswith(local_carry.script_text("trunk")))
            self.assertEqual(replay.count("170s press Y 250"), 1)
            self.assertNotIn("press Y", replay.split("170s press Y 250")[1])
            args = SimpleNamespace(hold=120, timeout=250, scenario=route, profile="authoring",
                                   title_a=True, close=True, frames=True)
            with self.assertRaisesRegex(ValueError, "Driving requires"):
                play.launch(self.root, args)

    @staticmethod
    def ride_samples(mode, speeds=(7, 7, 8, 8, 8), wake_at=3):
        events = ["drive mode " + mode]
        for i, speed in enumerate(speeds):
            t = i + 72
            ko = "true" if i < wake_at else "false"
            events += [f"t={t} recovery hp=10 ko={ko} state=7",
                       f"car t={t} seat=none attached=true parent=true lid=0",
                       f"ride t={t} carxy={i},2 speed={speed} stored=true driver=true flee=false running=false"]
            if mode == "request" and i == 2:
                events.append(f"wake requested t={t}")
        return events

    def test_wake_must_be_separate_from_request_and_escape(self):
        import local_carry
        natural = local_carry.drive_result(self.ride_samples("natural"), "trunk-drive")
        self.assertTrue(natural["wake_in_motion"])
        self.assertIsNone(natural["requested_wake_s"])
        self.assertEqual(natural["flee_samples"], 0)
        self.assertEqual(natural["detached_samples"], 0)
        events = self.ride_samples("request")
        self.assertTrue(local_carry.drive_result(events, "drive-wake")["confirmed"])
        for bad in (self.ride_samples("request", wake_at=1),
                    self.ride_samples("request", wake_at=6),
                    self.ride_samples("request", speeds=(7, 7, 8, 0, 6)),
                    self.ride_samples("request", speeds=(4, 5, 8, 8, 8)),
                    self.ride_samples("request", speeds=(2, 4, 0, 6, 6)),
                    self.ride_samples("request", speeds=(0, 0, 0, 0, 0)),
                    [s.replace("lid=0", "lid=1") for s in events],
                    [s.replace("driver=true", "driver=false") for s in events]):
            self.assertFalse(local_carry.drive_result(bad, "drive-wake")["confirmed"])
        with self.assertRaises(ValueError):
            local_carry.drive_result(events, "trunk-drive")

    def test_post_wake_separation_does_not_imply_fleeing(self):
        import local_carry
        rows = self.ride_samples("request")
        rows[-2] = rows[-2].replace("attached=true parent=true", "attached=false parent=false")
        report = local_carry.drive_result(rows, "drive-wake")
        self.assertEqual(report["post_wake_samples"], 2)
        self.assertEqual(report["post_wake_inside_samples"], 1)
        self.assertEqual(report["post_wake_flee_samples"], 0)
        self.assertEqual(report["detached_samples"], 1)
        rows[-1] = rows[-1].replace("flee=false", "flee=true")
        self.assertEqual(local_carry.drive_result(rows, "drive-wake")["post_wake_flee_samples"], 1)

    def test_slow_first_ko_clear_is_not_a_moving_wake(self):
        import local_carry
        rows = self.ride_samples("request", speeds=(7, 7, 8, 0.37, 7))
        report = local_carry.drive_result(rows, "drive-wake")
        self.assertEqual(report["wake_speed"], 0.37)
        self.assertFalse(report["wake_in_motion"])
        self.assertFalse(report["confirmed"])
        self.assertEqual(report["detached_samples"], 0)
        self.assertFalse(report["flee_samples"])

    def test_vehicle_routes_require_authoring(self):
        for scenario in ("trunk", "passenger"):
            args = SimpleNamespace(hold=117, timeout=235, scenario=scenario, profile="development",
                                   title_a=True, close=True, frames=True)
            with self.assertRaisesRegex(ValueError, "requires authoring"):
                play.launch(self.root, args)

    def test_virtual_input_is_fixed_and_local(self):
        env = play.environment({"env": {}}, self.root, False, True, "walk", True)
        script = Path(env["LARP_INPUT_SCRIPT"])
        self.assertEqual(script.parent, self.root)
        steps = script.read_bytes().decode("ascii").splitlines()
        self.assertEqual(steps[:2], ["f720 press A 150", "101s press RIGHT_STICK 350"])
        self.assertEqual(steps[-1], "106.5s stick l 0 0")
        self.assertEqual(len(steps), 8)

    def test_release_idle_is_explicit_and_needs_the_extra_steps(self):
        env = play.environment({"env": {}}, self.root, False, True, "walk", "axis", True)
        steps = Path(env["LARP_INPUT_SCRIPT"]).read_text().splitlines()
        self.assertEqual(steps[:3], ["f720 press A 150", "96.6s stick l 0.65 0", "96.8s stick l 0 0"])
        self.assertEqual(steps[3:], play.local_movement.script_text(False).splitlines())
        self.assertEqual(len(steps), 9)
        evidence = {"passed": True, "latest": {"ms": 105000, "car": False}}
        offsets = {1: 6110, 2: 6000, 3: 6300}
        meta = {"ack_marker": "axis", "release_idle": True}
        text = ("[INFO] [Interaction] Axis acknowledged ms=99460 held_ms=360\n"
                "[INFO] [Interaction] Marker acknowledged\n")
        self.vise.write_text(self.telemetry + text)
        self.host.write_text(HOST + self.plan.replace("steps=8", "steps=7"))
        self.assertFalse(play.check_walk(self.root, 111, meta, evidence, offsets)["passed"])
        self.host.write_text(HOST + self.plan.replace("steps=8", "steps=9"))
        self.assertTrue(play.check_walk(self.root, 111, meta, evidence, offsets)["passed"])
        self.assertFalse(self.walk(ack="axis")["passed"])
        self.vise.write_text(self.telemetry + text.replace("99460", "90800"))
        self.assertFalse(play.check_walk(self.root, 111, meta, evidence, offsets)["passed"])

    def test_release_idle_cannot_send_input_in_startup(self):
        args = SimpleNamespace(hold=20, timeout=200, scenario="startup", release_idle=True)
        with self.assertRaisesRegex(ValueError, "only with --scenario walk"):
            play.launch(self.root, args)
        self.assertFalse((self.root / "title-input.txt").exists())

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
