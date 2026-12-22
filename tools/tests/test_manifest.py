"""Exercise project manifests through the offline CLI, staging, ZIP and deployment."""
from contextlib import ExitStack, redirect_stderr, redirect_stdout
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import foundation_cli as cli
import gtamods as gm
import local_archive
import local_deploy as deploy
import local_native as native
import local_package as package
import local_profiles as profiles


ENTRY = "scripts/Demo.luau"
ASSETS = "scripts/assets/Demo/"
PNG_HEADER = b"\x89PNG\r\n\x1a\n" + bytes(32)


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


class ManifestTests(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        base = Path(stack.enter_context(tempfile.TemporaryDirectory())).resolve()
        self.root, self.home = base / "sources", base / "local"
        self.root.mkdir()
        self.home.mkdir()
        stack.enter_context(patch.object(gm, "ROOT", self.root))
        stack.enter_context(patch.object(gm, "dependencies"))
        stack.enter_context(patch.object(gm, "run", side_effect=AssertionError("unexpected external process")))
        stack.enter_context(redirect_stdout(io.StringIO()))
        self.verify = stack.enter_context(patch.object(local_archive, "verify"))
        self.mod = package.new_mod(self.root, "Demo")
        self.marker = self.mod / "gtamods.json"
        self.manifest = profiles.load(self.marker)

    def command(self, *args):
        with (patch.dict(os.environ, GTAMODS_HOME=str(self.home)),
              patch.object(sys, "argv", ["gtamods.py", *args]),
              redirect_stdout(io.StringIO()) as out, redirect_stderr(io.StringIO())):
            gm.main()
        return out.getvalue().strip()

    def test_new_passes_metadata_through_and_rejects_invalid_versions_before_creation(self):
        for kind in ("luau", "cpp", "hybrid"):
            with self.subTest(kind=kind):
                name = "New" + kind
                mod = Path(self.command("new", name, "--kind", kind, "--author", "Demo Team", "--version", "1.2.3"))
                self.assertEqual(mod, self.root / "mods" / name)
                data = profiles.load(mod / "gtamods.json")
                self.assertEqual((data["kind"], data["author"], data["version"]), (kind, "Demo Team", "1.2.3"))
                with self.assertRaises(ValueError):
                    self.command("new", "Invalid", "--kind", kind, "--version", "1.x")
                self.assertFalse((self.root / "mods/Invalid").exists())

    def test_templates_declare_identity_compatibility_and_runtime_files(self):
        projects = {"luau": self.mod, "cpp": native.new_project(self.root, "Native", "cpp"),
                    "hybrid": native.new_project(self.root, "Both", "hybrid")}
        for kind, mod in projects.items():
            with self.subTest(kind=kind):
                data = profiles.load(mod / "gtamods.json")
                self.assertEqual(data["schema"], "gtamods.project.v2")
                self.assertEqual((data["kind"], data["name"]), (kind, mod.name))
                self.assertTrue(data["author"].strip())
                self.assertTrue(data["version"].strip())
                self.assertEqual(data["compatibility"], {"game": "1.0.2.1", "vodka": "0.8.1", "vise": gm.VISE_VERSION})
                self.assertEqual(data["dependencies"], {"shared": [], "vise": []})
                expected = [] if kind == "cpp" else ["scripts/*.luau"]
                if kind != "luau":
                    expected.append(f"plugins/{mod.name}.asi")
                self.assertCountEqual(data["files"], expected)
                self.assertEqual(gm.resolve_mod(mod.name), mod)

    def rejected(self):
        with patch.object(gm, "check_luau") as host:
            with self.assertRaises(ValueError):
                gm.test_mod(self.home, self.mod)
            host.assert_not_called()
        self.assertFalse(list(self.home.glob("runs/*/tested.json")))

    def test_bad_manifest_fails_before_invoking_hosts(self):
        for key, value in (
            ("schema", "gtamods.project.v0"), ("name", "Other"), ("author", " "), ("version", 1),
            ("kind", "automatic"), ("compatibility", {**self.manifest["compatibility"], "vise": "0.9.0"}),
            ("dependencies", {"shared": "gm_math", "vise": []}),
            ("dependencies", {"shared": ["../private"], "vise": []}),
            ("dependencies", {"shared": [], "vise": ["vise_test"]}),
            ("files", []), ("files", ["scripts/**/*.luau"]), ("files", ["scripts/*.luau", "../Demo.luau"]),
            ("files", ["scripts/*.luau", "scripts/lib/*.luau"]), ("files", ["scripts/*.luau", "scripts/*.luau"]),
        ):
            with self.subTest(key=key, value=value):
                profiles.save(self.marker, {**self.manifest, key: value})
                self.rejected()

    def test_reserved_names_and_private_sources(self):
        for name in ("GtaModsDevTools", "gtamodsdevtools", "NightshiftLab"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                package.new_mod(self.root, name)
        for name in ("scripts/GtaModsDevTools.luau", "scripts/nightshiftlab.luau",
                     "scripts/lib/NightshiftLab.local.luau", "scripts/lib/ns_seed.luau",
                     "scripts/tests/helper.luau", "scripts/lib/one.test.luau", "scripts/extra/helper.luau",
                     ASSETS + "frame-23.png", "scripts/assets/Other/settings.json"):
            with self.subTest(name=name):
                put(self.mod / name, PNG_HEADER if name.endswith(".png") else b"{}")
                profiles.save(self.marker, {**self.manifest, "files": [ENTRY, name]})
                self.rejected()
                (self.mod / name).unlink()

    def test_undeclared_or_invalid_assets_cannot_be_silently_dropped(self):
        for name in ("scripts/settings.json", "scripts/lib/extra.luau", ASSETS + "settings.json"):
            with self.subTest(undeclared=name):
                put(self.mod / name, b"{}")
                self.rejected()
                (self.mod / name).unlink()
        for suffix in ("json", "png", "ttf", "wav", "txt"):
            with self.subTest(invalid=suffix):
                name = ASSETS + "invalid." + suffix
                put(self.mod / name, b"not a valid asset")
                profiles.save(self.marker, {**self.manifest, "files": ["scripts/*.luau", name]})
                self.rejected()
                (self.mod / name).unlink()

    def test_build_package_and_deploy_the_same_inventory(self):
        files = {
            "scripts/More.luau": b"return true",
            "scripts/lib/extra.luau": b"return {}",
            ASSETS + "settings.json": b'{"value": 1}',
            ASSETS + "ui/icon.png": PNG_HEADER,
            ASSETS + "alert.wav": b"RIFF\x10\x00\x00\x00WAVE" + bytes(12),
            ASSETS + "title.ttf": b"\x00\x01\x00\x00" + bytes(16),
        }
        for name, contents in files.items():
            put(self.mod / name, contents)
        deps = {"shared": ["gm_demo"], "vise": ["math_helpers"]}
        put(self.root / "shared/luau/gm_demo.luau", b"return {shared=true}")
        put(self.home / "vendor" / gm.BUNDLE / "scripts/lib/math_helpers.luau", b"return {math=true}")
        licenses = {"licenses/VISE.txt": b"VISE terms", "licenses/Luau.txt": b"Luau terms"}
        for name, data in licenses.items():
            put(self.home / "vendor" / gm.BUNDLE / name, data)
        declarations = ["scripts/*.luau", *(name for name in files if name.count("/") > 1)]
        profiles.save(self.marker, {**self.manifest, "files": declarations, "dependencies": deps})
        with patch.object(gm, "check_luau", return_value=1) as host:
            work = Path(json.loads(self.command("build", "Demo", "--json"))["projects"]["Demo"]["run"])
            host.assert_called_once_with(self.home, self.mod, work)
        stage, record = cli.receipt(self.home, work)
        files.update({ENTRY: (self.mod / ENTRY).read_bytes(), "scripts/lib/gm_demo.luau": b"return {shared=true}",
                      "scripts/lib/math_helpers.luau": b"return {math=true}"})
        self.assertEqual(record["tests"], profiles.inventory(self.mod / "tests"))
        self.assertEqual(record["manifest"]["dependencies"], deps)
        self.assertCountEqual(record["manifest"]["files"], files | licenses)
        self.assertEqual(record["files"], profiles.inventory(stage))
        with zipfile.ZipFile(package.package(self.home, work)) as archive:
            self.assertCountEqual(archive.namelist(), files | licenses)
            self.assertEqual({name: archive.read(name) for name in archive.namelist()}, files | licenses)
        self.verify.assert_called_once()
        sources, hashes = cli.sources(self.home, [work])
        self.assertEqual(hashes, {name: record["files"][name] for name in files})
        self.assertEqual(sources.owners, {"Demo": hashes})
        profile = self.home / "profiles/authoring"
        put(profile / "profile.json", b"{}")
        put(profile / "runner/vodka.exe", b"fixture")
        deploy.deploy(profile, sources, apply=True, hashes=hashes)
        self.assertEqual(deploy.deployed_projects(profile), sources.owners)
        for name, contents in files.items():
            self.assertEqual((profile / "runner" / name).read_bytes(), contents)

    def test_explicit_path_cannot_override_project_ignore_rules(self):
        name = "scripts/lib/private.luau"
        put(self.mod / name, b"return {}")
        put(self.mod / ".gitignore", b"scripts/lib/private.luau\n")
        profiles.save(self.marker, {**self.manifest, "files": ["scripts/*.luau", name]})
        env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        with patch.dict(os.environ, env, clear=True):
            subprocess.run(["git", "init", "--quiet"], cwd=self.root, check=True, capture_output=True)
            self.rejected()

    def test_old_receipt_cannot_bypass_runtime_rules(self):
        work = self.home / "runs/old"
        stage = work / "stage"
        put(stage / ENTRY, b"return true")

        def record():
            profiles.save(work / "tested.json", {"schema": "gtamods.test.v1", "mod": "Demo",
                                                 "passed": 1, "files": profiles.inventory(stage)})

        record()
        sources, hashes = cli.sources(self.home, [work])
        self.assertEqual(sources.owners, {"Demo": hashes})
        with zipfile.ZipFile(package.package(self.home, work)) as archive:
            self.assertEqual(archive.namelist(), [ENTRY])
        self.verify.reset_mock()
        for name in ("scripts/lib/NightshiftLab.local.luau", "scripts/lib/ns_seed.luau", "scripts/tests/one.luau",
                     "scripts/GtaModsDevTools.luau", "scripts/NIGHTshiftLab.luau", ASSETS + "settings.json"):
            with self.subTest(name=name):
                put(stage / name, b"{}")
                record()
                with self.assertRaises(ValueError):
                    package.package(self.home, work)
                with self.assertRaises(ValueError):
                    cli.sources(self.home, [work])
                (stage / name).unlink()
        self.verify.assert_not_called()

    def test_receipt_must_list_exact_files_and_include_declared_dependencies(self):
        with patch.object(gm, "check_luau", return_value=1):
            work = gm.test_mod(self.home, self.mod)
        record = profiles.load(work / "tested.json")
        for update in ({"files": ["scripts/*.luau"]}, {"files": [ENTRY, ASSETS + "missing.json"]},
                       {"dependencies": {"shared": ["gm_missing"], "vise": []}}, {"name": "Other"}):
            with self.subTest(update=update):
                manifest = {**record["manifest"], **update}
                profiles.save(work / "tested.json", {**record, "manifest": manifest})
                with self.assertRaises(ValueError):
                    package.package(self.home, work)
                with self.assertRaises(ValueError):
                    cli.sources(self.home, [work])
        self.verify.assert_not_called()

    def test_runtime_imports_must_resolve_without_test_support(self):
        from local_manifest import _imports
        for code in ('require("gm_demo")', 'pcall(require, "gm_demo")', 'require "gm_demo"'):
            _imports(code, code, {"gm_demo"}, "Demo")
        for code in ('local r = require\nr("vise_test")', 'require("vise_test")',
                     'require(name)', 'require("math_helpers")', 'pcall(require, "vise_test")'):
            with self.subTest(code=code), self.assertRaises(ValueError):
                _imports(code, code, {"gm_demo"}, "Demo")
        _imports('-- require("missing")', " " * 21, set(), "Demo")

    def test_changes_during_validation_or_execution_leave_no_passing_receipt(self):
        bundle = self.home / "vendor" / gm.BUNDLE / "scripts/lib"
        put(bundle / "vise_test.luau", b"return {}")
        put(bundle / "math_helpers.luau", b"return {}")

        def run(command, log):
            work = log.parent
            log.write_text("OK")
            if log.name == "validate.log":
                self.assertEqual(list((work / "stage/scripts/lib").iterdir()), [])
            elif log.name == "test.log":
                support = Path(command[command.index("--lib") + 1])
                self.assertEqual(set(profiles.inventory(support)), {"vise_test.luau"})
                tests = Path(command[command.index("--tests") + 1])
                profiles.save(Path(command[command.index("--json") + 1]), {
                    "schema": "vise.mod_test_report.v1", "passed": 1, "failed": 0,
                    "files": [{"file": str(tests / "Demo.test.luau"), "passed": 1}],
                })
            else:
                self.fail(f"Unexpected command: {command}")
            if log.name == change_at:
                path = self.mod / "tests/Demo.test.luau" if edit_tests else work / "stage" / ENTRY
                path.write_bytes(b"edited after validation")

        for change_at, edit_tests in (("validate.log", False), ("test.log", False), ("test.log", True)):
            with self.subTest(log=change_at, tests=edit_tests), patch.object(gm, "run", side_effect=run):
                reason = "Test files changed" if edit_tests else "Staged files changed"
                with self.assertRaisesRegex(ValueError, reason):
                    gm.test_mod(self.home, self.mod)
                self.assertFalse(list(self.home.glob("runs/*/tested.json")))


if __name__ == "__main__":
    unittest.main()
