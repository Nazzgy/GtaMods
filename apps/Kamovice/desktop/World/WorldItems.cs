using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Globalization;
using System.Web.Script.Serialization;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;
using System.Windows.Markup;
using System.Windows.Shell;
using System.Windows.Threading;

sealed partial class WorldWorkspace {
 string EffectsPath(){
  var file=new FileInfo(Path.Combine(paths.Game,"shaders.rpf"));
  if(!file.Exists)return null;
  var source=new FileInfo(Path.Combine(paths.Game,"data.rpf"));
  if(!source.Exists)return null;
  var key=file.FullName.ToUpperInvariant()+"|"+file.Length+"|"+file.LastWriteTimeUtc.Ticks+"|"+source.Length+"|"+source.LastWriteTimeUtc.Ticks;
  foreach(var name in new[]{"textures.rpf","data/ttdb/vfx/ttdb_vfx.ttpf"}){
   var map=new FileInfo(Path.Combine(paths.Game,name));
   if(map.Exists)key+="|"+map.Length+"|"+map.LastWriteTimeUtc.Ticks;
  }
  using(var sha=System.Security.Cryptography.SHA256.Create()){
   var stamp=BitConverter.ToString(sha.ComputeHash(System.Text.Encoding.UTF8.GetBytes(key))).Replace("-","");
   return Path.Combine(StudioPaths.Root,"Local","Atlas","gta6_shaders","effects-"+stamp+".json");
  }
 }
 void SetEffectProfile(){
  var path=EffectsPath();
  Environment.SetEnvironmentVariable("KAMOVICE_EFFECTS_KEY",path==null?null:Path.GetFileNameWithoutExtension(path).Substring(8));
 }
 sealed class Record {
  public string Name {get;set;}
  public string Family {get;set;}
  public string Key {get;set;}
  public string Note {get;set;}
  public Item Model;
  public bool Technical;
  public string[] Pictures;
  public double Seconds {get;set;}
  public string Title {get{
   var s=System.Text.RegularExpressions.Regex.Replace(Name,@"^(anm|scr|ent|sp|region|light|mtl|weap|veh|ped)_","").Replace('_',' ');
   s=s.Trim().Replace("flame fire ","").Replace("st checkpoint ","checkpoint ");
   return s.Length==0?Name:char.ToUpperInvariant(s[0])+s.Substring(1);
  }}
  public override string ToString(){return Name;}
 }
 static string ItemGroup(Item x){
  if(x.Name.IndexOf("_bag_player_",StringComparison.OrdinalIgnoreCase)>=0 &&
     BagSkin.All.Any(b=>b.Key==x.Id&&x.Name.EndsWith("_player_"+b.Model,StringComparison.OrdinalIgnoreCase)))return "Tašky";
  string s=x.Name.ToLowerInvariant();
  if(x.Group=="Nábytek"||s.Contains("chair")||s.Contains("sofa")||s.Contains("stool")||s.Contains("bench")||s.Contains("_desk")||s.Contains("_table"))return "Nábytek";
  if(s.Contains("lamp")||s.Contains("light")||s.Contains("neon"))return "Osvětlení";
  if(s.Contains("tree")||s.Contains("plant")||s.Contains("bush")||s.Contains("grass"))return "Rostliny";
  if(s.Contains("door")||s.Contains("window")||s.Contains("fence")||s.Contains("wall"))return "Stavby";
  if(s.Contains("monitor")||s.Contains("computer")||s.Contains("phone")||s.Contains("_tv_"))return "Elektronika";
  if(x.Group=="Auta"||x.Group=="Lodě")return "Doprava";
  if(x.Path.IndexOf("/props/",StringComparison.OrdinalIgnoreCase)>=0)return "Rekvizity";
  return "Další modely";
 }
 static bool TechnicalModel(string name){
  var value=name.ToLowerInvariant();
  return value.Contains("_batch")||value.Contains("slod")||value.Contains("_lod")||value.Contains("_col_")||value.Contains("_proxy");
 }
 static Record[] WorldModels(IEnumerable<Item> list){
  return list.Where(x=>x.Model&&x.Id.StartsWith("levels.rpf:",StringComparison.Ordinal)).Select(x=>
    new Record{Name=x.Name,Key=x.Id,Note=x.Path,Family=ItemGroup(x),Model=x,Technical=TechnicalModel(x.Name)})
   .OrderBy(x=>x.Name,StringComparer.OrdinalIgnoreCase).ThenBy(x=>x.Key,StringComparer.Ordinal).ToArray();
 }
 static string ShaderGroup(string name){
  string s=name.ToLowerInvariant();
  if(s.StartsWith("ptx")||s.Contains("particle"))return "Částicové shadery";
  if(s.Contains("water")||s.Contains("ocean")||s.Contains("river"))return "Voda";
  if(s.Contains("sky")||s.Contains("fog")||s.Contains("rain")||s.Contains("cloud")||s.Contains("weather"))return "Obloha a počasí";
  if(s.Contains("ped_")||s.Contains("hair")||s.Contains("skin"))return "Postavy";
  if(s.Contains("weapon"))return "Zbraně";
  if(s.Contains("vehicle")||s.Contains("wheel"))return "Vozidla";
  if(s.Contains("grass")||s.Contains("tree")||s.Contains("terrain")||s.Contains("trunk"))return "Krajina";
  if(s.Contains("light")||s.Contains("emissive")||s.Contains("shadow"))return "Světla a stíny";
  if(s.Contains("glass")||s.Contains("reflect"))return "Sklo a odrazy";
  if(s.StartsWith("prop"))return "Předměty";
  if(s.StartsWith("standard")||s.Contains("spec")||s.Contains("decal"))return "Povrchy";
  return "Ostatní shadery";
 }
 public class ShaderFile {public string title{get;set;}public ShaderRow[] shaders{get;set;}}
 public class ShaderRow {public string effect{get;set;} public string name{get;set;} public uint name_hash{get;set;} public Param[] parameters{get;set;}}
 public class Param {public object kind{get;set;} public string KindLabel{get{return kind as string??"Neznámý typ";}}public string name{get;set;}}
 [System.Runtime.InteropServices.DllImport("motion_atlas.dll",CallingConvention=System.Runtime.InteropServices.CallingConvention.Cdecl)]
 static extern int atlas_particles();
 public class Particle {public string[] images{get;set;}public string name{get;set;}public string library{get;set;}public double duration{get;set;}public double end{get;set;}public int loops{get;set;}public string[] emitters{get;set;}}
 static string ParticleGroup(string key){
  var s=key.ToLowerInvariant();
  if(s.StartsWith("weap_")||s.StartsWith("proj_")||s.StartsWith("col_"))return "Zbraně a zásahy";
  if(s.StartsWith("blood_")||s.StartsWith("ped_"))return "Částice postav";
  if(s.StartsWith("liquid_"))return "Kapaliny";
  if(s.StartsWith("exp_"))return "Oheň a výbuchy";
  if(s.StartsWith("glass_")||s.StartsWith("bulb_")||s.StartsWith("lens_"))return "Sklo a světla";
  if(s.Contains("smoke")||s.Contains("steam")||s.Contains("fog"))return "Kouř a pára";
  if(s.Contains("expl")||s.Contains("fire")||s.Contains("flame")||s.Contains("burn"))return "Oheň a výbuchy";
  if(s.Contains("spark")||s.Contains("electric")||s.Contains("flash"))return "Jiskry a záblesky";
  if(s.Contains("dust")||s.Contains("sand")||s.Contains("debris")||s.Contains("dirt"))return "Prach a úlomky";
  if(s.Contains("water")||s.Contains("splash")||s.Contains("rain")||s.Contains("bubble"))return "Voda a déšť";
  if(s.StartsWith("veh")||s.Contains("wheel")||s.Contains("tyre"))return "Částice vozidel";
  if(s.StartsWith("ped")||s.Contains("blood"))return "Částice postav";
  if(s.StartsWith("anm_"))return "Animace";
  if(s.StartsWith("scr_"))return "Scény";
  if(s.StartsWith("ent_")||s.StartsWith("region_"))return "Prostředí";
  return "Další částice";
 }
 static Record[] WorldEffects(string file){
  var particles=Path.Combine(Path.GetDirectoryName(file),Path.GetFileName(file).Replace("effects-","particles3-"));
  var items=new List<Record>();
  if(!File.Exists(particles))atlas_particles();
  if(File.Exists(particles)){
   foreach(var p in new JavaScriptSerializer{MaxJsonLength=64000000}.Deserialize<Particle[]>(File.ReadAllText(particles))){
    string timing=p.duration.ToString("0.###")+(p.end==p.duration?"":" – "+p.end.ToString("0.###"))+" s";
    var pics=new List<string>();
    foreach(string image in p.images??new string[0]){
     if(string.IsNullOrWhiteSpace(image))continue;
     var name=Path.GetFileName(image);
     if(name.EndsWith(".png",StringComparison.OrdinalIgnoreCase)&&name.IndexOfAny(Path.GetInvalidFileNameChars())<0){
      var path=Path.Combine(Path.GetDirectoryName(file),Path.GetFileNameWithoutExtension(particles),name);
      if(File.Exists(path))pics.Add(path);
     }
    }
    items.Add(new Record{Seconds=p.duration,Pictures=pics.Count>0?pics.ToArray():null,Name=p.name,Key=p.name,Family=ParticleGroup(p.name),Note=(pics.Count==0?"Bez dostupné textury":"Textury   "+pics.Count)+"   ·   "+p.library+"\n\nDélka   "+timing+"     ·     Smyčky   "+(p.loops<0?"∞":p.loops.ToString())+"\n\nZdroje částic   ·   "+p.emitters.Length+"\n"+string.Join("\n",p.emitters)});
   }
  }
  var src=new JavaScriptSerializer{MaxJsonLength=128000000}.Deserialize<ShaderFile>(File.ReadAllText(file));
  if(src==null||src.title!="gta6"||src.shaders==null)throw new InvalidDataException("Index neobsahuje efekty GTA VI.");
  items.AddRange(src.shaders.Where(e=>e!=null&&!String.IsNullOrEmpty(e.name)).Select(e=>{
   var p=e.parameters??new Param[0];
   var groups=p.GroupBy(a=>a.KindLabel).OrderByDescending(a=>a.Count());
   return new Record{Name=e.name,Key="0x"+e.name_hash.ToString("X8"),Family=ShaderGroup(e.name),
     Note="Shader   ·   "+e.effect+"\nTextury určuje konkrétní materiál."+"\n\nParametry   ·   "+p.Length+"\n"+
     string.Join("\n",groups.Select(g=>(g.Key??"").Replace('_',' ')+"    "+g.Count()))+"\n\n"+
     string.Join("\n",p.Where(a=>!string.IsNullOrEmpty(a.name)&&!a.name.StartsWith("hash_")).Select(a=>a.name+"   ·   "+a.KindLabel).Take(32))};
  }));return items.OrderBy(r=>r.Name,StringComparer.OrdinalIgnoreCase).ToArray();
 }
 Task<Record[]> modelIndex,effectIndex;
 string indexedEffects;
 async Task<Record[]> ReadIndex(bool fx,CancellationToken cancel){
  if(!fx){
   await library.EnsureLoaded();
   cancel.ThrowIfCancellationRequested();
   if(modelIndex==null||modelIndex.IsFaulted)modelIndex=Task.Run(()=>WorldModels(library.Models));
   return await modelIndex;
  }
  string file=EffectsPath();
  if(file==null)throw new FileNotFoundException("Ve složce GTA VI chybí shaders.rpf nebo data.rpf. Zkontroluj cestu v Nastavení.");
  for(int n=0;n<240&&!File.Exists(file);n++)await Task.Delay(500,cancel);
  if(!File.Exists(file))throw new IOException("Index ještě není připravený. Otevři Svět a zkus obnovit seznam.");
  if(effectIndex==null||indexedEffects!=file||effectIndex.IsFaulted){
   indexedEffects=file;
   effectIndex=Task.Run(async ()=>{
    for(int attempt=0;;attempt++){
     try{return WorldEffects(file);}
     catch(IOException){if(attempt>=3)throw;}
     catch(ArgumentException){if(attempt>=3)throw;}
     await Task.Delay(350);
    }
   });
  }
  return await effectIndex;
 }
 readonly List<Window> browsers=new List<Window>();
 public void OpenEffects(){
  if(!AtlasAvailable()){ViewResources.OpalNotice(pages.Window,"Pro náhled efektů je potřeba odpovídající verze motion_atlas.dll.","Efekty");return;}
  SetEffectProfile();
  Environment.SetEnvironmentVariable("OPENRAGE_CONFIG_DIR",Path.Combine(StudioPaths.Root,"Local","Atlas"));
  var path=EffectsPath();
  if(path!=null&&!File.Exists(path)&&(atlas==null||!atlas.Running))OpenWorkspace(true);
  ShowEffects();
 }
 void OpenBrowser(bool effects){
  var browser=new WorldBrowser(this,effects);
  browsers.Add(browser);
  browser.Closed+=(s,e)=>browsers.Remove(browser);
  browser.Show();
 }
 sealed class WorldBrowser:Window {
  readonly WorldWorkspace owner;
  readonly bool effects;
  readonly CancellationTokenSource life=new CancellationTokenSource();
  CancellationTokenSource request;
  readonly ComboBox group=new ComboBox(),bagPicker=new ComboBox();
  bool updatingBags;
  readonly TextBox search=new TextBox();
  readonly ListBox list=new ListBox();
  readonly TextBlock count=new TextBlock(),headline=new TextBlock(),note=new TextBlock(),key=new TextBlock();
  readonly Image picture=new Image{Stretch=Stretch.Uniform,Visibility=Visibility.Collapsed};
  readonly Button textureButton=new Button{Visibility=Visibility.Collapsed,HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Bottom,Padding=new Thickness(10,4,10,4)};
  readonly ScrollViewer scroll=new ScrollViewer{VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
  readonly CheckBox option=new CheckBox{Content="S texturou",Foreground=Brushes.PaleTurquoise,VerticalAlignment=VerticalAlignment.Center,ToolTip="Jen efekty s nalezenou texturou částic"};
  ImageSource[] maps=new ImageSource[0];
  int mapIndex;
  readonly Viewport3D preview=new Viewport3D{ClipToBounds=true};
  readonly PerspectiveCamera camera=new PerspectiveCamera{FieldOfView=38,UpDirection=new Vector3D(0,0,1)};
  readonly ModelVisual3D model=new ModelVisual3D();
  Record[] data=new Record[0];
  double yaw=.65,elev=.25,zoom=1,radius=1;
  Point mouse;Point3D center;
  int revision;
  readonly DispatcherTimer debounce=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(165)};
  static Brush ColorOf(string hex){return (Brush)new BrushConverter().ConvertFromString(hex);}
  static Button Control(string caption,string hint,Action run){
   var b=new Button{Content=caption,ToolTip=hint,Margin=new Thickness(3),Padding=new Thickness(10,6,10,6),Foreground=Brushes.White,Background=ViewResources.Slate};
   b.Click+=(s,e)=>run();return b;
  }
  static void Place(Grid panel,UIElement child,int row){Grid.SetRow(child,row);panel.Children.Add(child);}
  public WorldBrowser(WorldWorkspace parent,bool fx){
   owner=parent;effects=fx;Owner=owner.pages.Window;ShowInTaskbar=false;
   Title=fx?"Efekty":"Předměty";Icon=Owner.Icon;WindowStyle=WindowStyle.None;
   ResizeMode=ResizeMode.CanResizeWithGrip;Width=408;Height=Math.Min(680,SystemParameters.WorkArea.Height*.88);MinHeight=420;MinWidth=332;
   Background=Brushes.Transparent;AllowsTransparency=true;
   Resources.MergedDictionaries.Add(ViewResources.LoadView<ResourceDictionary>("Styles.xaml"));
   var origin=Owner.PointToScreen(new Point());var src=PresentationSource.FromVisual(Owner);
   if(src!=null)origin=src.CompositionTarget.TransformFromDevice.Transform(origin);
   int pos=owner.browsers.Count;
   Left=origin.X+Math.Max(12,Owner.ActualWidth-Width-34-(pos%Math.Max(1,(int)(Owner.ActualWidth/(Width+12))))*(Width+12));
   Top=origin.Y+Math.Min(96+pos%4*22,Math.Max(8,Owner.ActualHeight-Height-15));
   var grid=new Grid();
   Content=new Border{Child=grid,Background=ColorOf("#FA211831"),BorderBrush=ColorOf("#605F517D"),BorderThickness=new Thickness(1),CornerRadius=new CornerRadius(18),Padding=new Thickness(15,10,15,16)};
   foreach(var spec in new[]{"Auto","Auto","Auto","Auto","*","1.15*","Auto","Auto"}){
    grid.RowDefinitions.Add(new RowDefinition{Height=(GridLength)new GridLengthConverter().ConvertFromInvariantString(spec)});
   }
   var bar=new DockPanel{Background=Brushes.Transparent,Margin=new Thickness(0,0,0,8)};
   Place(grid,bar,0);
   Action<UIElement> right=b=>{DockPanel.SetDock(b,Dock.Right);bar.Children.Add(b);};
   right(Control("✕","Zavřít okno · Esc",Close));
   right(Control("＋","Další okno · Ctrl+N",()=>owner.OpenBrowser(effects)));
   right(Control("↻","Obnovit seznam",()=>{if(effects&&owner.effectIndex!=null&&owner.effectIndex.IsCompleted)owner.effectIndex=null;LoadIndex();}));
   var title=new TextBlock{Text=Title,FontSize=23,FontFamily=new FontFamily("Georgia"),Foreground=Brushes.White,VerticalAlignment=VerticalAlignment.Center,Padding=new Thickness(4,4,0,5),Cursor=Cursors.SizeAll,ToolTip="Přesunout okno"};
   bar.Children.Add(title);title.MouseLeftButtonDown+=(s,e)=>{if(e.ButtonState==MouseButtonState.Pressed)DragMove();};
   Place(grid,group,1);group.Name="Family";group.ToolTip="Kategorie";group.MinHeight=33;
   search.Margin=new Thickness(0,7,0,3);search.MinHeight=34;search.Name="Query";search.ToolTip="Vyhledat název, kategorii nebo ID · Ctrl+K";
   Place(grid,search,2);
   var searchHint=new TextBlock{Text=fx?"Hledat efekt nebo ID…":"Hledat předmět nebo ID…",Margin=new Thickness(13,9,10,5),VerticalAlignment=VerticalAlignment.Center,Foreground=ColorOf("#B6A9C6"),IsHitTestVisible=false};
   Place(grid,searchHint,2);
   search.TextChanged+=(s,e)=>searchHint.Visibility=search.Text.Length==0?Visibility.Visible:Visibility.Collapsed;
   var info=new DockPanel();Place(grid,info,3);
   if(!fx){option.Content="I technické";option.ToolTip="Zahrnout vzdálené modely, kolize a zástupné objekty";}
   DockPanel.SetDock(option,Dock.Right);info.Children.Add(option);option.Margin=new Thickness(3,3,3,7);option.Click+=(s,e)=>Filter();
   info.Children.Add(count);count.TextTrimming=TextTrimming.CharacterEllipsis;count.Foreground=Brushes.PaleTurquoise;count.FontSize=12;count.Margin=new Thickness(5,3,2,7);
   list.Name="Entries";list.Background=Brushes.Transparent;ScrollViewer.SetHorizontalScrollBarVisibility(list,ScrollBarVisibility.Disabled);
   VirtualizingStackPanel.SetIsVirtualizing(list,true);VirtualizingStackPanel.SetVirtualizationMode(list,VirtualizationMode.Recycling);
   list.ItemTemplate=(DataTemplate)XamlReader.Parse(@"<DataTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><Grid Margin='3,4' ToolTip='{Binding Name}'><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width='Auto'/></Grid.ColumnDefinitions><TextBlock Text='{Binding Name}' TextTrimming='CharacterEllipsis' Foreground='#FFF6FF'/><TextBlock Grid.Column='1' Foreground='#A5DFDE' FontSize='11' Margin='5,1,1,0' Text='{Binding Family}'/></Grid></DataTemplate>");
   Place(grid,list,4);
   var panel=new Border{Margin=new Thickness(0,8,0,5),Background=ColorOf("#171123"),CornerRadius=new CornerRadius(12),Padding=new Thickness(9)};
   Place(grid,panel,5);
   var detail=new Grid();panel.Child=detail;
   note.TextWrapping=TextWrapping.Wrap;note.Foreground=Brushes.Lavender;note.FontSize=13;
   scroll.Content=note;
   picture.Cursor=Cursors.Hand;picture.ToolTip="Zvětšit nebo přepnout texturu";
   picture.MouseLeftButtonDown+=(s,e)=>{e.Handled=true;CycleMap();};
   textureButton.Click+=(s,e)=>CycleMap();
   textureButton.ToolTip=fx?"Přepnout mezi detaily a texturou":"Prohlédnout textury a vrátit se k modelu";
   detail.Children.Add(preview);detail.Children.Add(scroll);detail.Children.Add(picture);detail.Children.Add(textureButton);preview.Camera=camera;
   var lights=new Model3DGroup();lights.Children.Add(new AmbientLight(Color.FromRgb(96,99,108)));
   lights.Children.Add(new DirectionalLight(Color.FromRgb(197,193,189),new Vector3D(-.6,.6,-1)));
   lights.Children.Add(new DirectionalLight(Color.FromRgb(92,88,102),new Vector3D(.8,-.4,-.3)));
   preview.Children.Add(new ModelVisual3D{Content=lights});preview.Children.Add(model);
   panel.ToolTip=fx?"Parametry vybraného efektu":"Tažení otáčí modelem, kolečko přibližuje";
   panel.MouseLeftButtonDown+=(s,e)=>{if(!fx&&mapIndex<0){mouse=e.GetPosition(panel);panel.CaptureMouse();}};
   panel.MouseLeftButtonUp+=(s,e)=>panel.ReleaseMouseCapture();
   panel.MouseMove+=(s,e)=>{if(!panel.IsMouseCaptured)return;var at=e.GetPosition(panel);yaw+=(at.X-mouse.X)*.012;elev=Math.Max(-1.48,Math.Min(1.48,elev+(at.Y-mouse.Y)*.012));mouse=at;Orbit();};
   panel.PreviewMouseWheel+=(s,e)=>{if(!fx&&mapIndex<0){zoom=Math.Max(.45,Math.Min(5,zoom*Math.Pow(1.13,e.Delta/120.0)));Orbit();e.Handled=true;}};
   panel.SizeChanged+=(s,e)=>Orbit();
   var bagHeader=new DockPanel();Place(grid,bagHeader,6);
   DockPanel.SetDock(bagPicker,Dock.Right);bagPicker.MinWidth=126;
   bagPicker.ToolTip="Vzhled tašky v Kamovicích";bagPicker.Visibility=Visibility.Collapsed;
   bagPicker.SelectionChanged+=(sender,ev)=>{
    var skin=bagPicker.SelectedItem as BagSkin;
    if(updatingBags||skin==null)return;
    if(skin.Choose())SelectRow();
    else{
     updatingBags=true;bagPicker.SelectedItem=BagSkin.Selected((BagSkin[])bagPicker.ItemsSource);updatingBags=false;
     note.Text="Volbu se nepodařilo uložit.";
    }
   };
   bagHeader.Children.Add(bagPicker);bagHeader.Children.Add(headline);
   headline.TextTrimming=TextTrimming.CharacterEllipsis;headline.Foreground=Brushes.White;headline.FontWeight=FontWeights.SemiBold;headline.Margin=new Thickness(4,5,0,2);
   var footer=new DockPanel();Place(grid,footer,7);
   var copy=Control("Kopírovat ID","Zkopírovat identifikátor vybrané položky",()=>{try{if(key.Text!="")Clipboard.SetText(key.Text);}catch(System.Runtime.InteropServices.COMException){count.Text="Schránka je zaneprázdněná."; }});
   DockPanel.SetDock(copy,Dock.Right);footer.Children.Add(copy);footer.Children.Add(key);key.VerticalAlignment=VerticalAlignment.Center;key.Margin=new Thickness(4,0,0,0);key.Foreground=Brushes.PaleTurquoise;
   debounce.Tick+=(s,e)=>Filter();
   search.TextChanged+=(s,e)=>{debounce.Stop();debounce.Start();};group.SelectionChanged+=(s,e)=>Filter();
   list.SelectionChanged+=(s,e)=>SelectRow();
   PreviewKeyDown+=(s,e)=>{
    if(e.Key==Key.Escape&&!group.IsDropDownOpen&&!bagPicker.IsDropDownOpen){e.Handled=true;Close();}
    if(Keyboard.Modifiers!=ModifierKeys.Control)return;
    if(e.Key==Key.K){search.Focus();search.SelectAll();e.Handled=true;}
    if(e.Key==Key.N){owner.OpenBrowser(fx);e.Handled=true;}
   };
   Closed+=(s,e)=>{debounce.Stop();life.Cancel();if(request!=null)request.Cancel();model.Content=null;};
   Loaded+=(s,e)=>LoadIndex();
  }
  async void LoadIndex(){
   int seq=++revision;
   count.Text=effects?"Načítám místní efekty GTA VI…":"Načítám modely…";
   try{
    var rows=await owner.ReadIndex(effects,life.Token);
    if(life.IsCancellationRequested||seq!=revision)return;
    data=rows;var prev=group.SelectedItem as string;
    var categories=rows.Select(x=>x.Family).Distinct().OrderBy(x=>x).ToList();
    categories.Insert(0,effects?"Všechny efekty":"Všechny předměty");
    group.ItemsSource=categories;
    if(effects)group.ToolTip=rows.Any(x=>x.Key==x.Name)?"Částicové efekty a shadery GTA VI":"Částice nejsou dostupné, zobrazuji shadery";
    group.SelectedItem=prev!=null&&categories.Contains(prev)?prev:!effects&&categories.Contains("Nábytek")?"Nábytek":categories[0];
    search.Focus();
   }catch(OperationCanceledException){}catch(Exception e){count.Text="Seznam se nepodařilo načíst";note.Text=e.Message;}
  }
  async void Filter(){
   debounce.Stop();if(group.SelectedIndex<0||life.IsCancellationRequested)return;
   int seq=++revision;
   string category=group.SelectedIndex==0?null:(string)group.SelectedItem, q=search.Text.Trim();
   var source=data;bool extra=option.IsChecked==true;
   var rows=await Task.Run(()=>source.Where(r=>(effects?!extra||r.Pictures!=null:extra||!r.Technical)&&(category==null||r.Family==category)&&(q.Length==0||r.Name.IndexOf(q,StringComparison.OrdinalIgnoreCase)>=0||r.Key.IndexOf(q,StringComparison.OrdinalIgnoreCase)>=0||r.Family.IndexOf(q,StringComparison.CurrentCultureIgnoreCase)>=0)).ToList());
   if(life.IsCancellationRequested||seq!=revision)return;
   count.Text=rows.Count.ToString("N0")+" položek   ·   A–Z   ·   hledat přes Ctrl+K";
   list.ItemsSource=rows;list.SelectedIndex=rows.Count==0?-1:effects&&q.Length==0?Math.Max(0,rows.FindIndex(row=>row.Pictures!=null)):0;
   if(rows.Count>0)list.ScrollIntoView(list.SelectedItem);else SelectRow();
  }
  void CycleMap(){
   if(maps.Length==0)return;
   mapIndex=mapIndex+1>=maps.Length?-1:mapIndex+1;
   ShowMap();
  }
  void ShowMap(){
   bool full=mapIndex>=0;
   if(effects&&maps.Length>0){
    int i=full?mapIndex:0;
    var row=list.SelectedItem as Record;
    if(maps[i]==null&&row!=null&&row.Pictures!=null){
     try{
      var bitmap=new BitmapImage();
      bitmap.BeginInit();bitmap.CacheOption=BitmapCacheOption.OnLoad;
      bitmap.UriSource=new Uri(row.Pictures[i],UriKind.Absolute);
      bitmap.EndInit();bitmap.Freeze();maps[i]=bitmap;
     }catch(Exception){note.Text="Texturu se nepodařilo načíst.\n"+row.Note;full=false;}
    }
   }
   bool thumb=effects&&!full&&maps.Length>0;
   textureButton.Visibility=maps.Length==0?Visibility.Collapsed:Visibility.Visible;
   textureButton.Content=full?(mapIndex+1<maps.Length?(mapIndex+1)+" / "+maps.Length+"  ·  Další  ›":effects?"Zpět":"3D model"):effects?"Zvětšit":"Textury  ·  "+maps.Length;
   picture.Source=full?maps[mapIndex]:thumb?maps[0]:null;
   picture.Visibility=picture.Source==null?Visibility.Collapsed:Visibility.Visible;
   picture.HorizontalAlignment=thumb?HorizontalAlignment.Left:HorizontalAlignment.Stretch;
   picture.Width=thumb?108:double.NaN;
   picture.Margin=new Thickness(0,0,0,full?28:0);
   scroll.Margin=new Thickness(thumb?120:0,0,0,thumb?30:0);
   scroll.Visibility=full?Visibility.Collapsed:Visibility.Visible;
   preview.Visibility=effects||full?Visibility.Collapsed:Visibility.Visible;
  }
  async void SelectRow(){
   if(request!=null)request.Cancel();
   var r=list.SelectedItem as Record;
   var skins=BagSkin.All.Where(x=>r!=null&&r.Model!=null&&r.Key==x.Key&&r.Name.EndsWith("_player_"+x.Model,StringComparison.OrdinalIgnoreCase)).ToArray();
   var bag=BagSkin.Selected(skins);
   updatingBags=true;
   bagPicker.Visibility=skins.Length>1?Visibility.Visible:Visibility.Collapsed;
   bagPicker.ItemsSource=skins;bagPicker.SelectedItem=bag;
   updatingBags=false;
   model.Content=null;headline.Text=r==null?"":bag==null?r.Name:bag.Title;key.Text=r==null?"":r.Key;
   note.Text=r==null?"Žádná shoda. Změň kategorii nebo hledaný výraz.":r.Note;
   maps=new ImageSource[0];mapIndex=-1;scroll.ScrollToTop();
   if(r!=null&&r.Pictures!=null)maps=new ImageSource[r.Pictures.Length];
   ShowMap();
   if(r==null||r.Model==null||life.IsCancellationRequested)return;
   var current=new CancellationTokenSource();request=current;
   try{
    note.Text="Načítám 3D náhled…";await Task.Delay(135,current.Token);
    var asset=await Task.Run(()=>Asset.FetchCommand(StudioPaths.Root,bag==null?"world "+r.Key:bag.Command,current.Token),current.Token);
    current.Token.ThrowIfCancellationRequested();asset.Mount();var bounds=asset.Group.Bounds;
    if(bounds.IsEmpty)throw new InvalidDataException("Prázdný model.");
    center=new Point3D(bounds.X+bounds.SizeX/2,bounds.Y+bounds.SizeY/2,bounds.Z+bounds.SizeZ/2);
    radius=Math.Max(.02,new Vector3D(bounds.SizeX,bounds.SizeY,bounds.SizeZ).Length/2);
    maps=asset.Group.Children.OfType<GeometryModel3D>().Select(m=>m.Material).OfType<DiffuseMaterial>().Select(m=>m.Brush).OfType<ImageBrush>().Select(b=>b.ImageSource).Where(b=>b!=null).Distinct().ToArray();
    zoom=1;model.Content=asset.Group;Orbit();
    var n=asset.Group.Children.OfType<GeometryModel3D>().Count();
    note.Text=maps.Length==0?"Jen geometrie · chybí čitelná barevná textura":maps.Length<n?"Textury u "+maps.Length+" z "+n+" částí":maps.All(b=>b.Width<=4&&b.Height<=4)?"Jednobarevný materiál · textura do 4 px":"";
    ShowMap();
   }catch(OperationCanceledException){}catch(Exception e){if(!current.IsCancellationRequested)note.Text="Náhled není dostupný.\n"+e.Message;}
   finally{if(request==current)request=null;current.Dispose();}
  }
  void Orbit(){
   if(model.Content==null)return;
   var from=new Vector3D(Math.Sin(yaw)*Math.Cos(elev),-Math.Cos(yaw)*Math.Cos(elev),Math.Sin(elev));
   var aspect=preview.ActualWidth/Math.Max(preview.ActualHeight,1);
   double distance=radius*Math.Max(1,aspect)*2.7/zoom;
   camera.Position=center+distance*from;camera.LookDirection=-from;camera.NearPlaneDistance=Math.Max(.001,distance/10000);camera.FarPlaneDistance=distance+radius*3;
  }
 }
}
