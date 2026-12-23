using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text.RegularExpressions;

sealed class GarageCatalog {
 public sealed class Car {
  public string Key,Title;
  public Item Body;
  public bool Spawnable,Bike;
  public readonly List<Piece> BikeParts=new List<Piece>();
  public readonly Dictionary<string,Piece> ShopMeshes=new Dictionary<string,Piece>();
  public string Hash;
  public readonly Dictionary<string,string> Versions=new Dictionary<string,string>{{"-","Sériová verze"}};
  public readonly List<string> Order=new List<string>();
  public readonly HashSet<string> Options=new HashSet<string>();
  public readonly HashSet<string> Classes=new HashSet<string>();
  public readonly List<string> Audio=new List<string>();
  public readonly List<Piece> Parts=new List<Piece>();
  public override string ToString(){return Title;}
 }
 public sealed class Piece {
  public string Key,Category,Label,Anchor,Zone,GameId;
  public Item Mesh;
  public Item[] Alternatives;
 }
 public Item Rim,Tyre;
 public readonly List<Piece> Wheels=new List<Piece>();
 public readonly HashSet<string> Paints=new HashSet<string>();
 public readonly List<Car> Cars=new List<Car>();
 public readonly Dictionary<string,string> Names=new Dictionary<string,string>();
 public readonly Dictionary<string,string> Slots=new Dictionary<string,string>();
 public readonly Dictionary<string,string> Vehicles=new Dictionary<string,string>();
 static readonly Regex Lod=new Regex("_(hi|mid)$");
 static readonly Regex ModelId=new Regex(@"\Alevels\.rpf:[0-9]+:[0-9]+\z");
 static string Canonical(Item i){return Lod.Replace(i.Name.ToLowerInvariant(),"");}
 static int Rank(Item i){return i.Name.EndsWith("_hi",StringComparison.OrdinalIgnoreCase)?2:i.Name.EndsWith("_mid",StringComparison.OrdinalIgnoreCase)?0:1;}
 static readonly Regex AudioPart=new Regex(@"(?:^|[\W_])(?:audio|speakers?|speakermount|subwoofers?|woofers?|stereo|amplifiers?|hifi)(?:[\W_]|$)",RegexOptions.IgnoreCase|RegexOptions.CultureInvariant);

