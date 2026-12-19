"""Synthetic profile tests. No game, SDK or launcher required."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import local_deploy as ld


SCRIPT = "scripts/example.luau"
PLUGIN = "plugins/example.asi"
LICENSE = "licenses/example.txt"


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


def snapshot(root):
    return {p.relative_to(root): p.read_bytes() if p.is_file() else None for p in root.rglob("*")}


class DeploymentTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.profile = self.root / "profile"
        self.runner = self.profile / "runner"
        self.logs = self.profile / "deployments"
        put(self.profile / "profile.json", b'{"schema":"gtamods.profile.v1","name":"development"}')
        put(self.runner / "vodka.exe", b"fixture")
        put(self.runner / "vise.ini", b"keep")
        self.src = put(self.root / "source", b"new")

    def test_preview_install_and_rollback(self):
        old = put(self.runner / SCRIPT, b"old")
        mtime = old.stat().st_mtime_ns
        put(self.runner / "plugins/other.asi", b"unrelated")
        put(self.runner / LICENSE, b"new")
        put(self.runner / ld.SEED, b"PRIVATE")
        original, runner = snapshot(self.profile), snapshot(self.runner)
        files = dict.fromkeys((SCRIPT, PLUGIN, LICENSE, ld.SEED), self.src)
        plan = ld.deploy(self.profile, files)
        self.assertEqual(plan, dict(action="deploy", applied=False, create=[PLUGIN], replace=[SCRIPT],
                                    preserve=[ld.SEED], unchanged=[LICENSE]))
        self.assertEqual(snapshot(self.profile), original)
        self.assertEqual(ld.deploy(self.profile, files, apply=True), dict(plan, applied=True))
        self.assertEqual((self.runner / ld.SEED).read_bytes(), b"PRIVATE")
        self.assertNotIn(b"PRIVATE", next(self.logs.iterdir()).read_bytes())
        self.assertEqual(old.read_bytes(), b"new")
        self.assertEqual((self.runner / PLUGIN).read_bytes(), b"new")
        installed = snapshot(self.profile)
        self.assertFalse(ld.deploy(self.profile, files, apply=True)["applied"])
        undo = ld.rollback(self.profile)
        self.assertEqual(undo["remove"], [PLUGIN])
        self.assertEqual(undo["restore"], [SCRIPT])
        self.assertNotIn("PRIVATE", json.dumps(undo))
        self.assertEqual(snapshot(self.profile), installed)
        ld.rollback(self.profile, apply=True)
        self.assertEqual(snapshot(self.runner), runner)
        self.assertEqual(old.stat().st_mtime_ns, mtime)
        with self.assertRaises(ValueError):
            ld.rollback(self.profile)

    def test_multiple_updates_undo_individually(self):
        initial = snapshot(self.runner)
        self.assertEqual(ld.expected_changes(self.profile), {})
        ld.deploy(self.profile, {ld.SEED: self.src, PLUGIN: self.src}, apply=True)
        first = snapshot(self.runner)
        first_hashes = dict.fromkeys((ld.SEED, PLUGIN), hashlib.sha256(b"new").hexdigest())
        self.assertEqual(ld.expected_changes(self.profile), first_hashes)
        self.src.write_bytes(b"second")
        ld.deploy(self.profile, {SCRIPT: self.src, PLUGIN: self.src}, apply=True)
        changed = dict.fromkeys((SCRIPT, PLUGIN), hashlib.sha256(b"second").hexdigest())
        self.assertEqual(ld.expected_changes(self.profile), first_hashes | changed)
        ld.rollback(self.profile, apply=True)
        self.assertEqual(snapshot(self.runner), first)
        self.assertEqual(ld.expected_changes(self.profile), first_hashes)
        ld.rollback(self.profile, apply=True)
        self.assertEqual(snapshot(self.runner), initial)
        self.assertEqual(ld.expected_changes(self.profile), {})

    def test_customized_seed_survives_updates_and_undo(self):
        ld.deploy(self.profile, {ld.SEED: self.src}, apply=True)
        seed = put(self.runner / ld.SEED, b"PRIVATE")
        ld.deploy(self.profile, {ld.SEED: self.src, SCRIPT: self.src}, apply=True)
        ld.rollback(self.profile, apply=True)
        with self.assertRaisesRegex(ValueError, "Changed"):
            ld.rollback(self.profile, apply=True)
        self.assertEqual(seed.read_bytes(), b"PRIVATE")

    def test_drift_blocks_both_operations_before_any_write(self):
        ld.deploy(self.profile, {SCRIPT: self.src, PLUGIN: self.src}, apply=True)
        for change in (b"edited", None):
            path = self.runner / SCRIPT
            if change:
                path.write_bytes(change)
            else:
                path.unlink()
            before = snapshot(self.profile)
            with self.assertRaisesRegex(ValueError, "Changed"):
                ld.rollback(self.profile, apply=True)
            with self.assertRaisesRegex(ValueError, "Changed"):
                ld.deploy(self.profile, {LICENSE: self.src}, apply=True)
            self.assertEqual(snapshot(self.profile), before)

    def test_unsafe_names_and_collisions(self):
        original = snapshot(self.profile)
        invalid = ["vise.ini", "plugins/other.dll", "mods/x.asi", "../scripts/x.luau",
                   "scripts/../x.luau", "scripts//x.luau", "scripts/./x.luau", "scripts/a:b.luau",
                   r"scripts\x.luau", "/scripts/x.luau", "scripts/NUL.luau", "scripts/con.x.luau",
                   "scripts/dir./x.luau", "scripts/Example.luau", SCRIPT + "/nested.luau"]
        for key in invalid:
            with self.subTest(key=key), self.assertRaises(ValueError):
                ld.deploy(self.profile, {SCRIPT: self.src, key: self.src}, apply=True)
        self.assertEqual(snapshot(self.profile), original)

    def test_disabled_files_and_nonfiles(self):
        for name in (SCRIPT + ".off", SCRIPT + ".disabled", "scripts/.disabled/example.luau"):
            parked = put(self.runner / name, b"disabled")
            with self.assertRaisesRegex(ValueError, "Disabled"):
                ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)
            parked.unlink()
        (self.runner / SCRIPT).mkdir()
        with self.assertRaises(ValueError):
            ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)
        self.assertFalse(self.logs.exists())

    def test_hard_links_and_internal_sources(self):
        private = put(self.runner / "private", b"fixture")
        with self.assertRaises(ValueError):
            ld.deploy(self.profile, {SCRIPT: private}, apply=True)
        target = self.runner / SCRIPT
        target.parent.mkdir()
        try:
            target.hardlink_to(private)
            (self.root / "alias").hardlink_to(self.src)
        except PermissionError:
            # Restricted Windows app containers forbid creating even temporary hard links.
            if not target.exists():
                put(target, b"fixture")
            real = Path.lstat

            def aliased(path):
                info = real(path)
                if path in (target, self.src):
                    return SimpleNamespace(st_mode=info.st_mode, st_nlink=2)
                return info

            mock = patch.object(Path, "lstat", aliased)
            mock.start()
            self.addCleanup(mock.stop)
        for key, source in ((SCRIPT, put(self.root / "plain", b"fixture")), (PLUGIN, self.src)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                ld.deploy(self.profile, {key: source}, apply=True)
        self.assertFalse(self.logs.exists())

    def test_reparse_directory_rejected(self):
        real = Path.lstat
        scripts = self.runner / "scripts"
        scripts.mkdir()

        def reparse(path):
            info = real(path)
            if path == scripts:
                return SimpleNamespace(st_file_attributes=ld.stat.FILE_ATTRIBUTE_REPARSE_POINT)
            return info

        with patch.object(Path, "lstat", reparse), self.assertRaises(ValueError):
            ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)

    def test_deploy_interruption_restores_previous_version(self):
        put(self.runner / PLUGIN, b"old")
        original, write = snapshot(self.runner), ld._write

        def interrupt(folder, path, *args):
            if path == self.runner / SCRIPT:
                raise KeyboardInterrupt
            write(folder, path, *args)

        with patch.object(ld, "_write", interrupt), self.assertRaises(KeyboardInterrupt):
            ld.deploy(self.profile, {SCRIPT: self.src, PLUGIN: self.src}, apply=True)
        self.assertEqual(snapshot(self.runner), original)
        self.assertEqual(list(self.logs.iterdir()), [])
        ld.check_pending(self.profile)

    def test_resume_interrupted_rollback_and_block_launch(self):
        put(self.runner / SCRIPT, b"old")
        put(self.runner / PLUGIN, b"old")
        original, write = snapshot(self.runner), ld._write
        ld.deploy(self.profile, {SCRIPT: self.src, PLUGIN: self.src}, apply=True)

        def interrupt(folder, path, *args):
            if path == self.runner / SCRIPT:
                raise OSError("disk full")
            write(folder, path, *args)

        with patch.object(ld, "_write", interrupt), self.assertRaises(OSError):
            ld.rollback(self.profile, apply=True)
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            ld.check_pending(self.profile)
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            ld.expected_changes(self.profile)
        with self.assertRaisesRegex(ValueError, "Incomplete"):
            ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)
        self.assertTrue(ld.rollback(self.profile)["recovering"])
        ld.rollback(self.profile, apply=True)
        ld.check_pending(self.profile)
        self.assertEqual(snapshot(self.runner), original)

    def test_busy_or_damaged_profile(self):
        with ld._locked(self.profile), self.assertRaisesRegex(ValueError, "busy"):
            ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)
        ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)
        next(self.logs.iterdir()).write_bytes(b"truncated")
        with self.assertRaisesRegex(ValueError, "Damaged"):
            ld.rollback(self.profile, apply=True)
        with self.assertRaisesRegex(ValueError, "Damaged"):
            ld.expected_changes(self.profile)
        self.assertEqual((self.runner / SCRIPT).read_bytes(), b"new")
        (self.profile / "profile.json").unlink()
        with self.assertRaises(ValueError):
            ld.deploy(self.profile, {SCRIPT: self.src}, apply=True)


if __name__ == "__main__":
    unittest.main()
