using System;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Diagnostics;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using System.Web.Script.Serialization;

public static class LuciaPreset {
    public static readonly Dictionary<string,string> Values = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {
        {"lucia.body.chest_fat","10"}, {"lucia.body.chest_muscle","50"},
        {"lucia.body.breast_size","100"}, {"lucia.body.breast_spacing","45"},
        {"lucia.body.breast_round","20"}, {"lucia.body.hip_height","50"},
        {"lucia.body.butt_fat","10"}, {"lucia.body.butt_muscle","20"},
        {"lucia.body.butt_size","30"}, {"lucia.bounce.breast","20"},
        {"lucia.bounce.butt","20"}
    };
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false,true);
    static readonly Regex Entry = new Regex(@"^([ \t]*([A-Za-z0-9_.]+)[ \t]*=[ \t]*)([^#;\s]+)([ \t]*(?:[#;].*)?)$");
    static readonly Regex Number = new Regex(@"^[+-]?\d+(?:\.\d+)?$");
    static void CheckPath(string path) {
        if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)
            throw new IOException("Odkaz místo běžného souboru nebo složky. Vyber přímo instalaci.");
    }
    public static string Target(string folder) {
        var mods=Path.Combine(Path.GetFullPath(folder),"mods");
        var dir=Path.Combine(mods,"Kerosene");
        if(!File.Exists(Path.Combine(folder,"vodka.exe")) || !File.Exists(Path.Combine(mods,"Kerosene.asi")) || !Directory.Exists(dir))
            throw new IOException("Vyber vodka.exe z instalace s modem Kerosene a složkou mods\\Kerosene.");
        CheckPath(mods); CheckPath(dir);
        return Path.Combine(dir,"bodyshape.ini");
    }
    static string ReadIni(string path) {
        CheckPath(path);
        if(new FileInfo(path).Length>1024*1024) throw new InvalidDataException("Neobvykle velký soubor. Zkontroluj instalaci.");
        string text=Utf8.GetString(File.ReadAllBytes(path));
        if(text.IndexOf('\0')>=0) throw new InvalidDataException("Nepodporovaný formát nastavení.");
        return text;
    }
    // Keep other characters, per-installation baseline and unrelated settings byte-for-byte.
    public static string Merge(string original, IDictionary<string,string> wanted, IDictionary<string,string> found) {
        string bom=original.StartsWith("\uFEFF",StringComparison.Ordinal)?"\uFEFF":"";
        var lines=Regex.Split(original.Substring(bom.Length),@"(\r\n|\n|\r)");
        var output=new StringBuilder();
        var seen=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var newline=lines.Length>1?lines[1]:"\r\n";
        for(int i=0;i<lines.Length;i+=2){
            string line=lines[i], end=i+1<lines.Length?lines[i+1]:"";
            int eq=line.IndexOf('=');
            string key=(eq<0?line:line.Substring(0,eq)).Trim();
            if(!Values.ContainsKey(key)){output.Append(line).Append(end);continue;}
            var match=Entry.Match(line);
            if(!match.Success || !Number.IsMatch(match.Groups[3].Value) || !seen.Add(key))
                throw new InvalidDataException("Neplatná nebo opakovaná položka "+key+". Soubor zůstal beze změny.");
            if(found!=null)found.Add(key,match.Groups[3].Value);
            string value;
            if(wanted.TryGetValue(key,out value))
                output.Append(match.Groups[1].Value).Append(value).Append(match.Groups[4].Value).Append(end);
        }
        foreach(var pair in wanted) {
            if(seen.Contains(pair.Key))continue;
            if(output.Length>0 && output[output.Length-1]!='\r' && output[output.Length-1]!='\n')output.Append(newline);
            output.Append(pair.Key).Append('=').Append(pair.Value).Append(newline);
        }
        return bom+output.ToString();
    }
    static void RequireClosed(){
        foreach(string name in new[]{"vodka","game_scarlett_master","larp"}){
            var processes=Process.GetProcessesByName(name);
            foreach(var p in processes)p.Dispose();
            if(processes.Length!=0)throw new IOException("Nejdřív ukonči hru a běžící emulátor. Potom akci zopakuj.");
        }
    }
    public static string Save(string folder,string restore) {
        RequireClosed();
        var target=Target(folder);
        var backups=Path.Combine(Path.GetDirectoryName(target),"Backups-Lucie");
        bool exists=File.Exists(target);
        var before=exists?ReadIni(target):"";
        var wanted=Values;
        if(restore!=null) {
            CheckPath(backups);
            if(!String.Equals(Path.GetDirectoryName(Path.GetFullPath(restore)),backups,StringComparison.OrdinalIgnoreCase)
                || !Regex.IsMatch(Path.GetFileName(restore),@"^bodyshape-\d{8}-\d{6}-[a-f0-9]{8}\.bak$"))
                throw new InvalidDataException("Vyber zálohu Lucie ze stejné instalace.");
            wanted=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            Merge(ReadIni(restore),Values,wanted);
        }
        var after=Merge(before,wanted,null);
        if(after==before)return null;
        Directory.CreateDirectory(backups);CheckPath(backups);
        var id=DateTime.UtcNow.ToString("yyyyMMdd-HHmmss",System.Globalization.CultureInfo.InvariantCulture)+"-"+Guid.NewGuid().ToString("N").Substring(0,8);
        var bak=Path.Combine(backups,"bodyshape-"+id+".bak");
        var tmp=target+"."+id+".tmp";
        using(var stream=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
            var bytes=Utf8.GetBytes(after);
            stream.Write(bytes,0,bytes.Length);
            stream.Flush(true);
        }
        try {
            RequireClosed();
            if(ReadIni(tmp)!=after || exists!=File.Exists(target) || (exists && ReadIni(target)!=before))
                throw new IOException("Soubor se změnil. Zkus to znovu.");
            if(exists)File.Replace(tmp,target,bak);
            else {
                // An empty snapshot restores the original absence of custom values.
                using(File.Open(bak,FileMode.CreateNew,FileAccess.Write)) {}
                File.Move(tmp,target);
            }
            if(ReadIni(target)!=after || ReadIni(bak)!=before)
                throw new IOException("Kontrola po zápisu selhala. Zkontroluj zálohu v "+backups);
            return bak;
        } finally {if(File.Exists(tmp))File.Delete(tmp);}
    }
}