 // Zones group previews for browsing. Only known mounting points set Anchor.
 static string Category(string label,out string zone,out string mount){
  mount=null;
  zone="body";
  if(AudioPart.IsMatch(label)){
   zone=label.StartsWith("roof_")?"roof":"cabin";
   return "Audio";
  }
  var tokens=label.Split('_');
  string prefix=tokens[0],sub=tokens.Length>1?tokens[1]:"";
  bool bracket=label.Contains("_mnt_")||label.Contains("_mount");
  if(label.EndsWith("_dmg"))return "Poškozené díly";
  if(prefix=="dre"||prefix=="whaletail")prefix=sub;
  if(prefix=="body"&&label.Contains("_bumf"))prefix="bumf";
  if(label.Contains("_sirens_")||prefix=="siren"||prefix=="sirens"||prefix=="lightbar"){
   zone="lights";return "Majáky a sirény";
  }
  if(label.Contains("_lightmount")||label.Contains("_lightbar")||label.Contains("_lights_")||
     bracket&&(label.Contains("_spot_")||label.Contains("_bar_")||label.Contains("_light_"))){
   zone="lights";return bracket?"Držáky světel":"Přídavná světla";
  }
  switch(prefix){
   case "bumf":case "bumpf":case "bumfaccess":case "bumper":
    if(prefix=="bumper"&&sub=="r")goto case "bumr";
    zone="front";return sub=="canards"?"Boční křidélka":"Přední nárazníky";
   case "bullbar":zone="front";mount="bullbar_attach";return "Ochranné rámy";
   case "splitter":case "canard":zone="front";return "Přední splittery";
   case "grill":case "grille":zone="front";return "Masky chladiče";
   case "nose":case "plough1":zone="front";return "Přední výbava";
   case "windshield":case "windscreen":case "windsceen":case "wind":zone="front";return "Čelní skla a štíty";
   case "bonnet":case "hood":zone="front";if(tokens[0]==prefix)mount="bonnet";return "Kapoty";
   case "skidplate":case "sumpguard":zone="front";return "Kryty podvozku";
   case "bumr":case "bumpr":case "bmpr1":case "bumraccess":zone="rear";return label.Contains("_dangle")?"Úchyty nárazníku":"Zadní nárazníky";
   case "spoiler":case "spolier":zone="rear";mount="mod_spoiler_attach";return "Spoilery";
   case "diffuser":zone="rear";return "Difuzory";
   case "wheeliebar":zone="rear";return "Opěrná kolečka";
   case "drag":zone="rear";return "Brzdicí padáky";
   case "exhaust":case "exhausts":case "exhuast":case "exhaust1":case "exh":case "mod":case "front":
    zone=prefix=="front"?"front":"rear";return "Výfuky";
   case "boot":case "bootmesh":case "bootaccess":zone="rear";return "Víka kufru";
   case "towing":case "towbar":case "towbed":case "dangle":zone="rear";return "Tažná zařízení";
   case "tb":case "pickup":case "flatbed":case "bed":case "truckbed":case "cargobed":case "tonneau":
    zone="rear";return prefix=="tb"&&sub=="acc"?"Doplňky korby":"Korby a kryty";
   case "rear":case "rearbox":case "sissybar":case "deliverybag":case "storage":case "wooden":case "bike":
    zone="rear";return "Zadní výbava";
   case "plate":case "nplate":case "platemount":case "platedirt":
    zone=sub=="f"?"front":"rear";return "Poznávací značky";
   case "intake":case "intakes":case "scoop":case "snorkel":
    zone="engine";
    if(tokens[0]=="intake")mount="mod_intake_attach";
    if(prefix=="snorkel")return "Zvýšené sání";
    return label.Contains("_filter")?"Vzduchové filtry":"Sání";
   case "induction":zone="engine";return label.Contains("_blower_")?"Kompresory":label.Contains("_carb_")?"Karburátory":"Přeplňování";
   case "fuel":zone="engine";return "Palivové nádrže";
   case "engine":case "alt":case "outboard":zone="engine";return "Motor";
   case "roof":case "roofracks":case "roofrack":case "roofext":case "roofaccess":
    zone="roof";
    if(sub=="scoop")return "Střešní sání";
    if(sub=="att")return bracket?"Střešní úchyty":"Střešní doplňky";
    return sub=="utilityrack"||prefix.StartsWith("roofrack")?"Střešní nosiče":"Střecha";
   case "aerial":case "antennaset1":case "radar":zone="roof";return "Antény a radary";
   case "adboard":case "aicon":case "rotor":zone="roof";return "Střešní výbava";
   case "headlights":case "headlightcase":case "headlightdirt":case "rearlightdirt":case "reflector":
    zone="lights";return "Světlomety a odrazky";
   case "lights":case "whiplight":case "light":case "bar":case "cmn":
    zone="lights";return bracket?"Držáky světel":"Přídavná světla";
   case "pol":case "police":case "emg":
    if(label.Contains("light")||sub=="siren"){zone="lights";return "Policejní světla";}
    zone=sub=="aerial"?"roof":"cabin";return "Policejní výbava";
   case "int":case "interior":case "taxi":case "lux":case "cargo":case "armrest":case "centerconsole":
    zone="cabin";return sub=="pol"?"Policejní výbava":sub=="cage"?"Ochranné klece":"Interiér";
   case "seat":case "seats":zone="cabin";return "Sedadla";
   case "dash":case "steering":case "handlebars":case "handguard":case "handguards":
    zone="cabin";return prefix.StartsWith("handguard")?"Chrániče rukou":"Řízení";
   case "sunshade":zone="cabin";return "Sluneční clony";
   case "wheel":case "wheels":case "tyre":case "rim":case "spare":case "sparewheel":zone="wheels";return "Kola";
   case "forks":case "fork":case "caliper":case "sprocket":
    zone="wheels";return label.Contains("caliper")?"Brzdové třmeny":prefix=="sprocket"?"Rozety":"Vidlice";
   case "curbfeeler":zone="wheels";return "Indikátory obrubníku";
   case "mudflap":case "mudguard":case "wing":case "fender":case "arches":case "archl":case "offr":return "Blatníky a lemy";
   case "skirt":case "skirts":return "Boční prahy";
   case "fairing":return "Kapotáž";
   case "space":case "frame":case "chassis":return "Rámy a podvozky";
   case "body":return "Rozšíření karoserie";
   case "stepplate1":case "sidestep":case "nerfguards":return "Nášlapy";
   case "mirror":return "Zrcátka";
   case "door":case "cargodoor":case "dsidedoor1":case "dsidedoor2":case "psidedoor1":case "psidedoor2":return "Dveře";
   case "opaque":case "block":case "windowless":return "Okna";
   case "armor":return "Pancéřování";
   case "plaque":mount="mod_plaque_attach";return "Štítky";
   case "callsign":case "sign":case "oceanbeach":case "watsonbay":case "racenumber":case "banner":case "hospitalsticker":return "Polepy a označení";
   case "turret":case "gun":case "weap":case "weapon":case "harpoons":case "shorad":return "Speciální výzbroj";
   case "base":case "rescuehoist":case "ropebase":case "cable":case "ladder2":case "walkway":case "gangway":
   case "crop":case "whaletank":case "float":case "proxy":case "mis":return "Pracovní výbava";
   case "cylinder":case "cylinderboom":case "stick":case "claw":case "boom":case "bucket":return "Hydraulika a ramena";
   case "rusty":case "worn":case "tarnished":case "ducttape":return "Opotřebení";
   default:return label.EndsWith("_overlay")?"Opotřebení":"Karoserie";
  }
 }
 static IEnumerable<string[]> Rows(string runner,string file){
  if(String.IsNullOrEmpty(runner))yield break;
  var path=Path.Combine(runner,"mods","Kerosene",file);
  if(!File.Exists(path))yield break;
  foreach(string line in File.ReadLines(path))if(line.Length>0&&line[0]!='#')yield return line.Split('|');
 }
 internal static string PartId(string key){
  // Kerosene indexes purchasable items by the canonical drawable name, without LOD.
  unchecked{
   uint h=0;
   foreach(char ch in key.ToLowerInvariant()){h+=ch;h+=h<<10;h^=h>>6;}
   h+=h<<3;h^=h>>11;h+=h<<15;
   return h.ToString("X8");
  }
 }
 static bool RoadModel(string key,Item item){
  string archive=Path.GetFileName(item.Path??"").ToLowerInvariant();
  if(Regex.IsMatch(archive,@"^vehicles_(flyers|trains|trailers|boats_.*)\.rpf$"))return false;
  return !Regex.IsMatch(key,@"(_dmg|_frag|trailer)$|^(trailer.*|muckspreader|sprayer|spreader|crake|polmav|cargobob|coastguard|lazer|valkyrie|voyager|wheelchair|mobilityscooter)$");
 }
 public GarageCatalog(IEnumerable<Item> items,string runner){
  var levels=items.Where(i=>i.Group=="Auta"&&ModelId.IsMatch(i.Id)&&!String.IsNullOrEmpty(i.Name))
   .GroupBy(Canonical).ToDictionary(g=>g.Key,g=>g.OrderByDescending(Rank).ToArray());
  var models=levels.ToDictionary(g=>g.Key,g=>g.Value[0]);
  models.TryGetValue("rim_muscle_001",out Rim);
  models.TryGetValue("tyre_car_001",out Tyre);
  var groups=new Dictionary<string,List<string>>();
  var titles=new Dictionary<string,string>();
  var vehicles=Rows(runner,"vehicles.txt").ToList();
  foreach(var v in vehicles){
   if(v.Length<2)continue;
   string key=v[1].ToLowerInvariant();
   if(!groups.ContainsKey(key))groups.Add(key,new List<string>());
   groups[key].Add(v[0]);
   if(v.Length>3&&v[3].StartsWith("title="))titles[key]=v[3].Substring(6).Split(';')[0];
   if(v.Length>2&&v[2].StartsWith("0x"))Vehicles[v[2].Substring(2).ToUpperInvariant()]=titles.ContainsKey(key)?titles[key]:key;
  }
  var parts=Rows(runner,"vehicle_parts.txt").ToList();
  foreach(var v in parts){
   if(v.Length>=4&&v[0]=="S")Slots[v[1]]=v[3];
   if(v.Length>=3&&v[0]=="P")Names[v[1]]=v[2];
  }
  foreach(var pair in Names)
   if(Regex.IsMatch(pair.Value,@"^Paint \d+$")&&Regex.IsMatch(pair.Key,"^[A-F0-9]{8}$"))Paints.Add(pair.Key);
  var cars=new Dictionary<string,Car>();
  foreach(var row in models){
   string key=row.Key;
   if(!RoadModel(key,row.Value))continue;
   if(!groups.ContainsKey(key)&&(groups.Count!=0||!Regex.IsMatch(key,"^[a-z][a-z0-9]+$")))continue;
   string name;
   if(!titles.TryGetValue(key,out name))name=Char.ToUpperInvariant(key[0])+key.Substring(1);
   cars[key]=new Car{Key=key,Title=name,Body=row.Value};
  }
  // These are browsing collections, not game compatibility declarations.
  var low=new HashSet<string>("buccaneer chino devanity emperor hermes impaler6 lowline primo slamvan tulip willard".Split(' '));
  var luxury=new HashSet<string>("astron baller2 baller8 cavalcade3 dubsta jubilee paragon raiden reblagts schafter3 schafters tailgater2 toros vstr windsor2 xls".Split(' '));
  foreach(var car in cars.Values){
   if(groups.ContainsKey(car.Key))car.Classes.UnionWith(groups[car.Key]);
   else{
    string folder=Path.GetFileNameWithoutExtension(car.Body.Path).Replace("vehicles_","").Replace("cars_","").Replace('_',' ');
    car.Classes.Add(folder.Length>0?Char.ToUpperInvariant(folder[0])+folder.Substring(1):"Ostatní");
   }
   string archive=Path.GetFileName(car.Body.Path??"").ToLowerInvariant();
   car.Bike=archive=="vehicles_motorbikes.rpf"||archive=="vehicles_bicycles-scooters-mobility.rpf";
   car.Spawnable=!car.Bike&&groups.ContainsKey(car.Key)&&!car.Classes.Overlaps(new[]{"Boats","Trailers & Trains","Planes","Helicopters","Motorcycles & Bicycles"});
   if(low.Contains(car.Key))car.Classes.Add("Lowrider");
   if(luxury.Contains(car.Key))car.Classes.Add("Luxury");
  }
  foreach(var v in vehicles){
   Car car;
   if(v.Length<4||!cars.TryGetValue(v[1],out car))continue;
   if(Regex.IsMatch(v[2],@"^0x[A-Fa-f0-9]{16}$"))car.Hash=v[2].Substring(2).ToUpperInvariant();
   if(!v[3].StartsWith("name="))continue;
   var spec=v[3].Substring(5).Split(new[]{";presets="},StringSplitOptions.None);
   if(spec.Length!=2)continue;
   foreach(Match m in Regex.Matches(spec[1],@"0x([0-9A-Fa-f]{8})")){
    string id=m.Groups[1].Value.ToUpperInvariant();
    car.Versions[id]=spec[0]+" · "+id;
    car.Classes.Add("Unikátní verze");
   }
  }
  foreach(var v in parts){
   Car car;
   if(v.Length<5||v[0]!="K"||!cars.TryGetValue(v[1],out car))continue;
   foreach(string id in v[4].Split(',')){
    if(!Regex.IsMatch(id,"^[A-F0-9]{8}$")||car.Versions.ContainsKey(id))continue;
    car.Versions[id]=(v[3]==""?"Sada "+v[2]:v[3])+" · "+id;
   }
  }
  foreach(var v in Rows(runner,"vehicle_model_parts.txt")){
   Car car;
   if(v.Length!=2||!cars.TryGetValue(v[0],out car))continue;
   foreach(var raw in v[1].Split(',')){
    string id=raw.PadLeft(8,'0').ToUpperInvariant(),name;
    if(!Regex.IsMatch(id,"^[A-F0-9]{8}$"))continue;
    if(car.Options.Add(id))car.Order.Add(id);
    if(!Names.TryGetValue(id,out name))continue;
    if(AudioPart.IsMatch(name)){
     car.Classes.Add("Audio · reproduktory");car.Audio.Add(name+"  ·  "+id);
    }
   }
  }
  foreach(var row in models.OrderBy(p=>p.Key)){
   string key=row.Key;
   if(Regex.IsMatch(key,@"^(rim|tyre)_(motorbike|bicycle)_")&&(row.Value.Path??"").EndsWith("vehicles_wheels.rpf",StringComparison.OrdinalIgnoreCase)){
    string itemId=PartId(key);
    bool isRim=key.StartsWith("rim_");
    var bikeWheel=new Piece{Key=key,Label=key.Replace('_',' '),Mesh=row.Value,GameId=itemId,
     Alternatives=levels[key].Skip(1).Where(i=>i.Path==row.Value.Path&&Rank(i)<Rank(row.Value)).ToArray(),
     Category=isRim?"Rims":"Tyres",Anchor=isRim?"@rim":"@tyre",Zone="wheels"};
    foreach(var bike in cars.Values.Where(c=>c.Bike&&c.Options.Contains(itemId)))bike.BikeParts.Add(bikeWheel);
    continue;
   }
   if(Regex.IsMatch(key,@"^(rim_(donk|muscle|street|race|highend|offroad|lowrider|retro|hotrod|uni_([0-9]{2}_(alloy|sports|suv|classic)|steel)|serv911|truck|misc)|tyre_(car|drift|offroad|muscle|lowrider|race|truck|lowprofile|lowprofile2))_[0-9]+$")&&
      (row.Value.Path??"").EndsWith("vehicles_wheels.rpf",StringComparison.OrdinalIgnoreCase)){
    bool rim=key.StartsWith("rim_");
    string series=key.Substring(4,key.LastIndexOf('_')-4).Trim('_').Replace('_',' ');
    Wheels.Add(new Piece{Key=key,Label=key.Substring(key.IndexOf('_')+1).Replace('_',' '),
     Mesh=row.Value,Alternatives=levels[key].Skip(1).Where(i=>i.Path==row.Value.Path&&Rank(i)<Rank(row.Value)).ToArray(),
     Category=rim?"Disky · "+series:"Pneumatiky",Anchor=rim?"@rim":"@tyre",Zone="wheels"});
    continue;
   }
   if(cars.ContainsKey(key)||key.EndsWith("_dmg")||key.EndsWith("_frag")||key.Contains("_dmg_")||key.Contains("batchlod"))continue;
   for(int end=key.LastIndexOf('_');end>0;end=key.LastIndexOf('_',end-1)){
    Car car;
    if(!cars.TryGetValue(key.Substring(0,end),out car))continue;
    string label=key.Substring(end+1),anchor,zone;
    string category=Category(label,out zone,out anchor);
    if(category=="Audio")car.Classes.Add("Audio · reproduktory");
    // Match the exact model and archive, never another car's similarly named part.
    var primary=row.Value;
    var alternatives=levels[key].Skip(1).Where(i=>i.Id!=primary.Id&&Rank(i)<Rank(primary)
      &&String.Equals(i.Path,primary.Path,StringComparison.OrdinalIgnoreCase)).ToArray();
    car.Parts.Add(new Piece{Key=key,Label=label.Replace('_',' '),Mesh=primary,Alternatives=alternatives,
      Category=category,Anchor=anchor,Zone=zone});
    break;
   }
  }
  Cars.AddRange(cars.Values.Where(c=>c.Parts.Count>0||groups.ContainsKey(c.Key)).OrderBy(c=>c.Title));
  foreach(var piece in Wheels.Concat(Cars.SelectMany(c=>c.Parts)))piece.GameId=PartId(piece.Key);
  foreach(var car in Cars){
   car.BikeParts.Sort((a,b)=>car.Order.IndexOf(a.GameId).CompareTo(car.Order.IndexOf(b.GameId)));
   foreach(var piece in car.Parts.Concat(car.Bike?car.BikeParts:Wheels)){
    if(car.Options.Contains(piece.GameId))car.ShopMeshes[piece.GameId]=piece;
   }
  }
 }
}
