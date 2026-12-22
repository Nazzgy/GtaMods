using System;
using System.IO;
using System.Collections.Generic;
using System.Linq;
using System.Diagnostics;
using System.Web.Script.Serialization;

partial class Studio {
 static void RunIndexer(string bin,string cwd,string args) {
  var start=new ProcessStartInfo(Path.Combine(Root,"Engine",bin+".exe"),args){
    UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=cwd};
  using(var p=Process.Start(start)){
   p.WaitForExit();
   if(p.ExitCode!=0)throw new IOException("Chyba při čtení herních dat ("+bin+"). Zkontroluj cestu v Nastavení.");
  }
 }
 static void InitAtlas(){
  if(!File.Exists(Path.Combine(Root,"motion_atlas.dll")))return;
  string dir=Path.Combine(Root,"Local","Atlas");
  Directory.CreateDirectory(dir);
  string prefs=Path.Combine(dir,"prefs.json");
  if(File.Exists(prefs))return;
  var values=new {schema=6,active_game="gta-vi",game_paths=new Dictionary<string,string>{{"gta-vi",game}},
   appearance=new {theme="Dark",accent="#0078d4",font="default",reduce_motion=false,ui_scale_percent=100},
   world_viewer=new {hour=13.0,lod_scale=1.0,modes=1,speed=10.0,weather="CLEAR"}};
  File.WriteAllText(prefs,new JavaScriptSerializer().Serialize(values));
 }
 static void PrepareLibrary(){
  var lib=Path.Combine(Root,"Library");
  var clips=Path.Combine(lib,"cliplist.tsv");
  var models=Path.Combine(lib,"models.tsv");
  if(File.Exists(clips)&&File.Exists(models))return;
  using(var guard=new FileStream(Path.Combine(lib,"prepare.lock"),FileMode.OpenOrCreate,FileAccess.Write,FileShare.None,1,FileOptions.DeleteOnClose)){
   var work=Path.Combine(lib,Guid.NewGuid().ToString("N"));
   Directory.CreateDirectory(work);
   var files=new[]{"levels.rpf","packs.rpf","data.rpf","anim.rpf"};
   RunIndexer("index",work,"\""+game.TrimEnd('\\')+"\" . "+string.Join(" ",files));
   RunIndexer("clips",work,"\""+Path.Combine(game,"anim.rpf")+"\" cliplist.tsv");
   var rows=new Dictionary<string,string[]>();
   foreach(var file in files)
    foreach(string row in File.ReadLines(Path.Combine(work,file+".tsv"))){
     var f=row.Split('\t');
     string name=f[3],path=f[2];
     if(!new[]{".#dd",".#dr",".#ft"}.Any(s=>name.EndsWith(s,StringComparison.OrdinalIgnoreCase)))continue;
     name=name.Substring(0,name.Length-4);
     if(name.StartsWith("entries/"))name=name.Substring(8);
     if(f[0]=="levels.rpf:955:204")name="Dinghy • boat";
     var category=path.Contains("metaped")?"Postavy":path.Contains("vehicles_boat")?"Lodě":path.Contains("/vehicles/")?"Auta":path.Contains("/furniture/")?"Nábytek":"Modely";
     rows[f[0]]=new[]{f[0],category,name,path};
    }
   using(var dest=new StreamWriter(Path.Combine(work,"models"),false)){
    foreach(var key in new[]{"mandy","vicki"})
     dest.WriteLine(key+"\tPostavy\t"+(key=="mandy"?"Mandy":"Viki")+" • cs_"+key+"\tHerní sada • přibližné barvy a účes\tPostavy");
    foreach(var id in new[]{"1449:2","1940:1","483:18","1602:4","21:14","955:204"}){
     var key="levels.rpf:"+id;
     WriteRow(dest,rows[key],true);
     rows.Remove(key);
    }
    foreach(var f in rows.Values.OrderBy(x=>x[2],StringComparer.OrdinalIgnoreCase))WriteRow(dest,f,true);
   }
   var labels=new Dictionary<string,string>{{"9:54:0","Gauč • sledování televize"},{"9:75:2","Postel • sezení"},{"46:35:0","Lehátko • odpočinek"},{"159:156:16","Auto • nastoupení"},{"154:84:0","Člun • nastoupení"},{"9:4:0","Židle • odpočinek"}};
   string raw=Path.Combine(work,"cliplist.tsv");
   var first=File.ReadLines(raw).Select(x=>x.Split('\t')).Where(f=>labels.ContainsKey(f[0])).ToDictionary(f=>f[0]);
   int count=0;
   using(var dest=new StreamWriter(Path.Combine(work,"clips"),false)){
    foreach(var pair in labels){
     var f=first[pair.Key];f[2]=pair.Value+" • "+f[2];WriteRow(dest,f,false);
    }
    foreach(var row in File.ReadLines(raw)){
     var f=row.Split('\t');count++;
     if(!labels.ContainsKey(f[0]))WriteRow(dest,f,false);
    }
    foreach(var name in new[]{"hc_sit","hc_rise"})dest.WriteLine("vise:"+name+"\tVISE / Blender / hc_motion85\t"+name+"\t3.600\t109\t8\tVISE / Blender");
   }
   if(count!=294836 || rows.Count!=265783)throw new InvalidDataException("Neúplná knihovna. Zkontroluj verzi herních souborů.");
   if(!File.Exists(clips))File.Move(Path.Combine(work,"clips"),clips);
   if(!File.Exists(models))File.Move(Path.Combine(work,"models"),models);
   foreach(var file in files)File.Delete(Path.Combine(work,file+".tsv"));
   File.Delete(raw);
   File.Delete(Path.Combine(work,"clips"));File.Delete(Path.Combine(work,"models"));
   Directory.Delete(work);
  }
 }
 static void WriteRow(StreamWriter writer,string[] f,bool model){
  writer.WriteLine(string.Join("\t",f)+"\t"+Item.Classify(f[2]+" "+f[1]+(model?" "+f[3]:""),model));
 }
}