class PresetWindow : Form {
    readonly TextBox path=new TextBox();
    readonly Label state=new Label();
    string folder;
    static string FindFolder() {
        var dir=AppDomain.CurrentDomain.BaseDirectory;
        if(File.Exists(Path.Combine(dir,"vodka.exe")))return dir;
        try {
            var cfg=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),"app.skuza.vodka","launcher-config.json");
            var obj=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(cfg));
            var exe=(string)((Dictionary<string,object>)obj["paths"])["larpExe"];
            if(String.Equals(Path.GetFileName(exe),"vodka.exe",StringComparison.OrdinalIgnoreCase) && File.Exists(exe))
                return Path.GetDirectoryName(exe);
        } catch(Exception) { /* Selecting vodka.exe manually works without launcher settings. */ }
        return null;
    }
    Button ActionButton(string text,int x,int y,int width,bool primary,Action click) {
        var b=new Button{Text=text,Location=new Point(x,y),Size=new Size(width,40),FlatStyle=FlatStyle.Flat,
            BackColor=primary?Color.FromArgb(179,246,244):Color.FromArgb(71,52,94),
            ForeColor=primary?BackColor:Color.White,Cursor=Cursors.Hand};
        b.FlatAppearance.BorderSize=0;
        b.Click+=(s,e)=>{try {click();}catch(Exception ex){MessageBox.Show(this,ex.Message,Text,MessageBoxButtons.OK,MessageBoxIcon.Warning);}};
        Controls.Add(b);return b;
    }
    void ShowFolder(string selected) {
        folder=selected;
        path.Text=folder??"Vyber soubor vodka.exe";
        try{var target=LuciaPreset.Target(folder);state.Text=File.Exists(target)?"Nastavení je připravené. Před změnou vznikne záloha.":"První použití vytvoří soubor bodyshape.ini.";}
        catch(Exception){state.Text="Vyber instalaci VODKA s modem Kerosene.";}
    }
    void Pick(){
        using(var dlg=new OpenFileDialog{Title="Vyber vodka.exe",Filter="VODKA|vodka.exe"}){
            if(dlg.ShowDialog(this)==DialogResult.OK)ShowFolder(Path.GetDirectoryName(dlg.FileName));
        }
    }
    void Change(bool undo) {
        if(folder==null)Pick();
        if(folder==null)return;
        var target=LuciaPreset.Target(folder);
        string backup=null;
        if(undo) {
            var dir=Path.Combine(Path.GetDirectoryName(target),"Backups-Lucie");
            if(!Directory.Exists(dir) || Directory.GetFiles(dir,"bodyshape-*.bak").Length==0)
                throw new IOException("Tady zatím žádná záloha Lucie není.");
            using(var dlg=new OpenFileDialog{InitialDirectory=dir,Title="Vyber zálohu Lucie",Filter="Zálohy Lucie|bodyshape-*.bak"}){
                if(dlg.ShowDialog(this)!=DialogResult.OK)return;
                backup=dlg.FileName;
            }
        }
        var prompt=undo?"Obnovit hodnoty Lucie ze zálohy "+Path.GetFileName(backup)+"?":"Použít 11 hodnot postavy Lucie?";
        if(MessageBox.Show(this,prompt+"\n\n"+target+"\n\nNastavení Jasona zůstane zachované.",Text,MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)!=DialogResult.Yes)return;
        var saved=LuciaPreset.Save(folder,backup);
        state.Text=saved==null?"Hodnoty už souhlasí. Nic se nezměnilo.":(undo?"Obnoveno.":"Hotovo.")+" Zálohu najdeš ve složce Backups-Lucie.";
        if(saved!=null)MessageBox.Show(this,"Změna je uložená. Hru můžeš spustit.\n\nZáloha před změnou\n"+saved,Text);
    }
    PresetWindow() {
        Text="Kamovice  /  Lucie";Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Font=new Font("Segoe UI",10);StartPosition=FormStartPosition.CenterScreen;
        AutoScaleDimensions=new SizeF(96,96);AutoScaleMode=AutoScaleMode.Dpi;
        ClientSize=new Size(550,300);FormBorderStyle=FormBorderStyle.FixedSingle;MaximizeBox=false;
        BackColor=Color.FromArgb(31,23,46);ForeColor=Color.White;
        Controls.Add(new Label{Text="Lucie",Location=new Point(24,18),AutoSize=true,Font=new Font("Georgia",23)});
        Controls.Add(new Label{Text="KEROSENE    /    BODY SHAPE",AutoSize=true,Location=new Point(323,32),ForeColor=Color.FromArgb(179,246,244)});
        Controls.Add(new Label{Text="Nejdřív zavři hru. Změní se jen tvar a pohyb těla Lucie.\nJason, uložené hry a výbava zůstanou beze změny.",Location=new Point(26,69),Size=new Size(500,49)});
        path.SetBounds(28,137,375,30);path.ReadOnly=true;path.BackColor=BackColor;path.ForeColor=Color.White;Controls.Add(path);
        ActionButton("Vybrat…",414,129,108,false,Pick);
        state.SetBounds(25,182,505,42);state.ForeColor=Color.FromArgb(224,207,244);Controls.Add(state);
        ActionButton("Obnovit ze zálohy",27,230,226,false,()=>Change(true));
        ActionButton("Použít preset Lucie",265,230,257,true,()=>Change(false));
        ShowFolder(FindFolder());
    }
    [STAThread] static void Main(){
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new PresetWindow());
    }
}
