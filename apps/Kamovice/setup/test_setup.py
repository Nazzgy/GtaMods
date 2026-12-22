"""Exercise the Windows installer on disposable installations without opening Studio."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile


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


def compile_setup(folder, data, digest):
    folder.mkdir()
    (folder / "payload.zip").write_bytes(data)
    (folder / "hash.txt").write_bytes(digest.encode("ascii"))
    compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    subprocess.run([compiler, "/nologo", "/target:winexe", "/platform:x64", "/optimize+", "/codepage:65001",
                    "/r:System.Windows.Forms.dll", "/r:System.IO.Compression.dll",
                    "/resource:payload.zip,Payload", "/resource:hash.txt,PayloadHash",
                    "/out:Setup.exe", Path(__file__).resolve().with_name("Setup.cs")],
                   cwd=folder, check=True, timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
    return folder / "Setup.exe"


@unittest.skipUnless(os.name == "nt", "Requires the Windows .NET Framework installer toolchain")
class SetupTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.root = Path(work.name).resolve()
        archive = cls.root / "fixture.zip"
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as payload:
            for name, data in PAYLOAD.items():
                payload.writestr(name, data)
        data = archive.read_bytes()
        cls.setup = compile_setup(cls.root / "current", data, hashlib.sha256(data).hexdigest())
        cls.bad_hash = compile_setup(cls.root / "bad-hash", data, "0" * 64)
        broken = data[:32]
        cls.bad_zip = compile_setup(cls.root / "bad-zip", broken, hashlib.sha256(broken).hexdigest())

    def setUp(self):
        work = tempfile.TemporaryDirectory(dir=self.root)
        self.addCleanup(work.cleanup)
        self.parent = Path(work.name) / "Moje nástroje"
        self.parent.mkdir()
        self.install = self.parent / "Kamovice"

    def invoke(self, mode, target, *, binary=None, success=True):
        result = subprocess.run([binary or self.setup, mode, target], cwd=self.parent, timeout=20,
                                capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
        self.assertEqual(result.returncode, 0 if success else 1, (mode, target, result.stderr))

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

    def test_failed_activation_restores_the_original_directory(self):
        # Simulate the prepared directory becoming unavailable after the old tree is moved.
        write_files(self.install, PAYLOAD | PERSONAL)
        before = snapshot(self.install)
        probe = self.parent / "Swap.cs"
        probe.write_text("""
using System.IO;
class Swap {
    static int Main(string[] args) {
        try { Setup.Activate(args[0], args[1], args[2]); }
        catch (DirectoryNotFoundException) { return 0; }
        return 1;
    }
}
""", encoding="utf-8")
        compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
        subprocess.run([compiler, "/nologo", "/main:Swap", "/codepage:65001", "/out:Swap.exe",
                        "/r:System.Windows.Forms.dll", "/r:System.IO.Compression.dll",
                        probe, Path(__file__).resolve().with_name("Setup.cs")], cwd=self.parent,
                       check=True, timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
        subprocess.run([self.parent / "Swap.exe", self.parent / "missing", self.install,
                        self.parent / "backup"], cwd=self.parent, check=True, timeout=20,
                       creationflags=subprocess.CREATE_NO_WINDOW)
        self.assertFalse((self.parent / "backup").exists())
        self.assertEqual(snapshot(self.install), before)

    def test_corrupt_payload_never_replaces_the_installation(self):
        write_files(self.install, PAYLOAD | PERSONAL)
        before = snapshot(self.parent)
        for binary in (self.bad_hash, self.bad_zip):
            with self.subTest(binary=binary):
                self.invoke("--update", self.parent, binary=binary, success=False)
                self.assertEqual(snapshot(self.parent), before)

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
