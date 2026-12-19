"""Exercise package verification using synthetic ZIPs and offline host stand-ins."""
from contextlib import ExitStack, redirect_stdout
import hashlib
from io import BytesIO, StringIO
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gtamods as gm
import local_archive
import local_native
import local_package
import local_profiles as profiles


def zipped(files):
    data = BytesIO()
    with zipfile.ZipFile(data, "w") as archive:
        for name, content in files:
            archive.writestr(name, content)
    return data.getvalue()


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name).resolve()
        self.home = base / "home"
        self.home.mkdir()
        root = base / "checkout"
        patches = ExitStack()
        self.addCleanup(patches.close)
        patches.enter_context(patch.object(gm, "ROOT", root))
        patches.enter_context(patch.object(gm, "LAB", root / "mods/NightshiftLab"))
        self.check_luau = gm.check_luau
        self.luau = patches.enter_context(patch.object(gm, "check_luau", return_value=1))
        self.native = patches.enter_context(patch.object(gm, "run", side_effect=self.sdk))

    def fixture(self, name="Demo", kind=None):
        mod = gm.ROOT / "mods" / name
        mod.mkdir(parents=True)
        record = {"mod": name, "schema": "gtamods.test.v1", "passed": 2 if kind == "hybrid" else 1}
        files = {}
        if kind or mod == gm.LAB:
            (mod / "native").mkdir()
            (mod / "native/CMakeLists.txt").touch()
        if kind:
            profiles.save(mod / "gtamods.json", {"schema": local_native.SCHEMA, "kind": kind})
            files[f"plugins/{name}.asi"] = b"plugin"
            record.update(kind=kind, native_sha256=hashlib.sha256(b"plugin").hexdigest())
        if kind != "cpp":
            (mod / "tests").mkdir()
            (mod / "tests/example.test.luau").write_bytes(b"tests")
            record["tests"] = profiles.inventory(mod / "tests")
            (mod / "scripts").mkdir()
            (mod / f"scripts/{name}.luau").write_bytes(b"source")
            files[f"scripts/{name}.luau"] = b"packaged"
        if mod == gm.LAB:
            files["plugins/NightshiftPocket.asi"] = b"pocket"
        record["files"] = {rel: hashlib.sha256(data).hexdigest() for rel, data in files.items()}
        if mod == gm.LAB:
            record["files"]["vise.ini"] = "a" * 64
        return mod, record, files

    def sdk(self, command, log):
        exe, plugin = command
        self.assertEqual(exe, self.home / "vendor" / gm.SDK / "bin/vise-sdk-host.exe")
        self.assertEqual(plugin, log.parent / "stage/plugins" / plugin.name)
        self.assertEqual(plugin.read_bytes(), b"plugin")
        log.write_text("".join(f"[{plugin.stem}] native {event}\n"
                               for event in ("init", "tick", "tick", "shutdown")) + "VISE SDK host finished.\n")

    def verify(self, record, files, data=None):
        before = set(self.home.iterdir())
        try:
            local_archive.verify(self.home, data if data is not None else zipped(files.items()), record, set(files))
        finally:
            self.assertEqual(set(self.home.iterdir()), before)

    def test_exact_unpacked_scripts_in_fresh_stage(self):
        mod, record, files = self.fixture()

        lib = self.home / "vendor" / gm.BUNDLE / "scripts/lib"
        lib.mkdir(parents=True)
        (lib / "vise_test.luau").write_bytes(b"test support")
        (lib / "math_helpers.luau").write_bytes(b"unpackaged")

        def run(command, log):
            work = log.parent
            self.assertEqual(work.parent, self.home)
            self.assertEqual((work / "stage/scripts/Demo.luau").read_bytes(), b"packaged")
            self.assertEqual(list((work / "stage/scripts/lib").iterdir()), [])
            self.assertEqual(profiles.inventory(work / "stage"), record["files"])
            log.write_text("OK")
            if log.name == "validate.log":
                self.assertEqual(command[-1], work / "stage/scripts")
                return
            self.assertEqual(command[1], work / "stage/scripts")
            self.assertEqual(command[command.index("--tests") + 1], mod / "tests")
            support = command[command.index("--lib") + 1]
            self.assertEqual(profiles.inventory(support), {"vise_test.luau": gm.digest(lib / "vise_test.luau")})
            profiles.save(command[command.index("--json") + 1], {
                "schema": "vise.mod_test_report.v1", "passed": 1, "failed": 0,
                "files": [{"file": str(mod / "tests/example.test.luau"), "passed": 1}],
            })

        self.luau.side_effect = self.check_luau
        with patch.object(gm, "run", side_effect=run) as commands, redirect_stdout(StringIO()):
            self.verify(record, files)
        self.assertEqual(commands.call_count, 2)

    def test_package_waits_for_extracted_tests_and_preserves_exit_code(self):
        _, record, files = self.fixture()
        run = self.home / "runs/demo"
        for name, data in files.items():
            path = run / "stage" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        profiles.save(run / "tested.json", record)
        with patch.object(gm, "dependencies") as dependencies:
            self.luau.side_effect = SystemExit(7)
            with self.assertRaises(SystemExit) as failure:
                local_package.package(self.home, run)
            self.assertEqual(failure.exception.code, 7)
            dependencies.assert_called_once_with(self.home)
            self.assertFalse((self.home / "packages").exists())
            self.luau.side_effect = None
            with zipfile.ZipFile(local_package.package(self.home, run)) as archive:
                self.assertEqual({name: archive.read(name) for name in archive.namelist()}, files)

    def test_missing_extra_duplicate_or_changed_member_stops_before_hosts(self):
        _, record, files = self.fixture(kind="hybrid")
        entries = list(files.items())
        with self.assertWarns(UserWarning):
            duplicate = zipped(entries + entries[:1])
        for data in (duplicate, zipped(entries[1:]), zipped(entries + [("../outside", b"extra")]),
                     zipped(entries + [("INSTALL.txt", b"extra")]), zipped([(entries[0][0], b"changed"), entries[1]])):
            with self.subTest(size=len(data)), self.assertRaisesRegex(ValueError, "ZIP"):
                self.verify(record, files, data)
        self.luau.assert_not_called()
        self.native.assert_not_called()

    def test_changed_tests_before_between_and_after_hosts(self):
        mod, record, files = self.fixture(kind="hybrid")
        for tests in (None, {}):
            with self.subTest(tests=tests), self.assertRaisesRegex(ValueError, "test inventory"):
                self.verify(dict(record, tests=tests), files)
        self.luau.assert_not_called()
        self.native.assert_not_called()
        suite = mod / "tests/example.test.luau"

        def mutate(command, log):
            self.sdk(command, log)
            suite.write_bytes(b"changed")

        self.native.side_effect = mutate
        with self.assertRaisesRegex(ValueError, "test inventory"):
            self.verify(record, files)
        self.luau.assert_not_called()
        suite.write_bytes(b"tests")
        self.native.side_effect = self.sdk
        self.luau.side_effect = lambda *_: suite.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "test inventory"):
            self.verify(record, files)

    def test_native_and_hybrid_replay_the_sdk_lifecycle(self):
        for kind in ("cpp", "hybrid"):
            with self.subTest(kind=kind):
                _, record, files = self.fixture("Demo_" + kind, kind)
                self.verify(record, files)
                self.native.assert_called_once()
                self.native.reset_mock()
                self.assertEqual(self.luau.call_count, int(kind == "hybrid"))

    def test_unverified_native_code_never_runs(self):
        _, record, files = self.fixture(kind="cpp")
        for changed in (dict(record, kind="hybrid"), dict(record, native_sha256="b" * 64)):
            with self.assertRaises(ValueError):
                self.verify(changed, files)
        self.native.assert_not_called()

    def test_sdk_must_record_two_ticks(self):
        _, record, files = self.fixture(kind="hybrid")
        self.native.side_effect = lambda command, log: log.write_text("VISE SDK host finished.\n")
        with self.assertRaisesRegex(ValueError, "lifecycle"):
            self.verify(record, files)
        self.luau.assert_not_called()

    def test_reject_stage_drift_in_either_host(self):
        _, record, files = self.fixture(kind="hybrid")

        def mutate(command, log):
            self.sdk(command, log)
            command[1].write_bytes(b"changed")

        self.native.side_effect = mutate
        with self.assertRaisesRegex(ValueError, "changed during the native"):
            self.verify(record, files)
        self.luau.assert_not_called()
        self.native.side_effect = self.sdk
        self.luau.side_effect = lambda home, mod, work: (work / "stage/extra").touch()
        with self.assertRaisesRegex(ValueError, "changed during the Luau"):
            self.verify(record, files)

    def test_nightshift_verifies_install_note_and_luau_only(self):
        _, record, files = self.fixture("NightshiftLab")
        with self.assertRaisesRegex(ValueError, "ZIP"):
            self.verify(record, files)
        with self.assertRaisesRegex(ValueError, "ZIP"):
            self.verify(record, files, zipped([*files.items(), ("INSTALL.txt", b"wrong")]))
        self.verify(record, files, zipped([*files.items(), ("INSTALL.txt", local_package.INSTALL.encode())]))
        self.luau.assert_called_once()
        self.native.assert_not_called()


if __name__ == "__main__":
    unittest.main()
