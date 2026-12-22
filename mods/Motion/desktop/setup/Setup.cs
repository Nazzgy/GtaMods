using System;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Windows.Forms;
using System.Diagnostics;

static class Setup {
    [STAThread]
    static int Main(string[] args) {
        bool verify = args.Length == 2 && args[0] == "--extract";
        try {
            string parent;
            if (verify) {
                parent = Path.GetFullPath(args[1]);
            } else {
                Application.EnableVisualStyles();
                using (var dialog = new FolderBrowserDialog()) {
                    dialog.Description = "Vyber místo pro novou složku Kamovice.";
                    dialog.SelectedPath = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    if (dialog.ShowDialog() != DialogResult.OK) return 0;
                    parent = dialog.SelectedPath;
                }
            }
            string destination = Path.Combine(parent, "Kamovice");
            if (Directory.Exists(destination) || File.Exists(destination))
                throw new IOException("Kamovice už v této složce existuje. Vyber jiné umístění.");
            string stage = Path.Combine(parent, "Kamovice-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(stage);
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Payload"))
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read)) {
                foreach (var item in archive.Entries) {
                    var path = Path.GetFullPath(Path.Combine(stage, item.FullName));
                    if (!path.StartsWith(stage + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("Neplatná cesta v instalačních datech.");
                    Directory.CreateDirectory(Path.GetDirectoryName(path));
                    using (var input = item.Open())
                    using (var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write)) {
                        input.CopyTo(output);
                        if (output.Length != item.Length) throw new InvalidDataException(item.FullName);
                    }
                }
            }
            Directory.Move(stage, destination);
            if (!verify && MessageBox.Show("Kamovice jsou nainstalované ve složce " + destination + ". Spustit?",
                    "Kamovice", MessageBoxButtons.YesNo) == DialogResult.Yes) {
                var studio = Path.Combine(destination, "Studio");
                Process.Start(new ProcessStartInfo(Path.Combine(studio, "Kamovice.exe")) { WorkingDirectory = studio });
            }
            return 0;
        } catch (Exception e) {
            if (!verify) MessageBox.Show(e.Message, "Kamovice");
            return 1;
        }
    }
}
