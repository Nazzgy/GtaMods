using System;
using System.IO;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;

class Item {
 public string Id,Name,Path,Category,Group;
 public string Key{get{return (Name+" "+Path+" "+Group).ToLowerInvariant();}}
 public bool Match(string t){return (Category=="Zatčení"&&Label.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0)||Name.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0||Id.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0||Path.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0||(Group!=null&&Group.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0);}
 static string Dedup(Dictionary<string,string> cache,string value){string v;if(cache.TryGetValue(value,out v))return v;cache.Add(value,value);return value;}
 public bool Model;
 public string Display {get{return (Label.Length==0?"":Label+" · ")+Name.Replace('_',' ');}}
 public string Info {get{return (Trio?"Trojice  ·  ":Partner!=null?"Dvojice  ·  ":"")+Category+"    ·    "+Id;}}
 public static string Classify(string value,bool model){
  var s=value.ToLowerInvariant();
  if(s.Contains("hc_motion85"))return "VISE / Blender";
  if(s.Contains("beachchair")||s.Contains("sunbed")||s.Contains("lounger"))return "Spánek a leh";
  if(s.Contains("vehicles@car@"))return "Auta";
  if(s.Contains("vehicles@boat@"))return "Lodě a voda";
  if(s.Contains("metaped")||s.Contains("cs_mandy")||s.Contains("cs_vicki"))return "Postavy";
  foreach(var pair in Groups)foreach(var token in pair.Value)if(s.Contains(token))return pair.Key;
  return model?"Další modely":"Ostatní";
 }
 static Dictionary<string,string[]> Groups=new Dictionary<string,string[]>{
 {"Lodě a voda",new[]{"boat","watercraft","dinghy","yacht","jetski","seashark","sail","vessel","marine","kajak","kayak","sloep","pwc_","submarine","lode","lodě"}},
 {"Letadla",new[]{"helicop","heli_","plane","aircraft","airplane","jetpack","parachut"}},
 {"Motorky a kola",new[]{"bike","bicycle","cycle","moto","scooter","quad_"}},
 {"Auta",new[]{"vehic","@veh","veh_","car_","@car@","driving","automobile","truck","van_","garage","parked","passenger","sedan","convertible","cars","auto","auta","drive_"}},
 {"Spánek a leh",new[]{"sleep","lying","laying","bed_","@bed","loung","nap_","sofa","couch","recline"}},
 {"Sezení",new[]{"@sit@","sit_","chair","seated","stool","bench","seat_","sitting"}},
 {"Sport",new[]{"gym","sport","tennis","golf","baseball","yoga","basketball","surf","swim","workout","fitness","exercise","boxing"}},
 {"Tanec a hudba",new[]{"dance","dancing","music","guitar","band_","singer","piano","dj_"}},
 {"Jídlo a pití",new[]{"food","eating","eat_","drink","bar_","kitchen","cook","restaurant","cafe","beer"}},
 {"Telefon",new[]{"phone","selfie","tablet","texting","mobile"}},
 {"Policie a pouta",new[]{"police","arrest","cuff","cop_","custody","jail","prison","surrender","hostage"}},
 {"Boj a zbraně",new[]{"combat","melee","fight","gun","weapon","rifle","pistol","shoot","kick","punch","aim_","reload","attack"}},
 {"Pohyb",new[]{"loco","walk","sprint","jump","climb","vault","running","swimming","stair","crawl","run_"}},
 {"Zvířata",new[]{"animal","dog_","@dog","bird_","horse","alligator","shark","wildlife","cat_"}},
 {"Aktivity",new[]{"activity","activit","interaction","prop_","world_human","carry","pickup","work","fish","smoke","clean","tool","shop","machine","chore","repair","sport","world@","job_"}},
 {"Gesta a postoj",new[]{"gesture","greet","idle","standing","stand_","lean","conversation","reaction","chat","wave_"}},
 {"Postavy",new[]{"ped_","cs_","charact","people","human","person","clothing","face_","outfit"}},
 {"Prostředí",new[]{"building","interior","exterior","landscape","trees","tree_","wall","floor","house","ambient","street"}}
 };
 public static List<Item> Load(string file,bool model,CancellationToken cancel=default(CancellationToken)) {
  var rows=new List<Item>();var cache=new Dictionary<string,string>();
  if(!File.Exists(file))return rows;
  foreach(string line in File.ReadLines(file)){
   cancel.ThrowIfCancellationRequested();
   var a=line.Split('\t');
   if(a.Length<3||!Safe(a[0]))continue;
   string category=a.Length>=(model?5:7)?a[model?4:6]:Classify(a[2]+" "+a[1],model);
   if(!model&&(a[1].Contains("@arrest")||a[2].Contains("arrest")||a[1].Contains("@surrender")||a[1].Contains("cuffed")||a[1].Contains("@handcuffs")))category="Zatčení";
   double secs;int ticks=!model&&a.Length>3&&double.TryParse(a[3],NumberStyles.Float,CultureInfo.InvariantCulture,out secs)&&secs>0&&secs<=150?(int)Math.Round(secs*24):0;
   rows.Add(new Item{Ticks=ticks,Id=a[0],Name=string.IsNullOrWhiteSpace(a[2])?a[1]:a[2],Model=model,Path=Dedup(cache,model&&a.Length>3?a[3]:a[1]),Group=model?Dedup(cache,a[1]):null,Category=Dedup(cache,category)});
  }
  if(!model)Link(rows);return rows;
 }
 public static bool Safe(string id){return id.Length>0&&id.Length<180&&id.All(c=>char.IsLetterOrDigit(c)||":._@-".Contains(c));}

