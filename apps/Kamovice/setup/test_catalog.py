"""Compile the desktop and exercise its headless catalog path with synthetic reader output."""
from hashlib import sha256
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import unittest


APP = Path(__file__).resolve().parents[1]
MODELS = ("1449:2", "1940:1", "483:18", "1602:4", "21:14", "955:204")
CLIPS = ("9:54:0", "9:75:2", "46:35:0", "159:156:16", "154:84:0", "9:4:0")


@unittest.skipUnless(os.name == "nt", "Requires the Windows .NET Framework compiler")
class CatalogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory()
        cls.addClassCleanup(work.cleanup)
        cls.root = Path(work.name).resolve()
        cls.exe = runpy.run_path(str(APP / "build.py"))["compile_desktop"](cls.root)

    def setUp(self):
        work = tempfile.TemporaryDirectory(dir=self.root)
        self.addCleanup(work.cleanup)
        self.stage = Path(work.name)
        self.program = self.stage / "Kamovice.exe"
        shutil.copyfile(self.exe, self.program)
        self.lib = self.stage / "Library"
        self.raw = self.stage / "Původní indexy"
        self.raw.mkdir()
        for archive in ("levels", "packs", "data", "anim"):
            (self.raw / f"{archive}.rpf.tsv").touch()

    def invoke(self, success):
        result = subprocess.run([self.program, "--catalog", "--indexes", self.raw], cwd=self.root,
                                timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
        error = self.stage / "test.txt"
        self.assertEqual(result.returncode, 0 if success else 1,
                         error.read_text(encoding="utf-8-sig") if error.exists() else "")
        self.assertFalse((self.lib / "prepare.lock").exists())
        self.assertFalse(any(path.is_dir() for path in self.lib.iterdir()))

    def test_incomplete_index_keeps_existing_catalog_and_cleans_up(self):
        self.lib.mkdir()
        (self.lib / "cliplist.tsv").write_bytes(b"keep")
        self.invoke(False)
        self.assertEqual((self.lib / "cliplist.tsv").read_bytes(), b"keep")
        self.assertFalse((self.lib / "models.tsv").exists())

    def test_duplicate_model_is_rejected(self):
        row = b"levels.rpf:1:0\tdr\t/path\tduplicate.#dr\t0\n"
        (self.raw / "levels.rpf.tsv").write_bytes(row * 2)
        self.invoke(False)
        self.assertIn("Duplicitní model", (self.stage / "test.txt").read_text(encoding="utf-8-sig"))
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_cancellation_stops_the_reader_and_releases_the_work_folder(self):
        # Act as both a caller and the waiting child. No real reader or archive is needed.
        source = self.stage / "Cancel.cs"
        source.write_text("""
using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

class Cancel {
    static int Main(string[] args) {
        if (args.Length != 0) {
            File.WriteAllText(Path.Combine(args[0], "started"), "reader");
            Thread.Sleep(15000);
            return 1;
        }
        string root = Environment.CurrentDirectory;
        using (var stop = new CancellationTokenSource()) {
            var work = Task.Run(() => Catalog.Prepare(root, root, stop.Token));
            bool started = SpinWait.SpinUntil(() => File.Exists("started"), 5000);
            stop.Cancel();
            try { work.GetAwaiter().GetResult(); }
            catch (OperationCanceledException) { return started ? 0 : 2; }
            return 1;
        }
    }
}
""", encoding="utf-8")
        (self.stage / "Engine").mkdir()
        compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
        library = APP / "desktop/Library"
        subprocess.run([compiler, "/nologo", "/codepage:65001", "/out:Cancel.exe", source,
                        library / "Catalog.cs", library / "Item.cs"], cwd=self.stage, check=True, timeout=60)
        program = self.stage / "Cancel.exe"
        shutil.copyfile(program, self.stage / "Engine/index.exe")
        subprocess.run([program], cwd=self.stage, timeout=10, check=True, creationflags=subprocess.CREATE_NO_WINDOW)
        self.assertEqual(list(self.lib.iterdir()), [])

    def test_build_uses_raw_indexes_without_modifying_them(self):
        # Match the supported archive counts without depending on any local game files.
        with (self.raw / "levels.rpf.tsv").open("w", encoding="utf-8") as models:
            for key in reversed(MODELS):
                models.write(f"levels.rpf:{key}\tdr\t/furniture/\tentries/sofa.#dr\t0\n")
            for n in range(265791 - 2 - len(MODELS)):
                models.write(f"levels.rpf:0:{n}\tdd\t/metaped\tped.#dd\t0\n")
        with (self.raw / "cliplist.tsv").open("w", encoding="utf-8") as clips:
            for key in reversed(CLIPS):
                clips.write(f"{key}\t@sofa\tbase\t4.000\t121\t174\n")
            for n in range(294838 - 2 - len(CLIPS)):
                clips.write(f"0:0:{n}\tvehicles@car@\tbase\t1.000\t31\t10\n")
        before = {p.name: sha256(p.read_bytes()).digest() for p in self.raw.iterdir()}
        self.invoke(True)
        self.assertEqual(before, {p.name: sha256(p.read_bytes()).digest() for p in self.raw.iterdir()})
        with (self.lib / "models.tsv").open(encoding="utf-8", newline="") as models:
            first = [next(models) for _ in range(8)]
            self.assertEqual([s.split("\t")[0] for s in first],
                             ["mandy", "vicki", *("levels.rpf:" + k for k in MODELS)])
            self.assertIn("\tDinghy • boat\t", first[-1])
            self.assertTrue(first[2].endswith("\tSpánek a leh\r\n"))
            self.assertEqual(8 + sum(1 for _ in models), 265791)
        with (self.lib / "cliplist.tsv").open(encoding="utf-8", newline="") as clips:
            first = [next(clips) for _ in CLIPS]
            self.assertEqual(tuple(s.split("\t")[0] for s in first), CLIPS)
            self.assertIn("Gauč • sledování televize • base", first[0])
            self.assertTrue(first[3].endswith("\tSpánek a leh\n"))
            self.assertEqual([line.split("\t")[0] for line in clips if line.startswith("vise:")],
                             ["vise:hc_sit", "vise:hc_rise"])


if __name__ == "__main__":
    unittest.main()
