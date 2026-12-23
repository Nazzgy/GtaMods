using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;

using Microsoft.Win32;
using Car=GarageCatalog.Car;
using Piece=GarageCatalog.Piece;

sealed partial class GarageController {
 public GarageController(PageHost host,StudioPaths settings,LibrarySession session){pages=host;paths=settings;library=session;}
 readonly PageHost pages;
 readonly StudioPaths paths;
 readonly LibrarySession library;
 UserControl root;
 T Get<T>(string id) where T:class{return (T)root.FindName(id);}
 Button Btn(string id){return Get<Button>(id);}
 TextBlock Txt(string id){return Get<TextBlock>(id);}
 ComboBox Box(string id){return Get<ComboBox>(id);}
 public TextBox SearchBox{get{return liveMode?null:Get<TextBox>("Query");}}
 GarageCatalog catalog;
 GarageReader reader;
 GarageScene scene;
 CancellationTokenSource lifetime,bodyRequest,tilesRequest,pieceRequest;
 Car target,source;
 bool choosingSource,updating,liveMode;
 int page;
 Model3DGroup body,part;
 Dictionary<string,Matrix3D> mounts;
 readonly Dictionary<string,BitmapSource> thumbnails=new Dictionary<string,BitmapSource>();
 readonly Dictionary<string,Fit> fitted=new Dictionary<string,Fit>();
 sealed class Fit {
  public Piece Piece;
  public Model3DGroup Model;
  public Matrix3D Matrix;
 }
 static CancellationToken Renew(ref CancellationTokenSource previous){
  if(previous!=null){previous.Cancel();previous.Dispose();}
  previous=new CancellationTokenSource();return previous.Token;
 }
 void Close(){
  building=false;wheels=null;pendingBuild=false;
  lifetime.Cancel();lifetime.Dispose();
  foreach(var c in new[]{tilesRequest,bodyRequest,pieceRequest,paintRequest})if(c!=null){c.Cancel();c.Dispose();}
  tilesRequest=bodyRequest=pieceRequest=paintRequest=null;baseBody=null;
  reader.Dispose();
  root=null;scene=null;body=part=null;fitted.Clear();catalog=null;target=source=null;
 }
 public async void Open(){
  pages.Home();pages.Frame(false);
  root=ViewResources.LoadView<UserControl>("Garage.xaml");
  pages.Show(root,Close,Section.Garage);
  lifetime=new CancellationTokenSource();
  var token=lifetime.Token;
  reader=new GarageReader(paths.Game);
  scene=new GarageScene(Get<Viewport3D>("Scene"));scene.Bind(Get<Grid>("Surface"));
  Txt("Headline").Text="Načítám katalog…";
  Get<Grid>("StudioView").IsEnabled=false;
  Btn("Build").IsEnabled=Btn("Live").IsEnabled=false;
  InitPins();Mode(false);
  try{
   await library.EnsureLoaded();token.ThrowIfCancellationRequested();
   var items=library.Models;var runner=paths.Runner;
   var result=await Task.Run(()=>new GarageCatalog(items,runner),token);
   token.ThrowIfCancellationRequested();catalog=result;
   if(catalog.Cars.Count==0)throw new InvalidDataException("V knihovně chybí modely aut. Obnov index hry v nastavení.");
   target=source=catalog.Cars.FirstOrDefault(x=>x.Key=="gauntlet4")??catalog.Cars[0];
   InitLive();InitBuild();
   Btn("Workshop").Click+=(s,e)=>ClosePanel();
   Btn("Live").Click+=(s,e)=>Mode(true);
   Btn("Build").IsEnabled=Btn("Live").IsEnabled=true;
   Get<Grid>("StudioView").IsEnabled=true;
   Btn("Target").Click+=(s,e)=>Choose(false);
   Btn("Donor").Click+=(s,e)=>{Choose(true);if(!panelOpen)OpenZone(null);};
   Box("ClassFilter").ItemsSource=new[]{"Všechny třídy"}.Concat(catalog.Cars.SelectMany(c=>c.Classes).Distinct().OrderBy(x=>x)).ToArray();
   Box("ClassFilter").SelectedIndex=0;
   Box("ClassFilter").SelectionChanged+=(s,e)=>FilterCars();
   Get<TextBox>("Query").TextChanged+=(s,e)=>FilterCars();
   Get<ListBox>("Cars").SelectionChanged+=(s,e)=>{
    var car=Get<ListBox>("Cars").SelectedItem as Car;
    if(updating||car==null)return;
    if(choosingSource){Renew(ref pieceRequest);source=car;Parts();ShowBody();}
    else if(car!=target){
     if(source==target)source=car;
     target=car;LoadCar(null);Parts();
    }
   };
   Btn("Reset").Click+=(s,e)=>scene.Reset();
   Btn("Whole").Click+=(s,e)=>ShowBody();
   Btn("Alone").Click+=(s,e)=>{if(part!=null){wholeCar=false;scene.Show(part);}};
   Btn("Clear").Click+=(s,e)=>{Renew(ref pieceRequest);fitted.Clear();ShowBody();Tiles();};
   Btn("Save").Click+=(s,e)=>Preset(true);
   Btn("Load").Click+=(s,e)=>Preset(false);
   Box("Categories").SelectionChanged+=(s,e)=>{if(!updating){page=0;Tiles();}};
   Get<TextBox>("Filter").TextChanged+=(s,e)=>{if(!updating){page=0;Tiles();}};
   Btn("Previous").Click+=(s,e)=>{page--;Tiles();};
   Btn("Next").Click+=(s,e)=>{page++;Tiles();};
   Get<UniformGrid>("Tiles").SizeChanged+=(s,e)=>{if(root!=null&&source!=null)Tiles();};
   Choose(false);LoadCar(null);Parts();
  }catch(Exception ex){if(!token.IsCancellationRequested)Txt("Note").Text=ex.Message;}
 }
 static void Select(Button b,bool active){
  b.Background=active?ViewResources.Tide:ViewResources.Slate;
  b.Foreground=active?ViewResources.Ink:Brushes.White;
 }
 void Mode(bool game){
  if(tilesRequest!=null)tilesRequest.Cancel();
  if(pieceRequest!=null)pieceRequest.Cancel();
  if(game){zone=null;panelOpen=false;}
  liveMode=game;
  building=false;UpdateBuild();
  Select(Btn("Workshop"),!game);Select(Btn("Live"),game);
  Get<Grid>("StudioView").Visibility=game?Visibility.Collapsed:Visibility.Visible;
  Get<Grid>("GameView").Visibility=game?Visibility.Visible:Visibility.Collapsed;
  Txt("Intro").Text=game?"VISE   /   Po jednom dílu · mimo misi":"Místní návrh   /   Bez změn ve hře";

  if(!game&&source!=null&&panelOpen)Parts();
  if(trial!=null){trial=null;RefreshPaint();}
 }
 void Choose(bool donor){
  choosingSource=donor;
  Select(Btn("Target"),!donor);Select(Btn("Donor"),donor);
  FilterCars();
 }
 void FilterCars(){
  updating=true;
  var search=Get<TextBox>("Query").Text.Trim();
  string group=Box("ClassFilter").SelectedItem as string;
  var matches=catalog.Cars.Where(c=>(Box("ClassFilter").SelectedIndex<=0||c.Classes.Contains(group))
   &&(c.Title+" "+c.Key+" "+String.Join(" ",c.Audio)).IndexOf(search,StringComparison.OrdinalIgnoreCase)>=0).ToArray();
  var cars=Get<ListBox>("Cars");
  cars.ItemsSource=matches;cars.SelectedItem=choosingSource?source:target;
  if(cars.SelectedItem!=null)cars.ScrollIntoView(cars.SelectedItem);
  Txt("CarCount").Text="Hledat vůz   ·   "+matches.Length+"   /   Ctrl + K";
  updating=false;
 }
 IEnumerable<Piece> AvailableParts(){
  return target.Bike?source.Parts.Concat(target.BikeParts):target.Spawnable?source.Parts.Concat(catalog.Wheels):source.Parts;
 }
 bool FitPoint(Piece piece,Dictionary<string,Matrix3D> points,out Matrix3D matrix){
  matrix=Matrix3D.Identity;
  if(piece.Anchor=="@rim"||piece.Anchor=="@tyre")return target.Bike?target.BikeParts.Contains(piece):HasWheels(points);
  return piece.Anchor!=null&&points.TryGetValue(piece.Anchor,out matrix);
 }
 void Parts(){
  updating=true;
  var pin=pins.FirstOrDefault(p=>p.Key==zone);
  Txt("SourceTitle").Text=pin==null?"Všechny díly":pin.Title;
  Txt("PartSource").Text=zone=="wheels"&&target.Spawnable?"Společná kola  ·  3D náhled":"3D náhledy  ·  "+source.Title;
  Btn("ZoneBuild").ToolTip="Herní díly pro "+target.Title;
  Txt("SourceTitle").ToolTip=source.Key;
  Txt("Audio").Text=zone!=null&&zone!="cabin"?"":String.Join("\n",source.Audio.Select(s=>"Audio  ·  "+s));
  Box("Categories").ItemsSource=new[]{"Všechny díly"}.Concat(AvailableParts().Where(p=>zone==null||p.Zone==zone).Select(p=>p.Category).Distinct().OrderBy(s=>s)).ToArray();
  Box("Categories").SelectedIndex=0;
  Get<TextBox>("Filter").Clear();page=0;
  updating=false;Tiles();
 }
 async void Tiles(){
  if(liveMode||building||!panelOpen||source==null)return;
  var cancel=Renew(ref tilesRequest);
  var tiles=Get<UniformGrid>("Tiles");
  int cols=Math.Max(1,(int)(tiles.ActualWidth/111)),rows=Math.Max(1,(int)(tiles.ActualHeight/104));
  int count=cols*rows;
  string filter=Get<TextBox>("Filter").Text.Trim();
  var matches=AvailableParts().Where(p=>(zone==null||zone==p.Zone)&&(Box("Categories").SelectedIndex==0||p.Category==(string)Box("Categories").SelectedItem)
   &&(PieceTitle(p)+" "+p.Key+" "+p.Category).IndexOf(filter,StringComparison.OrdinalIgnoreCase)>=0).ToArray();
  int last=Math.Max(0,(matches.Length-1)/count);
  page=Math.Min(last,Math.Max(0,page));
  tiles.Children.Clear();tiles.Columns=cols;tiles.Rows=rows;
  Txt("PartCount").Text="Hledat díl   ·   "+matches.Length;
  Txt("Page").Text=matches.Length==0?"Žádné modely dílů":(page+1)+"  /  "+(last+1);
  Btn("Previous").IsEnabled=page>0;Btn("Next").IsEnabled=page<last;
  var requests=new List<Tuple<Piece,Image,Button>>();
  foreach(var piece in matches.Skip(page*count).Take(count)){
   var panel=new DockPanel();
   var label=new TextBlock{Text=PieceTitle(piece),FontSize=12,TextTrimming=TextTrimming.CharacterEllipsis,TextAlignment=TextAlignment.Center};
   DockPanel.SetDock(label,Dock.Bottom);panel.Children.Add(label);
   var image=new Image{Stretch=Stretch.Uniform};panel.Children.Add(image);
   var b=new Button{Content=panel,Padding=new Thickness(4),Margin=new Thickness(3),HorizontalContentAlignment=HorizontalAlignment.Stretch,VerticalContentAlignment=VerticalAlignment.Stretch,ToolTip=PieceTitle(piece)+"\nLevý klik zobrazí díl · pravý ho sundá z návrhu"};
   Select(b,fitted.Values.Any(f=>f.Piece==piece));
   b.Click+=(s,e)=>Preview(piece);
   b.PreviewMouseRightButtonUp+=(s,e)=>{RemovePiece(piece);e.Handled=true;};
   tiles.Children.Add(b);
   if(thumbnails.ContainsKey(piece.Key))image.Source=thumbnails[piece.Key];
   else requests.Add(Tuple.Create(piece,image,b));
  }
  foreach(var job in requests){
   try{
    await Task.Delay(12,cancel);
    var mesh=await reader.Load(job.Item1,cancel,true);
    cancel.ThrowIfCancellationRequested();
    if(!GarageScene.HasTexture(mesh)){
     job.Item3.ToolTip=job.Item1.Key+" · pouze geometrie, bez barevné textury";
     job.Item3.Content=new TextBlock{Text="Bez textury\n"+job.Item1.Label,TextAlignment=TextAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis};
     continue;
    }
    var bmp=GarageScene.Thumbnail(mesh,job.Item1.Anchor=="@rim");
    if(thumbnails.Count>=250)thumbnails.Remove(thumbnails.Keys.First());
    thumbnails[job.Item1.Key]=bmp;job.Item2.Source=bmp;
   }catch(Exception ex){
    if(cancel.IsCancellationRequested)return;
    job.Item3.ToolTip=job.Item1.Key+"\n"+ex.Message;
    job.Item3.Opacity=.65;
    job.Item3.Content=new TextBlock{Text="Bez náhledu\n"+job.Item1.Label,TextAlignment=TextAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis};
   }
  }
 }
 async void LoadCar(string[] setup){
  trial=null;ResetBuild(setup);Btn("Spawn").IsEnabled=false;
  var token=Renew(ref bodyRequest);
  Renew(ref paintRequest);baseBody=null;previewColor=null;
  Renew(ref pieceRequest);
  wholeCar=false;body=part=null;mounts=null;fitted.Clear();scene.Show(null);scene.Reset();
  Btn("Alone").IsEnabled=false;Btn("Save").IsEnabled=false;
  Get<WrapPanel>("Fitted").Children.Clear();
  Txt("Headline").Text=target.Title;Txt("Info").Text=target.Key;
  Txt("Note").Text="Načítám model z herní složky…";
  try{
   var car=target;
   if(car.Hash==null)car.Hash=await reader.VehicleId(car.Key,token);
   token.ThrowIfCancellationRequested();
   catalog.Vehicles[car.Hash]=car.Title;
   var mesh=await reader.Load(car.Body,token);token.ThrowIfCancellationRequested();
   var points=await reader.Mounts(car.Body,token);token.ThrowIfCancellationRequested();
   if(car.Bike)await PrepareBike(car,token);else await PrepareWheels(points,token);token.ThrowIfCancellationRequested();
   int missing=0;
   var loaded=new List<Fit>();
   if(setup!=null){
    foreach(string key in setup.Where(k=>!k.StartsWith("@"))){
     var piece=catalog.Cars.SelectMany(c=>c.Parts).Concat(car.Bike?car.BikeParts:catalog.Wheels).FirstOrDefault(p=>p.Key==key);
     Matrix3D m;
     if(piece==null||!FitPoint(piece,points,out m)){missing++;continue;}
     var shape=await reader.Load(piece,token);token.ThrowIfCancellationRequested();
     loaded.Add(new Fit{Piece=piece,Matrix=m,Model=shape});
    }
   }
   foreach(var f in loaded)fitted[f.Piece.Anchor]=f;
   baseBody=body=mesh;mounts=points;Btn("Save").IsEnabled=true;
   ShowBody();UpdateBuild();RefreshPaint();
   if(missing>0)Txt("Note").Text="Nedostupné díly v návrhu · "+missing;
  }catch(Exception ex){if(!token.IsCancellationRequested)Txt("Note").Text="Model se nepodařilo načíst. "+ex.Message;}
 }
 void ShowBody(){
  if(body==null)return;
  var composite=new Model3DGroup();composite.Children.Add(body);if(target.Bike)AddBike(composite);else AddWheels(composite);
  var chips=Get<WrapPanel>("Fitted");chips.Children.Clear();
  foreach(var fit in fitted.Values){
   if(building&&(fit.Piece.GameId==null||!selected.Contains(fit.Piece.GameId)))continue;
   if(!fit.Piece.Anchor.StartsWith("@")){
    var node=new Model3DGroup{Transform=new MatrixTransform3D(fit.Matrix)};
    node.Children.Add(fit.Model);composite.Children.Add(node);
   }
   var b=new Button{Content=PieceTitle(fit.Piece)+"  ×",ToolTip=fit.Piece.Key,Margin=new Thickness(2)};
   b.Click+=(s,e)=>RemovePiece(fit.Piece);chips.Children.Add(b);
  }
  wholeCar=true;scene.Show(composite);
  if(building){BuildNote();return;}
  Txt("Info").Text=target.Key+"    /    "+String.Join("  ·  ",target.Classes)+"    /    Dílů v návrhu "+fitted.Count;
  Txt("Note").Text=fitted.Count>0&&fitted.Keys.All(k=>k.StartsWith("@"))?"Náhled kol na nápravách vozu. Velikost je orientační.":fitted.Count==0?"Klikni na ikonu u auta pro výběr dílů. Kola jsou ilustrační.":"Orientační náhled na úchytech vozu. Původní geometrie zůstává.";
 }
 void RemovePiece(Piece piece){
  if(!fitted.Values.Any(f=>f.Piece==piece))return;
  Renew(ref pieceRequest);fitted.Remove(piece.Anchor);ShowBody();Tiles();
 }
 async void Preview(Piece piece){
  if(body==null)return;
  var token=Renew(ref pieceRequest);
  Txt("Note").Text="Načítám "+piece.Label+"…";
  try{
   var mesh=await reader.Load(piece,token);token.ThrowIfCancellationRequested();
   part=mesh;Btn("Alone").IsEnabled=true;
   Matrix3D m;
   if(FitPoint(piece,mounts,out m)){
    fitted[piece.Anchor]=new Fit{Piece=piece,Model=mesh,Matrix=m};
    ShowBody();Tiles();
   }else{
    wholeCar=false;scene.Show(mesh);
    Txt("Note").Text=piece.Label+(GarageScene.HasTexture(mesh)?"   ·   Samostatný díl. Úchyt na tomto voze není ověřený.":"   ·   Pouze geometrie, barevná textura není dostupná.");
   }
  }catch(Exception ex){if(!token.IsCancellationRequested)Txt("Note").Text=ex.Message;}
 }
 void Preset(bool save){
  try{
   var dir=Path.Combine(StudioPaths.Root,"Local","Garage");Directory.CreateDirectory(dir);
   FileDialog dlg=save?(FileDialog)new SaveFileDialog{FileName=target.Key}:new OpenFileDialog();
   dlg.InitialDirectory=dir;dlg.Filter="Návrh garáže|*.garage";dlg.DefaultExt=".garage";
   if(dlg.ShowDialog(pages.Window)!=true)return;
   if(save){
    File.WriteAllLines(dlg.FileName,new[]{target.Key}.Concat(BuildLines()).Concat(fitted.Values.Select(f=>f.Piece.Key)));
    Txt("Note").Text="Uloženo · "+Path.GetFileName(dlg.FileName);return;
   }
   if(new FileInfo(dlg.FileName).Length>16384)throw new InvalidDataException("Návrh je příliš velký.");
   var lines=File.ReadAllLines(dlg.FileName);
   var car=catalog.Cars.FirstOrDefault(c=>c.Key==lines.FirstOrDefault());
   if(car==null||lines.Length>32)throw new InvalidDataException("Neznámý návrh nebo model.");
   target=source=car;Box("ClassFilter").SelectedIndex=0;Get<TextBox>("Query").Clear();Choose(false);Parts();LoadCar(lines.Skip(1).ToArray());
  }catch(Exception ex){Txt("Note").Text=ex.Message;}
 }
}
