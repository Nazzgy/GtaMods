using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

static class Setup {
    const string Product = "Kamovice";
    const string MarkerName = "Kamovice.install";
    const string MarkerValue = "Kamovice-x64-v1";
    const StringComparison IgnoreCase = StringComparison.OrdinalIgnoreCase;
    static readonly UTF8Encoding ReportEncoding = new UTF8Encoding(true);
    static readonly Regex BackupName = new Regex(
        @"^Kamovice-backup-[0-9]{8}-[0-9]{6}-[0-9a-f]{8}$",
        RegexOptions.CultureInvariant | RegexOptions.IgnoreCase);
    static readonly Regex HashText = new Regex(
        @"^[0-9a-f]{64}$", RegexOptions.CultureInvariant);
    static readonly Regex UninstallerName = new Regex(
        @"^unins[0-9a-f]+\.(exe|dat|msg)$",
        RegexOptions.CultureInvariant | RegexOptions.IgnoreCase);

    sealed class Plan {
        internal readonly string Root;
        internal readonly string Kind;

        internal Plan(string root, string kind) {
            Root = root;
            Kind = kind;
        }
    }

    sealed class ManifestEntry {
        internal readonly string Hash;
        internal readonly string Relative;

        internal ManifestEntry(string hash, string relative) {
            Hash = hash;
            Relative = relative;
        }
    }

    static string Normalize(string path) {
        if (String.IsNullOrWhiteSpace(path))
            throw new ArgumentException("Chybí cesta.");
        string full = Path.GetFullPath(path);
        string volume = Path.GetPathRoot(full);
        if (!String.Equals(full, volume, IgnoreCase))
            full = full.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        return full;
    }

    static bool SamePath(string left, string right) {
        return String.Equals(Normalize(left), Normalize(right), IgnoreCase);
    }

    static bool IsInside(string path, string root) {
        string prefix = Normalize(root) + Path.DirectorySeparatorChar;
        return Normalize(path).StartsWith(prefix, IgnoreCase);
    }

    static void CheckExistingPath(string path) {
        string full = Normalize(path);
        string volume = Path.GetPathRoot(full);
        string current = volume;
        if (Directory.Exists(current) || File.Exists(current))
            CheckNode(current);
        string rest = full.Substring(volume.Length);
        foreach (string part in rest.Split(new char[] { '\\', '/' }, StringSplitOptions.RemoveEmptyEntries)) {
            current = Path.Combine(current, part);
            if (!Directory.Exists(current) && !File.Exists(current)) break;
            CheckNode(current);
        }
    }

