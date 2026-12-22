using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using System.Globalization;
using System.Threading;
using System.Threading.Tasks;

sealed partial class AnimationController {
 readonly Window w;
 readonly PageHost pages;
 readonly StudioPaths paths;
 readonly LibrarySession library;
 public string ActorId {get{return actor;}}
 public TextBox SearchBox {get{return query;}}
 public event Action<string> CharacterRequested;
 public event Action ActorChanged;

 T C<T>(string id) where T:class{return w.FindName(id) as T;}
 Button B(string id){return C<Button>(id);}
 TextBlock L(string id){return C<TextBlock>(id);}
 Slider S(string id){return C<Slider>(id);}
 ComboBox D(string id){return C<ComboBox>(id);}
 ListBox rows;TextBox query;Viewport3D world;
 PerspectiveCamera cam=new PerspectiveCamera();
 Model3DGroup content=new Model3DGroup(),floor=new Model3DGroup();
 double yaw=.65,elev=.30,distance=4,time=0;
 Point3D focus=new Point3D(0,0,1);
 Point mouse;
 bool moving,pan,loop=true,playing,ignore;
 string mode="Clips",actor="mandy";
 Item current,chosen;
 Asset main,prop;
 CancellationTokenSource active,activeProp;
 DispatcherTimer delay=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(185)},propDelay=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(230)};
 Stopwatch watch=new Stopwatch();
 double last;
 void mark(string id,bool yes){B(id).Background=yes?ViewResources.Tide:ViewResources.Slate;B(id).Foreground=yes?ViewResources.Ink:Brushes.White;}
 void bind(string id,Action callback){B(id).Click+=(a,b)=>callback();}
 public AnimationController(PageHost pages,StudioPaths paths,LibrarySession library){
  this.pages=pages;
  this.paths=paths;
  this.library=library;
  w=pages.Window;
  pages.LeavingHome+=()=>SetPlaying(false);
  library.Loaded+=OnLibraryLoaded;
  rows=C<ListBox>("Rows");query=C<TextBox>("Query");world=C<Viewport3D>("World");
  world.Camera=cam;cam.FieldOfView=42;cam.UpDirection=new Vector3D(0,0,1);
  var g=new Model3DGroup();
  g.Children.Add(new AmbientLight(Color.FromRgb(112,119,135)));
  g.Children.Add(new DirectionalLight(Color.FromRgb(206,211,219),new Vector3D(-.4,.7,-1)));
  g.Children.Add(new DirectionalLight(Color.FromRgb(107,121,125),new Vector3D(.8,-.4,-.3)));
  g.Children.Add(floor);g.Children.Add(content);
  world.Children.Add(new ModelVisual3D{Content=g});GridLines();Camera();
  foreach(string button in new[]{"Clips","Models","Scenes"})bind(button,()=>Mode(button));
  foreach(string name in new[]{"Mandy","Vicki"})bind(name,()=>{var id=name.ToLowerInvariant();if(mode=="Models"&&!live){if(CharacterRequested!=null)CharacterRequested("cs_"+id);}else Actor(id);});
  bind("Live",GoLive);bind("Reset",Fit);bind("Clear",()=>query.Clear());
  bind("GridBtn",()=>{if(floor.Children.Count==0)GridLines();else floor.Children.Clear();mark("GridBtn",floor.Children.Count!=0);});
  bind("Play",Toggle);bind("Back",()=>Step(-1));bind("Next",()=>Step(1));bind("Repeat",()=>{loop=!loop;mark("Repeat",loop);});
  bind("Copy",()=>{if(current!=null)try{Clipboard.SetText(current.Id);}catch(System.Runtime.InteropServices.COMException){L("Status").Text="Schránka není dostupná.";}});
  bind("Place",()=>{var item=D("Match").SelectedItem as Item;if(item!=null)LoadProp(item);else L("PropInfo").Text="Vyber model z nabídky.";});
  bind("Remove",RemoveProp);
  foreach(string n in new[]{"X","Y","Z","A"})S(n).ValueChanged+=(a,b)=>MoveProp();
  D("Match").AddHandler(TextBox.TextChangedEvent,new TextChangedEventHandler((a,b)=>{
    if(ignore||D("Match").SelectedItem!=null||!D("Match").IsKeyboardFocusWithin)return;propDelay.Stop();propDelay.Start();}));
  propDelay.Tick+=(a,b)=>{propDelay.Stop();PropList(D("Match").Text,true);};
  rows.SelectionChanged+=(a,b)=>{if(!ignore&&rows.SelectedItem!=null)Select(rows.SelectedItem as Item,false);};
  D("Category").SelectionChanged+=(a,b)=>{if(!ignore)Filter();};
  query.TextChanged+=(a,b)=>{C<TextBlock>("Placeholder").Visibility=query.Text.Length==0?Visibility.Visible:Visibility.Collapsed;delay.Stop();delay.Start();};
  delay.Tick+=(a,b)=>{delay.Stop();Filter();};
  S("Seek").ValueChanged+=(a,b)=>{if(!ignore&&main!=null)Seek(S("Seek").Value);};
  var stage=C<Grid>("Stage");ViewResources.RoundSurface(stage);
  stage.MouseDown+=(a,b)=>{mouse=b.GetPosition(stage);moving=true;pan=b.RightButton==MouseButtonState.Pressed;stage.CaptureMouse();};
  stage.LostMouseCapture+=(a,b)=>moving=false;
  stage.MouseUp+=(a,b)=>stage.ReleaseMouseCapture();
  stage.MouseMove+=(a,b)=>{if(!moving)return;var m=b.GetPosition(stage);var diff=m-mouse;mouse=m;
    if(pan){var dir=cam.LookDirection;dir.Normalize();var right=Vector3D.CrossProduct(dir,cam.UpDirection);right.Normalize();var up=Vector3D.CrossProduct(right,dir);
     focus+=(-diff.X*right+diff.Y*up)*distance/Math.Max(stage.ActualWidth,1)*.75;}
    else{yaw-=diff.X*.008;elev=Math.Max(-1.5,Math.Min(1.5,elev+diff.Y*.008));}
    Camera();};
  stage.MouseWheel+=(a,b)=>{distance=Math.Min(1e6,Math.Max(.03,distance*Math.Pow(.88,b.Delta/120.0)));Camera();};
  w.PreviewKeyDown+=(a,b)=>{if(!pages.IsHome||query.IsKeyboardFocusWithin||D("Match").IsKeyboardFocusWithin||D("Category").IsKeyboardFocusWithin)return;
    if(b.Key==Key.Space){Toggle();b.Handled=true;}else if(b.Key==Key.F){Fit();b.Handled=true;}};
  w.Closed+=(a,b)=>{if(active!=null)active.Cancel();if(activeProp!=null)activeProp.Cancel();playTimer.Stop();delay.Stop();propDelay.Stop();};
  watch.Start();playTimer.Tick+=Render;
  w.StateChanged+=(sender,arg)=>{if(w.WindowState==WindowState.Minimized){playTimer.Stop();pulse.Stop();if(shared!=null)shared.Write(0,0);}else{last=watch.Elapsed.TotalSeconds;if(playing)playTimer.Start();pulse.Start();}};
  w.Activated+=(sender,arg)=>playTimer.Interval=TimeSpan.FromMilliseconds(42);
  w.Deactivated+=(sender,arg)=>playTimer.Interval=TimeSpan.FromMilliseconds(100);
  bind("Arrest",Arrest);
  C<CheckBox>("Duo").Click+=(s,e)=>{QueueChanged(D("Order").SelectedIndex);if(current!=null&&current.Grouped&&!live)Select(current,true);};
  SetupQueue();mark("GridBtn",true);mark("Repeat",true);Actor(actor);SetPlaying(false);
 }
 void GridLines(){
  var mesh=new MeshGeometry3D();
  for(int n=-25;n<=25;n++){
   double d=n*.5,h=n%5==0?.004:.0016;
   foreach(bool x in new[]{true,false}){
    int i=mesh.Positions.Count;
    foreach(var p in new[]{new Point(-12.5,d-h),new Point(12.5,d-h),new Point(12.5,d+h),new Point(-12.5,d+h)})
     mesh.Positions.Add(new Point3D(x?p.X:p.Y,x?p.Y:p.X,-.002));
    foreach(int k in new[]{0,1,2,2,3,0})mesh.TriangleIndices.Add(i+k);
   }
  }
  var mat=new DiffuseMaterial(new SolidColorBrush(Color.FromArgb(95,63,83,100)));
  floor.Children.Add(new GeometryModel3D(mesh,mat){BackMaterial=mat});
 }
 void Camera(){
  double ce=Math.Cos(elev);
  var off=distance*new Vector3D(Math.Sin(yaw)*ce,-Math.Cos(yaw)*ce,Math.Sin(elev));
  cam.Position=focus+off;cam.LookDirection=-off;cam.NearPlaneDistance=Math.Max(.0005,distance*.001);cam.FarPlaneDistance=distance*100+100;
 }
 void Fit(){
  if(main==null&&!live)return;var r=content.Bounds;if(r.IsEmpty)return;
  if(main!=null&&main.Partner!=null){
   for(var performer=main;performer!=null;performer=performer.Partner)foreach(var frame in performer.Sequence)
    for(int j=0;j<frame.Length;j+=3)r.Union(new Point3D(frame[j],frame[j+1],frame[j+2]));
  }
  focus=new Point3D(r.X+r.SizeX/2,r.Y+r.SizeY/2,r.Z+r.SizeZ/2);
  distance=Math.Max(.1,Math.Sqrt(r.SizeX*r.SizeX+r.SizeY*r.SizeY+r.SizeZ*r.SizeZ)*1.5*Math.Max(1,world.ActualWidth/Math.Max(1,world.ActualHeight)));Camera();
 }
 readonly DispatcherTimer playTimer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(42)};
 void SetPlaying(bool on){playing=on&&main!=null&&main.Duration>0;if(playing&&w.WindowState!=WindowState.Minimized)playTimer.Start();else playTimer.Stop();B("Play").Content=playing?"Pozastavit":"Přehrát";last=watch.Elapsed.TotalSeconds;}
 void Toggle(){if(main!=null&&time>=main.Duration)Seek(0);SetPlaying(!playing);}
 void Step(int n){if(main==null||main.Duration<=0)return;SetPlaying(false);Seek(time+n*main.Stride/main.Fps);}
 void Seek(double t){
  if(main==null)return;
  time=Math.Max(0,Math.Min(main.Duration,t));main.Show(time);
  ignore=true;S("Seek").Value=time;ignore=false;
  if(main.Sequence.Count>0){
   int segment=Array.FindLastIndex(main.Starts,x=>x<=time*24+.0001);
   if(segment>=0&&segment<playlist.Count&&prepared==generation)L("Title").Text=(segment+1)+" / "+playlist.Count+"   ·   "+playlist[segment].Display;
  }
  L("Timer").Text=main.Duration==0?"Statický model":time.ToString("0.00")+" / "+main.Duration.ToString("0.00")+" s";
 }
 static readonly double[] rates={.25,.5,1,1.5,2};
 void Render(object sender,EventArgs e){
  if(!playing||main==null)return;
  double now=watch.Elapsed.TotalSeconds,t=time+(now-last)*rates[Math.Max(0,D("Rate").SelectedIndex)];last=now;
  if(t>main.Duration){if(loop)t%=main.Duration;else SetPlaying(false);} Seek(t);
 }

 readonly DispatcherTimer pulse=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(65)};
 System.IO.MemoryMappedFiles.MemoryMappedFile pipe;
 System.IO.MemoryMappedFiles.MemoryMappedViewAccessor shared;
 int seq;
 double nextRead;
 bool live,connected;
 string lastPose="";
 Model3DGroup rig=new Model3DGroup();
 void Connect(){
  try{
   pipe=System.IO.MemoryMappedFiles.MemoryMappedFile.CreateOrOpen("VISE.MotionStudio.Pose.1",256);
   shared=pipe.CreateViewAccessor();
  }catch(Exception e){L("Foot").Text=e.Message;}
  pulse.Tick+=(sender,e)=>TickPose();pulse.Start();
  w.Closed+=(sender,e)=>{pulse.Stop();if(shared!=null){shared.Write(0,0);shared.Dispose();}if(pipe!=null)pipe.Dispose();};
 }
 void TickPose(){
  if(shared!=null){
   if(!live&&main!=null&&main.Joints.Count>0){
    var joints=main.Joints[Math.Max(0,Math.Min(main.Joints.Count-1,main.last))];
    seq=seq>=2000000000?1:seq+1;
    shared.Write(0,-seq);
    shared.WriteArray<float>(8,joints,0,33);
    shared.Write(4,actor=="mandy"?1:2);
    shared.Write(140,seq);shared.Write(0,seq);
   }else shared.Write(0,0);
  }
  if(watch.Elapsed.TotalSeconds<nextRead)return;
  nextRead=watch.Elapsed.TotalSeconds+(live?.22:2.0);
  connected=false;
  try{
   if(!String.IsNullOrEmpty(paths.Runner)&&(DateTime.UtcNow-File.GetLastWriteTimeUtc(paths.PosePath)).TotalSeconds<3){
    var raw=File.ReadAllText(paths.PosePath);
    var fields=raw.Split('"')[3].Split('|');
    if(fields.Length==13){
     connected=true;
     if(live&&raw!=lastPose){
      var points=fields.Skip(2).Select(v=>v.Split(',').Select(x=>double.Parse(x,CultureInfo.InvariantCulture)).ToArray()).Select(a=>new Point3D(a[0],a[1],a[2])).ToArray();
      if(points.Any(p=>!((p-new Point3D()).Length<4)))throw new InvalidDataException();
      DrawRig(points);lastPose=raw;
      L("Status").Text="11 bodů   •   vzorek "+fields[0];
      L("Sub").Text="Hráč   •   "+fields[1]+"   •   Ctrl + Shift + F8 ve hře pozastaví přenos";
     }
    }
   }
  }catch(Exception){connected=false;}
  B("Live").Content=connected?"● VISE":"VISE • vyp.";
  if(live&&!connected)L("Status").Text="Přenos hráče zapneš ve hře přes Ctrl + Shift + F8.";
 }
 void DrawRig(Point3D[] pts){
  // Points 5 and 6 are SKEL_L_Thigh and SKEL_R_Thigh in both pose streams.
  int[] links={0,1,1,2,1,3,1,4,0,5,0,6,5,7,6,8,7,9,8,10};
  rig.Children.Clear();rig.Children.Add(RigGeometry.Create(pts,links,.034));
 }
 void GoLive(){
  if(!paths.LiveAvailable(w))return;
  StopMix();C<Border>("Playlist").Visibility=Visibility.Collapsed;
  if(active!=null)active.Cancel();RemoveProp();SetPlaying(false);main=null;current=null;
  live=true;mark("Live",true);lastPose="";nextRead=0;
  content.Children.Clear();content.Children.Add(rig);focus=new Point3D(0,0,-.12);distance=4.4;yaw=.35;elev=.15;Camera();
  floor.Transform=new TranslateTransform3D(0,0,-1);
  L("Title").Text="VISE • živá kostra hráče";L("Timer").Text="";L("Sub").Text="";TickPose();
 }
 public void OpenBlender(){
  try{
   var start=new ProcessStartInfo(paths.BlenderPath,"--factory-startup --disable-autoexec --python \""+Path.Combine(StudioPaths.Root,"Blender","ViseLive.py")+"\""){UseShellExecute=false};
   Process.Start(start);
  }catch(Exception e){L("Status").Text=e.Message;}
 }

 public void Start(){
  Connect();
  mode="Models";
  ShowLibrary();
 }

 public void OpenClips(){
  pages.Home();
  if(mode!="Clips"||live)Mode("Clips");
  ShowLibrary();
 }

 async void ShowLibrary(){
  try{
   var loading=library.EnsureLoaded();
   if(!loading.IsCompleted)L("Status").Text="Připravuji knihovnu… První načtení může trvat několik minut.";
   await loading;
  }catch(OperationCanceledException){}
  catch(Exception e){L("Status").Text=e.Message;}
 }

 void OnLibraryLoaded(){
  if(live)return;
  Mode(mode,true);
  Actor(actor);
 }

 IReadOnlyList<Item> Library{get{return mode=="Models"?library.Models:library.Clips;}}
 void Mode(string m,bool keepQuery=false){((UIElement)w.Content).InvalidateVisual();StopMix();C<Border>("Playlist").Visibility=m=="Models"?Visibility.Collapsed:Visibility.Visible;live=false;mark("Live",false);
  if(active!=null)active.Cancel();RemoveProp();current=null;mode=m;QueueButtons();
  SetPlaying(false);main=null;content.Children.Clear();
  foreach(var i in new[]{"Models","Clips","Scenes"})mark(i,m==i);
  B("Mandy").IsEnabled=B("Vicki").IsEnabled=true;
  C<Border>("Props").Visibility=m=="Scenes"?Visibility.Visible:Visibility.Collapsed;
  ignore=true;if(!keepQuery)query.Clear();
  D("Category").ItemsSource=new[]{"Všechny kategorie"}.Concat(Library.Select(i=>i.Category).Distinct().OrderBy(x=>x)).ToList();
  D("Category").SelectedIndex=0;ignore=false;delay.Stop();
  L("Title").Text=m=="Models"?"Vyber model":m=="Scenes"?"Vyber animaci a rekvizitu":"Vyber animaci";
  L("Sub").Text="";L("Timer").Text="";L("Status").Text=Library.Count==0?"Katalog není připraven.":"";
  L("Foot").Text=m=="Scenes"?"Odhad podle názvu klipu. Polohu rekvizity dolaď posuvníky.":"Myš otáčí pohled, pravé tlačítko posouvá, kolečko přibližuje. F obnoví záběr.";
  Filter();
 }
 void Filter(IEnumerable<Item> source=null){
  string[] terms=query.Text.Trim().ToLowerInvariant().Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
  var cat=D("Category").SelectedIndex>0?D("Category").SelectedItem as string:null;
  var items=(source??Library).Where(it=>(cat==null||cat==it.Category)&&(terms.Length==0||terms.All(it.Match))).ToList();
  if(cat=="Zatčení")items=items.OrderBy(i=>i.Rank).ThenBy(i=>i.Officer!=null?2:i.Second?1:0).ToList();
  ignore=true;rows.ItemsSource=items;if(current!=null&&items.Contains(current))rows.SelectedItem=current;ignore=false;
  L("Count").Text=items.Count.ToString("N0");
 }
 void MarkActor(string name){
  actor=name;
  if(ActorChanged!=null)ActorChanged();
  mark("Mandy",name=="mandy");mark("Vicki",name=="vicki");
 }
 void Actor(string name){
  if(actor!=name&&main!=null&&main.Sequence.Count>0)QueueChanged(D("Order").SelectedIndex);
  MarkActor(name);
  if(current!=null&&!current.Model){Select(current,true);return;}if(mode!="Models"&&!live)return;
  var preview=library.Models.FirstOrDefault(x=>x.Id==name);
  if(preview!=null){if(mode!="Models")Mode("Models");ignore=true;rows.SelectedItem=preview;ignore=false;Select(preview,false);}
 }
 async void Select(Item item,bool keep){StopMix();live=false;mark("Live",false);
  if(active!=null)active.Cancel();
  var source=active=new CancellationTokenSource();
  double at=keep?time:0;bool resume=!keep||playing;
  SetPlaying(false);
  if(!keep)RemoveProp();
  if(main!=null)content.Children.Remove(main.Group);main=null;current=item;QueueButtons();
  if(item.Id=="mandy"||item.Id=="vicki"){MarkActor(item.Id);}
  L("Title").Text=item.Display;L("Sub").Text=item.Path;L("Sub").ToolTip=item.Path;
  L("Status").Text="Načítám 3D data…";
  try{
   bool useIk=UseIK();var who=actor;
   bool duo=Together()&&item.Grouped;
   if(duo)L("Status").Text=item.Trio?"Načítám tři role…":"Načítám obě role…";
   var data=await Task.Run(()=>duo?DuoAsset(new[]{item},who,0,useIk,source.Token):Asset.Fetch(StudioPaths.Root,item,who,source.Token,useIk));

   if(source.IsCancellationRequested)return;
   main=data;main.Mount();content.Children.Add(main.Group);
   if(!keep){yaw=duo?1.3:item.Model?.32:3.55;elev=.19;}
   floor.Transform=new TranslateTransform3D(0,0,main.Group.Bounds.Z);
   S("Seek").Maximum=main.Duration;Seek(at);SetPlaying(resume&&pages.IsHome);if(!keep)Fit();
   L("Status").Text=main.Size.ToString("N0")+" bodů"+(main.Frames==0?"":"    ·    "+main.Frames+" snímků    ·    "+main.Fps.ToString("0.#")+" fps"+(main.Stride>1?"    ·    krok "+main.Stride:""));
   if(duo){
    var first=item.Primary;
    L("Status").Text=item.Trio?DuoText(data):RoleName(who)+"  ·  "+first.Display+"     /     "+RoleName(Other(who))+"  ·  "+first.Partner.Display;
    L("Sub").Text=first.Id+"   +   "+first.Partner.Id+(item.Trio?" + "+first.Helper.Id:"")+"    ·    "+item.Path;
   }
   if(mode=="Scenes"&&!keep)Suggest(item);
  }catch(Exception e){if(!source.IsCancellationRequested)L("Status").Text=e.Message;}
 }
 void RemoveProp(){
  if(activeProp!=null)activeProp.Cancel();
  if(prop!=null)content.Children.Remove(prop.Group);prop=null;chosen=null;
  L("PropInfo").Text="";ignore=true;D("Match").ItemsSource=null;D("Match").Text="";ignore=false;
 }
 void PropList(string term,bool open){
  var box=D("Match");ignore=true;string key=term.ToLowerInvariant();
  box.ItemsSource=library.Models.Where(x=>x.Match(key)).Take(150).ToList();
  box.Text=term;box.IsDropDownOpen=open;ignore=false;
 }
 void Suggest(Item item){
  string k=item.Key;
  string word=k.Contains("beachchair")?"levels.rpf:1602:411":k.Contains("sofa")||k.Contains("couch")?"sofa":k.Contains("@bed")||k.Contains("sleep")||k.Contains("lying")?"bed":k.Contains("bench")?"bench":item.Category=="Auta"?"dominator":item.Category=="Lodě a voda"?"boat":item.Category=="Sezení"?"chair":"";
  PropList(word,false);
  if(word!=""&&D("Match").Items.Count>0){D("Match").SelectedIndex=0;LoadProp((Item)D("Match").SelectedItem);}
  else L("PropInfo").Text="Zadej název modelu rekvizity a vyber ho ze seznamu.";
 }
 async void LoadProp(Item item){
  if(activeProp!=null)activeProp.Cancel();
  if(prop!=null)content.Children.Remove(prop.Group);prop=null;
  var source=activeProp=new CancellationTokenSource();
  chosen=item;L("PropInfo").Text="Načítám rekvizitu…";
  try{
   var data=await Task.Run(()=>Asset.Fetch(StudioPaths.Root,item,actor,source.Token));
   if(source.IsCancellationRequested)return;
   prop=data;prop.Mount();content.Children.Add(prop.Group);
   foreach(string key in new[]{"X","Y","Z","A"})S(key).Value=0;
   if(main!=null&&current!=null){
    string k=current.Key;
    double z=main.Group.Bounds.Z;
    if(item.Id=="levels.rpf:1449:2"||item.Id=="levels.rpf:1602:4"||item.Id=="levels.rpf:483:18"){
     S("A").Value=180;z=-.46;
     S("Y").Value=-.08;
    }else if(item.Id=="levels.rpf:1940:1"){z=-.56;S("Y").Value=k.Contains("@sit@")?-.93:0;}
    else if(item.Id=="levels.rpf:1602:411"){z=-.35;S("A").Value=180;}
    else if(item.Id=="levels.rpf:21:14"){S("X").Value=k.Contains("right")?-.95:.95;z=-.47;}
    S("Z").Value=z;
   }
   MoveProp();Fit();L("PropInfo").Text="Rekvizita • "+chosen.Display+"    ·    ruční zarovnání";
  }catch(Exception e){if(!source.IsCancellationRequested)L("PropInfo").Text=e.Message;}
 }
 void MoveProp(){
  if(prop==null)return;
  prop.Group.Transform=null;
  var r=prop.Group.Bounds;
  var t=new Transform3DGroup();
  t.Children.Add(new TranslateTransform3D(-r.X-r.SizeX/2,-r.Y-r.SizeY/2,-r.Z));
  t.Children.Add(new RotateTransform3D(new AxisAngleRotation3D(new Vector3D(0,0,1),S("A").Value)));
  t.Children.Add(new TranslateTransform3D(S("X").Value,S("Y").Value,S("Z").Value));
  prop.Group.Transform=t;
 }
}
