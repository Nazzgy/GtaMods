using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

sealed class BagSkin {
 internal readonly string Key,Model,Title,Id,Label;
 BagSkin(string[] f){Key=f[0];Model=f[1];Title=f[2];Id=f[3];Label=f[4];}
 public override string ToString(){return Label;}
 internal string Command {get{return "world "+Key+" "+Id;}}
 internal string Cache {get{return Path.Combine(StudioPaths.Root,"Local","BagThumbs-v1",Model+"_"+Id+".png");}}
 string Choice {get{return Path.Combine(StudioPaths.Root,"Local","BagChoices",Model+".txt");}}
 internal static readonly BagSkin[] All=Read();
 static BagSkin[] Read(){
  var list=new List<BagSkin>();
  using(var reader=new StreamReader(typeof(BagSkin).Assembly.GetManifestResourceStream("BagCatalog.tsv"))){
   string line;
   while((line=reader.ReadLine())!=null)list.Add(new BagSkin(line.Split('\t')));
  }
  return list.ToArray();
 }
 internal static BagSkin Selected(BagSkin[] skins){
  if(skins.Length==0)return null;
  if(skins.Length>1){
   try{
    if(File.Exists(skins[0].Choice)){
     var id=File.ReadAllText(skins[0].Choice).Trim();
     return skins.FirstOrDefault(b=>b.Id==id)??skins[0];
    }
   }catch(IOException){}catch(UnauthorizedAccessException){}
  }
  return skins[0];
 }
 internal bool Choose(){
  try{
   Directory.CreateDirectory(Path.GetDirectoryName(Choice));
   File.WriteAllText(Choice,Id);
   return true;
  }catch(IOException){return false;}catch(UnauthorizedAccessException){return false;}
 }
}
