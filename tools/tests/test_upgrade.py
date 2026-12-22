"""Exercise the VISE profile upgrade using only synthetic files in a temporary home."""
import argparse
from contextlib import ExitStack, redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import foundation_cli as cli
import gtamods as gm
import local_deploy as deploy
import local_manifest
import local_profiles as profiles
import local_upgrade


OLD = "0.9.1"
NEW = gm.VISE_VERSION
SHARED = "scripts/lib/gm_pair.luau"


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


def bundle(folder, version):
    for name in profiles.VISE:
        put(folder / name, f"{name} {version}".encode())
    profiles.save(folder / "vise-bundle.json", {"version": version})
    return {name: gm.digest(folder / name) for name in profiles.VISE}


class UpgradeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve() / "home"
        self.vendor = self.home / "vendor" / gm.BUNDLE
        self.pinned = bundle(self.vendor, NEW)
        put(self.vendor / "vise.ini", b"packaged settings must not be copied")
        self.profile = self.home / "profiles/authoring"
        self.runner = self.profile / "runner"
        put(self.runner / "vise.ini", b"[vise]\r\ntick_hz = 17\r\n")
        put(self.runner / "D3D12/D3D12Core.dll", b"keep this runtime")
        exe = put(self.runner / "vodka.exe", b"synthetic runner")
        self.set_baseline(OLD)
        stack = ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(redirect_stdout(StringIO()))
        stack.enter_context(patch.object(profiles, "RUNNER_SHA", gm.digest(exe)))
        self.config = stack.enter_context(patch.object(profiles, "configuration"))
        self.dependencies = stack.enter_context(patch.object(gm, "dependencies"))
        self.idle = stack.enter_context(patch.object(profiles, "idle"))
        stack.enter_context(patch.object(profiles, "vise_hashes", return_value=self.pinned))
        (self.home / "runs").mkdir()
        self.runs = [self.build(project) for project in ("Alpha", "Beta")]

    def set_baseline(self, version):
        bundle(self.runner, version)
        self.baseline = profiles.inventory(self.runner)
        profiles.save(self.profile / "profile.json",
                      dict(schema=profiles.PROFILE_SCHEMA, name="authoring", files=self.baseline))

    def build(self, project, version=NEW, *, shared=True, entry=None):
        run = Path(tempfile.mkdtemp(dir=self.home / "runs", prefix=project + "-"))
        stage = run / "stage"
        put(stage / f"scripts/{entry or project}.luau", f"{project} built for {version}".encode())
        manifest = local_manifest.template(project, "luau")
        manifest["compatibility"]["vise"] = version
        if shared:
            put(stage / SHARED, f"pair {version}".encode())
            manifest["dependencies"]["shared"] = ["gm_pair"]
        files = profiles.inventory(stage)
        manifest["files"] = sorted(files)
        profiles.save(run / "tested.json", dict(schema="gtamods.test.v1", mod=project, passed=1,
                                                files=files, manifest=manifest))
        return run

    def install_old(self, *, legacy=False):
        # Construct historical journals without passing an old receipt to the current validator.
        for project in ("Alpha", "Beta"):
            run = self.build(project, OLD)
            record = profiles.load(run / "tested.json")
            sources = cli.Sources()
            sources.update({name: run / "stage" / name for name in record["files"]})
            sources.owners[project] = record["files"]
            sources.manifests[project] = record["manifest"]
            deploy.deploy(self.profile, dict(sources) if legacy else sources, apply=True, hashes=record["files"])

    def rejected(self, runs, name="authoring"):
        before = profiles.inventory(self.home)
        for apply in (False, True):
            with self.subTest(apply=apply), self.assertRaises(ValueError):
                local_upgrade.upgrade(self.home, name, runs, apply=apply)
            self.assertEqual(profiles.inventory(self.home), before)

    def test_preview_backup_rebuilt_ownership_and_single_rollback(self):
        self.install_old()
        before, original = profiles.inventory(self.home), profiles.inventory(self.profile)
        preview = local_upgrade.upgrade(self.home, "authoring", self.runs)
        self.assertFalse(preview["applied"])
        self.assertEqual(profiles.inventory(self.home), before)
        self.config.assert_called_with(self.home)
        self.dependencies.assert_called_with(self.home)
        self.idle.assert_not_called()
        result = local_upgrade.upgrade(self.home, "authoring", self.runs, apply=True)
        self.idle.assert_called()
        self.assertTrue(result["applied"])
        for report in (preview, result):
            self.assertEqual(set(report["projects"]), {"Alpha", "Beta"})
            self.assertEqual((report["previous_version"], report["version"]), (OLD, NEW))
        backup = Path(result["backup"])
        self.assertNotEqual(backup, self.profile)
        self.assertEqual(profiles.inventory(backup), original)
        self.assertEqual(len(list((backup / "deployments").glob("*.json"))), 2)
        baseline = self.baseline | self.pinned
        self.assertEqual(profiles.load(self.profile / "profile.json")["files"], baseline)
        sources, hashes = cli.sources(self.home, self.runs)
        self.assertEqual(profiles.inventory(self.runner), baseline | hashes)
        self.assertEqual(profiles.check_profile(self.home, "authoring", verify_deployments=True), self.profile)
        self.assertEqual(deploy.deployed_projects(self.profile), sources.owners)
        journal, = (self.profile / "deployments").glob("*.json")
        self.assertEqual(profiles.load(journal)["manifests"], sources.manifests)
        self.rejected(self.runs)  # Already current.
        deploy.rollback(self.profile, apply=True)
        self.assertEqual(profiles.inventory(self.runner), baseline)
        self.assertEqual(deploy.ownership_status(self.profile), "baseline")
        self.assertEqual(profiles.inventory(backup), original)

    def test_exact_projects_and_each_projects_paths_are_required(self):
        self.install_old()
        alpha, beta = self.runs
        for runs in ([], [alpha], [alpha, beta, self.build("Gamma")],
                     [alpha, self.build("Beta", entry="Renamed")],
                     [alpha, self.build("Beta", shared=False)]):  # Same union, different owner.
            with self.subTest(runs=[p.name for p in runs]):
                self.rejected(runs)

    def test_earlier_090_baseline_still_upgrades_directly(self):
        self.set_baseline("0.9.0")
        result = local_upgrade.upgrade(self.home, "authoring", [], apply=True)
        self.assertEqual((result["previous_version"], result["version"]), ("0.9.0", NEW))
        self.assertEqual(profiles.inventory(self.runner), self.baseline | self.pinned)

    def test_unsupported_runtime_cannot_be_downgraded(self):
        self.set_baseline("1.0.0")
        self.rejected([])

    def test_reject_old_missing_and_modified_build_evidence(self):
        self.install_old()
        prior = self.build("Alpha", OLD)
        incomplete = self.build("Alpha")
        record = profiles.load(incomplete / "tested.json")
        del record["manifest"]
        profiles.save(incomplete / "tested.json", record)
        edited = self.build("Alpha")
        put(edited / "stage/scripts/Alpha.luau", b"untested")
        for run in (prior, incomplete, edited):
            with self.subTest(run=run.name):
                self.rejected([run, self.runs[1]])

    def test_legacy_and_clean_profiles_are_never_inferred(self):
        self.install_old(legacy=True)
        self.assertEqual(deploy.ownership_status(self.profile), "legacy")
        self.rejected(self.runs)
        clean = self.home / "profiles/clean"
        put(clean / "runner/vodka.exe", (self.runner / "vodka.exe").read_bytes())
        profiles.save(clean / "profile.json", dict(schema=profiles.PROFILE_SCHEMA, name="clean",
                                                   files=profiles.inventory(clean / "runner")))
        self.rejected([], "clean")

    def test_altered_baseline_deployments_and_pending_operations_are_preserved(self):
        self.install_old()
        for name in ("vise.ini", "vise_core.dll", SHARED, "plugins/untracked.asi"):
            with self.subTest(name=name):
                path = self.runner / name
                original = path.read_bytes() if path.exists() else None
                put(path, b"local modification")
                self.rejected(self.runs)
                if original is None:
                    path.unlink()
                else:
                    path.write_bytes(original)
        log = sorted((self.profile / "deployments").glob("*.json"))[-1]
        log.rename(log.with_suffix(".pending"))
        self.rejected(self.runs)

    def test_apply_refuses_an_active_session(self):
        self.install_old()
        before = profiles.inventory(self.home)
        self.idle.side_effect = ValueError("busy")
        with self.assertRaisesRegex(ValueError, "busy"):
            local_upgrade.upgrade(self.home, "authoring", self.runs, apply=True)
        self.assertEqual(profiles.inventory(self.home), before)

    def test_failed_second_rename_restores_the_original_profile_and_history(self):
        self.install_old()
        original = profiles.inventory(self.profile)
        owners = deploy.deployed_projects(self.profile)
        handoff = []
        move = deploy._move_new

        def fail_activation(source, destination):
            if source == self.profile:
                handoff.append(destination)
            elif destination == self.profile and source != handoff[0]:
                self.assertFalse(self.profile.exists())
                self.assertEqual(profiles.inventory(handoff[0]), original)
                raise PermissionError("activation denied")
            move(source, destination)

        with patch.object(deploy, "_move_new", fail_activation), self.assertRaisesRegex(PermissionError, "denied"):
            local_upgrade.upgrade(self.home, "authoring", self.runs, apply=True)
        self.assertEqual(profiles.inventory(self.profile), original)
        self.assertEqual(deploy.deployed_projects(self.profile), owners)
        self.assertEqual(profiles.check_profile(self.home, "authoring", verify_deployments=True, for_rollback=True),
                         self.profile)

    def test_editor_save_during_handoff_is_preserved(self):
        self.install_old()
        changed = profiles.inventory(self.profile)
        move = deploy._move_new

        def save(source, destination):
            if source == self.profile:
                edited = put(self.runner / "vise.ini", b"saved during rename")
                changed["runner/vise.ini"] = gm.digest(edited)
            move(source, destination)

        with patch.object(deploy, "_move_new", save), self.assertRaisesRegex(ValueError, "changed"):
            local_upgrade.upgrade(self.home, "authoring", self.runs, apply=True)
        self.assertEqual((self.runner / "vise.ini").read_bytes(), b"saved during rename")
        self.assertEqual(profiles.inventory(self.profile), changed)

    def test_changed_vendor_file_cannot_replace_the_original(self):
        original = profiles.inventory(self.profile)
        put(self.vendor / "vise_core.dll", b"different from the verified ZIP")
        with self.assertRaises(ValueError):
            local_upgrade.upgrade(self.home, "authoring", [], apply=True)
        self.assertEqual(profiles.inventory(self.profile), original)

    def test_cli_previews_a_baseline_without_creating_a_deployment(self):
        parser = argparse.ArgumentParser()
        cli.register(parser.add_subparsers(dest="action", required=True))
        before = profiles.inventory(self.home)
        args = parser.parse_args(["upgrade-profile", "authoring"])
        with redirect_stdout(StringIO()) as output:
            args.handler(self.home, args)
        self.assertFalse(json.loads(output.getvalue())["applied"])
        self.assertEqual(profiles.inventory(self.home), before)
        result = local_upgrade.upgrade(self.home, "authoring", [], apply=True)
        self.assertEqual(result["projects"], [])
        self.assertEqual(profiles.inventory(self.runner), self.baseline | self.pinned)
        self.assertEqual(deploy.ownership_status(self.profile), "baseline")


if __name__ == "__main__":
    unittest.main()
