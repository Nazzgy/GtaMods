"""Exercise the Windows installer on disposable installations without opening Studio."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build


PAYLOAD = {
    "Studio/Kamovice.exe": b"current program",
    "Studio/Kamovice.ico": b"icon",
    "Studio/motion_atlas.dll": b"current editor",
    "Studio/Engine/motionreader.exe": b"reader",
    "Studio/VISE/scripts/MotionStudioPose.luau": b"-- pose",
    "Studio/Library/models.tsv": b"catalog",
    "Studio/Local/Atlas/Leonida/0-0-0.jpg": b"map",
    "Licenses/VISE.txt": b"license",
}
PERSONAL = {
    "Projects/Interiéry/byt.motionroom": b"project",
    "Studio/Local/paths.json": b'{"game":"custom"}',
    "Studio/Local/favorites.txt": b"cs_mandy",
    "Studio/Local/Atlas/prefs.json": b'{"zoom":1}',
    "Studio/Library/custom.tsv": b"user catalog",
    "notes.txt": b"keep me",
}


def snapshot(root):
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


def write_files(root, files):
    for name, data in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


def compile_setup(folder, *, damaged=False):
    payload = folder / "payload"
    write_files(payload, PAYLOAD)
    hashes = {name: hashlib.sha256(data).digest() for name, data in PAYLOAD.items()}
    if damaged:
        (payload / "Studio/Kamovice.exe").write_bytes(b"bad program")
    return build.compile_setup(folder, hashes)


@unittest.skipUnless(os.name == "nt", "Requires Windows with Inno Setup 7")
class SetupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.root = Path(work.name).resolve()
        cls.setup = compile_setup(cls.root / "current")
        cls.bad_hash = compile_setup(cls.root / "bad-hash", damaged=True)

    def setUp(self):
        work = tempfile.TemporaryDirectory(dir=self.root)
        self.addCleanup(work.cleanup)
        self.parent = Path(work.name) / "Moje nástroje"
        self.parent.mkdir()
        self.install = self.parent / "Kamovice"

    def invoke(self, mode, target, *, binary=None, success=True):
        args = [mode, target] if mode else [f"/DIR={target}"]
        log = self.parent.parent / "setup.log"
        result = subprocess.run([binary or self.setup, *build.SILENT, f"/LOG={log}", *args], cwd=self.parent,
                                timeout=45, capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
        if (result.returncode == 0) != success:
            notes = log.read_text(encoding="utf-8-sig", errors="replace")[-1100:] if log.exists() else ""
            self.fail(f"{mode} {target} returned {result.returncode}\n{notes}")

    def test_exact_empty_and_new_folders(self):
        for name in ("Kamovice", "Moje instalace", "New/Studio tools"):
            with self.subTest(name=name):
                folder = self.parent / name
                if name != "New/Studio tools":
                    folder.mkdir()
                self.invoke(None, folder)
                self.assertEqual(snapshot(folder), PAYLOAD)

    def test_managed_install_shortcuts_repair_and_uninstall(self):
        # Exercise the native installer and uninstaller. Redirect shell links to
        # the fixture and disable Windows registration on the test machine.
        tools = self.parent.parent / "tools"
        tools.mkdir()
        script = (build.HERE / "Kamovice.iss").read_text(encoding="utf-8")
        for key, value in (("AppId=Kamovice.Desktop.x64", "AppId=Kamovice.DisposableTest"),
                           ("CreateUninstallRegKey=not Portable", "CreateUninstallRegKey=no"),
                           ("UsePreviousAppDir=yes", "UsePreviousAppDir=no"),
                           ("{userprograms}", r"{app}\TestMenu"), ("{userdesktop}", r"{app}\TestDesktop")):
            self.assertIn(key, script)
            script = script.replace(key, value)
        (tools / "Kamovice.iss").write_text(script, encoding="utf-8")
        shutil.copyfile(build.HERE / "Setup.cs", tools / "Setup.cs")
        with mock.patch.object(build, "HERE", tools):
            wizard = compile_setup(self.parent.parent / "native")
        silent = ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/SP-"]
        command = [wizard, *silent, "/TASKS=desktopicon", f"/DIR={self.install}"]
        self.install.mkdir()
        subprocess.run(command, cwd=self.parent, check=True, timeout=45, creationflags=subprocess.CREATE_NO_WINDOW)
        self.assertTrue((self.install / "Kamovice.install").is_file())
        for name in ("TestMenu", "TestDesktop"):
            self.assertTrue((self.install / name / "Kamovice.lnk").is_file())
        write_files(self.install, PERSONAL | {"Studio/Kamovice.exe": b"damaged"})
        subprocess.run(command, cwd=self.parent, check=True, timeout=45, creationflags=subprocess.CREATE_NO_WINDOW)
        self.assertEqual((self.install / "Studio/Kamovice.exe").read_bytes(), PAYLOAD["Studio/Kamovice.exe"])
        uninstaller, = self.install.glob("unins*.exe")
        subprocess.run([uninstaller, *silent], cwd=self.parent, check=True, timeout=45,
                       creationflags=subprocess.CREATE_NO_WINDOW)
        # Inno's temporary child removes the original uninstaller after it exits.
        deadline = time.monotonic() + 10
        while uninstaller.exists() and time.monotonic() < deadline:
            time.sleep(0.1)
        remaining = snapshot(self.install)
        self.assertEqual(remaining.keys(), PERSONAL.keys())
        self.assertEqual(remaining, PERSONAL)

    def test_wizard_upgrades_the_installation_in_place(self):
        write_files(self.install, PAYLOAD | PERSONAL | {"Studio/Kamovice.exe": b"old"})
        before = snapshot(self.install)
        self.invoke(None, self.install / "Studio")
        self.assertEqual(snapshot(self.install), PAYLOAD | PERSONAL)
        self.assertEqual(snapshot(next(self.parent.glob("Kamovice-backup-*"))), before)

    def test_installer_in_empty_target_is_allowed(self):
        self.install.mkdir()
        setup = self.install / "Kamovice-Setup-x64.exe"
        shutil.copyfile(self.setup, setup)
        self.invoke(None, self.install, binary=setup)
        self.assertEqual(snapshot(self.install), PAYLOAD | {setup.name: self.setup.read_bytes()})

    def test_unknown_nonempty_folder_is_untouched(self):
        write_files(self.install, {"other.txt": b"not ours"})
        self.invoke(None, self.install, success=False)
        self.assertEqual(snapshot(self.install), {"other.txt": b"not ours"})

    def test_marker_allows_repair_of_missing_application_files(self):
        old = PERSONAL | {"Kamovice.install": b"Kamovice-x64-v1\n"}
        write_files(self.install, old)
        self.invoke(None, self.install)
        self.assertEqual(snapshot(self.install), old | PAYLOAD)

    def test_extract_only_creates_a_fresh_installation(self):
        self.invoke("--update", self.parent, success=False)
        self.assertFalse(self.install.exists())
        self.invoke("--extract", self.parent)
        self.assertEqual(snapshot(self.install), PAYLOAD)
        write_files(self.install, {"Studio/Kamovice.exe": b"modified"})
        before = snapshot(self.parent)
        self.invoke("--extract", self.parent, success=False)
        self.assertEqual(snapshot(self.parent), before)

    def test_update_preserves_personal_files_and_each_previous_installation(self):
        write_files(self.install, PAYLOAD | PERSONAL)
        backups = {}
        for target in (self.parent, self.install, self.install / "Studio"):
            with self.subTest(target=target):
                write_files(self.install, {"Studio/Kamovice.exe": target.name.encode(), "Studio/motion_atlas.dll": b"old"})
                before = snapshot(self.install)
                self.invoke("--update", target)
                self.assertEqual(snapshot(self.install), PAYLOAD | PERSONAL)
                created = set(self.parent.glob("Kamovice-backup-*")) - backups.keys()
                self.assertEqual(len(created), 1)
                backups[created.pop()] = before
                for backup, expected in backups.items():
                    self.assertEqual(snapshot(backup), expected)

    def test_update_rejects_an_unrelated_folder_even_with_a_similarly_named_program(self):
        write_files(self.install, {"Studio/Kamovice.exe": b"unrelated", "private.txt": b"keep"})
        before = snapshot(self.parent)
        self.invoke("--update", self.install, success=False)
        self.assertEqual(snapshot(self.parent), before)

    def test_repairs_a_renamed_installation_with_a_missing_executable(self):
        destination = self.parent / "Moje Kamovice"
        files = PAYLOAD | PERSONAL
        del files["Studio/Kamovice.exe"]
        write_files(destination, files)
        self.invoke("--update", destination / "Studio")
        self.assertEqual(snapshot(destination), PAYLOAD | PERSONAL)
        self.assertFalse((destination / "Kamovice").exists())
        self.assertEqual(snapshot(next(self.parent.glob("Kamovice-backup-*"))), files)

    def test_running_copy_blocks_only_its_own_update(self):
        write_files(self.install, PAYLOAD | PERSONAL)
        program = self.install / "Studio/Kamovice.exe"
        stub = self.parent / "Wait.cs"
        stub.write_text("class Wait { static void Main() { System.Console.ReadLine(); } }", encoding="ascii")
        compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
        subprocess.run([compiler, "/nologo", "/platform:x64", "/out:" + str(program), stub],
                       check=True, timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
        before = snapshot(self.install)
        with subprocess.Popen([program], stdin=subprocess.PIPE, cwd=self.parent,
                              creationflags=subprocess.CREATE_NO_WINDOW) as child:
            try:
                self.invoke("--update", self.install, success=False)
                self.assertIsNone(child.poll())
                self.assertEqual(snapshot(self.install), before)
                second = self.parent / "other" / "Kamovice"
                write_files(second, PAYLOAD)
                self.invoke("--update", second)
            finally:
                child.communicate(input=b"\n", timeout=10)
        self.invoke("--update", self.install)
        self.assertEqual(snapshot(self.install), PAYLOAD | PERSONAL)

    def test_bad_update_is_rejected_before_backup(self):
        old = PAYLOAD | PERSONAL | {"Studio/Kamovice.exe": b"old program", "Studio/Library/models.tsv": b"old catalog"}
        write_files(self.install, old)
        self.invoke("--update", self.parent, binary=self.bad_hash, success=False)
        self.assertEqual(snapshot(self.install), old)
        self.assertFalse(list(self.parent.glob("Kamovice-backup-*")))

    def test_restore_overlays_the_known_backup_after_a_failed_upgrade(self):
        old = PAYLOAD | PERSONAL | {"Studio/Kamovice.exe": b"old program"}
        write_files(self.install, old)
        helper = self.setup.parent / "KamoviceSupport.exe"
        report = self.parent.parent / "result.txt"
        args = ["auto", self.install, self.setup, report]
        subprocess.run([helper, "backup", *args], check=True, timeout=15, creationflags=subprocess.CREATE_NO_WINDOW)
        backup = Path(report.read_text(encoding="utf-8-sig").splitlines()[2])
        write_files(self.install, {"Studio/Kamovice.exe": b"partial replacement", "notes.txt": b"new edit"})
        subprocess.run([helper, "restore", *args, backup], check=True, timeout=15, creationflags=subprocess.CREATE_NO_WINDOW)
        self.assertEqual(snapshot(self.install), old | {"notes.txt": b"new edit"})
        self.assertEqual(snapshot(backup), old)

    def test_corrupt_fresh_install_is_rejected_before_writing(self):
        self.invoke(None, self.install, binary=self.bad_hash, success=False)
        self.assertFalse(snapshot(self.install))

    def test_conflicting_file_or_directory_leaves_original_intact(self):
        for conflict in ("Studio/Library", "Studio/Library/models.tsv/private.txt"):
            with self.subTest(conflict=conflict):
                parent = self.parent / Path(conflict).name
                old = {name: data for name, data in PAYLOAD.items() if not name.startswith("Studio/Library/")}
                write_files(parent / "Kamovice", old | {conflict: b"personal data", "Studio/Kamovice.exe": b"old"})
                before = snapshot(parent)
                self.invoke("--update", parent, success=False)
                self.assertEqual(snapshot(parent), before)


if __name__ == "__main__":
    unittest.main()
