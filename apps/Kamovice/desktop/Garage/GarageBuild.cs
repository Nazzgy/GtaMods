using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Media3D;

sealed partial class GarageController {

 static readonly HashSet<string> PaintSlots=new HashSet<string>{"FDB508CB","96853611","5A3D8325","32A87BF6"};
 static readonly HashSet<string> InvalidVersions=new HashSet<string>{"526BC3A0","6459677B","691E2C3B"};
 readonly Dictionary<string,string> knownSlots=new Dictionary<string,string>();
 readonly Dictionary<string,string> colors=new Dictionary<string,string>();
 readonly List<string> selected=new List<string>();
 string[] batchIds=new string[0];
 bool building,pendingBuild;
 int batch;
 Model3DGroup wheels,baseBody;
 CancellationTokenSource paintRequest;
 string previewColor;
 async void RefreshPaint(){
  if(baseBody==null)return;
  string id=selected.FirstOrDefault(i=>IsPaint(i)&&knownSlots[i]=="FDB508CB");
  string color=trial??(id==null?null:colors[id]);
  if(previewColor==color)return;
  var token=Renew(ref paintRequest);
  previewColor=color;
  if(color==null){body=baseBody;ShowBody();return;}
  try{
   var mesh=await reader.Load(target.Body,token,false,color);token.ThrowIfCancellationRequested();
   body=mesh;ShowBody();
  }catch(Exception ex){
   if(!token.IsCancellationRequested){previewColor=null;body=baseBody;ShowBody();Txt("BuildStatus").Text="Lak se nepodařilo zobrazit. "+ex.Message;}
  }
 }
 sealed class VersionChoice {
  public string Key{get;set;}
  public string Value{get;set;}
  public override string ToString(){return Value;}
 }
 static readonly string[] Hubs={"wheel_lf","wheel_rf","wheel_lr","wheel_rr"};
 async Task PrepareWheels(Dictionary<string,Matrix3D> points,CancellationToken cancel){
  if(wheels!=null||catalog.Tyre==null||catalog.Rim==null||!Hubs.All(points.ContainsKey)||!target.Spawnable)return;
  try{
   var tyre=await reader.Load(catalog.Tyre,cancel);cancel.ThrowIfCancellationRequested();
   var rim=await reader.Load(catalog.Rim,cancel);cancel.ThrowIfCancellationRequested();
   wheels=new Model3DGroup();wheels.Children.Add(tyre);wheels.Children.Add(rim);wheels.Freeze();
  }catch(IOException){return;}catch(InvalidDataException){return;}
 }
 bool HasWheels(Dictionary<string,Matrix3D> points){
  return wheels!=null&&target.Spawnable&&points!=null&&Hubs.All(points.ContainsKey);
 }
 void AddWheels(Model3DGroup composite){
  if(!HasWheels(mounts))return;
  var pair=new Model3DGroup();
  int index=0;
  foreach(string key in new[]{"@tyre","@rim"}){
   Fit fit;
   pair.Children.Add(fitted.TryGetValue(key,out fit)&&(!building||selected.Contains(fit.Piece.GameId))?fit.Model:wheels.Children[index]);
   index++;
  }
  pair.Freeze();
  // Relative hub spacing supplies an approximate radius when the game build is offline.
  double scale=Math.Min(.61,Math.Abs(mounts["wheel_rf"].OffsetX-mounts["wheel_lf"].OffsetX)*.27);
  foreach(string key in Hubs){
   var matrix=mounts[key];
   // Shared car rims face the negative local X axis.
   matrix.ScalePrepend(new Vector3D(matrix.OffsetX>0?-scale:scale,scale,scale));
   var wheel=new Model3DGroup{Transform=new MatrixTransform3D(matrix)};
   wheel.Children.Add(pair);composite.Children.Add(wheel);
  }
 }
 void InitBuild(){
  ReadPaintCache();
  Btn("Build").Click+=(s,e)=>Configure(null);
  Btn("ReadPalette").Click+=(s,e)=>BuildRequest(false,true);
  InitShop();
  Box("Version").SelectionChanged+=(s,e)=>{if(building&&!changingShop)BuildNote();};
  Btn("BackBatch").Click+=(s,e)=>{batch--;Options();};
  Btn("NextBatch").Click+=(s,e)=>{batch++;Options();};
  Btn("Spawn").Click+=(s,e)=>BuildRequest(true);
  Btn("Inspect").Click+=(s,e)=>BuildRequest(false);
  Select(Btn("Spawn"),true);
 }
 void Configure(string key){
   zone=key;panelOpen=true;
   Renew(ref pieceRequest);
   if(tilesRequest!=null)tilesRequest.Cancel();
   liveMode=false;building=true;Choose(false);
   Get<Grid>("StudioView").Visibility=Visibility.Visible;
   Get<Grid>("GameView").Visibility=Visibility.Collapsed;
   Select(Btn("Workshop"),false);Select(Btn("Live"),false);
   Txt("Intro").Text="Vyber výbavu a vytvoř vůz ve hře";
   NavigateShop(key);UpdateBuild();ShowBody();
 }
 void UpdateBuild(){
  Select(Btn("Build"),building);
  LayoutPanel();
  foreach(string key in new[]{"Donor","Whole","Alone","Clear"})Btn(key).Visibility=building?Visibility.Collapsed:Visibility.Visible;
  if(target==null)return;
  if(building){Options();BuildNote();}
  else if(!liveMode)ShowBody();
 }
 string OptionTitle(string id){return NameOf(catalog.Names,id);}
 bool MatchFinish(string id){
  int finish=Box("Finish").SelectedIndex;
  if(finish<=0)return true;
  if(!IsPaint(id))return false;
  string slot=knownSlots[id];
  return finish==1?slot=="FDB508CB":finish==2?slot=="96853611"||slot=="32A87BF6":slot=="5A3D8325";
 }
 string Version{get{return Box("Version").SelectedValue as string??"-";}}
 IEnumerable<string> BuildLines(){
  yield return "@preset "+Version;
  foreach(string id in selected)yield return "@item "+id;
 }
 void ResetBuild(string[] setup){
  selected.Clear();batch=0;changingShop=true;
  Box("Version").ItemsSource=target.Versions.Where(v=>!InvalidVersions.Contains(v.Key)).OrderBy(v=>v.Key=="-"?0:1).Select(v=>new VersionChoice{Key=v.Key,Value=VersionLabel(v.Key,v.Value)}).ToList();
  Box("Version").SelectedValue="-";
  if(setup!=null){
   foreach(string line in setup){
    if(line.StartsWith("@preset ")&&target.Versions.ContainsKey(line.Substring(8))&&!InvalidVersions.Contains(line.Substring(8)))Box("Version").SelectedValue=line.Substring(8);
    if(line.StartsWith("@item ")){
     string id=line.Substring(6);
     if((target.Options.Contains(id)||catalog.Paints.Contains(id))&&!selected.Contains(id)&&selected.Count<16)selected.Add(id);
    }
   }
  }
  changingShop=false;
  IndexShop();
  if(building)NavigateShop(department);
 }
 bool IsPaint(string id){return knownSlots.ContainsKey(id)&&PaintSlots.Contains(knownSlots[id])&&colors.ContainsKey(id);}
 bool Eligible(string id){return target.Options.Contains(id)||(catalog.Paints.Contains(id)&&IsPaint(id));}
 void Toggle(string id,bool add){
  if(add){
   if(!Eligible(id)){Txt("BuildStatus").Text="Nejdřív ověř pozici a barvu tohoto laku ve hře.";return;}
   if(selected.Contains(id))return;
   string slot;
   if(knownSlots.TryGetValue(id,out slot)&&slot!="00000000")
    selected.RemoveAll(i=>knownSlots.ContainsKey(i)&&knownSlots[i]==slot);
   if(selected.Count>=16){Txt("BuildStatus").Text="Limit je 16 položek. Odeber některou kliknutím na ×.";return;}
   selected.Add(id);
  }else selected.Remove(id);
  if(IsPaint(id))trial=null;
  ShowBody();Options();RefreshPaint();
  if(add)ShowShopMesh(id);
 }
 void BuildNote(){
  var chips=Get<WrapPanel>("Fitted");chips.Children.Clear();
  foreach(string id in selected){
   var chip=new Button{Content=ItemLabel(id)+"  ×",ToolTip=OptionTitle(id),Margin=new Thickness(2)};
   chip.Click+=(s,e)=>Toggle(id,false);chips.Children.Add(chip);
  }
  var variant=Box("Version").SelectedItem as VersionChoice;
  Txt("Info").Text=(variant==null?"Stock":variant.Value)+"    /    "+selected.Count+" z 16 úprav";
  Txt("Note").Text=trial!=null?"Zkušební barva. Před vytvořením vozu vyber herní lak nebo vrať původní barvu.":"Velikost kol je orientační. Konečnou výbavu a materiály vykreslí hra.";
  Btn("Basket").Content="Výběr  ·  "+selected.Count;
  Btn("Spawn").IsEnabled=trial==null&&!pendingBuild&&body!=null&&target.Spawnable&&target.Hash!=null&&selected.All(Eligible);
 }
 internal static bool ValidBuildCommand(string data){
  return Regex.IsMatch(data,@"\A-\|[a-f0-9]{32}\|[0-9]+\|(?:spawn\|[A-F0-9]{16}\|(?:-|[A-F0-9]{8})\|(?:-|[A-F0-9]{8}(?:,[A-F0-9]{8}){0,15})|inspect\|[A-F0-9]{8}(?:,[A-F0-9]{8}){0,127})\z");
 }
 static readonly Dictionary<string,string> BuildReplies=new Dictionary<string,string>{
  {"spawned","Hra potvrdila vytvoření vozu."},{"presetSent","Vůz vytvořen. Odeslanou předvolbu zkontroluj ve hře."},
  {"spawnPartial","Vůz se vytvořil, ale hra nepotvrdila všechny díly."},{"spawnUnverified","Výsledek není ověřený. Zkontroluj vůz ve hře."},
  {"noSpot","Najdi volné místo na silnici."},{"onFoot","Vystup z vozu a zůstaň na volném prostranství."},
  {"badModel","Tento model není dostupný pro vytvoření."},{"badPreset","Předvolba není pro tento model dostupná."},
  {"badPart","Některý díl nelze nasadit. Ověř pozice nebo ho odeber."},{"duplicateSlot","Více dílů na stejné pozici. Ponech jen jeden."},
  {"busy","Vyčkej na dokončení předchozího příkazu."}
 };
 async void BuildRequest(bool spawn,bool allPaints=false){
  if(pendingBuild)return;
  var token=lifetime.Token;
  pendingBuild=true;
  Get<Grid>("StudioView").IsEnabled=false;Btn("Live").IsEnabled=Btn("Workshop").IsEnabled=Btn("Build").IsEnabled=false;
  try{
   if(String.IsNullOrEmpty(paths.Runner))throw new IOException("Chybí cesta k VISE.");
   string dir=Path.Combine(paths.Runner,"scripts");
   if(!File.Exists(Path.Combine(dir,"KamoviceGarage.luau"))||!File.Exists(Path.Combine(dir,"lib","kamovice_spawn.luau")))throw new IOException("Ve VISE chybí aktuální skripty Garáže.");
   var requested=allPaints?catalog.Paints.OrderBy(x=>x).ToArray():spawn?selected.ToArray():batchIds;
   for(int offset=0;offset<Math.Max(1,requested.Length);offset+=128){
    var ids=requested.Skip(offset).Take(128).ToArray();
    if(spawn&&(trial!=null||!target.Spawnable||!target.Versions.ContainsKey(Version)||InvalidVersions.Contains(Version)||!ids.All(Eligible)))throw new InvalidDataException("Neověřená kombinace. Ověř laky nebo je odeber.");
    string id=Guid.NewGuid().ToString("N");
    string request=spawn?"spawn|"+target.Hash+"|"+Version+"|"+(ids.Length>0?String.Join(",",ids):"-"):"inspect|"+String.Join(",",ids);
    string file=Path.Combine(dir,".data","KamoviceGarage.json");
    WriteGarageCommand(dir,"-|"+id+"|"+DateTimeOffset.UtcNow.ToUnixTimeSeconds()+"|"+request);
    Txt("BuildStatus").Text=allPaints?"Načítám laky ze hry  ·  "+offset+" / "+requested.Length:"Čekám na odpověď hry…";
    bool inspected=false;
    for(int i=0;i<(spawn?115:44);i++){
     await Task.Delay(200,token);
     string json;
     try{json=File.ReadAllText(file);}catch(IOException){continue;}
     var reply=ParseReply(json,id);
     if(reply==null)continue;
     state=reply;RefreshLive();
     if(reply[2]=="inspected"){
      var report=Regex.Match(json,@"""inspection""\s*:\s*"""+id+@"\|([A-F0-9:,\-]+)""");
      if(!report.Success)continue;
      int count=0;
      foreach(string record in report.Groups[1].Value.Split(',')){
       if(!Regex.IsMatch(record,@"\A[A-F0-9]{8}:[A-F0-9]{8}:(?:[A-F0-9]{6}|-)\z"))continue;
       var row=record.Split(':');
       if(!ids.Contains(row[0]))continue;
       knownSlots[row[0]]=row[1];
       if(row[2]!="-"){colors[row[0]]=row[2];count++;}else colors.Remove(row[0]);
      }
      if(allPaints||ids.Any(catalog.Paints.Contains)){
       bool saved=WritePaintCache();
       Txt("BuildStatus").Text="Ověřené laky  ·  "+catalog.Paints.Count(IsPaint)+" / "+catalog.Paints.Count+(saved?"  ·  Uloženo":"  ·  Jen pro toto spuštění");
      }else Txt("BuildStatus").Text="Ověření stránky dokončeno · odstínů s RGB "+count;
      inspected=true;break;
     }else Txt("BuildStatus").Text=BuildReplies.ContainsKey(reply[2])?BuildReplies[reply[2]]:NameOf(Responses,reply[2]);
     return;
    }
    if(!inspected){Txt("BuildStatus").Text=spawn?"Hra neodpověděla. Před opakováním zkontroluj výsledek ve hře.":"Hra neodpověděla. Zkontroluj, že běží hra a VISE.";return;}
   }
   IndexShop();RefreshPaint();
  }catch(Exception ex){if(!token.IsCancellationRequested)Txt("BuildStatus").Text=ex.Message;}
  finally{
   if(!token.IsCancellationRequested){
    pendingBuild=false;
    Get<Grid>("StudioView").IsEnabled=true;
    Btn("Live").IsEnabled=Btn("Workshop").IsEnabled=Btn("Build").IsEnabled=true;Options();BuildNote();
   }
  }
 }
}
