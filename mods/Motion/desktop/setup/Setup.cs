using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class Setup {
    const string Product = "Kamovice";
    const StringComparison IgnoreCase = StringComparison.OrdinalIgnoreCase;

    static string Destination(string selected) {
        var folder = new DirectoryInfo(Path.GetFullPath(selected));
        if (folder.Name.Equals("Studio", IgnoreCase) && folder.Parent != null &&
                (folder.Parent.Name.Equals(Product, IgnoreCase) || IsInstallation(folder.Parent.FullName)))
            folder = folder.Parent;
        if (folder.Parent != null && (folder.Name.Equals(Product, IgnoreCase) || IsInstallation(folder.FullName)))
            return folder.FullName.TrimEnd('\\', '/');
        return Path.Combine(folder.FullName, Product);
    }

    static void CheckFolder(string path) {
        if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Aktualizace nemůže procházet odkaz nebo připojenou složku: " + path);
    }

    static bool IsInstallation(string folder) {
        if (!Directory.Exists(folder)) return false;
        CheckFolder(folder);
        string studio = Path.Combine(folder, "Studio");
        if (!Directory.Exists(studio)) return false;
        CheckFolder(studio);
        // A missing executable can be repaired if the rest of the distribution is present.
        return (File.Exists(Path.Combine(studio, "Kamovice.exe")) ||
                File.Exists(Path.Combine(studio, "Kamovice.ico"))) &&
               (File.Exists(Path.Combine(studio, "motion_atlas.dll")) ||
                File.Exists(Path.Combine(studio, "Engine", "motionreader.exe"))) &&
               (File.Exists(Path.Combine(folder, "Licenses", "VISE.txt")) ||
                File.Exists(Path.Combine(studio, "VISE", "scripts", "MotionStudioPose.luau")));
    }

    static void CheckClosed(string folder) {
        string exe = Path.Combine(folder, "Studio", "Kamovice.exe");
        foreach (Process process in Process.GetProcessesByName(Product)) {
            using (process) {
                try {
                    if (String.Equals(process.MainModule.FileName, exe, IgnoreCase))
                        throw new IOException("Před aktualizací zavři Kamovice a spusť instalátor znovu.");
                } catch (InvalidOperationException) {
                    // This instance closed during enumeration.
                } catch (System.ComponentModel.Win32Exception) {
                    // An inaccessible process may belong to a different installation.
                }
            }
        }
        if (Assembly.GetExecutingAssembly().Location.StartsWith(folder + "\\", IgnoreCase))
            throw new IOException("Spusť instalátor ze složky mimo aktualizované Kamovice.");
    }

    static void Unpack(string stage) {
        var assembly = Assembly.GetExecutingAssembly();
        using (var stream = assembly.GetManifestResourceStream("Payload"))
        using (var expected = new StreamReader(assembly.GetManifestResourceStream("PayloadHash")))
        using (var hash = SHA256.Create()) {
            string actual = BitConverter.ToString(hash.ComputeHash(stream)).Replace("-", "");
            if (!actual.Equals(expected.ReadToEnd().Trim(), IgnoreCase))
                throw new InvalidDataException("Instalační soubor je poškozený. Stáhni ho znovu.");
            stream.Position = 0;
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read)) {
                foreach (var item in archive.Entries) {
                    var path = Path.GetFullPath(Path.Combine(stage, item.FullName));
                    if (!path.StartsWith(stage + "\\", IgnoreCase) || item.FullName.Contains(":"))
                        throw new InvalidDataException("Neplatná cesta v instalačních datech.");
                    Directory.CreateDirectory(Path.GetDirectoryName(path));
                    using (var input = item.Open())
                    using (var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write)) {
                        input.CopyTo(output);
                        if (output.Length != item.Length) throw new InvalidDataException(item.FullName);
                    }
                }
            }
        }
        if (!IsInstallation(stage) || !File.Exists(Path.Combine(stage, "Studio", "Kamovice.exe")))
            throw new InvalidDataException("V instalačním souboru chybí části aplikace.");
    }

    // The payload owns its files (including Leonida tiles). Everything else is local.
    static void Preserve(string source, string stage) {
        foreach (string entry in Directory.EnumerateFileSystemEntries(source)) {
            string target = Path.Combine(stage, Path.GetFileName(entry));
            CheckFolder(entry);
            if (Directory.Exists(entry)) {
                Directory.CreateDirectory(target);
                Preserve(entry, target);
            } else if (!File.Exists(target)) {
                File.Copy(entry, target);
            }
        }
    }

    // Both moves stay on the same volume. Never delete or overwrite a prior backup.
    internal static void Activate(string stage, string destination, string backup) {
        if (backup != null) Directory.Move(destination, backup);
        try {
            Directory.Move(stage, destination);
        } catch {
            if (backup != null) {
                try { Directory.Move(backup, destination); }
                catch (Exception restore) {
                    throw new IOException("Původní instalaci se nepodařilo vrátit. Zůstala v " + backup, restore);
                }
            }
            throw;
        }
    }

    static void ClearStage(string stage) {
        // File.Copy preserves read-only flags. Only change copies in our unpublished folder.
        foreach (string file in Directory.EnumerateFiles(stage, "*", SearchOption.AllDirectories)) {
            var flags = File.GetAttributes(file);
            if ((flags & FileAttributes.ReadOnly) != 0)
                File.SetAttributes(file, flags & ~FileAttributes.ReadOnly);
        }
        Directory.Delete(stage, true);
    }

    static string Install(string destination, bool update) {
        string key;
        using (var sha = SHA256.Create())
            key = BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(destination.ToUpperInvariant())));
        bool first;
        using (var guard = new Mutex(false, @"Local\Kamovice-Setup-" + key, out first)) {
            if (!first) throw new IOException("V této složce už probíhá instalace Kamovic.");
            return Prepare(destination, update);
        }
    }

    static string Prepare(string destination, bool update) {
        string parent = Path.GetDirectoryName(destination);
        string stage = Path.Combine(parent, Path.GetRandomFileName());
        if (Directory.Exists(stage) || File.Exists(stage)) throw new IOException("Dočasná cesta je obsazená.");
        string backup = null;
        Directory.CreateDirectory(stage);
        try {
            Unpack(stage);
            if (update) {
                if (!IsInstallation(destination)) throw new IOException("Původní instalace se změnila.");
                CheckClosed(destination);
                Preserve(destination, stage);
                CheckClosed(destination);
                backup = Path.Combine(parent, "Kamovice-backup-" + DateTime.Now.ToString("yyyyMMdd-HHmmss")
                    + "-" + Guid.NewGuid().ToString("N").Substring(0, 8));
            }
            Activate(stage, destination, backup);
            return backup;
        } finally {
            if (Directory.Exists(stage)) ClearStage(stage);
        }
    }

    [STAThread]
    static int Main(string[] args) {
        bool interactive = args.Length == 0;
        bool extract = args.Length == 2 && args[0] == "--extract";
        bool updateOnly = args.Length == 2 && args[0] == "--update";
        if (!interactive && !extract && !updateOnly) return 1;
        try {
            string destination;
            if (interactive) {
                Application.EnableVisualStyles();
                using (var dialog = new FolderBrowserDialog()) {
                    dialog.Description = "Pro aktualizaci nebo přeinstalaci vyber složku Kamovice. " +
                        "Pro novou instalaci vyber nadřazenou složku.";
                    dialog.SelectedPath = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    if (dialog.ShowDialog() != DialogResult.OK) return 0;
                    destination = Destination(dialog.SelectedPath);
                }
            } else {
                destination = extract ? Path.Combine(Path.GetFullPath(args[1]), Product) : Destination(args[1]);
            }
            bool exists = Directory.Exists(destination);
            if (File.Exists(destination) || (extract && exists))
                throw new IOException("Cíl už existuje: " + destination);
            if (updateOnly && !exists)
                throw new IOException("Instalace Kamovic nebyla nalezena.");
            if (exists) {
                if (!IsInstallation(destination))
                    throw new IOException("Složka neobsahuje rozpoznanou instalaci Kamovic: " + destination);
                CheckClosed(destination);
                if (interactive && MessageBox.Show("Aktualizovat nebo přeinstalovat Kamovice?\n\n" +
                        destination + "\n\nProjekty, nastavení a vlastní soubory zůstanou zachované. " +
                        "Soubory z balíčku se nahradí. Vedle instalace vznikne úplná záloha.",
                        Product, MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                        MessageBoxDefaultButton.Button2) != DialogResult.Yes) return 0;
            }
            string backup = Install(destination, exists);
            string message = "Kamovice jsou připravené v " + destination;
            if (backup != null) message += "\n\nPůvodní instalace je v " + backup;
            if (interactive && MessageBox.Show(message + "\n\nSpustit Kamovice?",
                    Product, MessageBoxButtons.YesNo) == DialogResult.Yes) {
                var studio = Path.Combine(destination, "Studio");
                Process.Start(new ProcessStartInfo(Path.Combine(studio, "Kamovice.exe")) { WorkingDirectory = studio });
            }
            return 0;
        } catch (Exception e) {
            if (interactive) MessageBox.Show(e.Message, Product, MessageBoxButtons.OK, MessageBoxIcon.Error);
            else Console.Error.WriteLine(e.Message);
            return 1;
        }
    }
}
