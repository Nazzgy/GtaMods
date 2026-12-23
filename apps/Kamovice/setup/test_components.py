"""Verify desktop boundaries with the production compiler and disposable inputs."""
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest


APP = Path(__file__).resolve().parents[1]
DESKTOP = APP / "desktop"
LIBRARY = sorted((DESKTOP / "Library").glob("*.cs"))


@unittest.skipUnless(os.name == "nt", "Requires the Windows .NET Framework compiler")
class ComponentTests(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name).resolve()
        self.compiler = runpy.run_path(str(APP / "build.py"))["desktop_compiler"]()

    def test_features_compile_without_studio_or_sibling_controllers(self):
        common = [DESKTOP / name for name in ("PageHost.cs", "StudioPaths.cs", "ViewResources.cs", "Checks.cs")]
        preview = [DESKTOP / "Asset.cs", DESKTOP / "RigGeometry.cs", *LIBRARY]
        for feature in ("Animation", "Wardrobe", "World", "Garage", "LiveMonitor", "SettingsPage"):
            with self.subTest(feature=feature):
                folder = DESKTOP / feature
                sources = [*preview, *sorted(folder.rglob("*.cs"))] if folder.is_dir() else [folder.with_suffix(".cs")]
                if feature in ('Wardrobe', 'World'):
                    sources.append(DESKTOP / 'BagSkin.cs')
                if feature == "LiveMonitor":
                    sources.append(DESKTOP / "LiveEditor.cs")
                # Only animation assigns Asset.Partner and Lead. Partial builds omit those writes.
                warnings = ["/nowarn:0649"] if feature in ("World", "Wardrobe", "Garage") else []
                subprocess.run([*self.compiler, *warnings, "/target:library", f"/out:{feature}.dll", *common, *sources],
                               cwd=self.root, timeout=60, check=True)

    def test_library_retry_publishes_both_lists_once_without_wpf(self):
        data = self.root / "Library"
        data.mkdir()
        (data / "models.tsv").write_text("model\tgroup\tsofa\tpath\tgroup\n", encoding="utf-8")
        (data / "cliplist.tsv").write_text("1:2:3\tgroup\tsit\t1.0\t31\t7\tgroup\n", encoding="utf-8")
        probe = self.root / "Session.cs"
        probe.write_text("""
using System;
using System.IO;
using System.Collections.Generic;

class Session {
    static int Main() {
        int published = 0;
        var session = new LibrarySession(Environment.CurrentDirectory, () => "");
        using (session) {
            session.Loaded += () => published++;
            using (File.Open("Library/models.tsv", FileMode.Open, FileAccess.Read, FileShare.None)) {
                try { session.EnsureLoaded().GetAwaiter().GetResult(); return 1; }
                catch (IOException) {}
            }
            if (published != 0 || session.Clips.Count != 0 || session.Models.Count != 0) return 2;
            var retry = session.EnsureLoaded();
            retry.GetAwaiter().GetResult();
            if (session.Clips.Count != 1 || session.Models.Count != 1) return 3;
            if (session.EnsureLoaded() != retry || published != 1) return 4;
            if (!((IList<Item>)session.Models).IsReadOnly || !((IList<Item>)session.Clips).IsReadOnly) return 5;
        }
        return session.Token.IsCancellationRequested ? 0 : 6;
    }
}
""", encoding="utf-8")
        # Deliberately omit the desktop references and all window classes.
        subprocess.run([self.compiler[0], "/nologo", "/codepage:65001", "/out:Session.exe", probe, *LIBRARY],
                       cwd=self.root, timeout=60, check=True)
        subprocess.run([self.root / "Session.exe"], cwd=self.root, timeout=15, check=True,
                       creationflags=subprocess.CREATE_NO_WINDOW)


if __name__ == "__main__":
    unittest.main()
