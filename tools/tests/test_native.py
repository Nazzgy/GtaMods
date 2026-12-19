"""Check native project opt-in, staged module identity and SDK lifecycle evidence."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gtamods as gm
import local_native as native
import local_package as package
import local_profiles as profiles


class NativeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.root = self.home / "sources"
        self.root.mkdir()
        self.work = self.home / "run"
        self.work.mkdir()

    def test_templates(self):
        for kind in ("cpp", "hybrid"):
            name = "Sample_2-" + kind
            project = native.new_project(self.root, name, kind)
            self.assertEqual(project, self.root / "mods" / name)
            self.assertEqual(native.project_kind(project), kind)
            source = (project / "native/plugin.cpp").read_text()
            cmake = (project / "native/CMakeLists.txt").read_text()
            self.assertIn(f"[{name}] native init", source)
            self.assertIn("VISE_PLUGIN_SHUTDOWN", source)
            self.assertIn("cxx_std_20", cmake)
            self.assertIn("vise::sdk_cpp", cmake)
            self.assertIn(f'OUTPUT_NAME "{name}"', cmake)
            self.assertIn(f"test {name}", (project / "README.md").read_text())
            self.assertIn("../../docs/native.md", (project / "README.md").read_text())
            self.assertEqual((project / f"scripts/{name}.luau").is_file(), kind == "hybrid")
            self.assertEqual((project / f"tests/{name}.test.luau").is_file(), kind == "hybrid")

    def test_invalid_or_existing_name_never_writes(self):
        for bad in ("..", "Bad/Plugin", "COM1", "ns_seed", "ViSe-LuAu", "NightshiftPocket",
                    "NightshiftLab", "Bad;", "a" * 65):
            with self.subTest(name=bad), self.assertRaises(ValueError):
                native.new_project(self.root, bad, "cpp")
        with self.assertRaises(ValueError):
            native.new_project(self.root, "Demo", "lua")
        self.assertEqual(list(self.root.iterdir()), [])
        project = native.new_project(self.root, "Demo", "cpp")
        source = project / "native/plugin.cpp"
        source.write_bytes(b"edited")
        for kind in native.KINDS:
            with self.assertRaises(ValueError):
                native.new_project(self.root, "dEmo", kind)
        self.assertEqual(source.read_bytes(), b"edited")

    def test_marker_required_before_cmake(self):
        project = self.root / "mods/Demo"
        (project / "native").mkdir(parents=True)
        (project / "native/CMakeLists.txt").write_text("project(Demo)")
        self.assertIsNone(native.project_kind(project))
        with patch.object(gm, "cmake_tools") as tools:
            with self.assertRaises(ValueError):
                native.build_native(self.home, project, self.work)
            for data in ("{", "[]", "{}", '{"kind":"cpp"}',
                         '{"schema":"gtamods.project.v1","kind":"unknown"}',
                         '{"schema":"gtamods.project.v1","kind":"cpp","command":"other"}'):
                (project / "gtamods.json").write_text(data)
                with self.subTest(data=data), self.assertRaises(ValueError):
                    native.build_native(self.home, project, self.work)
            tools.assert_not_called()

    def _build(self, events=("init", "tick", "tick", "shutdown"), *, change=False):
        project = native.new_project(self.root, "Demo", "cpp")
        sdk = self.home / "vendor" / gm.SDK
        staged = self.work / "stage/plugins/Demo.asi"

        def fake_run(command, log):
            if log.name == "configure.log":
                self.assertIn("x64", command)
                self.assertIn(f"-DVISE_SDK={sdk}", command)
            elif log.name == "build.log":
                self.assertIn("Release", command)
                output = self.work / "build/Release"
                output.mkdir()
                (output / "Demo.asi").write_bytes(b"module")
            elif log.name == "native.log":
                self.assertEqual(command, [sdk / "bin/vise-sdk-host.exe", staged])
                self.assertEqual(staged.read_bytes(), b"module")
                if change:
                    staged.write_bytes(b"other")
                log.write_text("".join(f"[Demo] native {event}\n" for event in events)
                               + "VISE SDK host finished.\n")
            else:
                self.fail(f"Unexpected command: {command}")

        with patch.object(gm, "cmake_tools", return_value=("cmake", "ctest")), \
                patch.object(gm, "run", side_effect=fake_run):
            return native.build_native(self.home, project, self.work)

    def test_exact_staged_module_tested(self):
        staged = self._build()
        self.assertEqual(staged, self.work / "stage/plugins/Demo.asi")
        self.assertEqual(staged.read_bytes(), b"module")

    def test_host_success_without_ticks_is_insufficient(self):
        with self.assertRaisesRegex(ValueError, "lifecycle"):
            self._build(("init", "shutdown"))

    def test_misordered_duplicate_or_incomplete_markers_fail(self):
        log = self.work / "native.log"
        done = "VISE SDK host finished.\n"
        for events, tail in ((("init", "tick", "shutdown", "tick"), done),
                             (("init", "tick", "tick", "tick", "shutdown"), done),
                             (("init", "tick", "tick", "shutdown"), "")):
            log.write_text("".join(f"[Demo] native {event}\n" for event in events) + tail)
            with self.assertRaisesRegex(ValueError, "lifecycle"):
                native._check_host(log, "Demo")

    def test_staged_module_cannot_change(self):
        with self.assertRaisesRegex(ValueError, "changed"):
            self._build(change=True)

    def test_preserve_first_failure(self):
        project = native.new_project(self.root, "Demo", "cpp")
        with patch.object(gm, "cmake_tools", return_value=("cmake", "ctest")), \
                patch.object(gm, "run", side_effect=SystemExit(7)) as run, \
                self.assertRaises(SystemExit) as exc:
            native.build_native(self.home, project, self.work)
        self.assertEqual(exc.exception.code, 7)
        run.assert_called_once()
        self.assertFalse((self.work / "stage").exists())

    def test_resolve_requires_native_project_and_hybrid_tests(self):
        project = native.new_project(self.root, "Demo", "cpp")
        hybrid = native.new_project(self.root, "Both", "hybrid")
        with patch.object(gm, "ROOT", self.root):
            self.assertEqual(gm.resolve_mod("Demo"), project)
            self.assertEqual(gm.resolve_mod("Both"), hybrid)
            (project / "native/CMakeLists.txt").unlink()
            (hybrid / "tests/Both.test.luau").unlink()
            for name in ("Demo", "Both"):
                with self.assertRaises(ValueError):
                    gm.resolve_mod(name)

    @staticmethod
    def _passed_host(home, project, work):
        plugin = work / "stage/plugins" / (project.name + ".asi")
        plugin.parent.mkdir(parents=True)
        plugin.write_bytes(b"tested")
        return plugin

    def test_native_receipts_and_package(self):
        def fake_luau(home, project, work):
            script = work / "stage/scripts/Both.luau"
            script.parent.mkdir()
            script.write_bytes(b"return true")
            return 3

        with patch.object(gm, "ROOT", self.root), \
                patch.object(native, "build_native", side_effect=self._passed_host), \
                patch.object(gm, "_test_luau", side_effect=fake_luau) as luau:
            for name, kind, count in (("Demo", "cpp", 1), ("Both", "hybrid", 4)):
                project = native.new_project(self.root, name, kind)
                run = gm.test_mod(self.home, project)
                record = profiles.load(run / "tested.json")
                plugin = f"plugins/{name}.asi"
                self.assertEqual(record["kind"], kind)
                self.assertEqual(record["mod"], name)
                self.assertEqual(record["passed"], count)
                self.assertEqual(record["native_sha256"], gm.digest(run / "stage" / plugin))
                with zipfile.ZipFile(package.package(self.home, run)) as archive:
                    expected = {plugin} if kind == "cpp" else {plugin, "scripts/Both.luau"}
                    self.assertEqual(set(archive.namelist()), expected)
                    self.assertEqual(archive.read(plugin), b"tested")
        luau.assert_called_once()

    def test_failure_after_host_leaves_no_receipt(self):
        def alter_plugin(home, project, work):
            script = work / "stage/scripts/Both.luau"
            script.parent.mkdir()
            script.write_bytes(b"return true")
            (work / "stage/plugins/Both.asi").write_bytes(b"changed")
            return 1

        project = native.new_project(self.root, "Both", "hybrid")
        with patch.object(gm, "ROOT", self.root), \
                patch.object(native, "build_native", side_effect=self._passed_host):
            with patch.object(gm, "_test_luau", side_effect=SystemExit(3)), self.assertRaises(SystemExit):
                gm.test_mod(self.home, project)
            with patch.object(gm, "_test_luau", side_effect=alter_plugin), self.assertRaises(ValueError):
                gm.test_mod(self.home, project)
        self.assertEqual(list(self.home.rglob("tested.json")), [])

    def test_unmarked_luau_does_not_run_cmake(self):
        project = package.new_mod(self.root, "Demo")
        (project / "native").mkdir()
        (project / "native/CMakeLists.txt").write_text("project(Demo)")
        with patch.object(gm, "ROOT", self.root), patch.object(native, "build_native") as build, \
                patch.object(gm, "_test_luau", return_value=2), \
                patch.object(profiles, "inventory", return_value={"scripts/Demo.luau": "stub"}):
            run = gm.test_mod(self.home, gm.resolve_mod("Demo"))
        build.assert_not_called()
        self.assertEqual(profiles.load(run / "tested.json"), {
            "schema": "gtamods.test.v1", "mod": "Demo", "passed": 2, "files": {"scripts/Demo.luau": "stub"},
        })


if __name__ == "__main__":
    unittest.main()
