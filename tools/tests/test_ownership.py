"""Synthetic, multi-project deployment and recovery tests."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import local_deploy as deploy


LIB = "scripts/lib/gm_shared.luau"
ENTRY = "scripts/Alpha.luau"
PROBE = "scripts/GtaModsDevTools.luau"
PLUGIN = "plugins/Alpha.asi"


def snapshots(folder):
    return {p.relative_to(folder): p.read_bytes() if p.is_file() else None for p in folder.rglob("*")}


class Sources(dict):
    """Mirror the ownership contract of foundation_cli.sources."""

    def __init__(self, base, projects):
        super().__init__()
        self.owners = {}
        self.hashes = {}
        for project, files in projects.items():
            inventory = {}
            for name, data in files.items():
                digest = hashlib.sha256(data).hexdigest()
                path = base / digest
                path.write_bytes(data)
                self[name] = path
                self.hashes[name] = digest
                inventory[name] = digest
            self.owners[project] = inventory


class OwnershipTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        # Match the CLI's resolved home even when Windows supplies an 8.3 TEMP alias.
        self.root = Path(tmp.name).resolve()
        self.profile = self.root / "profile"
        self.runner = self.profile / "runner"
        self.runner.mkdir(parents=True)
        (self.profile / "profile.json").write_text("{}")
        (self.runner / "vodka.exe").write_bytes(b"fixture")

    def install(self, projects, **options):
        sources = Sources(self.root, projects)
        return deploy.deploy(self.profile, sources, apply=True, hashes=sources.hashes, **options)

    def rejected(self, projects, reason, **options):
        before = snapshots(self.profile)
        sources = Sources(self.root, projects)
        for apply in (False, True):
            with self.subTest(apply=apply), self.assertRaisesRegex(ValueError, reason):
                deploy.deploy(self.profile, sources, apply=apply, hashes=sources.hashes, **options)
            self.assertEqual(snapshots(self.profile), before)

    def test_cli_receipts_keep_both_users_of_an_identical_library(self):
        import foundation_cli as cli
        import local_manifest

        def receipt(project, revision):
            folder = self.root / "runs" / (project + revision)
            files = {f"scripts/{project}.luau": b"entry", LIB: revision.encode()}
            for name, data in files.items():
                target = folder / "stage" / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
            manifest = local_manifest.template(project, "luau", version=f"1.0.{revision}")
            manifest["dependencies"]["shared"] = ["gm_shared"]
            manifest["files"] = sorted(files)
            hashes = {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}
            record = dict(schema="gtamods.test.v1", mod=project, passed=1, files=hashes, manifest=manifest)
            (folder / "tested.json").write_text(json.dumps(record))
            return folder

        sources, hashes = cli.sources(self.root, [receipt("Alpha", "1"), receipt("Beta", "1")])
        report = deploy.deploy(self.profile, sources, apply=True, hashes=hashes)
        self.assertEqual(report["versions"], {"Alpha": "1.0.1", "Beta": "1.0.1"})
        owners = deploy.deployed_projects(self.profile)
        self.assertEqual(owners["Alpha"][LIB], owners["Beta"][LIB])
        update, hashes = cli.sources(self.root, [receipt("Alpha", "2")])
        with self.assertRaisesRegex(ValueError, "Conflicting owners.*Beta"):
            deploy.deploy(self.profile, update, apply=True, hashes=hashes)
        deploy.rollback(self.profile, apply=True)
        self.assertEqual(deploy.deployed_projects(self.profile), {})

    def test_conflicting_versions_in_each_order_and_joint_upgrade(self):
        original = snapshots(self.runner)
        for first, second in (("Alpha", "Beta"), ("Beta", "Alpha")):
            with self.subTest(first=first):
                def release(name, version):
                    return {name: {f"scripts/{name}.luau": name.encode(), LIB: version}}

                self.install(release(first, b"one"))
                self.rejected(release(second, b"two"), f"Conflicting owners.*{first}.*{second}")
                before = snapshots(self.runner)
                plan = self.install(release(second, b"one"))
                self.assertEqual(plan["unchanged"], [LIB])
                joint = snapshots(self.runner)
                self.rejected(release(first, b"two"), f"Conflicting owners.*{first}.*{second}")
                upgrade = release(first, b"two") | release(second, b"two")
                self.assertEqual(self.install(upgrade)["replace"], [LIB])
                self.assertFalse(self.install(upgrade)["applied"])
                self.assertEqual(deploy.deployed_projects(self.profile), Sources(self.root, upgrade).owners)
                deploy.rollback(self.profile, apply=True)
                self.assertEqual(snapshots(self.runner), joint)
                self.rejected(release(first, b"two"), "Conflicting owners")
                deploy.rollback(self.profile, apply=True)
                self.assertEqual(snapshots(self.runner), before)
                self.assertEqual(set(deploy.deployed_projects(self.profile)), {first})
                deploy.rollback(self.profile, apply=True)
                self.assertEqual(snapshots(self.runner), original)

    def test_ownership_only_transaction_and_undo(self):
        first = {"Alpha": {LIB: b"one"}}
        self.install(first)
        runner = snapshots(self.runner)
        report = self.install({"Beta": {LIB: b"one"}})
        self.assertTrue(report["ownership_changed"])
        self.assertEqual(report["unchanged"], [LIB])
        self.assertEqual(snapshots(self.runner), runner)
        self.rejected({"Alpha": {LIB: b"two"}}, "Conflicting owners")
        self.assertEqual(deploy.rollback(self.profile, apply=True)["projects"], ["Beta"])
        self.assertEqual(snapshots(self.runner), runner)
        self.assertEqual(self.install({"Alpha": {LIB: b"two"}})["replace"], [LIB])

    def test_manifest_version_change_is_journaled_even_with_identical_files(self):
        projects = {"Alpha": {ENTRY: b"main", LIB: b"shared"}}
        stage = Sources(self.root, projects)
        manifest = {"schema": "gtamods.project.v2", "name": "Alpha", "version": "1.0.0",
                    "kind": "luau", "dependencies": {"shared": ["gm_shared"], "vise": []},
                    "files": [ENTRY, LIB]}
        stage.manifests = {"Alpha": manifest}
        deploy.deploy(self.profile, stage, apply=True, hashes=stage.hashes)
        self.install({"Beta": {"scripts/Beta.luau": b"beta", LIB: b"shared"}})
        before = snapshots(self.profile)
        runner = snapshots(self.runner)
        self.assertFalse(deploy.deploy(self.profile, stage, apply=True)["applied"])
        manifest["version"] = "1.0.1"
        preview = deploy.deploy(self.profile, stage)
        self.assertEqual(preview["versions"], {"Alpha": "1.0.1"})
        self.assertTrue(preview["manifests_changed"])
        self.assertEqual(snapshots(self.profile), before)
        self.assertTrue(deploy.deploy(self.profile, stage, apply=True)["applied"])
        journal = sorted((self.profile / "deployments").iterdir())[-1]
        data = json.loads(journal.read_text())
        self.assertEqual(data["files"], {})
        self.assertEqual(data["manifests"], stage.manifests)
        self.assertEqual(snapshots(self.runner), runner)
        deploy.rollback(self.profile, apply=True)
        self.assertEqual(snapshots(self.profile), before)

    def test_stale_files_conflicting_identities_and_incomplete_inventories(self):
        self.install({"Alpha": {ENTRY: b"main", LIB: b"one"}})
        self.rejected({"Alpha": {"scripts/New.luau": b"main", LIB: b"one"}}, "Obsolete.*Alpha.luau.*Roll back")
        self.rejected({"Alpha": {ENTRY: b"main"}}, "Obsolete.*gm_shared.luau")
        self.rejected({"Beta": {ENTRY: b"main"}}, "Conflicting owners")
        self.rejected({"alpha": {"scripts/Other.luau": b"other"}}, "duplicate")
        self.rejected({"Beta": {PROBE: b"main"}}, "reserved for DevTools")
        self.rejected({"Beta": {"scripts/gtamodsdevtools.luau": b"main"}}, "reserved for DevTools")
        self.rejected({"Interaction": {"scripts/Interaction.luau": b"main"}}, "reserved for examples/Interaction")
        self.rejected({"Beta": {"plugins/NightshiftPocket.asi": b"native"}}, "reserved")
        self.rejected({"vise-luau": {"plugins/vise-luau.asi": b"loader"}}, "Unexpected plugin")
        self.rejected({"Beta": {PLUGIN: b"native"}}, "Unexpected plugin")
        sources = Sources(self.root, {"Beta": {"scripts/Beta.luau": b"beta"}})
        with self.assertRaisesRegex(ValueError, "Supply tested"):
            deploy.deploy(self.profile, dict(sources), apply=True)
        with self.assertRaisesRegex(ValueError, "does not match"):
            deploy.deploy(self.profile, sources, hashes={}, apply=True)

    def test_verified_plugins_follow_versions_and_rollback(self):
        (self.runner / "plugins").mkdir()
        (self.runner / "plugins/vise-luau.asi").write_bytes(b"baseline")
        self.install({"Alpha": {PLUGIN: b"v1", ENTRY: b"alpha"}})
        prior = deploy.deployed_plugins(self.profile)
        self.assertEqual(prior, {PLUGIN: hashlib.sha256(b"v1").hexdigest()})
        self.install({"Alpha": {PLUGIN: b"v2", ENTRY: b"alpha"}})
        self.assertNotEqual(deploy.deployed_plugins(self.profile), prior)
        deploy.rollback(self.profile, apply=True)
        self.assertEqual(deploy.deployed_plugins(self.profile), prior)
        (self.runner / PLUGIN).write_bytes(b"manual")
        with self.assertRaisesRegex(ValueError, "Changed"):
            deploy.deployed_plugins(self.profile)

    def test_legacy_adoption_is_explicit_exact_complete_and_reversible(self):
        projects = {"Alpha": {PLUGIN: b"native", ENTRY: b"alpha"}, "DevTools": {PROBE: b"probe"}}
        old = Sources(self.root, projects)
        deploy.deploy(self.profile, dict(old), apply=True)
        journal = snapshots(self.profile)
        runner = snapshots(self.runner)
        self.assertEqual(deploy.deployed_projects(self.profile), {})
        self.assertEqual(deploy.deployed_plugins(self.profile), {})
        self.rejected(projects, "Legacy deployment ownership unknown")
        self.rejected({"Alpha": projects["Alpha"]}, "every installed", adopt_legacy=True)
        self.rejected(projects | {"DevTools": {PROBE: b"other"}}, "every installed", adopt_legacy=True)
        plan = deploy.deploy(self.profile, old, hashes=old.hashes, adopt_legacy=True)
        self.assertEqual(plan["projects"], ["Alpha", "DevTools"])
        self.assertEqual(snapshots(self.profile), journal)
        self.install(projects, adopt_legacy=True)
        self.assertEqual(snapshots(self.runner), runner)
        self.assertEqual(deploy.deployed_projects(self.profile), old.owners)
        self.rejected(projects, "every installed", adopt_legacy=True)
        deploy.rollback(self.profile, apply=True)
        self.assertEqual(snapshots(self.profile), journal)
        self.assertEqual(deploy.deployed_projects(self.profile), {})
        deploy.rollback(self.profile, apply=True)
        self.assertFalse((self.runner / PLUGIN).exists())

    def test_file_only_api_cannot_replace_a_previously_installed_library(self):
        first = Sources(self.root, {"Alpha": {ENTRY: b"alpha", LIB: b"one"}})
        deploy.deploy(self.profile, dict(first), apply=True)
        before = snapshots(self.profile)
        other = Sources(self.root, {"Beta": {"scripts/Beta.luau": b"beta", LIB: b"two"}})
        with self.assertRaisesRegex(ValueError, "Unknown legacy owners"):
            deploy.deploy(self.profile, dict(other), apply=True)
        self.assertEqual(snapshots(self.profile), before)

    def test_private_seed_is_not_claimed_or_copied_into_history(self):
        seed = self.runner / deploy.SEED
        seed.parent.mkdir(parents=True)
        seed.write_bytes(b"private")
        entry = "scripts/NightshiftLab.luau"
        self.install({"NightshiftLab": {deploy.SEED: b"default", entry: b"main"}})
        self.assertEqual(set(deploy.deployed_projects(self.profile)["NightshiftLab"]), {entry})
        journal = next((self.profile / "deployments").iterdir())
        self.assertNotIn(deploy.SEED, journal.read_text())
        deploy.rollback(self.profile, apply=True)
        self.assertEqual(seed.read_bytes(), b"private")

    def test_legacy_adoption_rechecks_installed_and_staged_seed(self):
        entry = "scripts/NightshiftLab.luau"
        projects = {"NightshiftLab": {deploy.SEED: b"default", entry: b"main"}}
        original = Sources(self.root, projects)
        deploy.deploy(self.profile, dict(original), apply=True)
        seed = self.runner / deploy.SEED
        seed.write_bytes(b"private")
        self.rejected(projects, "Changed since deployment", adopt_legacy=True)
        self.rejected({"NightshiftLab": {entry: b"main"}}, "every installed", adopt_legacy=True)
        self.assertEqual(seed.read_bytes(), b"private")
        seed.unlink()
        self.rejected(projects, "Changed since deployment", adopt_legacy=True)
        seed.write_bytes(b"default")
        original[deploy.SEED].write_bytes(b"untested")
        with self.assertRaisesRegex(ValueError, "changed before deployment"):
            deploy.deploy(self.profile, original, apply=True, adopt_legacy=True)
        self.assertEqual(deploy.deployed_projects(self.profile), {})
        self.assertTrue(self.install(projects, adopt_legacy=True)["applied"])
        self.assertEqual(deploy.deployed_projects(self.profile), original.owners)

    def test_scoped_asset_paths_and_case_collisions(self):
        files = {f"scripts/assets/Alpha/ui/settings{suffix}": b"asset" for suffix in deploy.ASSETS}
        self.install({"Alpha": {ENTRY: b"main", **files}})
        self.assertTrue(files.keys() <= deploy.expected_changes(self.profile).keys())
        self.rejected({"Beta": files}, "Unexpected asset")
        for path in ("scripts/assets/Alpha/data.luau", "scripts/assets/settings.json",
                     "scripts/assets/Alpha/../settings.json", "scripts/ASSETS/Alpha/settings.png",
                     "scripts/assets/Alpha/CON.png", "scripts/Alpha/settings.json"):
            with self.subTest(path=path), self.assertRaises(ValueError):
                deploy.validate_names([path])
        with self.assertRaisesRegex(ValueError, "Conflicting"):
            deploy.validate_names([*files, "scripts/assets/Alpha/UI/other.png"])


if __name__ == "__main__":
    unittest.main()
