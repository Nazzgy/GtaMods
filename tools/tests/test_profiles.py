"""Exercise isolated profiles with temporary fixtures and no external processes."""
import argparse
from contextlib import nullcontext, redirect_stderr, redirect_stdout
from io import StringIO
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import foundation_cli as cli
import gtamods as gm
import local_play as play
import local_profiles as profiles
import local_windows


def put(path, data=b"fixture"):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


class ProfileGuardTests(unittest.TestCase):
    def test_only_live_snapshot_retries_a_transient_windows_lock(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "result.json"
            profiles.save(path, {"tick": 1})
            locked = PermissionError("test lock")
            locked.winerror = 5
            replace = os.replace
            with patch.object(profiles.time, "sleep"), patch.object(profiles.os, "replace") as swap:
                def once(src, dst):
                    if swap.call_count == 1:
                        raise locked
                    replace(src, dst)
                swap.side_effect = once
                profiles.save(path, {"tick": 2})
                self.assertEqual(swap.call_count, 2)
                self.assertEqual(profiles.load(path), {"tick": 2})
                swap.side_effect = locked
                with self.assertRaises(PermissionError):
                    profiles.save(path, {"tick": 3})
                self.assertEqual(swap.call_count, 8)
                with self.assertRaises(PermissionError):
                    profiles.save(path.with_name("profile.json"), {})
                self.assertEqual(swap.call_count, 9)
            self.assertEqual(profiles.load(path), {"tick": 2})
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_cli_selects_doctor_mode_and_defaults_to_live(self):
        parser = argparse.ArgumentParser()
        cli.register(parser.add_subparsers(dest="action", required=True))
        home = Path("fixture")
        for mode in ("luau", "native", "live", None):
            with self.subTest(mode=mode), patch.object(profiles, "doctor") as doctor:
                args = parser.parse_args(["doctor", "--mode", mode] if mode else ["doctor"])
                args.handler(home, args)
                doctor.assert_called_once_with(home, None, mode=mode or "live")

    def test_idle_requires_a_readable_game_free_process_list(self):
        windows = SimpleNamespace(name="nt", environ={"SystemRoot": "fixture"})
        with patch.object(profiles, "os", windows), patch.object(profiles.subprocess, "run") as tasklist:
            tasklist.return_value.stdout = b'"explorer.exe","42"\r\n'
            profiles.idle()
            tasklist.return_value.stdout = b"unreadable"
            with self.assertRaisesRegex(ValueError, "process list"):
                profiles.idle()
            for name in ("VoDkA.exe", profiles.GAME_EXE, "victory.exe", "larp.exe", "darner.exe"):
                tasklist.return_value.stdout = f'"explorer.exe","42"\r\n"{name}","123"\r\n'.encode()
                with self.subTest(name=name), self.assertRaisesRegex(ValueError, "already running"):
                    profiles.idle()

    def test_cli_protects_clean_profile_and_previews_by_default(self):
        parser = argparse.ArgumentParser()
        cli.register(parser.add_subparsers(dest="action", required=True))
        for action, extra in (("deploy", ["run"]), ("rollback", [])):
            self.assertFalse(parser.parse_args([action, "development", *extra]).apply)
            with self.subTest(action=action), redirect_stderr(StringIO()), self.assertRaises(SystemExit) as ex:
                parser.parse_args([action, "clean", *extra, "--apply"])
            self.assertEqual(ex.exception.code, 2)


class ProfileTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.home = self.root / "home"
        self.run = self.root / "run"
        self.run.mkdir()
        self.source = self.root / "data/a1b2c3d4"
        put(self.source / "settings.ini", b"settings")
        put(self.source / "saves/slot", b"save")
        put(self.source / "storage/nested/item", b"storage")
        self.original = self.root / "original"
        exe = put(self.original / "vodka.exe", b"runner")
        self.launcher = put(self.original / "vodka-launcher.exe", b"launcher")
        self.game = put(self.root / "game" / profiles.GAME_EXE, b"game")
        self.cache = self.root / "cache"
        self.cache.mkdir()
        self.settings = self.root / "app.skuza.vodka"
        self.settings.mkdir()
        paths = dict(larpExe=exe, dataDir=self.source.parent, gameDir=self.game.parent, cacheDir=self.cache)
        self.cfg = {"paths": {k: str(v) for k, v in paths.items()},
                    "launch": {"console": "fixture", "resolution": "fixture"}}
        profiles.save(self.settings / "launcher-config.json", self.cfg)
        kit = self.home / "vendor" / gm.BUNDLE
        for rel in profiles.VISE:
            put(kit / rel)
        profiles.save(kit / "profiles/1.0.2.1.json", {"sha256": gm.digest(self.game)})
        self.start(patch.dict(os.environ, APPDATA=str(self.root), GTAMODS_PROFILE="", GTAMODS_VODKA_SETTINGS=""))
        self.start(patch.object(play.subprocess, "Popen", side_effect=AssertionError("Unexpected process")))
        self.start(patch.multiple(profiles, RUNNER_SHA=gm.digest(exe), LAUNCHER_SHA=gm.digest(self.launcher)))

    def start(self, mock):
        mock.start()
        self.addCleanup(mock.stop)

    def pin_bundle(self):
        archive = self.home / "downloads" / gm.RUNNER_ZIP
        archive.parent.mkdir(exist_ok=True)
        with zipfile.ZipFile(archive, "x") as package:
            for rel in profiles.VISE:
                package.write(self.home / "vendor" / gm.BUNDLE / rel, f"{gm.BUNDLE}/{rel}")
        self.start(patch.dict(gm.PACKAGES, {gm.RUNNER_ZIP: (gm.digest(archive), gm.BUNDLE)}))

    def create(self, name):
        archive = self.home / "downloads" / profiles.ARCHIVE
        archive.parent.mkdir(exist_ok=True)
        if name != "clean" and not (archive.parent / gm.RUNNER_ZIP).exists():
            self.pin_bundle()
        with zipfile.ZipFile(archive, "w") as package:
            package.write(self.original / "vodka.exe", "vodka.exe")
        for rel in profiles.RUNTIMES[:2]:
            put(self.original / rel, b"runtime")
        with (patch.object(profiles, "ARCHIVE_SHA", gm.digest(archive)),
              patch.object(profiles, "dependencies"),
              patch.object(shutil, "disk_usage", return_value=SimpleNamespace(free=2**31)),
              redirect_stdout(StringIO())):
            profiles.create(self.home, name)
        return profiles.check_profile(self.home, name)

    def test_luau_doctor_only_needs_verified_vise(self):
        with (patch.object(profiles, "dependencies", side_effect=lambda _: print("verified")) as verify,
              patch.object(profiles, "configuration", side_effect=AssertionError("launcher")),
              patch.object(profiles, "cmake_tools", side_effect=AssertionError("compiler")),
              redirect_stdout(StringIO()) as output, redirect_stderr(StringIO())):
            profiles.doctor(self.home, mode="luau")
            verify.assert_called_once_with(self.home)
            report = json.loads(output.getvalue())
            self.assertEqual(report["mode"], "luau")
            self.assertEqual(report["vise"], gm.VISE_VERSION)
            self.assertNotIn("game", report)
            self.assertNotIn("cmake", report)
            with self.assertRaisesRegex(ValueError, "only used in live"):
                profiles.doctor(self.home, self.game, mode="luau")

    def test_native_doctor_builds_an_isolated_probe_and_requires_output(self):
        commands = []

        def build(command, cwd, check, stdout):
            self.assertTrue(check)
            self.assertEqual(cwd.parent, self.home)
            commands.append(command)
            if "--build" in command:
                self.assertIn("windows.h", (cwd / "src/probe.cpp").read_text())
                self.assertIn("cxx_std_20", (cwd / "src/CMakeLists.txt").read_text())
                put(cwd / "Release/probe.exe")

        cmake, ctest = Path("cmake.exe"), Path("ctest.exe")
        before = set(self.home.iterdir())
        with (patch.object(profiles, "dependencies"),
              patch.dict(os.environ, GTAMODS_BUILD_ROOT=str(self.home)),
              patch.object(local_windows, "BUILD_PATH_BUDGET", 1024),
              patch.object(profiles, "configuration", side_effect=AssertionError("launcher")),
              patch.object(profiles, "cmake_tools", return_value=(cmake, ctest)),
              patch.object(profiles.subprocess, "run", side_effect=build) as run,
              redirect_stdout(StringIO()) as output):
            profiles.doctor(self.home, mode="native")
            self.assertEqual(json.loads(output.getvalue())["compiler"], "MSVC x64")
            self.assertEqual(commands[0], [ctest, "--version"])
            self.assertEqual(commands[1][-2:], ["-A", "x64"])
            self.assertEqual(commands[2][0], cmake)
            run.side_effect = None
            with self.assertRaisesRegex(ValueError, "no valid probe"):
                profiles.doctor(self.home, mode="native")
        self.assertEqual(set(self.home.iterdir()), before)

    def live_report(self, *, invalid=False):
        archive = self.home / "downloads" / profiles.ARCHIVE
        with (patch.object(profiles, "ARCHIVE_SHA", gm.digest(archive)),
              patch.object(profiles, "dependencies"),
              patch.object(profiles, "cmake_tools", side_effect=AssertionError("compiler")),
              redirect_stdout(StringIO()) as output,
              self.assertRaisesRegex(ValueError, "Invalid profiles") if invalid else nullcontext()):
            profiles.doctor(self.home, None)
        return json.loads(output.getvalue())

    def test_live_doctor_verifies_legacy_deployments_and_rejects_drift(self):
        clean = self.create("clean")
        profile = self.create("authoring")
        name = "scripts/example.luau"
        script = put(profile / "runner" / name)
        # A committed journal from before ownership metadata was introduced.
        journal = {"files": {name: {"before": None, "after": gm.digest(script)}}, "created_dirs": ["scripts"]}
        tmp = put(profile / "deployments/record", json.dumps(journal).encode())
        tmp.rename(tmp.with_name(f"00000001-{gm.digest(tmp)}.json"))
        before = profiles.inventory(self.home)
        report = self.live_report()
        self.assertEqual(report["mode"], "live")
        self.assertEqual(report["profiles"], ["clean", "authoring"])
        self.assertEqual(report["ownership"], {"clean": "baseline", "authoring": "legacy"})
        self.assertEqual(report["profile_status"]["development"], "missing")
        self.assertEqual(profiles.inventory(self.home), before)
        script.write_bytes(b"edited")
        report = self.live_report(invalid=True)
        self.assertEqual(report["profiles"], ["clean"])
        self.assertEqual(report["profile_status"]["authoring"], "invalid")
        self.assertIn(name, report["profile_errors"]["authoring"])
        script.unlink()
        self.assertIn("authoring", self.live_report(invalid=True)["profile_errors"])
        put(script)
        put(profile / "runner/plugins/untracked.asi")
        (clean / "runner/vodka.exe").write_bytes(b"wrong build")
        report = self.live_report(invalid=True)
        self.assertEqual(report["profiles"], [])
        self.assertIn("vodka.exe", report["profile_errors"]["clean"])
        self.assertIn("Unexpected", report["profile_errors"]["authoring"])

    def test_live_doctor_rejects_pending_deployment_but_allows_recovery(self):
        profile = self.create("development")
        play.local_deploy.deploy(profile, {"scripts/example.luau": put(self.run / "mod")}, apply=True)
        journal, = (profile / "deployments").glob("*.json")
        pending = journal.rename(journal.with_suffix(".pending"))
        report = self.live_report(invalid=True)
        self.assertIn("rollback", report["profile_errors"]["development"].lower())
        self.assertEqual(profiles.check_profile(self.home, "development"), profile)
        self.assertTrue(pending.is_file())

    def test_live_doctor_rejects_alias_even_with_identical_bytes(self):
        profile = self.create("regression")
        target = profile / "runner/vise.ini"
        try:
            (self.root / "alias").hardlink_to(target)
        except PermissionError:
            # Some Windows app containers forbid hard links even inside the fixture.
            real = Path.lstat

            def aliased(path):
                info = real(path)
                return SimpleNamespace(st_mode=info.st_mode, st_nlink=2) if path == target else info

            self.start(patch.object(Path, "lstat", aliased))
        report = self.live_report(invalid=True)
        self.assertEqual(report["profile_status"]["regression"], "invalid")

    def test_live_doctor_before_profile_creation_never_imports_the_archive(self):
        source = put(self.root / "vodka.zip")
        for rel in profiles.RUNTIMES[:2]:
            put(self.original / rel)
        with (patch.object(profiles, "ARCHIVE_SHA", gm.digest(source)),
              patch.object(profiles, "dependencies"), redirect_stdout(StringIO()) as output):
            profiles.doctor(self.home, source, mode="live")
        report = json.loads(output.getvalue())
        self.assertEqual(report["profile_status"], dict.fromkeys(profiles.NAMES, "missing"))
        self.assertFalse((self.home / "downloads").exists())
        self.assertFalse((self.home / "profiles").exists())

    def test_isolated_clean_and_vise_profiles(self):
        put(self.original / "vise.ini", b"personal")
        put(self.original / "scripts/unrelated.luau")
        clean = self.create("clean") / "runner"
        dev = self.create("development") / "runner"
        regression = self.create("regression") / "runner"
        self.assertEqual(set(profiles.inventory(clean)), {"vodka.exe", *profiles.RUNTIMES[:2]})
        self.assertEqual(set(profiles.inventory(dev)), {*profiles.inventory(clean), *profiles.VISE, "vise.ini"})
        self.assertEqual(profiles.inventory(dev), profiles.inventory(regression))
        (dev / "vise.ini").write_bytes(b"edited")
        self.assertEqual((self.original / "vise.ini").read_bytes(), b"personal")
        self.assertEqual((regression / "vise.ini").read_text(encoding="ascii"), profiles.INI)
        with self.assertRaisesRegex(ValueError, "Missing or modified profile file"):
            self.create("development")
        self.assertEqual((dev / "vise.ini").read_bytes(), b"edited")
        put(regression / "scripts/untracked.luau")
        with self.assertRaisesRegex(ValueError, "Unexpected files"):
            self.create("regression")

    def test_profile_requires_every_pinned_component_even_if_baseline_matches(self):
        profile = self.create("authoring")
        marker = profile / "profile.json"
        info = profiles.load(marker)
        for rel in profiles.VISE:
            with self.subTest(component=rel):
                component = profile / "runner" / rel
                original = component.read_bytes()
                component.write_bytes(b"older build")
                info["files"][rel] = gm.digest(component)
                profiles.save(marker, info)
                with self.assertRaisesRegex(ValueError, "Profile requires VISE"):
                    profiles.check_profile(self.home, "authoring")
                component.write_bytes(original)
                info["files"][rel] = gm.digest(component)
        del info["files"]["vise_core.dll"]
        (profile / "runner/vise_core.dll").unlink()
        profiles.save(marker, info)
        report = self.live_report(invalid=True)
        self.assertIn("vise_core.dll", report["profile_errors"]["authoring"])
        self.assertEqual(report["vise"], gm.VISE_VERSION)

    def test_reject_changed_vendor_before_publishing_a_profile(self):
        self.pin_bundle()
        put(self.home / "vendor" / gm.BUNDLE / "plugins/vise-luau.asi", b"mixed version")
        with self.assertRaisesRegex(ValueError, "Profile requires VISE"):
            self.create("development")
        self.assertFalse((self.home / "profiles/development").exists())

    def test_bundle_pin_is_checked_independently_of_profile_and_vendor(self):
        self.create("clean")
        self.create("development")
        with (self.home / "downloads" / gm.RUNNER_ZIP).open("ab") as archive:
            archive.write(b"modified")
        with self.assertRaisesRegex(ValueError, "Unexpected SHA-256"):
            profiles.check_profile(self.home, "development")
        profiles.check_profile(self.home, "clean", verify_deployments=True)

    def test_old_profile_can_only_be_recovered_with_intact_recorded_baseline(self):
        profile = self.create("regression")
        play.local_deploy.deploy(profile, {"scripts/example.luau": put(self.run / "mod")}, apply=True)
        for rel in profiles.VISE:
            put(profile / "runner" / rel, b"old release")
        marker = profile / "profile.json"
        info = profiles.load(marker)
        info["files"].update({rel: gm.digest(profile / "runner" / rel) for rel in profiles.VISE})
        profiles.save(marker, info)
        report = self.live_report(invalid=True)
        self.assertIn(gm.VISE_VERSION, report["profile_errors"]["regression"])
        args = SimpleNamespace(action="rollback", profile="regression", apply=False)
        with redirect_stdout(StringIO()) as output:
            cli._change(self.home, args)
        self.assertEqual(json.loads(output.getvalue())["remove"], ["scripts/example.luau"])
        put(profile / "runner/vise_core.dll", b"edited outside the profile")
        with self.assertRaisesRegex(ValueError, "Changed baseline"):
            cli._change(self.home, args)

    def test_live_paths_use_relocated_launcher_settings(self):
        settings = self.root / "Přenosné nastavení [2]"
        settings.mkdir()
        moved = self.root / "Hry" / "東京 build"
        moved.parent.mkdir()
        self.game.parent.rename(moved)
        paths = {**self.cfg["paths"], "gameDir": str(moved)}
        profiles.save(settings / "launcher-config.json", {**self.cfg, "paths": paths})
        with patch.dict(os.environ, GTAMODS_VODKA_SETTINGS=str(settings), GTAMODS_HOME=str(self.home), APPDATA=""):
            with patch.object(sys, "argv", ["gtamods.py", "paths", "--live", "--json"]), redirect_stdout(StringIO()) as output:
                gm.main()
            result = json.loads(output.getvalue())
            self.assertEqual(Path(result["settings"]), settings)
            self.assertEqual(Path(result["runner"]), self.original)
            self.assertEqual(Path(result["game"]), moved)
            self.assertEqual(Path(result["data"]), self.source.parent)
            self.assertEqual(Path(result["cache"]), self.cache)
            with self.assertRaisesRegex(ValueError, "separate tool home"):
                profiles.configuration(settings)
        with patch.dict(os.environ, GTAMODS_VODKA_SETTINGS=str(self.root / "missing")):
            with self.assertRaisesRegex(ValueError, "GTAMODS_VODKA_SETTINGS"):
                profiles.configuration(self.home)

    def test_relative_bindings_use_launcher_cwd(self):
        put(self.original / "layout/keys.ini", b"launcher")
        put(self.root / "layout/keys.ini", b"wrong")
        warm = {"cwd": str(self.original), "env": {"LARP_MNK_BINDINGS": "layout/keys.ini"}}
        cwd = Path.cwd()
        try:
            os.chdir(self.root)
            env = play.environment(warm, self.run, False)
        finally:
            os.chdir(cwd)
        self.assertEqual(Path(env["LARP_MNK_BINDINGS"]), self.run / "bindings.ini")
        self.assertEqual((self.run / "bindings.ini").read_bytes(), b"launcher")

    def test_configuration_rejects_overlaps_and_build_drift(self):
        self.assertEqual(profiles.configuration(self.home), (self.settings, self.cfg, self.launcher))
        for path in (self.original, self.settings, self.source, self.game.parent, self.cache, self.root):
            with self.subTest(path=path.name), self.assertRaisesRegex(ValueError, "separate tool home"):
                profiles.configuration(path)
        for path in (self.launcher, self.game, self.original / "vodka.exe"):
            with self.subTest(path=path.name), self.assertRaises(ValueError):
                original = path.read_bytes()
                path.write_bytes(b"wrong build")
                try:
                    profiles.configuration(self.home)
                finally:
                    path.write_bytes(original)

    def test_select_one_complete_save(self):
        self.assertEqual(profiles.save_source(self.cfg), self.source)
        (self.source.parent / "12345678/saves").mkdir(parents=True)
        with self.assertRaises(ValueError):
            profiles.save_source(self.cfg)
        with patch.dict(os.environ, GTAMODS_PROFILE="A1B2C3D4"):
            self.assertEqual(profiles.save_source(self.cfg), self.source)
            (self.source / "settings.ini").unlink()
            with self.assertRaises(FileNotFoundError):
                profiles.save_source(self.cfg)

    def test_only_save_data_is_cloned_and_originals_are_rechecked(self):
        put(self.source / "unrelated.log")
        dest = self.run / "data" / self.source.name
        hashes = play.copy_save(self.source, dest)
        self.assertEqual(set(hashes), {"settings.ini", "saves/slot", "storage/nested/item"})
        self.assertEqual(profiles.inventory(dest), hashes)
        for rel in hashes:
            (dest / rel).write_bytes(b"new")
        self.assertTrue(play.verify_originals(self.source, hashes))
        slot = self.source / "saves/slot"
        slot.write_bytes(b"stale")
        self.assertFalse(play.verify_originals(self.source, hashes))
        slot.write_bytes(b"save")
        (self.source / "settings.ini").unlink()
        self.assertFalse(play.verify_originals(self.source, hashes))

    def test_snapshot_rejects_corruption_or_concurrent_source_change(self):
        copy = shutil.copyfile
        for side in ("source", "destination"):
            put(self.source / "saves/slot", b"save")

            def corrupt(src, dst):
                copy(src, dst)
                if src.name == "slot":
                    (src if side == "source" else dst).write_bytes(side.encode())

            with self.subTest(side=side), patch.object(shutil, "copyfile", corrupt):
                with self.assertRaisesRegex(ValueError, "changed during snapshot"):
                    play.copy_save(self.source, self.run / side)

    def test_launch_plan_matches_saved_game_runner_and_cache(self):
        warm = dict(program=str(self.original / "vodka.exe"), cwd=str(self.original),
                    args=["run", str(self.game), "--execute"], env={"LARP_CACHE_DIR": str(self.cache)})

        def read(**changes):
            plan = {"adapter": "fixture", "localWarm": warm | changes}
            with patch.object(play.subprocess, "run", return_value=SimpleNamespace(stdout=json.dumps(plan))):
                return play.read_plan(self.settings, self.cfg, self.launcher)

        self.assertEqual(read(), ("fixture", warm))
        alternative = self.game.as_posix()
        if os.name == "nt":
            alternative = alternative.swapcase()
        self.assertEqual(read(args=["run", alternative, "--execute"])[0], "fixture")
        for change in (dict(program="other.exe"), dict(cwd="elsewhere"),
                       dict(args=["run"]), dict(args=["run", str(self.game), "--wrong"]),
                       dict(args=["run", "other.exe", "--execute"]), dict(env={"LARP_CACHE_DIR": "other"})):
            with self.subTest(field=next(iter(change))), self.assertRaises(ValueError):
                read(**change)

    def test_environment_isolates_writes_and_opt_in_captures(self):
        bindings = put(self.original / "keys.ini", b"original")
        warm = {"env": dict(LARP_CACHE_DIR=str(self.cache), LARP_RESOLUTION="1440p", LARP_RT=None,
                            LARP_MNK_BINDINGS=str(bindings), LARP_CAPTURE=str(self.original),
                            LARP_CAPTURE_FRAMES="5", LARP_DUMP_DIR=str(self.original),
                            LARP_DATA_DIR="original", LARP_MODS_DIR="mods", LARP_INPUT_SCRIPT="script",
                            LARP_MFG_UNLOCKER="1", VISE_CONFIG="other", PATH="override")}
        with patch.dict(os.environ, {"PATH": "system", "LARP_OTHER": "1", "VISE_DEBUG": "1"}, clear=True):
            env = play.environment(warm, self.run, False)
            self.assertEqual(env["PATH"], "system")
            self.assertEqual(env["LARP_CACHE_DIR"], str(self.cache))
            self.assertEqual(env["LARP_RESOLUTION"], "1440p")
            self.assertEqual(env["LARP_NO_MODS"], "1")
            for key in ("LARP_OTHER", "LARP_RT", "VISE_DEBUG", "VISE_CONFIG", "LARP_MODS_DIR",
                        "LARP_MFG_UNLOCKER", "LARP_INPUT_SCRIPT", "LARP_CAPTURE", "LARP_CAPTURE_FRAMES",
                        "LARP_DUMP_DIR"):
                self.assertNotIn(key, env)
            for key, rel in (("LARP_DATA_DIR", "data"), ("LARP_LOG_FILE", "vodka.log"),
                             ("LARP_MNK_BINDINGS", "bindings.ini"), ("LARP_SHADER_REPLACE", "runner/shader-replace")):
                self.assertEqual(Path(env[key]), self.run / rel)
            self.assertFalse((self.run / "frames").exists())
            copied = Path(env["LARP_MNK_BINDINGS"])
            self.assertEqual(copied.read_bytes(), b"original")
            copied.write_bytes(b"edited")
            self.assertEqual(bindings.read_bytes(), b"original")
            capture = play.environment({"env": {}}, self.run, True)
            self.assertEqual(Path(capture["LARP_CAPTURE"]), self.run / "frames")
            self.assertTrue((self.run / "frames").is_dir())

    def test_optional_one_shot_virtual_input(self):
        warm = {"env": {"LARP_INPUT_SCRIPT": "unrelated"}}
        env = play.environment(warm, self.run, False, title_a=True)
        script = Path(env["LARP_INPUT_SCRIPT"])
        self.assertEqual(script.parent, self.run)
        self.assertEqual(script.read_bytes(), b"f720 press A 150\n")

    def test_ready_session_requires_successful_shutdown_and_intact_originals(self):
        self.create("clean")
        args = SimpleNamespace(profile="clean", close=True, timeout=30, hold=0, frames=False, hud_dx12=False, title_a=False)
        warm = dict(args=["run", str(self.game), "--execute"], env={"LARP_CACHE_DIR": str(self.cache)})
        ready = dict(status="passed", passed=True, reasons=[], fps={"count": 2})

        def close(child, exe):
            result = exe.parent.parent / "result.json"
            if result.exists():
                self.assertNotEqual(profiles.load(result)["status"], "passed")
            if case == "close-error":
                raise OSError("fixture")
            if case == "missing":
                (self.source / "settings.ini").unlink()
            child.poll.return_value = 0
            return "closed"

        with (patch.object(play, "dependencies"), patch.object(profiles, "idle"),
              patch.object(play, "session_lock", return_value=nullcontext()),
              patch.object(play, "read_plan", return_value=("fixture", warm)),
              patch.object(play, "version", return_value={"commit": None}),
              patch.object(shutil, "disk_usage", return_value=SimpleNamespace(free=2**31)),
              patch.object(play.subprocess, "CREATE_NO_WINDOW", 0, create=True),
              patch.object(play.subprocess, "Popen") as spawn,
              patch.object(play, "observe", return_value=ready), patch.object(play, "close_owned", close),
              redirect_stdout(StringIO())):
            for case in ("success", "close-error", "late-exit", "missing"):
                with self.subTest(case=case):
                    spawn.return_value.pid = 42
                    args.close = case != "late-exit"
                    spawn.return_value.poll.side_effect = [None, 5] if case == "late-exit" else None
                    spawn.return_value.poll.return_value = None
                    self.assertEqual(play.launch(self.home, args), 0 if case == "success" else 1)
                    run = spawn.call_args.kwargs["cwd"].parent
                    result = profiles.load(run / "result.json")
                    self.assertEqual(result["status"], "passed" if case == "success" else "failed")
                    self.assertEqual(result["original_files_unchanged"], case != "missing")
                    expected = {"close-error": "close-error", "late-exit": "not-requested"}
                    self.assertEqual(result["shutdown"], expected.get(case, "closed"))

    def test_capture_waits_for_a_new_finished_png(self):
        png = b"\x89PNG\r\n\x1a\n" + bytes(32) + b"\x00\x00\x00\x00IEND\xaeB`\x82"
        previous = {"frame-8.png"}
        (self.run / "frame-8.png").write_bytes(png)
        candidate = self.run / "frame-15.png"
        candidate.write_bytes(png[:-2])
        self.assertIsNone(play.final_capture(self.run, previous))
        candidate.write_bytes(png)
        marker = self.run / "now"
        marker.touch()
        self.assertIsNone(play.final_capture(self.run, previous))
        marker.unlink()
        self.assertEqual(play.final_capture(self.run, previous), candidate.name)

    def test_no_pass_on_frozen_baseline(self):
        data = {"status": "passed", "passed": True, "fps": {"count": 2}, "reasons": []}
        proc = SimpleNamespace(pid=37, poll=lambda: None)
        args = SimpleNamespace(timeout=40, hold=10, frames=False)
        with (patch.object(play, "observe", return_value=data),
              patch.object(play.time, "monotonic", side_effect=[0, 0, 10, 14]),
              patch.object(play.time, "sleep"), redirect_stdout(StringIO())):
            result = play.await_ready(self.run, proc, {"profile": "clean"}, args)
        self.assertEqual(result["status"], "failed")

    def test_only_verified_deployments_reach_run(self):
        profile = self.create("development")
        run = self.home / "runs/devtools"
        name = "scripts/GtaModsDevTools.luau"
        src = put(run / "stage" / name, b"tested")
        profiles.save(run / "tested.json", dict(schema="gtamods.test.v1", mod="DevTools", passed=1,
                                                files={name: gm.digest(src)}))
        parser = argparse.ArgumentParser()
        cli.register(parser.add_subparsers(dest="action", required=True))
        args = parser.parse_args(["deploy", "development", str(run), "--apply"])
        src.write_bytes(b"untested")
        with patch.object(profiles, "idle"), self.assertRaisesRegex(ValueError, "changed since testing"):
            cli._change(self.home, args)
        self.assertFalse((profile / "runner" / name).exists())
        src.write_bytes(b"tested")
        files, hashes = cli.sources(self.home, [run])
        src.write_bytes(b"changed after preview")
        with self.assertRaisesRegex(ValueError, "changed before deployment"):
            play.local_deploy.deploy(profile, files, apply=True, hashes=hashes)
        self.assertFalse((profile / "runner" / name).exists())
        src.write_bytes(b"tested")
        with patch.object(profiles, "idle"), redirect_stdout(StringIO()):
            cli._change(self.home, args)
        dest = self.run / "runner"
        self.assertEqual(play.copy_runner(profile, dest)[name], gm.digest(src))
        self.assertEqual(self.live_report()["ownership"]["development"], "recorded")
        (dest / name).write_bytes(b"edited in game")
        self.assertEqual((profile / "runner" / name).read_bytes(), b"tested")
        put(profile / "runner/plugins/untracked.asi")
        with self.assertRaisesRegex(ValueError, "Unexpected or modified"):
            play.copy_runner(profile, self.run / "unexpected")
        self.assertFalse((self.run / "unexpected").exists())

    def test_script_stage_cannot_deploy_native_plugins(self):
        run = self.home / "runs/example"
        stage = run / "stage"
        put(stage / "scripts/example.luau")
        put(stage / "plugins/extra.asi")
        profiles.save(run / "tested.json", dict(schema="gtamods.test.v1", mod="example", passed=1,
                                                files=profiles.inventory(stage)))
        with self.assertRaisesRegex(ValueError, "script-only"):
            cli.sources(self.home, [run])


if __name__ == "__main__":
    unittest.main()
