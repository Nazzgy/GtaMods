using System;
using System.IO;
using System.Text;
using System.Linq;

using System.Windows.Forms;

class Test {
    static int checks=0;
    static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);checks++;}
    static void Reject(Action action){try{action();}catch(IOException){checks++;return;}catch(InvalidDataException){checks++;return;}throw new Exception("expected rejection");}
    [STAThread] static void Main(){
        var rows=new[]{
            "lucia.body.chest_fat=10","lucia.body.chest_muscle=50","lucia.body.breast_size=100",
            "lucia.body.breast_spacing=45","lucia.body.breast_round=20","lucia.body.hip_height=50",
            "lucia.body.butt_fat=10","lucia.body.butt_muscle=20","lucia.body.butt_size=30",
            "lucia.bounce.breast=20","lucia.bounce.butt=20"
        };
        var source=String.Join("\n",rows)+"\n";
        var root=Path.Combine(Path.GetTempPath(),"test-"+Guid.NewGuid().ToString("N"));
        var dir=Path.Combine(root,"mods","Kerosene");
        Directory.CreateDirectory(dir);
        Reject(()=>LuciaPreset.Save(root,null));
        File.WriteAllText(Path.Combine(root,"vodka.exe"),"");
        File.WriteAllText(Path.Combine(root,"mods","Kerosene.asi"),"");
        var target=LuciaPreset.Target(root);
        File.WriteAllText(target,source);
        Check(LuciaPreset.Save(root,null)==null,"own preset");
        Check(File.ReadAllText(target)==source,"unchanged");
        string other="# Nastavení hráče\r\njason.body.chest_fat=18\r\nlucia.base.AAAA=0.1\r\nlucia.own_size=0.86\r\nlucia.new.setting=17\r\n";
        var before=other+"lucia.body.butt_size=7\r\n";
        File.WriteAllText(target,before,new UTF8Encoding(true));
        var exact=File.ReadAllBytes(target);
        var bak=LuciaPreset.Save(root,null);
        Check(File.ReadAllBytes(bak).SequenceEqual(exact),"backup bytes");
        var after=File.ReadAllText(target);
        Check(after.StartsWith(other),"other settings");
        Check(File.ReadAllBytes(target).Take(3).SequenceEqual(new byte[]{239,187,191}),"bom");
        Check(File.ReadAllLines(target).Where(s=>s.StartsWith("lucia.body.")||s.StartsWith("lucia.bounce.")).OrderBy(x=>x).SequenceEqual(rows.OrderBy(x=>x)),"11 source values");
        Check(LuciaPreset.Save(root,null)==null,"idempotence");
        var changed=after.Replace("fat=18","fat=37");
        File.WriteAllText(target,changed);
        var bak2=LuciaPreset.Save(root,bak);
        Check(File.ReadAllText(target)==before.Replace("fat=18","fat=37"),"undo after editing Jason");
        Check(File.ReadAllText(bak2)==changed,"undo backup");
        Check(LuciaPreset.Save(root,bak2)!=null && File.ReadAllText(target)==changed,"redo");
        File.WriteAllText(target,"lucia.body.chest_fat=2\nlucia.body.chest_fat=4\n");
        Reject(()=>LuciaPreset.Save(root,null));
        File.WriteAllText(target,"lucia.body.butt_size=nan\n");
        Reject(()=>LuciaPreset.Save(root,null));
        Reject(()=>LuciaPreset.Save(root,target));
        File.WriteAllText(target,"# local\nlucia.bounce.butt = 3  ; comment\njason.x=4");
        LuciaPreset.Save(root,null);
        Check(File.ReadAllText(target).StartsWith("# local\nlucia.bounce.butt = 20  ; comment\njason.x=4\n"),"lf and comments");
        File.Delete(target);
        var empty=LuciaPreset.Save(root,null);
        Check(File.ReadAllLines(target).OrderBy(x=>x).SequenceEqual(rows.OrderBy(x=>x)),"new settings");
        Check(new FileInfo(empty).Length==0,"empty backup");
        LuciaPreset.Save(root,empty);
        Check(File.ReadAllText(target)=="","undo new");
        var win=typeof(LuciaPreset).Assembly.GetType("PresetWindow");
        using(var form=(Form)Activator.CreateInstance(win,true)){
            Check(form.Controls.OfType<Button>().Count()==3,"actions");
        }
        Console.WriteLine("PASS "+checks+" checks "+root);
    }
}