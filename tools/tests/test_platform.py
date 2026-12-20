"""Platform CLI checks with isolated receipts. No SDK, game or network needed."""
from contextlib import redirect_stderr, redirect_stdout
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import foundation_cli as cli
import gtamods as gm
import local_package
import local_profiles as profiles


class PlatformTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.run = self.home / "runs" / "Example"
        self.stage = self.run / "stage"
        self.runner = self.home / "runner"
        self.runner.mkdir()
        (self.runner / "vodka.exe").touch()
        self.out = io.StringIO()

    def command(self, *args):
        with patch.dict(os.environ, GTAMODS_HOME=str(self.home)), patch.object(
                sys, "argv", ["gtamods.py", *map(str, args)]), redirect_stdout(self.out), redirect_stderr(io.StringIO()):
            return gm.main()

    def test_paths_follow_renamed_checkout_from_an_unrelated_directory(self):
        checkout = self.home / "příspěvky" / "Mods [東京]"
        shutil.copytree(gm.ROOT / "tools", checkout / "tools", ignore=shutil.ignore_patterns("tests", "__pycache__"))
        cli_path = checkout / "tools/gtamods.py"
        separate = self.home / "work data"
        default = checkout.with_name(checkout.name + ".local")
        for value, expected in (("", default), (str(separate), separate), ("../../work data", separate)):
            with self.subTest(home=value):
                command = [*gm.PY, cli_path, "paths", "--json"]
                env = dict(os.environ, GTAMODS_HOME=value, APPDATA="", GTAMODS_VODKA_SETTINGS="")
                result = json.loads(subprocess.check_output(command, cwd=self.runner, env=env))
                self.assertEqual(Path(result["checkout"]), checkout)
                self.assertEqual(Path(result["home"]), expected)
                self.assertEqual(Path(result["sdk"]), expected / "vendor" / gm.SDK)
                self.assertEqual(Path(result["runner_zip"]), expected / "downloads" / gm.RUNNER_ZIP)
                self.assertNotIn("game", result)
                self.assertFalse(expected.exists())

    def record(self, name="scripts/Example.luau"):
        script = self.stage / name
        script.parent.mkdir(parents=True, exist_ok=True)
        script.write_bytes(b"fixture")
        profiles.save(self.run / "tested.json", {
            "schema": "gtamods.test.v1", "mod": "Example", "passed": 1, "files": profiles.inventory(self.stage)
        })
        return script

    def test_default_suite_reports_the_exact_run_for_each_mod(self):
        def fake_build(home, mod):
            print("this belongs on stderr")
            work = home / "runs" / mod.name
            (work / "stage/scripts").mkdir(parents=True)
            (work / "stage/scripts/demo.luau").write_bytes(b"example")
            profiles.save(work / "tested.json", {
                "schema": "gtamods.test.v1", "mod": gm.project_id(mod),
                "passed": 1, "files": profiles.inventory(work / "stage")})
            return work

        with patch.object(gm, "dependencies"), patch.object(gm, "test_mod", side_effect=fake_build):
            self.assertIsNone(self.command("test", "--json"))
        data = json.loads(self.out.getvalue())
        self.assertEqual(set(data["projects"]), {"examples/Hello", "DevTools", "examples/Interaction",
                                                  "examples/PhoneNotes"})
        self.assertEqual(data["passed"], 4)
        self.assertEqual(Path(data["projects"]["DevTools"]["run"]), self.home / "runs/DevTools")

    def test_build_requires_a_project(self):
        with self.assertRaises(SystemExit) as ex:
            self.command("build")
        self.assertEqual(ex.exception.code, 2)

    def test_project_ids_are_stable_across_source_moves(self):
        for name in ("DevTools", "NightshiftLab"):
            project = gm.ROOT / "mods" / name
            for ref in (name, f"mods/{name}", project):
                with self.subTest(ref=ref):
                    self.assertEqual(gm.resolve_mod(ref), project)
                    self.assertEqual(gm.project_id(gm.resolve_mod(ref)), name)
        self.assertEqual(gm.resolve_mod("NightshiftLab"), gm.LAB)
        self.assertEqual(gm.project_id(gm.resolve_mod("examples/Hello")), "examples/Hello")

    def test_nested_or_escaping_mod_paths_are_rejected(self):
        for ref in ("mods/..", "mods/../DevTools", "mods/DevTools/scripts", "tools/DevTools", self.home):
            with self.subTest(ref=ref), self.assertRaises(ValueError):
                gm.resolve_mod(ref)

    def test_authoring_preview_is_read_only(self):
        self.record()
        with patch.object(profiles, "configuration"), patch.object(profiles, "check_profile") as profile:
            with patch("local_deploy.deploy", return_value={"applied": False}) as deploy:
                profiles.save(self.runner / "profile.json", {"files": {}})
                profile.return_value = self.runner
                self.command("deploy", "authoring", self.run)
                self.assertEqual(profile.call_args.args[1], "authoring")
                self.assertFalse(deploy.call_args.kwargs["apply"])

    def test_compare_generic_stage_and_detect_drift(self):
        script = self.record()
        live = self.runner / "scripts/Example.luau"
        live.parent.mkdir()
        live.write_bytes(script.read_bytes())
        self.assertEqual(self.command("compare", self.stage, self.runner), 0)
        live.write_bytes(b"changed")
        self.assertEqual(self.command("compare", self.stage, self.runner), 1)
        self.assertEqual(live.read_bytes(), b"changed")
        script.write_bytes(b"post-test edit")
        with self.assertRaisesRegex(ValueError, "changed since testing"):
            self.command("compare", self.stage, self.runner)

    def test_compare_reports_only_obsolete_files_owned_by_this_project(self):
        import local_deploy
        runner = self.home / "profiles/authoring/runner"
        runner.mkdir(parents=True)
        (runner / "vodka.exe").touch()
        profiles.save(runner.parent / "profile.json", {"name": "authoring"})
        self.record()
        old = self.record("scripts/Old.luau")
        files, hashes = cli.sources(self.home, [self.run])
        local_deploy.deploy(runner.parent, files, hashes=hashes, apply=True)
        old.unlink()
        self.record()
        result = gm.compare_stage(self.stage, runner, self.home)
        self.assertEqual(result, {"issues": {"scripts/Old.luau": "obsolete"}, "checked": 2})

    def test_deploy_and_package_apply_the_same_exclusions(self):
        self.record()
        for name in ("scripts/one.test.luau", "scripts/tests/helper.luau", "scripts/lib/ns_seed.luau"):
            unwanted = self.record(name)
            with self.subTest(name=name):
                with self.assertRaises(ValueError):
                    cli.sources(self.home, [self.run])
                with self.assertRaises(ValueError):
                    local_package.package(self.home, self.run)
            unwanted.unlink()

    def test_runtime_scope_does_not_require_a_gameplay_mod(self):
        path = self.home / "vise.log"
        runtime = (f"[INFO] vise_core bootstrap started; version={gm.VISE_VERSION};\n"
                   "[INFO] matched target image: build='1.0.2.1'\n"
                   "[INFO] loaded plugin 'vise-luau.asi'\n")
        path.write_text(runtime)
        self.assertEqual(self.command("check-log", path, "--scope", "luau"), 0)
        self.assertEqual(self.command("check-log", path), 1)
        path.write_text(runtime + runtime.replace(gm.VISE_VERSION, "0.9.0"))
        self.assertEqual(self.command("check-log", path, "--scope", "luau"), 1)
        for error in ("[FATAL] stopped", "[INFO] unloaded plugin 'vise-luau.asi'"):
            path.write_text(runtime + error + "\n")
            self.assertEqual(self.command("check-log", path, "--scope", "luau"), 1)


if __name__ == "__main__":
    unittest.main()
