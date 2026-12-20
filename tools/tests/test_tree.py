"""Exercise the offline repository guard with a temporary Git index."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_tree


CHECK = Path(__file__).resolve().parents[1] / "check_tree.py"
SEED = "mods/NightshiftLab/scripts/lib/ns_seed.luau"
LICENSE = "mods/NightshiftLab/native/KEROSENE-LICENSE.txt"
STOCK = (
    "-- Local deployment may replace this seed with the verified v0.1 inventory.\n"
    "-- Never migrate old mod dollars into the story wallet.\n"
    "return {kits=2,stock=0,quality=0,level=0,site=0,workers=0,batches=0}\n"
)


class TreeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
        self.env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        self.git("init", "--quiet")
        self.write(SEED, STOCK)
        self.write(LICENSE, "Synthetic attribution")
        self.write(".gitignore", "*.log\n/private/\n")
        self.git("add", ".")

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.root, env=self.env, capture_output=True, check=True).stdout

    def write(self, name, data="PRIVATE_DATA"):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data.encode())

    def check(self, code):
        result = subprocess.run([sys.executable, "-I", "-B", str(CHECK)], cwd=self.root,
                                env=self.env, capture_output=True, text=True)
        output = result.stdout + result.stderr
        self.assertNotIn(str(self.root), output)
        self.assertNotIn("PRIVATE_DATA", output)
        self.assertEqual(result.returncode, code, output)
        return output

    def test_allowed_sources_ignored_files_and_crlf(self):
        self.write(SEED, STOCK.replace("\n", "\r\n"))
        for name in ("local.log", "private/dump.rpf", "tools/local_profiles.py",
                     "mods/NightshiftLab/tools/stage.py", "docs/profiles.md", "examples/demo.json",
                     "mods/Demo/scripts/demo.luau", "mods/Native/gtamods.json", "examples/Hello/scripts/a.luau"):
            self.write(name)
        self.check(0)

    def test_workspace_alias_preserves_child_checks(self):
        # Exercise unequal textual paths even when 8.3 names are disabled.
        alias = self.root / "mods" / ".."
        with patch.object(Path, "cwd", return_value=alias):
            self.assertEqual(check_tree.read(SEED), STOCK.encode())
            with self.assertRaises(ValueError):
                check_tree.read("../other.txt")

    def test_root_mods_and_generated_graphs_are_rejected(self):
        names = ("Demo/scripts/main.luau", "Plugin/native/CMakeLists.txt",
                 "Hybrid/gtamods.json", "graphify-out/graph.json")
        for name in names:
            self.write(name)
        output = self.check(1)
        for name in names:
            self.assertIn(name, output)

    def test_nonignored_and_force_added_artifacts(self):
        self.write("forced.log")
        self.git("add", "--force", "forced.log")
        names = ("game/Assets.RPF", "My SDK/sdk.Lib", "profile.json", "profiles/a/settings.json",
                 "runner/.data/inventory", "logs/session.txt", "saves/slot", "plugins/Plugin.ASI",
                 "launcher-config.json", "stage/scripts/entry.luau", "test/scripts/lib/ns_seed.luau")
        for name in names:
            self.write(name)
        output = self.check(1)
        for name in (*names, "forced.log"):
            self.assertIn(name, output)

    def test_private_exports_ignored_by_git_and_rejected_even_when_forced(self):
        private = (
            "frame-41.png", "mods/Demo/export/frame-final.png", "mods/Demo/session.json",
            "mods/Demo/export/result.json", "mods/Demo/export/report.json", "mods/Demo/tested.json",
            "mods/Demo/settings.ini", "mods/Demo/bindings.ini", "mods/Demo/title-input.txt",
            "mods/Demo/data/12ab34cd/storage/nested/item", "data/00000000/storage/record",
            "mods/Demo/profiles/authoring/runner/scripts/main.luau", "mods/Demo/profile.json",
            "mods/Demo/private/inventory.json", "mods/Demo/runs/sample/notes.txt",
            "mods/Demo/scripts/lib/NightshiftLab.local.luau", "mods/Demo/scripts/lib/example.local.luau",
            "mods/Demo/scripts/lib/ns_seed.luau",
        )
        public = ("docs/images/menu.png", "mods/Demo/docs/controls.png",
                  "mods/Demo/scripts/assets/MyMod/settings.json", "mods/Demo/data/items.json")
        for name in private + public:
            self.write(name)
        # A missing ignore rule must still fail the check on untracked files.
        output = self.check(1)
        for name in private:
            self.assertIn(name, output)

        self.write(".gitignore", (CHECK.parents[1] / ".gitignore").read_text(encoding="utf-8"))
        ignored = self.git("check-ignore", "--no-index", "--", SEED, *private).decode().splitlines()
        self.assertEqual(set(ignored), set(private))
        self.git("add", ".")
        indexed = set(self.git("ls-files", "-z").decode().split("\0")) - {""}
        self.assertEqual(indexed, {SEED, LICENSE, ".gitignore", *public})
        self.check(0)

        self.git("add", "--force", "--", *private)
        output = self.check(1)
        for name in private:
            self.assertIn(name, output)

    def test_runtime_paths_are_case_insensitive(self):
        for name in ("scripts/lib/NightshiftLab.local.luau", "scripts/lib/ns_seed.luau",
                     "FRAME-42.PNG", "mod/Session.Json", r"Demo\Data\A1B2C3D4\Storage\item"):
            self.assertTrue(check_tree.local_artifact(name), name)
        self.assertFalse(check_tree.local_artifact("scripts/assets/MyMod/settings.json"))
        self.assertFalse(check_tree.local_artifact(SEED))

    def test_seed_in_worktree_and_index(self):
        self.write(SEED, STOCK + "-- PRIVATE_DATA")
        self.assertIn(SEED, self.check(1))
        self.git("add", SEED)
        self.write(SEED, STOCK)
        self.assertIn(SEED, self.check(1))

    def test_license_required_on_disk_and_in_index(self):
        (self.root / LICENSE).unlink()
        self.assertIn(LICENSE, self.check(1))
        self.git("add", "-u")
        self.write(LICENSE, "Synthetic attribution")
        self.assertIn(LICENSE, self.check(1))

    def test_inline_links_are_relative_and_examples_are_ignored(self):
        self.write("a file.py")
        links = ("[file](../a%20file.py#here) [folder](../mods/NightshiftLab/) [site](https://example.org)\n"
                 "`[example](missing)`\n```md\n[example](missing)\n```\n")
        self.write("docs/guide.md", links)
        self.check(0)
        self.write("docs/guide.md", links + "[broken](PRIVATE_DATA.md)")
        output = self.check(1)
        self.assertIn("docs/guide.md", output)
        self.assertIn("line 6", output)

    def test_machine_paths_in_active_text_and_staged_changes(self):
        drive = "Q" + ":"
        unc = "\\" * 2 + "\\".join(("host", "share", "PRIVATE_DATA"))
        paths = {
            "docs/guide.md": "[checkout](" + drive + "/PRIVATE_DATA)",
            "README.md": "[game](" + "file:" + "///PRIVATE_DATA)",
            ".github/workflows/job.yml": "  run: " + drive.lower() + "\\PRIVATE_DATA",
            "tools/script.py": "target = " + repr(unc),
            "tools/launch.ps1": "Set-Location " + drive + "\\PRIVATE_DATA",
            "tools/templates/main.cpp.in": "/* " + unc + " */",
            "mods/Demo/scripts/Demo.luau": 'local root = "/' + 'Users/PRIVATE_DATA"',
            "mods/Demo/gtamods.json": '{"path": "/' + 'home/PRIVATE_DATA"}',
        }
        for name, line in paths.items():
            self.write(name, "\n" + line + "\n")
        self.git("add", "docs/guide.md", "README.md")
        self.write("docs/guide.md", "safe replacement")
        (self.root / "README.md").unlink()
        output = self.check(1)
        for name in paths:
            location = "index" if name.endswith(".md") else "checkout"
            self.assertIn(f"{name!a} | machine-specific path in {location} on line 2", output)

    def test_portable_paths_urls_and_archived_sources_remain_allowed(self):
        self.write("legacy/example.cpp", "Q" + ":/archive")
        route = "/".join(("", "home", "demo"))
        self.write("docs/help.md", "[project](../mods/NightshiftLab/)\n"
                   f"[source](https://example.org{route}) [guide](https://example.org/?next={route})\n")
        self.write("tools/script.py", f'target = "..{route}"  # Relative to the checkout')
        self.git("add", ".")
        self.check(0)


if __name__ == "__main__":
    unittest.main()