 public Item Partner,Helper,Officer;
 public Item Primary {get{return Officer??(Second?Partner:this);}}
 public bool Trio {get{return Primary.Helper!=null;}}
 public bool Grouped {get{return Partner!=null||Officer!=null;}}
 public int Rank {get{
  if(Name.StartsWith("stand_arrest_"))return 0;
  if(Trio)return 1;
  if(Name.StartsWith("prone_arrest_"))return 2;
  if(Path.Contains("@handsup@"))return 3;
  return 4;
 }}
 public string Label {get{
  if(Category!="Zatčení")return "";
  if(Rank==0)return "Ve stoje";
  if(Trio)return "Dvě policistky na zemi";
  if(Rank==2)return "Na zemi";
  if(Rank==3)return "Ruce nahoru";
  return "";
 }}
 public bool Second;
 public int Ticks;
 public static void Link(List<Item> list){
  var names=new Dictionary<string,Item>(StringComparer.OrdinalIgnoreCase);
  foreach(var x in list){
   int i=x.Id.LastIndexOf(':');if(i<1||x.Model||x.Ticks<2)continue;
   string key=x.Id.Substring(0,i)+"|"+x.Path+"|"+x.Name;
   if(names.ContainsKey(key))names[key]=null;else names.Add(key,x);
  }
  var suffixes=new[]{new[]{"_att","_vic"},new[]{"_perp","_victim"},new[]{"_ped1","_ped2"},new[]{"_ped_01","_ped_02"},new[]{"_att","_def"},new[]{"","_vtm"}};
  foreach(var row in names){
   var item=row.Value;if(item==null||item.Partner!=null)continue;
   foreach(var pair in suffixes){
    if(!item.Name.EndsWith(pair[0],StringComparison.OrdinalIgnoreCase))continue;
    string key=row.Key.Substring(0,row.Key.Length-pair[0].Length)+pair[1];Item other;
    if(names.TryGetValue(key,out other)&&other!=null&&other!=item&&other.Partner==null&&other.Ticks==item.Ticks){
     item.Partner=other;other.Partner=item;other.Second=true;
     if(item.Name.EndsWith("double_arrest_v1_att")){
      Item helper;
      if(names.TryGetValue(row.Key.Substring(0,row.Key.Length-3)+"ally",out helper)&&helper!=null&&helper.Ticks==item.Ticks){
       item.Helper=helper;helper.Officer=item;
      }
     }
     break;
    }
   }
  }
 }
}