    static void CheckNode(string path) {
        FileAttributes flags = File.GetAttributes(path);
        if ((flags & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Cesta nesmí procházet odkazem nebo připojenou složkou: " + path);
    }

    static bool HasMarker(string root) {
        string marker = Path.Combine(root, MarkerName);
        if (Directory.Exists(marker))
            throw new IOException("Instalační značka je složka místo souboru: " + marker);
        if (!File.Exists(marker)) return false;
        CheckExistingPath(marker);
        string value;
        try {
            value = File.ReadAllText(marker, new UTF8Encoding(false, true)).Trim();
        } catch (Exception e) {
            throw new IOException("Instalační značku nelze přečíst: " + marker, e);
        }
        if (!String.Equals(value, MarkerValue, StringComparison.Ordinal))
            throw new InvalidDataException("Instalační značka Kamovic má neznámou verzi.");
        return true;
    }

    static bool IsInstallation(string root) {
        if (!Directory.Exists(root)) return false;
        CheckExistingPath(root);
        if (HasMarker(root)) return true;

        return HasLegacyPayload(root);
    }

    static bool HasLegacyPayload(string root) {
        string studio = Path.Combine(root, "Studio");
        if (!Directory.Exists(studio)) return false;
        CheckExistingPath(studio);
        bool program = File.Exists(Path.Combine(studio, "Kamovice.exe")) ||
                       File.Exists(Path.Combine(studio, "Kamovice.ico"));
        bool engine = File.Exists(Path.Combine(studio, "motion_atlas.dll")) ||
                      File.Exists(Path.Combine(studio, "Engine", "motionreader.exe")) ||
                      File.Exists(Path.Combine(studio, "Engine", "index.exe"));
        bool data = File.Exists(Path.Combine(studio, "Library", "models.tsv")) ||
                    File.Exists(Path.Combine(studio, "Local", "Atlas", "Leonida", "0-0-0.jpg"));
        bool integration = File.Exists(Path.Combine(root, "Licenses", "VISE.txt")) ||
                           File.Exists(Path.Combine(studio, "VISE", "scripts", "MotionStudioPose.luau"));
        // A repair may be missing one whole group, including the executable and icon.
        return (program ? 1 : 0) + (engine ? 1 : 0) + (data ? 1 : 0) + (integration ? 1 : 0) >= 3;
    }

    static string FindInstallation(string selected) {
        if (Directory.Exists(selected)) CheckExistingPath(selected);
        var folder = new DirectoryInfo(selected);
        if (folder.Name.Equals("Studio", IgnoreCase) && folder.Parent != null &&
                IsInstallation(folder.Parent.FullName))
            return Normalize(folder.Parent.FullName);
        if (IsInstallation(selected)) return Normalize(selected);
        if (Directory.Exists(selected)) {
            string child = Path.Combine(selected, Product);
            if (IsInstallation(child)) return Normalize(child);
        }
        return null;
    }

    static bool EmptyExceptInstaller(string root, string sourceSetup) {
        if (!Directory.Exists(root)) return false;
        CheckExistingPath(root);
        foreach (string entry in Directory.EnumerateFileSystemEntries(root)) {
            CheckExistingPath(entry);
            if (File.Exists(entry) && (SamePath(entry, sourceSetup) ||
                    Path.GetFileName(entry).Equals("desktop.ini", IgnoreCase) ||
                    Path.GetFileName(entry).Equals("Thumbs.db", IgnoreCase))) continue;
            return false;
        }
        return true;
    }

    static Plan CreatePlan(string mode, string target, string sourceSetup) {
        string selected = Normalize(target);
        CheckExistingPath(selected);
        if (mode == "extract") {
            if (Directory.Exists(selected) || File.Exists(selected))
                throw new IOException("Cíl pro rozbalení už existuje: " + selected);
            CheckParent(selected);
            return new Plan(selected, "fresh");
        }

        string existing = FindInstallation(selected);
        if (existing != null) {
            CheckManifestConflicts(existing);
            CheckClosed(existing);
            return new Plan(existing, "update");
        }
        if (mode == "update")
            throw new IOException("V zadané cestě nebyla nalezena instalace Kamovic 2.x nebo 3.x.");
        if (SamePath(selected, Path.GetPathRoot(selected)))
            throw new IOException("Zvolte složku pro Kamovice, nikoli celý disk.");
        if (File.Exists(selected))
            throw new IOException("Cíl je soubor místo složky: " + selected);
        if (Directory.Exists(selected)) {
            if (!EmptyExceptInstaller(selected, sourceSetup))
                throw new IOException("Cílová složka není prázdná ani rozpoznaná instalace Kamovic. " +
                    "Vyberte prázdnou složku: " + selected);
        } else {
            CheckParent(selected);
        }
        return new Plan(selected, "fresh");
    }

    static void CheckParent(string path) {
        string parent = Path.GetDirectoryName(path);
        while (!String.IsNullOrEmpty(parent) && !Directory.Exists(parent)) {
            if (File.Exists(parent)) throw new IOException("Cestu blokuje soubor: " + parent);
            parent = Path.GetDirectoryName(parent);
        }
        if (String.IsNullOrEmpty(parent)) throw new IOException("Vyberte složku na dostupném disku.");
        CheckExistingPath(parent);
    }

    static void CheckClosed(string root) {
        string expected = Normalize(Path.Combine(root, "Studio", "Kamovice.exe"));
        foreach (Process process in Process.GetProcessesByName(Product)) {
            using (process) {
                try {
                    if (SamePath(process.MainModule.FileName, expected))
                        throw new IOException("Před pokračováním zavřete Kamovice v této instalaci.");
                } catch (InvalidOperationException) {
                    // The process closed during enumeration.
                } catch (System.ComponentModel.Win32Exception) {
                    throw new IOException("Nelze ověřit běžící proces Kamovice. Zavřete všechny spuštěné Kamovice.");
                }
            }
        }
    }

    static List<ManifestEntry> ReadManifest() {
        Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Files");
        if (stream == null)
            throw new InvalidDataException("Pomocný program neobsahuje seznam souborů Files.");
        var result = new List<ManifestEntry>();
        var files = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var requiredDirectories = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        using (stream)
        using (var reader = new StreamReader(stream, new UTF8Encoding(false, true), true)) {
            string line;
            int number = 0;
            while ((line = reader.ReadLine()) != null) {
                number++;
                if (line.Length == 0) continue;
                int tab = line.IndexOf('\t');
                if (tab != 64 || line.IndexOf('\t', tab + 1) >= 0)
                    throw new InvalidDataException("Neplatný řádek " + number + " v seznamu Files.");
                string hash = line.Substring(0, tab);
                string relative = ValidateRelative(line.Substring(tab + 1), number);
                if (!HashText.IsMatch(hash))
                    throw new InvalidDataException("Neplatný SHA-256 na řádku " + number + " v seznamu Files.");
                if (IsInstallerExtra(relative)) continue;
                if (!files.Add(relative))
                    throw new InvalidDataException("Duplicitní cesta v seznamu Files: " + relative);
                if (requiredDirectories.Contains(relative))
                    throw new InvalidDataException("Soubor a složka mají v seznamu Files stejnou cestu: " + relative);
                string parent = Path.GetDirectoryName(relative);
                while (!String.IsNullOrEmpty(parent)) {
                    if (files.Contains(parent))
                        throw new InvalidDataException("Soubor v seznamu Files má být zároveň složkou: " + parent);
                    requiredDirectories.Add(parent);
                    parent = Path.GetDirectoryName(parent);
                }
                result.Add(new ManifestEntry(hash, relative));
            }
        }
        if (result.Count == 0)
            throw new InvalidDataException("Seznam Files je prázdný.");
        return result;
    }

    static string ValidateRelative(string value, int line) {
        if (String.IsNullOrWhiteSpace(value) || Path.IsPathRooted(value) || value.IndexOf(':') >= 0)
            throw new InvalidDataException("Neplatná relativní cesta na řádku " + line + " v seznamu Files.");
        string[] parts = value.Replace('/', '\\').Split('\\');
        foreach (string part in parts) {
            if (part.Length == 0 || part == "." || part == "..")
                throw new InvalidDataException("Neplatná relativní cesta na řádku " + line + " v seznamu Files.");
        }
        return String.Join("\\", parts);
    }

    static bool IsInstallerExtra(string relative) {
        if (relative.Equals(MarkerName, IgnoreCase)) return true;
        return relative.IndexOf('\\') < 0 && UninstallerName.IsMatch(relative);
    }

    static string ManifestPath(string root, string relative) {
        string path = Normalize(Path.Combine(root, relative));
        if (!IsInside(path, root))
            throw new InvalidDataException("Cesta ze seznamu Files opouští instalaci: " + relative);
        return path;
    }

    static void CheckManifestConflicts(string root) {
        var checkedFolders = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (ManifestEntry entry in ReadManifest()) {
            string path = ManifestPath(root, entry.Relative);
            string parent = Path.GetDirectoryName(path);
            while (!SamePath(parent, root) && checkedFolders.Add(parent)) {
                if (File.Exists(parent)) throw new IOException("Soubor blokuje instalační složku: " + parent);
                if (Directory.Exists(parent)) CheckNode(parent);
                parent = Path.GetDirectoryName(parent);
            }
            if (Directory.Exists(path)) throw new IOException("Složka blokuje instalační soubor: " + path);
            if (File.Exists(path)) CheckNode(path);
        }
    }

    static string NewBackupPath(string root) {
        string parent = Path.GetDirectoryName(root);
        if (String.IsNullOrEmpty(parent))
            throw new IOException("Instalaci v kořeni svazku nelze bezpečně zálohovat.");
        for (int attempt = 0; attempt < 20; attempt++) {
            string name = "Kamovice-backup-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" +
                Guid.NewGuid().ToString("N").Substring(0, 8);
            string candidate = Path.Combine(parent, name);
            if (!Directory.Exists(candidate) && !File.Exists(candidate)) return candidate;
        }
        throw new IOException("Nepodařilo se vytvořit jedinečný název zálohy.");
    }

    static void CopyNewTree(string source, string destination) {
        CheckExistingPath(source);
        if (Directory.Exists(destination) || File.Exists(destination))
            throw new IOException("Cíl zálohy už existuje: " + destination);
        Directory.CreateDirectory(destination);
        foreach (string entry in Directory.EnumerateFileSystemEntries(source)) {
            CheckNode(entry);
            string target = Path.Combine(destination, Path.GetFileName(entry));
            if (Directory.Exists(entry)) CopyNewTree(entry, target);
            else File.Copy(entry, target);
        }
    }

    // Only the package and the uninstaller can have changed during setup.
    // Never roll back edits made to projects or other user files in the meantime.
    static void Restore(string backup, string destination) {
        var owned = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (ManifestEntry entry in ReadManifest()) owned.Add(entry.Relative);
        foreach (string path in Directory.EnumerateFiles(backup))
            if (IsInstallerExtra(Path.GetFileName(path))) owned.Add(Path.GetFileName(path));
        foreach (string relative in owned) {
            string source = ManifestPath(backup, relative);
            if (!File.Exists(source)) continue;
            CheckExistingPath(source);
            string target = ManifestPath(destination, relative);
            CheckExistingPath(target);
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            if (File.Exists(target)) {
                if (HashFile(source) == HashFile(target)) continue;
                FileAttributes flags = File.GetAttributes(target);
                if ((flags & FileAttributes.ReadOnly) != 0)
                    File.SetAttributes(target, flags & ~FileAttributes.ReadOnly);
            }
            File.Copy(source, target, true);
            File.SetAttributes(target, File.GetAttributes(source));
        }
    }

    static string HashFile(string path) {
        using (var hash = SHA256.Create())
        using (var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            return BitConverter.ToString(hash.ComputeHash(input)).Replace("-", "").ToLowerInvariant();
    }

    static Plan ResolveInstalled(string mode, string target) {
        string selected = Normalize(target);
        string root = mode == "extract" ? selected : FindInstallation(selected);
        if (root == null || !IsInstallation(root))
            throw new IOException("Po instalaci nebyl nalezen platný kořen Kamovic: " + selected);
        CheckExistingPath(root);
        return new Plan(root, mode == "extract" ? "fresh" : "update");
    }

    static void Verify(Plan plan) {
        foreach (ManifestEntry entry in ReadManifest()) {
            string path = ManifestPath(plan.Root, entry.Relative);
            if (Directory.Exists(path))
                throw new IOException("Složka je na místě očekávaného souboru: " + entry.Relative);
            if (!File.Exists(path))
                throw new FileNotFoundException("Po instalaci chybí soubor: " + entry.Relative, path);
            CheckExistingPath(path);
            string actual = HashFile(path);
            if (!String.Equals(actual, entry.Hash, StringComparison.Ordinal))
                throw new InvalidDataException("Po instalaci nesouhlasí SHA-256 souboru: " + entry.Relative);
        }
    }

    static void ValidateBackup(string root, string backup) {
        string parent = Path.GetDirectoryName(root);
        if (String.IsNullOrEmpty(parent) ||
                !String.Equals(parent, Path.GetDirectoryName(backup), IgnoreCase) ||
                !BackupName.IsMatch(Path.GetFileName(backup)))
            throw new IOException("Zadaná záloha nepatří k této instalaci: " + backup);
        if (!Directory.Exists(backup) || !IsInstallation(backup))
            throw new IOException("Záloha není úplná instalace Kamovic: " + backup);
        CheckExistingPath(backup);
    }

    static void WriteReport(string path, string root, string kind, string backup) {
        string report = Normalize(path);
        string parent = Path.GetDirectoryName(report);
        if (String.IsNullOrEmpty(parent) || !Directory.Exists(parent))
            throw new DirectoryNotFoundException("Složka pro report neexistuje: " + parent);
        CheckExistingPath(parent);
        if (Directory.Exists(report))
            throw new IOException("Report je složka místo souboru: " + report);
        if (File.Exists(report)) CheckExistingPath(report);
        File.WriteAllLines(report, new string[] { root, kind, backup ?? "" }, ReportEncoding);
    }

    static string ExceptionText(Exception error) {
        var parts = new List<string>();
        for (Exception current = error; current != null; current = current.InnerException) {
            string message = current.Message;
            if (!String.IsNullOrWhiteSpace(message) && !parts.Contains(message)) parts.Add(message.Trim());
        }
        string detail = parts.Count == 0 ? error.GetType().Name : String.Join(" | ", parts.ToArray());
        return ("Chyba: " + detail).Replace('\r', ' ').Replace('\n', ' ').Replace('\t', ' ');
    }

    static bool TryErrorReport(string path, Exception error) {
        try {
            string report = Normalize(path);
            string parent = Path.GetDirectoryName(report);
            if (String.IsNullOrEmpty(parent) || !Directory.Exists(parent)) return false;
            CheckExistingPath(parent);
            if (Directory.Exists(report)) return false;
            if (File.Exists(report)) CheckExistingPath(report);
            File.WriteAllLines(report, new string[] { ExceptionText(error) }, ReportEncoding);
            return true;
        } catch {
            return false;
        }
    }

    static string ValidateSourceSetup(string path) {
        string setup = Normalize(path);
        if (!File.Exists(setup))
            throw new FileNotFoundException("Zdrojový instalátor nebyl nalezen: " + setup, setup);
        return setup;
    }

    static int Run(string[] args) {
        if (args.Length < 5 || args.Length > 6)
            throw new ArgumentException("Použití: SetupHelper.exe plan|backup|verify|restore auto|extract|update cíl instalátor report [záloha]");
        string verb = args[0].ToLowerInvariant();
        string mode = args[1].ToLowerInvariant();
        if (mode != "auto" && mode != "extract" && mode != "update")
            throw new ArgumentException("Neznámý režim: " + args[1]);
        if (verb != "plan" && verb != "backup" && verb != "verify" && verb != "restore")
            throw new ArgumentException("Neznámá operace: " + args[0]);
        if ((verb == "restore") != (args.Length == 6))
            throw new ArgumentException("Operace restore vyžaduje právě jednu cestu zálohy navíc.");

        string sourceSetup = ValidateSourceSetup(args[3]);
        if (verb == "plan" || verb == "backup") {
            Plan plan = CreatePlan(mode, args[2], sourceSetup);
            string backup = "";
            if (verb == "backup" && plan.Kind == "update") {
                backup = NewBackupPath(plan.Root);
                CopyNewTree(plan.Root, backup);
                CheckClosed(plan.Root);
            }
            WriteReport(args[4], plan.Root, plan.Kind, backup);
            return 0;
        }
        if (verb == "verify") {
            Plan plan = ResolveInstalled(mode, args[2]);
            Verify(plan);
            WriteReport(args[4], plan.Root, plan.Kind, "");
            return 0;
        }

        if (mode == "extract")
            throw new ArgumentException("Operace restore není platná pro režim extract.");
        string destination = Normalize(args[2]);
        CheckExistingPath(destination);
        string restoreBackup = Normalize(args[5]);
        ValidateBackup(destination, restoreBackup);
        CheckClosed(destination);
        Directory.CreateDirectory(destination);
        Restore(restoreBackup, destination);
        WriteReport(args[4], destination, "update", restoreBackup);
        return 0;
    }

    static int Main(string[] args) {
        try {
            return Run(args);
        } catch (Exception error) {
            bool written = args.Length >= 5 && TryErrorReport(args[4], error);
            if (!written) Console.Error.WriteLine(ExceptionText(error));
            return 1;
        }
    }
}
