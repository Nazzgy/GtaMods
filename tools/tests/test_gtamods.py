"""Standard-library tests. No game, SDK, network, desktop or real logs required."""
import hashlib
from pathlib import Path
import shutil
import tempfile
import unittest
from unittest.mock import patch
import sys
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import gtamods as gm


BOOT = f"[INFO] vise_core bootstrap started; version={gm.VISE_VERSION}; root=PRIVATE_PATH\n"
HEALTHY = BOOT + """[INFO] matched target image: build='1.0.2.1'
[INFO] loaded plugin 'vise-luau.asi'
[INFO] Nightshift Pocket 0.4.1 ready
[INFO] Nightshift 0.4 | script loaded
[INFO] Nightshift 0.4 | player and save ready
"""


class ToolTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        # Match the CLI's canonical home when Windows supplies an 8.3 TEMP alias.
        self.root = Path(tmp.name).resolve()

    def test_lab_debug_uses_only_the_two_runtime_dependencies(self):
        import local_manifest as manifest
        kit = self.root / "vendor" / gm.BUNDLE
        mod = gm.resolve_mod("LabDebug")
        for name in manifest.LICENSES | {"scripts/lib/vise_helpers.luau"}:
            path = kit / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"fixture")
        data = manifest.resolve(mod, "luau")
        dest = self.root / "stage"
        manifest.stage(self.root, mod, dest, data)
        self.assertEqual(set(data["files"]) - manifest.LICENSES, {
            "scripts/NightshiftDebug.luau", "scripts/lib/lab_debug.luau",
            "scripts/lib/ns_garage.luau", "scripts/lib/vise_helpers.luau"})
        self.assertEqual((dest / "scripts/lib/vise_helpers.luau").read_bytes(), b"fixture")
        self.assertEqual((dest / "scripts/lib/ns_garage.luau").read_bytes(),
                         (gm.LAB / "scripts/lib/ns_garage.luau").read_bytes())
        self.assertFalse({"scripts/NightshiftDebug.luau", "scripts/lib/lab_debug.luau"}
                         & set(manifest.nightshift()["files"]))

    def evaluate(self, text):
        log = self.root / "vise.log"
        log.write_text(text, encoding="utf-8")
        result = gm.inspect_log(log)
        self.assertNotIn("PRIVATE_PATH", str(result))
        return result

    def test_latest_start_only(self):
        self.assertTrue(self.evaluate("[ERROR] unrelated\n" + HEALTHY)["passed"])
        self.assertFalse(self.evaluate(HEALTHY + BOOT)["passed"])
        legacy = HEALTHY.replace(gm.VISE_VERSION, "0.9.0")
        self.assertFalse(self.evaluate(HEALTHY + legacy)["passed"])
        note = f"[INFO] Example bootstrap started; version={gm.VISE_VERSION};\n"
        self.assertFalse(self.evaluate(legacy + note)["vise"])
        self.assertTrue(self.evaluate(legacy + HEALTHY)["passed"])

    def test_entry_is_not_gameplay(self):
        self.assertFalse(self.evaluate(HEALTHY.replace("player and save ready", "waiting for player"))["passed"])

    def test_reload_and_save_changes_reset_readiness(self):
        for event in ("script loaded", "waiting for player", "save unavailable: loading"):
            log = HEALTHY + "[INFO] Nightshift 0.4 | " + event + "\n"
            self.assertFalse(self.evaluate(log)["passed"])
            self.assertTrue(self.evaluate(log + "[INFO] Nightshift 0.4 | player and save ready")["passed"])

    def test_wrong_version_and_missing_plugin(self):
        for old in (gm.VISE_VERSION, "1.0.2.1", "Pocket 0.4.1", "vise-luau.asi"):
            with self.subTest(old=old):
                self.assertFalse(self.evaluate(HEALTHY.replace(old, "unknown"))["passed"])

    def test_runtime_errors(self):
        for issue in ("[ERROR] plugin failure", "Nightshift 0.4 | tick error: failed"):
            self.assertFalse(self.evaluate(HEALTHY + issue)["passed"])

    def test_plugin_unload(self):
        for name in ("NightshiftPocket.asi", "vise-luau.asi"):
            text = HEALTHY + f"[INFO] unloaded plugin '{name}'\n"
            self.assertFalse(self.evaluate(text)["passed"])
            self.assertFalse(self.evaluate(text + f"[INFO] loaded plugin '{name}'\n")["passed"])

    def test_reject_checkout_as_dependency_root(self):
        with self.assertRaises(ValueError):
            gm.external(gm.ROOT / "subdir" / ".." / "downloads")

    def test_only_declared_shared_modules_and_no_overwrites(self):
        import local_manifest
        stage = self.root / "stage"
        manifest = self.root / "shared.txt"
        manifest.write_text("../private")
        with self.assertRaises(ValueError):
            local_manifest.shared_names(self.root)
        manifest.write_text("gm_snapshot\n")
        data = local_manifest.template("Demo", "luau")
        data["dependencies"]["shared"] = local_manifest.shared_names(self.root)
        data["files"] = sorted(local_manifest.dependency_files(data["dependencies"]))
        local_manifest.stage(self.root, self.root, stage, data)
        self.assertTrue((stage / "scripts/lib/gm_snapshot.luau").is_file())
        with self.assertRaises(FileExistsError):
            local_manifest.stage(self.root, self.root, stage, data)

    def test_reject_legacy_and_parent(self):
        for name in ("..", "legacy/NightshiftLab-0.1", "."):
            with self.assertRaises(ValueError):
                gm.resolve_mod(name)

    def test_setup_verify_and_drift(self):
        zpath = self.root / "kit.zip"
        with zipfile.ZipFile(zpath, "w") as archive:
            archive.writestr("Kit/example.txt", "clean")
        expected = hashlib.sha256(zpath.read_bytes()).hexdigest()
        home = self.root / "cache"
        with patch.object(gm, "PACKAGES", {zpath.name: (expected, "Kit")}):
            gm.dependencies(home, self.root)
            gm.dependencies(home)
            item = home / "vendor/Kit/example.txt"
            item.write_text("changed", encoding="ascii")
            with self.assertRaises(ValueError):
                gm.dependencies(home, self.root)
            self.assertEqual(item.read_text(), "changed")
            (home / "downloads/kit.zip").write_bytes(b"bad")
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                gm.dependencies(home)

    def test_sdk_upgrade_keeps_previous_extraction_and_rechecks_versioned_files(self):
        home = self.root.resolve() / "home"
        previous = home / "vendor" / gm.SDK_ROOT / "bin/host.exe"
        previous.parent.mkdir(parents=True)
        previous.write_bytes(b"old")
        sdk = self.root / (gm.SDK + ".zip")
        with zipfile.ZipFile(sdk, "w") as archive:
            archive.writestr(gm.SDK_ROOT + "/bin/host.exe", b"new")
        with patch.object(gm, "PACKAGES", {sdk.name: (gm.digest(sdk), gm.SDK)}):
            gm.dependencies(home, self.root)
            self.assertEqual(previous.read_bytes(), b"old")
            current = home / "vendor" / gm.SDK / "bin/host.exe"
            self.assertEqual(current.read_bytes(), b"new")
            current.write_bytes(b"old")
            with self.assertRaisesRegex(ValueError, "Changed VISE file"):
                gm.dependencies(home, self.root)
            self.assertEqual(previous.read_bytes(), b"old")

    def test_standalone_nightshift_and_cli_pin_the_same_release(self):
        import runpy
        fixture = runpy.run_path(str(gm.LAB / "tools/stage.py"))
        self.assertEqual(gm.VISE_VERSION, "0.9.5")
        self.assertEqual(gm.PACKAGES[gm.RUNNER_ZIP], (fixture["DIGEST"], fixture["BUNDLE"]))
        self.assertEqual(gm.BUNDLE, fixture["BUNDLE"])
        self.assertIn(gm.VISE_VERSION, gm.SDK)

    def test_incomplete_stage_is_not_a_reference(self):
        self.assertRaisesRegex(ValueError, "Incomplete stage", gm.stage_files, self.root)

    def test_compare_respects_local_files(self):
        stage, runner = self.root / "stage", self.root / "runner"
        for name in gm.required_files():
            path = stage / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"mock")
        shutil.copytree(stage, runner)
        for folder in (stage, runner):
            (folder / "scripts/lib/ns_seed.luau").write_text(folder.name)
            (folder / "vise.ini").write_text(folder.name)
        (runner / "vodka.exe").touch()
        self.assertEqual(gm.compare_stage(stage, runner)["issues"], {})
        (runner / "scripts/NightshiftLab.luau").unlink()
        (runner / "plugins/NightshiftPocket.asi").write_bytes(b"old")
        (runner / "plugins/.disabled").mkdir()
        (runner / "plugins/vise-luau.asi").rename(runner / "plugins/.disabled/vise-luau.asi")
        self.assertEqual(gm.compare_stage(stage, runner)["issues"], {
            "scripts/NightshiftLab.luau": "missing", "plugins/NightshiftPocket.asi": "different",
            "plugins/vise-luau.asi": "disabled"})
        self.assertEqual((runner / "scripts/lib/ns_seed.luau").read_text(), "runner")


if __name__ == "__main__":
    unittest.main()
