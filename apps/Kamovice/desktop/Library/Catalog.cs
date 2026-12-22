using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;

// The desktop build and first-run recovery consume the same raw reader output.
static class Catalog {
 public const int ModelCount=265791, ClipCount=294838;
 static readonly string[] Archives={"levels.rpf","packs.rpf","data.rpf","anim.rpf"};
 static readonly string[] FirstModels={"1449:2","1940:1","483:18","1602:4","21:14","955:204"};
 static readonly string[][] FirstClips={
  new[]{"9:54:0","Gauč • sledování televize"},new[]{"9:75:2","Postel • sezení"},
  new[]{"46:35:0","Lehátko • odpočinek"},new[]{"159:156:16","Auto • nastoupení"},
  new[]{"154:84:0","Člun • nastoupení"},new[]{"9:4:0","Židle • odpočinek"}
 };

 static void RunIndexer(string root,string bin,string work,string args,CancellationToken cancel){
  cancel.ThrowIfCancellationRequested();
  var start=new ProcessStartInfo(Path.Combine(root,"Engine",bin+".exe"),args){
   UseShellExecute=false,CreateNoWindow=true,WorkingDirectory=work};
  using(var process=Process.Start(start))
  using(cancel.Register(delegate {
   try{if(!process.HasExited)process.Kill();}
   catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
  })){
   process.WaitForExit();
   cancel.ThrowIfCancellationRequested();
   if(process.ExitCode!=0)throw new IOException("Chyba při čtení herních dat ("+bin+"). Zkontroluj cestu v Nastavení.");
  }
 }

 public static void Prepare(string root,string source,CancellationToken cancel,bool fromIndexes=false){
  var lib=Path.Combine(root,"Library");
  var clips=Path.Combine(lib,"cliplist.tsv");
  var models=Path.Combine(lib,"models.tsv");
  if(File.Exists(clips)&&File.Exists(models))return;
  Directory.CreateDirectory(lib);
  using(var guard=new FileStream(Path.Combine(lib,"prepare.lock"),FileMode.OpenOrCreate,FileAccess.Write,FileShare.None,1,FileOptions.DeleteOnClose)){
   var work=Path.Combine(lib,Guid.NewGuid().ToString("N"));
   Directory.CreateDirectory(work);
   try{
    if(!fromIndexes){
     // A final backslash would escape the closing quote for a drive root.
     RunIndexer(root,"index",work,"\""+Path.Combine(source,".")+"\" . "+string.Join(" ",Archives),cancel);
     RunIndexer(root,"clips",work,"\""+Path.Combine(source,"anim.rpf")+"\" cliplist.tsv",cancel);
    }
    string indexes=fromIndexes?source:work;
    var nextModels=Path.Combine(work,"models");
    var nextClips=Path.Combine(work,"clips");
    WriteModels(indexes,nextModels,cancel);
    WriteClips(Path.Combine(indexes,"cliplist.tsv"),nextClips,cancel);
    cancel.ThrowIfCancellationRequested();
    // Publish only verified files. A repair must preserve the surviving catalog.
    if(!File.Exists(clips))File.Move(nextClips,clips);
    if(!File.Exists(models))File.Move(nextModels,models);
   }finally{
    Directory.Delete(work,true);
   }
  }
 }

 static IEnumerable<string[]> Rows(string file,int fields,CancellationToken cancel){
  int row=0;
  foreach(string line in File.ReadLines(file)){
   cancel.ThrowIfCancellationRequested();
   row++;
   var cells=line.Split('\t');
   if(cells.Length!=fields||!Item.Safe(cells[0]))
    throw new InvalidDataException("Neplatný řádek "+row+" v "+Path.GetFileName(file));
   yield return cells;
  }
 }

 static void WriteModels(string indexes,string output,CancellationToken cancel){
  var models=new List<string[]>();
  var ids=new HashSet<string>();
  foreach(string file in Archives){
   foreach(var f in Rows(Path.Combine(indexes,file+".tsv"),5,cancel)){
    string name=f[3],path=f[2];
    if(!name.EndsWith(".#dd",StringComparison.OrdinalIgnoreCase)&&!name.EndsWith(".#dr",StringComparison.OrdinalIgnoreCase)
       &&!name.EndsWith(".#ft",StringComparison.OrdinalIgnoreCase))continue;
    if(!ids.Add(f[0]))throw new InvalidDataException("Duplicitní model "+f[0]);
    name=name.Substring(0,name.Length-4);
    if(name.StartsWith("entries/",StringComparison.Ordinal))name=name.Substring(8);
    if(f[0]=="levels.rpf:955:204")name="Dinghy • boat";
    var category=path.Contains("metaped")?"Postavy":path.Contains("vehicles_boat")?"Lodě":path.Contains("/vehicles/")?"Auta":path.Contains("/furniture/")?"Nábytek":"Modely";
    models.Add(new[]{f[0],category,name,path});
   }
  }
  if(models.Count+2!=ModelCount)throw new InvalidDataException("Neúplný katalog modelů. Zkontroluj verzi herních souborů.");
  // Keep the shipped TSV conventions (CRLF for models, LF for clips).
  using(var dest=new StreamWriter(output,false){NewLine="\r\n"}){
   foreach(var key in new[]{"mandy","vicki"})
    dest.WriteLine(key+"\tPostavy\t"+(key=="mandy"?"Mandy":"Viki")+" • cs_"+key+"\tHerní sada • přibližné barvy a účes\tPostavy");
   foreach(string id in FirstModels){
    string key="levels.rpf:"+id;
    var model=models.Find(row=>row[0]==key);
    if(model==null)throw new InvalidDataException("Chybí model "+key);
    WriteRow(dest,model,true);
    models.Remove(model);
   }
   foreach(var row in models.OrderBy(x=>x[2].ToLowerInvariant(),StringComparer.Ordinal)){
    cancel.ThrowIfCancellationRequested();
    WriteRow(dest,row,true);
   }
  }
 }

 static void WriteClips(string raw,string output,CancellationToken cancel){
  var first=new HashSet<string>(FirstClips.Select(pair=>pair[0]));
  var featured=new Dictionary<string,string[]>();
  var ids=new HashSet<string>();
  foreach(var row in Rows(raw,6,cancel)){
   if(!ids.Add(row[0])||row[0].StartsWith("vise:",StringComparison.Ordinal))
    throw new InvalidDataException("Duplicitní nebo vyhrazený klip "+row[0]);
   if(first.Contains(row[0]))featured.Add(row[0],row);
  }
  if(ids.Count+2!=ClipCount||featured.Count!=FirstClips.Length)
   throw new InvalidDataException("Neúplný katalog animací. Zkontroluj verzi herních souborů.");
  using(var dest=new StreamWriter(output,false){NewLine="\n"}){
   foreach(var pair in FirstClips)WriteRow(dest,featured[pair[0]],false,pair[1]);
   foreach(var row in Rows(raw,6,cancel))
    if(!first.Contains(row[0]))WriteRow(dest,row,false);
   foreach(var name in new[]{"hc_sit","hc_rise"})
    dest.WriteLine("vise:"+name+"\tVISE / Blender / hc_motion85\t"+name+"\t3.600\t109\t8\tVISE / Blender");
  }
 }

 static void WriteRow(StreamWriter writer,string[] row,bool model,string label=null){
  string category=Item.Classify(row[2]+" "+row[1]+" "+(model?row[3]:""),model);
  if(label!=null)row[2]=label+" • "+row[2];
  writer.WriteLine(string.Join("\t",row)+"\t"+category);
 }
}
