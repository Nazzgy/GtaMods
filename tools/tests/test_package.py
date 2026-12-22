"""Exercise project creation and portable ZIPs with temporary, synthetic runs."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import foundation_cli
import gtamods as gm
import local_package as pkg
import local_profiles as profiles


class PackageTests(unittest.TestCase):
    def setUp(self):
        # Exercise the ZIP writer with synthetic receipts. Host replay has its own suite.
        for stub in (patch.object(gm, "dependencies"), patch("local_archive.verify")):
            stub.start()
            self.addCleanup(stub.stop)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.work = self.home / "runs" / "sample"
        self.stage = self.work / "stage"
        self.stage.mkdir(parents=True)

    def put(self, rel, data=b"fixture"):
        file = self.stage / rel
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(data)
        return file

    def record(self, mod="examples/Hello", passed=1):
        profiles.save(self.work / "tested.json", {
            "schema": "gtamods.test.v1", "mod": mod, "passed": passed,
            "files": profiles.inventory(self.stage),
        })

    def nightshift(self):
        for name in gm.required_files():
            self.put(name)
        self.put(pkg.SEED, (gm.LAB / pkg.SEED).read_bytes())
        self.record("NightshiftLab")

    def test_create_mod_and_preserve_existing_work(self):
        mod = pkg.new_mod(self.home, "Demo_2-X")
        self.assertEqual(mod, self.home / "mods/Demo_2-X")
        script = mod / "scripts/Demo_2-X.luau"
        self.assertIn('[Demo_2-X] Luau OK', script.read_text())
        self.assertIn('T.log_count("[Demo_2-X] Luau OK")', (mod / "tests/Demo_2-X.test.luau").read_text())
        self.assertIn("test Demo_2-X", (mod / "README.md").read_text())
        self.assertIn("../../docs/development.md", (mod / "README.md").read_text())
        script.write_bytes(b"local edits")
        for name in ("Demo_2-X", "demo_2-x"):
            with self.assertRaises(ValueError):
                pkg.new_mod(self.home, name)
        self.assertEqual(script.read_bytes(), b"local edits")

    def test_unsafe_projects(self):
        for name in ("", ".", "..", "a/b", r"a\b", "C:foo", "Bad ", "A.", "CON", "nUl", "LPT1",
                     "COM9", "Legacy", "Ns_Seed", "A" * 65, 'Bad"Name',
                     "build", "runs", "private", "BIN", "obj", "profiles", "vendor", "bad-stage"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                pkg.new_mod(self.home, name)
        self.assertEqual(list(self.home.iterdir()), [self.home / "runs"])

    def test_only_scripts_reproducible_and_no_overwrite(self):
        script = self.put("scripts/hello.luau")
        self.put("scripts/lib/util.luau")
        (self.work / "test.log").write_bytes(b"private")
        self.record()
        path = pkg.package(self.home, self.work)
        self.assertEqual(path.parent, self.home / "packages")
        self.assertEqual(path.name, f"Hello-{gm.digest(path)[:16]}.zip")
        with zipfile.ZipFile(path) as archive:
            self.assertEqual(archive.namelist(), ["scripts/hello.luau", "scripts/lib/util.luau"])
            self.assertEqual(archive.read("scripts/hello.luau"), b"fixture")
        os.utime(script, (1000000000, 1000000000))
        self.assertEqual(pkg.package(self.home, self.work), path)
        path.write_bytes(b"preserve me")
        with self.assertRaisesRegex(ValueError, "Conflicting"):
            pkg.package(self.home, self.work)
        self.assertEqual(path.read_bytes(), b"preserve me")

    def test_refuse_nonruntime_script_stage_files(self):
        self.put("scripts/hello.luau")
        for bad in ("vise.ini", "logs/vise.log", "plugins/extra.asi", "scripts/lib/NS_SEED.luau",
                    "scripts/hello.test.luau", "scripts/tests/hello.luau", "scripts/game.dat"):
            file = self.put(bad)
            self.record()
            with self.subTest(name=bad), self.assertRaises(ValueError):
                pkg.package(self.home, self.work)
            file.unlink()
        self.assertFalse((self.home / "packages").exists())

    def test_native_receipt_rejects_mismatched_host_and_stage(self):
        digest = gm.digest(self.put("plugins/Demo.asi"))
        self.put("scripts/Demo.luau")
        record = {"mod": "Demo", "kind": "hybrid", "passed": 2, "native_sha256": digest,
                  "files": profiles.inventory(self.stage)}
        self.assertEqual(pkg._members(record), set(record["files"]))
        for update in ({"mod": "Other"}, {"kind": "unknown"}, {"kind": "cpp", "passed": 1},
                       {"native_sha256": "0" * 64}, {"native_sha256": None}, {"passed": 1},
                       {"files": {"plugins/Demo.asi": digest}},
                       {"files": {"plugins/Demo.asi": digest, "scripts/lib/a.luau": digest}}):
            with self.subTest(update=update), self.assertRaises(ValueError):
                pkg._members({**record, **update})
        for extra in ("plugins/other.asi", "licenses/extra.txt", "scripts/one.test.luau",
                      "scripts/lib/ns_seed.luau", "scripts/tests/mod.luau", "vise.ini"):
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                pkg._members({**record, "files": {**record["files"], extra: digest}})
        self.put("scripts/Demo.luau", b"")
        with self.assertRaisesRegex(ValueError, "Empty"):
            pkg._members({**record, "files": profiles.inventory(self.stage)})

    def test_native_identity_cannot_claim_reserved_plugin(self):
        for name in ("vise-luau", "NightshiftPocket", "nightshiftlab"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                pkg._members({"mod": name, "kind": "cpp", "passed": 1, "native_sha256": "a" * 64,
                              "files": {f"plugins/{name}.asi": "a" * 64}})

    def test_require_successful_unchanged_run(self):
        script = self.put("scripts/hello.luau")
        self.record(passed=0)
        with self.assertRaises(ValueError):
            pkg.package(self.home, self.work)
        self.record()
        script.write_bytes(b"changed")
        with self.assertRaises(ValueError):
            pkg.package(self.home, self.work)
        self.record()
        receipt = foundation_cli.receipt(self.home, self.work)
        script.write_bytes(b"changed again")
        with patch.object(foundation_cli, "receipt", return_value=receipt), self.assertRaises(ValueError):
            pkg.package(self.home, self.work)
        self.assertFalse((self.home / "packages").exists())

    def test_incremental_nightshift(self):
        self.nightshift()
        expected = {p for p in gm.required_files() if p.startswith(("scripts/", "licenses/"))}
        expected.add("plugins/NightshiftPocket.asi")
        with zipfile.ZipFile(pkg.package(self.home, self.work)) as archive:
            self.assertEqual(set(archive.namelist()), expected | {"INSTALL.txt"})
            for rel in expected:
                self.assertEqual(archive.read(rel), (self.stage / rel).read_bytes())
            self.assertIn(f"VISE {gm.VISE_VERSION}".encode(), archive.read("INSTALL.txt"))
            self.assertIn(b"ns_seed.luau", archive.read("INSTALL.txt"))

    def test_refuse_personal_seed_even_in_passing_stage(self):
        self.nightshift()
        self.put(pkg.SEED, b"return {kits=3}")
        self.record("NightshiftLab")
        with self.assertRaisesRegex(ValueError, "personalized"):
            pkg.package(self.home, self.work)
        self.assertFalse((self.home / "packages").exists())

    def test_refuse_new_unreviewed_nightshift_helpers(self):
        self.nightshift()
        extra = "scripts/lib/ns_private.luau"
        self.put(extra)
        self.record("NightshiftLab")
        # The staging tool discovers ns_*.luau dynamically, including local experiments.
        with patch.object(gm, "required_files", return_value=gm.required_files() | {extra}):
            with self.assertRaises(ValueError):
                pkg.package(self.home, self.work)
        self.assertFalse((self.home / "packages").exists())


if __name__ == "__main__":
    unittest.main()
