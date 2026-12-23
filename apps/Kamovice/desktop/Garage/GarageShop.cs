using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using System.Threading;
using Piece=GarageCatalog.Piece;

sealed partial class GarageController {
 sealed class Product {
  public string Id,Group,Section,Search;
 }
 readonly List<Product> products=new List<Product>();
 string department,trial;
 bool changingShop;
 const int ShelfSize=96;
 static readonly string[] Departments={"paint","special","engine","wheels","front","rear","body","roof","lights","cabin","audio","finish","other","unknown"};
 static readonly string[] Captions={"Paint","Specials","Performance","Wheels","Front","Rear & Exhaust","Bodywork","Roof","Lights","Interior","Audio","Liveries & Trim","Accessories","Unidentified"};
 static string Caption(string name){
  int i=Array.IndexOf(Departments,name);
  return i>=0?Captions[i]:name=="basket"?"Výběr":name=="samples"?"Zkusit barvu":name=="all"?"All parts":"Obchod";
 }
 string VersionLabel(string id,string raw){
  if(id=="-")return "Stock";
  var clean=raw.Split('·')[0].Trim();
  int index=target.Versions.Keys.Where(k=>k!="-"&&!InvalidVersions.Contains(k)).TakeWhile(k=>k!=id).Count()+1;
  if(clean.StartsWith("Sada ")||clean.Length==0)clean="Preset";
  return clean+"  /  "+index.ToString("00");
 }
 string PieceTitle(Piece piece){
  string label;
  if(piece.GameId!=null&&catalog.Names.TryGetValue(piece.GameId,out label)&&!String.IsNullOrEmpty(label))return label;
  return System.Globalization.CultureInfo.InvariantCulture.TextInfo.ToTitleCase(piece.Label.Replace('_',' '));
 }
 string ItemLabel(string id){
  if(IsPaint(id))return PaintName(colors[id]);
  string name=OptionTitle(id);
  if(name!=id)return name;
  Piece p;
  if(target.ShopMeshes.TryGetValue(id,out p))return PieceTitle(p);
  string slot;
  if(knownSlots.TryGetValue(id,out slot)&&catalog.Slots.ContainsKey(slot))return catalog.Slots[slot];
  return "Unknown part";
 }
 static string ShopGroup(string text,string zone){
  string n=text.ToLowerInvariant().Replace('_',' ');
  if(Regex.IsMatch(n,@"speaker|woofer|audio|radio|stereo|amplifier"))return "audio";
  if(Regex.IsMatch(n,@"\b(police|cop\b|sheriff|emergency|siren|nitrous|boost|racing build|race prep|drag chute|armou?r|bulletproof|undercover)"))return "special";
  if(Regex.IsMatch(n,@"\b(steering wheel|interior|seat|console|dashboard|roll cage|int cage|upholstery)"))return "cabin";
  if(Regex.IsMatch(n,@"\b(wheel|rim|amrims|tyre|tire|suspension|brake|caliper|camber|centre cap|center cap|grip|height)"))return "wheels";
  if(Regex.IsMatch(n,@"\b(paint|premix|wrap|livery|respray|pearlescent|stripe|decal|vinyl|trim|wear|accent|dirt)"))return "finish";
  if(Regex.IsMatch(n,@"\b(headlight|light|taillight|neon|lamp|strobe|xenon|led\b)"))return "lights";
  if(zone!=null)return zone;
  if(Regex.IsMatch(n,@"\b(exhaust|spoiler|rear|wing\b|diffuser|pipe|trunk|tailgate|muffler|ducktail)"))return "rear";
  if(Regex.IsMatch(n,@"\b(front|grill|bull ?bar|splitter|bumper|ram bar|bash bar)"))return "front";
  if(Regex.IsMatch(n,@"\b(roof|rack|sunroof)"))return "roof";
  if(Regex.IsMatch(n,@"\b(engine|motor|bonnet|hood|turbo|transmission|air filter|camshaft|intake|cylinder|ignition|valve|piston|cooling|fuel)"))return "engine";
  if(Regex.IsMatch(n,@"\b(body|skirt|fender|mirror|side|door|window|tint|panel|widebody|arch|chassis)"))return "body";
  return "other";
 }
 void IndexShop(){
  products.Clear();
  foreach(string id in target.Options){
   string slot,slotName=null;
   if(knownSlots.TryGetValue(id,out slot))catalog.Slots.TryGetValue(slot,out slotName);
   Piece piece;target.ShopMeshes.TryGetValue(id,out piece);
   string name=ItemLabel(id);
   string group=catalog.Paints.Contains(id)?"paint":name=="Unknown part"?"unknown":ShopGroup(slotName+" "+name,piece==null?null:piece.Zone);
   string section=slotName??Regex.Replace(name,@"\s+\d+[a-zA-Z]?$","").Trim();
   products.Add(new Product{Id=id,Group=group,Section=section,Search=name+" "+id+" "+slotName+" "+Caption(group)});
  }
 }
 void InitShop(){
  Box("Finish").ItemsSource=new[]{"All paint","Primary Paint","Secondary Paint","Pearlescent"};
  Box("Finish").SelectedIndex=0;
  Box("Finish").SelectionChanged+=(s,e)=>ShopFilter();
  Box("SectionFilter").SelectionChanged+=(s,e)=>ShopFilter();
  Get<TextBox>("OptionSearch").TextChanged+=(s,e)=>ShopFilter();
  Btn("ClearSearch").Click+=(s,e)=>Get<TextBox>("OptionSearch").Clear();
  Btn("ShopBack").Click+=(s,e)=>NavigateShop(null);
  Btn("Basket").Click+=(s,e)=>NavigateShop(department=="basket"?null:"basket");
  Btn("Swatches").Click+=(s,e)=>NavigateShop("paint");
  Btn("Samples").Click+=(s,e)=>NavigateShop("samples");
  Get<ScrollViewer>("ShopScroll").SizeChanged+=(s,e)=>{if(root!=null&&building)Columns();};
 }
 void ShopFilter(){
  if(!building||changingShop)return;
  batch=0;Get<ScrollViewer>("ShopScroll").ScrollToTop();Options();
 }
 void NavigateShop(string key){
  changingShop=true;department=key;batch=0;
  zone=pins.Any(p=>p.Key==key)?key:null;
  if(trial!=null&&key!="samples"){trial=null;RefreshPaint();}
  Get<TextBox>("OptionSearch").Clear();
  var sections=products.Where(p=>p.Group==key).GroupBy(p=>p.Section).Where(g=>g.Count()>1).Select(g=>g.Key).OrderBy(n=>n);
  Box("SectionFilter").ItemsSource=new[]{"All styles"}.Concat(sections).ToArray();
  Box("SectionFilter").SelectedIndex=0;Box("Finish").SelectedIndex=0;
  Get<ScrollViewer>("ShopScroll").ScrollToTop();
  changingShop=false;
  Txt("BuildStatus").Text=!target.Spawnable?"Tento model je dostupný jen pro náhled.":key=="samples"?"Zkušební barvy se do hry nepřenášejí.":key=="paint"?"Hlavní lak uvidíš i na autě. Další vrstvy zobrazí hra.":
   key=="basket"?"Kliknutím odebereš položku z výběru.":key==null?"Vyber kategorii nebo vyhledej úpravu.":"Levým přidáš, pravým odebereš.";
  Options();BuildNote();PlacePins();
 }
 static Visibility Visible(bool show){return show?Visibility.Visible:Visibility.Collapsed;}
 void Columns(){
  int n=department=="paint"||department=="samples"?3:2;
  var width=Get<ScrollViewer>("ShopScroll").ViewportWidth;
  Get<UniformGrid>("Options").Columns=Math.Max(n,(int)(width/(n==3?107:151)));
 }
 void Options(){
  if(!building||changingShop||target==null)return;
  var cancel=Renew(ref tilesRequest);
  string q=Get<TextBox>("OptionSearch").Text.Trim();
  bool samples=department=="samples",palette=department=="paint",basket=department=="basket",home=department==null&&q.Length==0;
  Get<StackPanel>("Versions").Visibility=Visible(home||department=="special"||basket);
  Get<Grid>("ShopTabs").Visibility=Visible(palette||samples);
  Get<DockPanel>("PaintFilters").Visibility=Visible(palette);
  Get<Grid>("ShopSearch").Visibility=Visible(!samples&&!basket);
  Get<TextBlock>("SearchHint").Visibility=Visible(q.Length==0);Btn("ClearSearch").Visibility=Visible(q.Length!=0);
  Btn("ShopBack").Visibility=Visible(!home);
  Btn("ReadPalette").IsEnabled=catalog.Paints.Count>0;
  Select(Btn("Paint"),palette||samples);Select(Btn("Special"),department=="special");
  Select(Btn("Swatches"),palette);Select(Btn("Samples"),samples);Select(Btn("Basket"),basket);
  var shelf=Get<UniformGrid>("Options");shelf.Children.Clear();Columns();
  Txt("BuildTitle").Text=department==null&&!home?"Výsledky":Caption(department);
  Txt("EmptyShop").Visibility=Visibility.Collapsed;
  Box("SectionFilter").Visibility=Visible(!palette&&!samples&&Box("SectionFilter").Items.Count>1);
  Get<DockPanel>("Paging").Visibility=Visibility.Collapsed;
  batchIds=new string[0];
  if(home){
   Txt("ShopCount").Text="KATEGORIE   /   "+target.Title;
   foreach(string key in Departments){
    int count=key=="paint"?catalog.Paints.Count:products.Count(p=>p.Group==key);
    if(count==0&&key!="paint"&&key!="special")continue;
    string detail=key=="paint"?catalog.Paints.Count(IsPaint)+" / "+count+" odstínů":key=="special"?Box("Version").Items.Count+" verzí  ·  "+count+" dílů":count+" položek";
    var button=Card(Caption(key),detail,Icon(key),false,false);
    button.Click+=(s,e)=>NavigateShop(key);shelf.Children.Add(button);
   }
   if(target.Options.Count==0)Empty("Herní katalog pro tento model není dostupný.");
   return;
  }
  if(samples){DrawSamples(shelf);return;}
  string section=Box("SectionFilter").SelectedIndex>0?Box("SectionFilter").SelectedItem as string:null;
  string[] matches;
  if(palette){
   matches=catalog.Paints.Where(id=>IsPaint(id)&&MatchFinish(id)&&Contains(ItemLabel(id)+" "+OptionTitle(id)+" "+id+" "+colors[id]+" "+PaintChannel(id),q))
    .OrderBy(id=>ItemLabel(id)).ThenBy(id=>colors[id]).ToArray();
  }else if(basket)matches=selected.ToArray();
  else matches=products.Where(p=>(department==null||department==p.Group)&&(section==null||section==p.Section)&&Contains(p.Search,q))
   .OrderByDescending(p=>target.ShopMeshes.ContainsKey(p.Id)).ThenBy(p=>p.Section).ThenBy(p=>ItemLabel(p.Id)).ThenBy(p=>p.Id).Select(p=>p.Id).ToArray();
  int last=Math.Max(0,(matches.Length-1)/ShelfSize);
  batch=Math.Max(0,Math.Min(batch,last));batchIds=matches.Skip(batch*ShelfSize).Take(ShelfSize).ToArray();
  Btn("Inspect").IsEnabled=batchIds.Length>0&&!pendingBuild;
  Btn("Inspect").Visibility=Visible(!palette&&!basket);
  Btn("BackBatch").IsEnabled=batch>0;Btn("NextBatch").IsEnabled=batch<last;
  Btn("BackBatch").Visibility=Btn("NextBatch").Visibility=Visible(last>0);
  Txt("Batch").Text=last>0?(batch+1)+" / "+(last+1):"";
  Get<DockPanel>("Paging").Visibility=Visible(matches.Length>0&&!basket&&(!palette||last>0));
  Txt("ShopCount").Text=palette?"ODSTÍNY   /   "+matches.Length:"VÝBAVA   /   "+matches.Length;
  if(matches.Length==0){
   Empty(palette&&!catalog.Paints.Any(IsPaint)?"Spusť hru a klikni na „Načíst ze hry“. Odstíny se uloží i pro příště. Bez spuštěné hry otevři „Zkusit barvu“.":basket?"Ve výběru zatím nemáš žádné díly.":department=="special"?"Vyber provedení vozu nahoře. Pro tento model nejsou další speciální díly.":"Žádné odpovídající díly.");
   return;
  }
  var jobs=new List<Tuple<Piece,Image>>();
  foreach(string id in batchIds){
   Piece piece;target.ShopMeshes.TryGetValue(id,out piece);
   string slot,slotName=null;
   if(knownSlots.TryGetValue(id,out slot))catalog.Slots.TryGetValue(slot,out slotName);
   var p=products.FirstOrDefault(x=>x.Id==id);
   string key=p==null?"paint":p.Group;
   bool paint=IsPaint(id);
   FrameworkElement graphic;
   if(paint)graphic=Swatch(colors[id]);
   else if(piece!=null){
    var image=new Image{Height=65,Stretch=Stretch.Uniform};
    if(thumbnails.ContainsKey(piece.Key))image.Source=thumbnails[piece.Key];else jobs.Add(Tuple.Create(piece,image));
    graphic=image;
   }else graphic=Icon(key);
   string label=ItemLabel(id);
   string sub=paint?PaintChannel(id):slotName??(piece!=null?"3D  ·  "+Caption(key):Caption(key));
   if(label=="Unknown part")label="Part "+(Array.IndexOf(matches,id)+1).ToString("000");
   var b=Card(label,sub,graphic,selected.Contains(id),true);
   b.ToolTip=label+"\n"+sub+"   ·   "+id+(paint?"  #"+colors[id]:"");
   b.Click+=(s,e)=>Toggle(id,!basket);
   b.PreviewMouseRightButtonUp+=(s,e)=>{Toggle(id,false);e.Handled=true;};
   shelf.Children.Add(b);
  }
  LoadCards(jobs,cancel);
 }
 static bool Contains(string text,string query){return text.IndexOf(query,StringComparison.OrdinalIgnoreCase)>=0;}
 void Empty(string text){Txt("EmptyShop").Text=text;Txt("EmptyShop").Visibility=Visibility.Visible;}
 async void LoadCards(List<Tuple<Piece,Image>> jobs,CancellationToken cancel){
  foreach(var job in jobs){
   try{
    await System.Threading.Tasks.Task.Delay(10,cancel);
    var mesh=await reader.Load(job.Item1,cancel,true);cancel.ThrowIfCancellationRequested();
    var bmp=GarageScene.Thumbnail(mesh,job.Item1.Anchor=="@rim");
    if(thumbnails.Count>=250)thumbnails.Remove(thumbnails.Keys.First());
    thumbnails[job.Item1.Key]=bmp;job.Item2.Source=bmp;
   }catch(Exception){if(cancel.IsCancellationRequested)return;job.Item2.ToolTip="Náhled není dostupný.";}
  }
 }
 async void ShowShopMesh(string id){
  Piece p;Matrix3D matrix;
  if(body==null||!target.ShopMeshes.TryGetValue(id,out p))return;
  if(!FitPoint(p,mounts,out matrix)){Txt("BuildStatus").Text="Uchycení tohoto dílu zobrazí až hra.";return;}
  var cancel=Renew(ref pieceRequest);
  try{
   var mesh=await reader.Load(p,cancel);cancel.ThrowIfCancellationRequested();
   if(!selected.Contains(id))return;
   fitted[p.Anchor]=new Fit{Piece=p,Matrix=matrix,Model=mesh};ShowBody();
  }catch(Exception ex){if(!cancel.IsCancellationRequested)Txt("BuildStatus").Text=ex.Message;}
 }
}
