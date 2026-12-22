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
using System.Windows.Markup;
using System.Windows.Threading;
using System.Globalization;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Text.RegularExpressions;

partial class Item {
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
 public static List<Item> Load(string file,bool model) {
  var rows=new List<Item>();var cache=new Dictionary<string,string>();
  if(!File.Exists(file))return rows;
  foreach(string line in File.ReadLines(file)){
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
}
class Part {
 public SpecularMaterial[] Highlights;
 public Point3DCollection Base;public MeshGeometry3D Mesh;public GeometryModel3D Shape;public int Start;
}
class Asset {
 internal static readonly DependencyProperty PreviewTint=DependencyProperty.RegisterAttached("PreviewTint",typeof(bool),typeof(Asset),new PropertyMetadata(false));
 public Asset Partner;public string Lead;
 public Model3DGroup Group=new Model3DGroup();
 public List<Part> Parts=new List<Part>();
 public int[] Starts=new int[0];public List<float[]> Sequence=new List<float[]>();
 public int Frames,Stride,Size;
 public readonly List<Matrix3D> HeadFrames=new List<Matrix3D>();
 MatrixTransform3D hairPose;
 public double Fps;
 public List<float[]> Data=new List<float[]>();
 public double Duration{get{return Frames<=1?0:(Frames-1)/Fps;}}
 static int Bound(int n,int max){if(n<0||n>max)throw new InvalidDataException("Neplatná velikost modelu.");return n;}
 static float Num(BinaryReader r){float x=r.ReadSingle();if(!(Math.Abs(x)<1000000))throw new InvalidDataException("Neplatné souřadnice.");return x;}
 public static Asset Parse(Stream source,CancellationToken cancel){
  var a=new Asset();
  using(var r=new BinaryReader(new BufferedStream(source,262144))){
   uint magic=r.ReadUInt32();if(magic!=0x314d4348&&magic!=0x324d4348&&magic!=0x334d4348&&magic!=0x344d4348&&magic!=0x354d4348&&magic!=0x364d4348&&magic!=0x374d4348)throw new InvalidDataException("Nepodporovaná verze náhledu HCM.");
   bool layered=magic==0x374d4348;
   bool mix=magic==0x354d4348;
   int count=Bound(r.ReadInt32(),8192),indices=0;
   for(int m=0;m<count;m++){
    cancel.ThrowIfCancellationRequested();
    int n=Bound(r.ReadInt32(),2000000-a.Size),ni=Bound(r.ReadInt32(),12000000-indices);
    if(ni%3!=0)throw new InvalidDataException("Nesprávný počet indexů.");
    uint rgb=r.ReadUInt32();
    var pos=new Point3DCollection(n);var ix=new Int32Collection(ni);
    for(int i=0;i<n;i++)pos.Add(new Point3D(Num(r),Num(r),Num(r)));
    Vector3DCollection normals=null;
    if((layered||magic==0x334d4348)&&r.ReadByte()!=0){
     normals=new Vector3DCollection(n);
     for(int k=0;k<n;k++)normals.Add(new Vector3D(Num(r),Num(r),Num(r)));
    }
    for(int i=0;i<ni;i++)ix.Add(Bound(r.ReadInt32(),n-1));
    var geo=new MeshGeometry3D{Positions=pos,TriangleIndices=ix};
    if(normals!=null)geo.Normals=normals;
    Brush brush=new SolidColorBrush(Color.FromRgb((byte)(rgb>>16),(byte)(rgb>>8),(byte)rgb));
    SpecularMaterial[] highlights=null;
    if(layered||mix||magic==0x324d4348||magic==0x334d4348||magic==0x344d4348||magic==0x364d4348){
     int tw=Bound(r.ReadInt32(),2048);
     if(tw>0){
      int th=Bound(r.ReadInt32(),2048);
      byte[] raw=r.ReadBytes(checked(tw*th*4));
      if(raw.Length!=tw*th*4||th==0)throw new InvalidDataException("Textura je neúplná.");
      var picture=System.Windows.Media.Imaging.BitmapSource.Create(tw,th,96,96,PixelFormats.Bgra32,null,raw,tw*4);
      picture.Freeze();
      brush=new ImageBrush(picture){ViewportUnits=BrushMappingMode.Absolute,Viewport=new Rect(0,0,1,1),TileMode=TileMode.Tile};
      if((layered||magic==0x334d4348)&&rgb==0x91aabb)brush.SetValue(PreviewTint,true);
      var uv=new PointCollection(n);
      for(int k=0;k<n;k++)uv.Add(new Point(Num(r),Num(r)));
      geo.TextureCoordinates=uv;
      if(layered){
       int lobes=Bound(r.ReadByte(),2);
       if(lobes>0)highlights=new SpecularMaterial[lobes];
       for(int l=0;l<lobes;l++){
        byte[] mask=r.ReadBytes(tw*th);
        if(mask.Length!=tw*th)throw new InvalidDataException("Neúplná mapa odlesků.");
        for(int p=0;p<mask.Length;p++){
         int j=p*4;
         raw[j]=raw[j+1]=raw[j+2]=raw[j+3]=mask[p];
        }
        var gloss=System.Windows.Media.Imaging.BitmapSource.Create(tw,th,96,96,PixelFormats.Pbgra32,null,raw,tw*4);
        gloss.Freeze();
        var layer=new ImageBrush(gloss){ViewportUnits=BrushMappingMode.Absolute,Viewport=new Rect(0,0,1,1),TileMode=TileMode.Tile};
        highlights[l]=new SpecularMaterial(layer,l==0?16:85);
        highlights[l].Freeze();
       }
      }
     }
    }
    var mat=new DiffuseMaterial(brush);
    var shape=new GeometryModel3D(geo,mat){BackMaterial=mat}; shape.Freeze();
    a.Parts.Add(new Part{Start=a.Size*3,Base=pos,Shape=shape,Highlights=highlights});a.Size+=n;indices+=ni;
   }
   if(a.Size==0||indices==0)throw new InvalidDataException("Model neobsahuje geometrii.");
   if(mix){
    a.Frames=Bound(r.ReadInt32(),3600);a.Fps=24;a.Stride=Bound(r.ReadInt32(),a.Frames);
    a.Starts=new int[Bound(r.ReadInt32(),12)];
    if(a.Stride<1||a.Frames<2||a.Starts.Length<1)throw new InvalidDataException("Neplatná sestava.");
    for(int j=0;j<a.Starts.Length;j++){
     a.Starts[j]=Bound(r.ReadInt32(),a.Frames-1);
     if(j==0?a.Starts[j]!=0:a.Starts[j]<=a.Starts[j-1])throw new InvalidDataException("Pořadí klipů.");
    }
   }else{a.Frames=Bound(r.ReadInt32(),1000000);a.Fps=Num(r);}
   if(a.Frames>0&&(a.Fps<=0||a.Fps>1000))throw new InvalidDataException("Neplatná frekvence.");
   int moving=a.Size-(mix||magic==0x344d4348?a.Parts.Last().Base.Count:0);
   if(moving<=0)throw new InvalidDataException("Chybí tělo modelu.");
   int limit=Math.Max(2,384*1024*1024/(12*moving+196));
   if(!mix)a.Stride=Math.Max(1,(int)Math.Ceiling((a.Frames-1)/(double)(limit-1)));
   if(mix&&1+(a.Frames-1+a.Stride-1)/a.Stride>limit)throw new InvalidDataException("Příliš velká sestava.");
   var bytes=new byte[moving*12];
   for(int i=0;i<a.Frames;i++){
    cancel.ThrowIfCancellationRequested();
    if(mix){
     var full=new float[45];for(int j=0;j<full.Length;j++)full[j]=Num(r);
     a.Sequence.Add(full);
     if(i%a.Stride!=0&&i!=a.Frames-1)continue;
     var reduced=new float[33];for(int j=0;j<33;j++)reduced[j]=full[j]-full[j%3];a.Joints.Add(reduced);
    }
    if(magic==0x324d4348||magic==0x344d4348||magic==0x364d4348){
     var joints=new float[33];for(int j=0;j<33;j++)joints[j]=Num(r);
     if(i%a.Stride==0||i==a.Frames-1)a.Joints.Add(joints);
    }
    if(mix||magic==0x344d4348||magic==0x364d4348){
     var m=new float[16];for(int j=0;j<16;j++)m[j]=Num(r);
     if(i%a.Stride==0||i==a.Frames-1)a.HeadFrames.Add(new Matrix3D(m[0],m[1],m[2],0,m[4],m[5],m[6],0,m[8],m[9],m[10],0,m[12],m[13],m[14],1));
    }
    int got=0;
    while(got<bytes.Length){int block=r.Read(bytes,got,bytes.Length-got);if(block<=0)throw new EndOfStreamException();got+=block;}
    if(i%a.Stride!=0&&i!=a.Frames-1)continue;
    var f=new float[moving*3];Buffer.BlockCopy(bytes,0,f,0,bytes.Length);
    for(int j=0;j<f.Length;j++)if(!(Math.Abs(f[j])<1000000))throw new InvalidDataException("Chybná poloha snímku.");
    a.Data.Add(f);
   }
  }
  return a;
 }
 public void Mount(){
  Group=new Model3DGroup();
  foreach(var p in Parts){
   if(Frames==0)Group.Children.Add(p.Shape);
   else if(HeadFrames.Count>0&&p==Parts.Last()){
    hairPose=new MatrixTransform3D();var holder=new Model3DGroup{Transform=hairPose};holder.Children.Add(p.Shape);Group.Children.Add(holder);
   }
   else{
    var model=p.Shape.Clone();p.Mesh=(MeshGeometry3D)model.Geometry;
    Group.Children.Add(model);
   }
  }
  if(Partner!=null){Partner.Mount();Group.Children.Add(Partner.Group);} Show(0);
 }
 public int last=-1; public List<float[]> Joints=new List<float[]>();
 public void Show(double t){
  if(Partner!=null)Partner.Show(t);
  if(Data.Count==0)return;
  int i=Math.Min(Data.Count-1,(int)Math.Round(t*Fps/Stride));
  if(t>=Duration)i=Data.Count-1;
  if(i==last)return;
  var f=Data[i];
  if(hairPose!=null)hairPose.Matrix=HeadFrames[i];
  foreach(var p in Parts){
   if(hairPose!=null&&p==Parts.Last())continue;
   var pos=new Point3DCollection(p.Base.Count);int j=p.Start;
   for(int k=0;k<p.Base.Count;k++,j+=3)pos.Add(new Point3D(f[j],f[j+1],f[j+2]));
   pos.Freeze();p.Mesh.Positions=pos;
  }
  last=i;
 }
 public static Asset Fetch(string root,Item item,string actor,CancellationToken token,bool solve=false){
  return FetchCommand(root,(item.Model?"model ":"clip ")+item.Id+(item.Model?"":" "+actor+(solve?" ik":"")),token);
 }
 public static Asset FetchCommand(string root,string command,CancellationToken token){
  string file=Path.Combine(root,"Engine",command.StartsWith("world levels.rpf:",StringComparison.Ordinal)?"motionparts.exe":"motionreader.exe");
  if(!File.Exists(file))throw new FileNotFoundException("Chybí čtečka modelu vedle přehrávače.");
  var info=new ProcessStartInfo(file,command){
   WorkingDirectory=root,UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,StandardErrorEncoding=Encoding.UTF8};
  using(var p=new Process{StartInfo=info})
  using(var timer=new CancellationTokenSource(120000))
  using(var both=CancellationTokenSource.CreateLinkedTokenSource(token,timer.Token)){
   token.ThrowIfCancellationRequested();p.Start();
   Action stop=delegate{try{if(!p.HasExited)p.Kill();}catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}};
   using(both.Token.Register(stop)){
    var err=p.StandardError.ReadToEndAsync();
    try{
     var a=Parse(p.StandardOutput.BaseStream,both.Token);
     if(!p.WaitForExit(6000)||p.ExitCode!=0)throw new InvalidDataException("Čtečka nedokončila výstup.");
     return a;
    }catch(Exception e){
     stop();token.ThrowIfCancellationRequested();
     if(timer.IsCancellationRequested)throw new TimeoutException("Načítání trvá přes dvě minuty.");
     if(err.Wait(800)&&err.Result.Trim().Length>0)throw new InvalidDataException(err.Result.Trim().Substring(0,Math.Min(260,err.Result.Trim().Length)));
     throw new InvalidDataException("Čtení selhalo. "+e.Message);
    }
   }
  }
 }
}
partial class Studio {
 static string Root=AppDomain.CurrentDomain.BaseDirectory;
 static Brush Ink=new SolidColorBrush(Color.FromRgb(39,20,58)),Tide=new SolidColorBrush(Color.FromRgb(105,224,193)),Slate=new SolidColorBrush(Color.FromRgb(81,57,104));
 Window w;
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
 List<Item> clips=new List<Item>(),models=new List<Item>();
 CancellationTokenSource active,activeProp;
 DispatcherTimer delay=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(185)},propDelay=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(230)};
 Stopwatch watch=new Stopwatch();
 double last;
 void mark(string id,bool yes){B(id).Background=yes?Tide:Slate;B(id).Foreground=yes?Ink:Brushes.White;}
 void bind(string id,Action callback){B(id).Click+=(a,b)=>callback();}
 public Studio(){
  w=(Window)XamlReader.Parse(Layout);SetupHub();
  w.Width=Math.Min(w.Width,SystemParameters.WorkArea.Width);w.Height=Math.Min(w.Height,SystemParameters.WorkArea.Height);
  rows=C<ListBox>("Rows");query=C<TextBox>("Query");world=C<Viewport3D>("World");
  world.Camera=cam;cam.FieldOfView=42;cam.UpDirection=new Vector3D(0,0,1);
  var g=new Model3DGroup();
  g.Children.Add(new AmbientLight(Color.FromRgb(112,119,135)));
  g.Children.Add(new DirectionalLight(Color.FromRgb(206,211,219),new Vector3D(-.4,.7,-1)));
  g.Children.Add(new DirectionalLight(Color.FromRgb(107,121,125),new Vector3D(.8,-.4,-.3)));
  g.Children.Add(floor);g.Children.Add(content);
  world.Children.Add(new ModelVisual3D{Content=g});GridLines();Camera();
  foreach(string button in new[]{"Clips","Models","Scenes"})bind(button,()=>Mode(button));
  foreach(string name in new[]{"Mandy","Vicki"})bind(name,()=>{var id=name.ToLowerInvariant();if(mode=="Models"&&!live)Cast("cs_"+id,null);else Actor(id);});
  bind("Live",GoLive);bind("Blender",OpenMonitor);w.Closed+=(s,e)=>{if(monitor!=null)monitor.Close();};bind("Reset",Fit);bind("Clear",()=>query.Clear());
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
  var stage=C<Grid>("Stage");RoundSurface(stage);
  stage.MouseDown+=(a,b)=>{mouse=b.GetPosition(stage);moving=true;pan=b.RightButton==MouseButtonState.Pressed;stage.CaptureMouse();};
  stage.LostMouseCapture+=(a,b)=>moving=false;
  stage.MouseUp+=(a,b)=>stage.ReleaseMouseCapture();
  stage.MouseMove+=(a,b)=>{if(!moving)return;var m=b.GetPosition(stage);var diff=m-mouse;mouse=m;
    if(pan){var dir=cam.LookDirection;dir.Normalize();var right=Vector3D.CrossProduct(dir,cam.UpDirection);right.Normalize();var up=Vector3D.CrossProduct(right,dir);
     focus+=(-diff.X*right+diff.Y*up)*distance/Math.Max(stage.ActualWidth,1)*.75;}
    else{yaw-=diff.X*.008;elev=Math.Max(-1.5,Math.Min(1.5,elev+diff.Y*.008));}
    Camera();};
  stage.MouseWheel+=(a,b)=>{distance=Math.Min(1e6,Math.Max(.03,distance*Math.Pow(.88,b.Delta/120.0)));Camera();};
  w.PreviewKeyDown+=(a,b)=>{if(page!=null||query.IsKeyboardFocusWithin||D("Match").IsKeyboardFocusWithin||D("Category").IsKeyboardFocusWithin)return;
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
   if(!String.IsNullOrEmpty(runner)&&(DateTime.UtcNow-File.GetLastWriteTimeUtc(PosePath)).TotalSeconds<3){
    var raw=File.ReadAllText(PosePath);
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
  rig.Children.Clear();rig.Children.Add(RigModel(pts,links,.034));
 }
 static Model3DGroup RigModel(Point3D[] pts,int[] links,double radius){
  var mesh=new MeshGeometry3D();
  for(int i=0;i<links.Length;i+=2){
   var a=pts[links[i]];var b=pts[links[i+1]];var dir=b-a;
   if(dir.Length<.001)continue;
   dir.Normalize();var u=Vector3D.CrossProduct(dir,Math.Abs(dir.Z)>.9?new Vector3D(1,0,0):new Vector3D(0,0,1));u.Normalize();
   var v=Vector3D.CrossProduct(dir,u);int n=mesh.Positions.Count;
   mesh.Positions.Add(a);mesh.Positions.Add(b);
   for(int j=0;j<8;j++){
    double angle=j*Math.PI/4;
    mesh.Positions.Add(a+(b-a)*.26+radius*(u*Math.Cos(angle)+v*Math.Sin(angle)));
    int x=n+2+j,y=n+2+(j+1)%8;
    foreach(int k in new[]{n,x,y,n+1,y,x})mesh.TriangleIndices.Add(k);
   }
  }
  var mat=new DiffuseMaterial(Brushes.Turquoise);var group=new Model3DGroup();group.Children.Add(new GeometryModel3D(mesh,mat){BackMaterial=mat});return group;
 }
 void GoLive(){
  if(!LiveAvailable())return;
  StopMix();C<Border>("Playlist").Visibility=Visibility.Collapsed;
  if(active!=null)active.Cancel();RemoveProp();SetPlaying(false);main=null;current=null;
  live=true;mark("Live",true);lastPose="";nextRead=0;
  content.Children.Clear();content.Children.Add(rig);focus=new Point3D(0,0,-.12);distance=4.4;yaw=.35;elev=.15;Camera();
  floor.Transform=new TranslateTransform3D(0,0,-1);
  L("Title").Text="VISE • živá kostra hráče";L("Timer").Text="";L("Sub").Text="";TickPose();
 }
 void OpenBlender(){
  try{
   var start=new ProcessStartInfo(BlenderPath,"--factory-startup --disable-autoexec --python \""+Path.Combine(Root,"Blender","ViseLive.py")+"\""){UseShellExecute=false};
   Process.Start(start);
  }catch(Exception e){L("Status").Text=e.Message;}
 }

 Task preparingLibrary;
 public async void Start(){
  Connect();
  try{
   L("Status").Text="Připravuji knihovnu… První načtení může trvat několik minut.";
   preparingLibrary=Task.Run(()=>{
    PrepareLibrary();
    clips=Item.Load(Path.Combine(Root,"Library","cliplist.tsv"),false);
    models=Item.Load(Path.Combine(Root,"Library","models.tsv"),true);
   });
   await preparingLibrary;
   if(!live){Mode("Models");Actor(actor);}
  }catch(Exception e){L("Status").Text=e.Message;}
 }
 List<Item> Library{get{return mode=="Models"?models:clips;}}
 void Mode(string m){if(opalRoot!=null)opalRoot.InvalidateVisual();StopMix();C<Border>("Playlist").Visibility=m=="Models"?Visibility.Collapsed:Visibility.Visible;live=false;mark("Live",false);
  if(active!=null)active.Cancel();RemoveProp();current=null;mode=m;QueueButtons();
  SetPlaying(false);main=null;content.Children.Clear();
  foreach(var i in new[]{"Models","Clips","Scenes"})mark(i,m==i);
  B("Mandy").IsEnabled=B("Vicki").IsEnabled=true;
  C<Border>("Props").Visibility=m=="Scenes"?Visibility.Visible:Visibility.Collapsed;
  ignore=true;query.Clear();
  D("Category").ItemsSource=new[]{"Všechny kategorie"}.Concat(Library.Select(i=>i.Category).Distinct().OrderBy(x=>x)).ToList();
  D("Category").SelectedIndex=0;ignore=false;delay.Stop();
  L("Title").Text=m=="Models"?"Vyber model":m=="Scenes"?"Vyber animaci a rekvizitu":"Vyber animaci";
  L("Sub").Text="";L("Timer").Text="";L("Status").Text=Library.Count==0?"Katalog není připraven.":"";
  L("Foot").Text=m=="Scenes"?"Odhad podle názvu klipu. Polohu rekvizity dolaď posuvníky.":"Myš otáčí pohled, pravé tlačítko posouvá, kolečko přibližuje. F obnoví záběr.";
  Filter();
 }
 void Filter(){
  string[] terms=query.Text.Trim().ToLowerInvariant().Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
  var cat=D("Category").SelectedIndex>0?D("Category").SelectedItem as string:null;
  var items=Library.Where(it=>(cat==null||cat==it.Category)&&(terms.Length==0||terms.All(it.Match))).ToList();
  if(cat=="Zatčení")items=items.OrderBy(i=>i.Rank).ThenBy(i=>i.Officer!=null?2:i.Second?1:0).ToList();
  ignore=true;rows.ItemsSource=items;if(current!=null&&items.Contains(current))rows.SelectedItem=current;ignore=false;
  L("Count").Text=items.Count.ToString("N0");
 }
 void Actor(string name){
  if(actor!=name&&main!=null&&main.Sequence.Count>0)QueueChanged(D("Order").SelectedIndex);
  lastCast=null;actor=name;mark("Mandy",name=="mandy");mark("Vicki",name=="vicki");
  if(current!=null&&!current.Model){Select(current,true);return;}if(mode!="Models"&&!live)return;
  var preview=models.FirstOrDefault(x=>x.Id==name);
  if(preview!=null){if(mode!="Models")Mode("Models");ignore=true;rows.SelectedItem=preview;ignore=false;Select(preview,false);}
 }
 async void Select(Item item,bool keep){StopMix();live=false;mark("Live",false);
  if(active!=null)active.Cancel();
  var source=active=new CancellationTokenSource();
  double at=keep?time:0;bool resume=!keep||playing;
  SetPlaying(false);
  if(!keep)RemoveProp();
  if(main!=null)content.Children.Remove(main.Group);main=null;current=item;QueueButtons();
  if(item.Id=="mandy"||item.Id=="vicki"){lastCast=null;actor=item.Id;mark("Mandy",actor=="mandy");mark("Vicki",actor=="vicki");}
  L("Title").Text=item.Display;L("Sub").Text=item.Path;L("Sub").ToolTip=item.Path;
  L("Status").Text="Načítám 3D data…";
  try{
   bool useIk=UseIK();var who=actor;
   bool duo=Together()&&item.Grouped;
   if(duo)L("Status").Text=item.Trio?"Načítám tři role…":"Načítám obě role…";
   var data=await Task.Run(()=>duo?DuoAsset(new[]{item},who,0,useIk,source.Token):Asset.Fetch(Root,item,who,source.Token,useIk));

   if(source.IsCancellationRequested)return;
   main=data;main.Mount();content.Children.Add(main.Group);
   if(!keep){yaw=duo?1.3:item.Model?.32:3.55;elev=.19;}
   floor.Transform=new TranslateTransform3D(0,0,main.Group.Bounds.Z);
   S("Seek").Maximum=main.Duration;Seek(at);SetPlaying(resume&&page==null);if(!keep)Fit();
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
  box.ItemsSource=models.Where(x=>x.Match(key)).Take(150).ToList();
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
   var data=await Task.Run(()=>Asset.Fetch(Root,item,actor,source.Token));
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
 static void Check(bool value,string label){if(!value)throw new Exception(label);}
 static byte[] Mock(int index){
  using(var ms=new MemoryStream())using(var w=new BinaryWriter(ms)){
   w.Write(0x314d4348); w.Write(1);w.Write(3);w.Write(3);w.Write(0x336699);
   for(int i=0;i<9;i++)w.Write((float)(i%4));
   w.Write(0);w.Write(1);w.Write(index);w.Write(3);w.Write(30f);
   for(int f=0;f<3;f++)for(int i=0;i<9;i++)w.Write((float)(i+f));
   return ms.ToArray();
  }
 }
 void Test(){
  TestCast();CheckCrop();TestWindowLink();Check(w.Icon!=null&&C<Image>("Brand").Source!=null,"icon");
  var testWard=CastWindow();
  var testDwm=(UserControl)XamlReader.Parse(ViewLayout);
  var wardrobePreview=new Preview(testWard,this);
  ShowPage(testWard,wardrobePreview.Close);Check(page==testWard&&Window.GetWindow(testWard)==w,"wardrobe page");
  // Exercise the WPF event route without sending keyboard input to the desktop.
  var picker=(Border)testWard.FindName("Picker");picker.Visibility=Visibility.Visible;
  var search=(TextBox)testWard.FindName("ClipSearch");
  var handle=new System.Windows.Interop.WindowInteropHelper(w).EnsureHandle();
  var escape=new KeyEventArgs(Keyboard.PrimaryDevice,System.Windows.Interop.HwndSource.FromHwnd(handle),0,Key.Escape);
  escape.RoutedEvent=Keyboard.PreviewKeyDownEvent;search.RaiseEvent(escape);
  if(!escape.Handled){escape.RoutedEvent=Keyboard.KeyDownEvent;search.RaiseEvent(escape);}
  Check(page==testWard&&picker.Visibility==Visibility.Collapsed,"Escape closes the clip picker and keeps the outfit");
  ShowPage(testDwm,null);Check(Window.GetWindow(testDwm)==w,"live page");Home();Check(page==null&&home.Visibility==Visibility.Visible,"home");
  Check(Item.Classify("vehicle_car",false)=="Auta","car");
  Check(Item.Classify("vehicle_boat",false)=="Lodě a voda","boat");
  Check(Item.Classify("lying_sofa_onleft",false)=="Spánek a leh","sofa");
  var payload=Mock(2);
  var model=Task.Run(()=>Asset.Parse(new MemoryStream(payload),CancellationToken.None)).Result;
  Check(model.Frames==3&&model.Size==3,"decode");
  model.Mount();main=model;content.Children.Add(model.Group);Fit();
  Seek(.04);Check(model.Parts[0].Mesh.Positions[0].X==1,"timeline");
  Seek(42);Check(model.Parts[0].Mesh.Positions[0].X==2,"last");
  bool caught=false;
  try{Asset.Parse(new MemoryStream(Mock(3)),CancellationToken.None);}catch(InvalidDataException){caught=true;}
  Check(caught,"mesh bounds");
  caught=false;
  try{Asset.Parse(new MemoryStream(payload,0,payload.Length-1),CancellationToken.None);}catch(EndOfStreamException){caught=true;}
  Check(caught,"truncated frame");
  clips.Add(new Item{Id="1:2:3",Name="lying_sofa",Path="lying_sofa",Category="Spánek a leh"});
  Mode("Scenes");query.Text="sofa";Filter();Check(rows.Items.Count==1,"search");
  Mode("Models");Check(rows.Items.Count==0,"switch");
  Actor("vicki");Check(actor=="vicki","actor");w.Close();
 }
 [STAThread] public static int Main(string[] args){
  bool test=args.Contains("--duo-test")||args.Contains("--mix-test")||args.Contains("--parts")||args.Contains("--library")||args.Contains("--test")||args.Contains("--verify")||args.Contains("--catalog");
  try{
   var app=new Application();
   if(args.Contains("--catalog")){
    foreach(string file in new[]{"models.tsv","cliplist.tsv"}){
     using(var dest=new StreamWriter(file+".ready",false,new UTF8Encoding(false))){
      foreach(string line in File.ReadLines(file)){
       var cells=line.Split('\t');bool m=file=="models.tsv";
       if(cells.Length!=(m?4:6))throw new InvalidDataException(line);
       dest.WriteLine(line+"\t"+Item.Classify(cells[2]+" "+cells[1]+" "+(m?cells[3]:""),m));
      }
     }
    }
    return 0;
   }
   if(!Configure(test||args.Contains("--atlas-check"),false))return 2;
   Directory.CreateDirectory(Path.Combine(Root,"Library"));
   if(test)PrepareLibrary();
   var ui=new Studio();
   if(args.Contains("--duo-test")){ui.TestDuo();return 0;}
   if(args.Contains("--mix-test")){ui.TestMix();return 0;}
   if(args.Contains("--parts")){ui.CheckParts();return 0;}
   if(args.Contains("--library")){
    var m=Item.Load(Path.Combine(Root,"Library","models.tsv"),true);
    var c=Item.Load(Path.Combine(Root,"Library","cliplist.tsv"),false);
    Check(m.Count==265791&&c.Count==294838&&c[0].Match("SOFA")&&m[0].Match("mandy"),"catalog");
    var ws=OptionalCatalog("wardrobe.tsv").ToArray();
    Check(ws.All(x=>x.Split('\t').Length==4),"wardrobe");
    File.WriteAllText("library.log","PASS "+m.Count+" "+c.Count+" "+ws.Length+" "+GC.GetTotalMemory(true));GC.KeepAlive(m);GC.KeepAlive(c);return 0;
   }
   if(args.Contains("--verify")){
    ui.GoLive();Check(ui.connected&&ui.rig.Children.Count>0,"VISE");
    ui.Connect();
    var clips=Item.Load(Path.Combine(Root,"Library","cliplist.tsv"),false);
    var models=Item.Load(Path.Combine(Root,"Library","models.tsv"),true);
    Check(clips.Count>=294836&&models.Count>=265791,"catalogue");
    foreach(var key in new[]{"mandy","vicki","9:54:0","levels.rpf:1449:2","vise:hc_rise","159:156:16","levels.rpf:21:14","46:35:0","levels.rpf:1602:411","154:84:0","levels.rpf:955:204","9:75:2","levels.rpf:1940:1"}){
     var item=models.Concat(clips).First(x=>x.Id==key);
     var a=Task.Run(()=>Asset.Fetch(Root,item,key=="9:54:0"?"vicki":"mandy",CancellationToken.None)).Result;
     a.Mount();Check(a.Group.Bounds.SizeZ>.03,"height "+key);
     if(!item.Model){Check(a.Frames>=2&&!a.Data[0].SequenceEqual(a.Data[a.Data.Count/2]),"motion "+key);a.Show(a.Duration*.5);Check(a.Joints.Count==a.Data.Count,"joint count");
      ui.main=a;ui.live=false;ui.TickPose();Check(ui.shared.ReadInt32(0)>0,"Blender pose");}
     File.AppendAllText(Path.Combine(Root,"verify.txt"),key+" "+a.Size+" "+a.Frames+" "+a.Group.Bounds+Environment.NewLine);
    }
    File.AppendAllText(Path.Combine(Root,"verify.txt"),"PASS");return 0;
   }
   if(test){ui.Test();File.WriteAllText(Path.Combine(Root,"test.txt"),"PASS inline panels, Cast UI, filters, outfit and clip mapping, local catalog, icon, DWM bounds, Wardrobe XAML, HCM1 animation, frame seek, corruption checks, UI scenes, actors, category and search");return 0;}
   if(args.Contains("--atlas-check")){ui.w.ShowActivated=false;ui.w.ShowInTaskbar=false;ui.w.WindowStartupLocation=WindowStartupLocation.Manual;ui.w.WindowState=WindowState.Normal;ui.w.Left=-26000;ui.w.Top=-26000;}
   ui.w.Loaded+=(a,b)=>{ui.Start();if(args.Contains("--atlas")||args.Contains("--atlas-check")){if(!args.Contains("--atlas-check"))ui.w.WindowState=WindowState.Maximized;ui.OpenAtlas();}else ui.OpenLanding();};
   return app.Run(ui.w);
  }catch(Exception e){
   if(test||args.Contains("--atlas-check"))File.WriteAllText(Path.Combine(Root,"test.txt"),e.ToString());
   else MessageBox.Show(e.Message,"Kamovice");
   return 1;
  }
 }
 const string Layout=@"<Window xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation"" xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml"" Title=""Kamovice   /   Portable"" WindowStartupLocation=""CenterScreen"" Background=""#10151D"" Foreground=""#E8EFF8"" FontFamily=""Segoe UI"" FontSize=""13"" Width=""1420"" Height=""900"" MinWidth=""1100"" MinHeight=""620"">
<Window.Resources>




<Style TargetType=""TextBlock"" x:Key=""Hint""><Setter Property=""Foreground"" Value=""#D7CBE6""/><Setter Property=""FontSize"" Value=""12""/><Setter Property=""VerticalAlignment"" Value=""Center""/></Style>
</Window.Resources>
<DockPanel>
<Border DockPanel.Dock=""Top"" Background=""#D6291D45"" CornerRadius=""24"" Margin=""0,0,0,8"" Padding=""14,7"" BorderThickness=""0,0,0,1"" BorderBrush=""#293649""><DockPanel>
<StackPanel Orientation=""Horizontal"" DockPanel.Dock=""Right""><TextBlock Text=""POSTAVA  "" Style=""{StaticResource Hint}""/><Button Name=""Mandy"">Mandy</Button><Button Name=""Vicki"">Viki</Button></StackPanel>
<Image Visibility=""Collapsed"" Name=""Brand"" Height=""34"" Width=""34"" Margin=""0,0,9,0""/><TextBlock VerticalAlignment=""Center"" FontSize=""19"" FontWeight=""SemiBold"" Width=""125"" FontFamily=""Georgia"">Studio</TextBlock>
<StackPanel Orientation=""Horizontal""><Button Name=""Clips"">Animace</Button><Button Name=""Models"">Modely</Button><Button Name=""Scenes"">Scénky</Button><Button Visibility=""Collapsed"" Name=""Atlas"" ToolTip=""Motion Atlas · Svět, modely a projekty"">Svět</Button><Button Visibility=""Collapsed"" Name=""ViewGame"" ToolTip=""Výřezy z hlavní kamery hry"">Ze hry</Button><Button Name=""Live"" ToolTip=""Živé body hráče z VISE"">VISE</Button><Button Name=""Blender"" ToolTip=""Živý obraz hry v samostatném okně · možnost připnutí"">Live ↗</Button></StackPanel></DockPanel></Border>
<Border Background=""#DB291D45"" CornerRadius=""22"" Margin=""0,0,9,0"" DockPanel.Dock=""Left"" Width=""305"" Padding=""12"">
<DockPanel><StackPanel DockPanel.Dock=""Top"">
<DockPanel Margin=""5,3,4,12""><TextBlock Name=""Count"" DockPanel.Dock=""Right"" Style=""{StaticResource Hint}""/><TextBlock FontSize=""16"" FontWeight=""SemiBold"">Knihovna</TextBlock></DockPanel>
<Grid><TextBox Name=""Query"" Padding=""10,9,30,9""/><TextBlock Name=""Placeholder"" Text=""Vyhledat název nebo ID…"" Margin=""11,0"" IsHitTestVisible=""False"" Style=""{StaticResource Hint}""/><Button Name=""Clear"" HorizontalAlignment=""Right"" Background=""Transparent"" Padding=""6,3"">×</Button></Grid>
<ComboBox Name=""Category"" Margin=""0,8,0,6"" MaxDropDownHeight=""480""/>
<DockPanel Margin=""0,0,0,7""><Button DockPanel.Dock=""Right"" Name=""Arrest"" Margin=""0"" Padding=""9,5"" Background=""#694478"" ToolTip=""Všechny typy zatčení • jako první ve stoje"">Zatčení</Button><CheckBox Name=""Duo"" VerticalAlignment=""Center"" Foreground=""#C4FFF9"" IsChecked=""True"" ToolTip=""Přehraje dvojice i trojice. Tlačítka Mandy a Viki volí první roli."">Spojit role</CheckBox></DockPanel>
</StackPanel>
<StackPanel DockPanel.Dock=""Bottom"" Margin=""0,8,0,0""><Button Visibility=""Collapsed"" Name=""Characters"" Margin=""0,0,0,6"" Background=""{DynamicResource Pearl}"" Foreground=""#27143A"" FontWeight=""SemiBold"">Postavy a náhledy</Button><UniformGrid Columns=""2""><Button Visibility=""Collapsed"" Name=""Wardrobe"" Padding=""4,8"">Šatník</Button><Button Visibility=""Collapsed"" Name=""Paths"" Padding=""4,8"" Margin=""0"" ToolTip=""Vybrat VODKA, herní data a Blender"">Nastavení</Button></UniformGrid></StackPanel>
<Border Name=""Playlist"" DockPanel.Dock=""Bottom"" Visibility=""Collapsed"" Background=""#A923153E"" CornerRadius=""18"" Padding=""9"" Margin=""0,6,0,0""><StackPanel>
<DockPanel><Button Name=""AddClip"" DockPanel.Dock=""Right"" Margin=""0"" Padding=""8,5"" Background=""#694478"">+ Přidat klip</Button><TextBlock Name=""QueueCount"" FontWeight=""SemiBold"" VerticalAlignment=""Center"" Foreground=""#C4FFF9""/></DockPanel>
<ComboBox Name=""Order"" Margin=""0,6"" ToolTip=""Vyber klip pro změnu pořadí nebo odebrání""/>
<DockPanel><Button Name=""Earlier"" Padding=""10,4"" ToolTip=""Posunout dřív"">↑</Button><Button Name=""Later"" Padding=""10,4"" ToolTip=""Posunout později"">↓</Button><Button Name=""DropClip"" Padding=""7,4"">Odebrat</Button><CheckBox Name=""IK"" Foreground=""White"" IsChecked=""True"" VerticalAlignment=""Center"" HorizontalAlignment=""Right"" ToolTip=""Stabilizace rukou a chodidel, řešení loktů a kolen při přechodu"">IK</CheckBox></DockPanel>
<DockPanel Margin=""0,6""><TextBlock VerticalAlignment=""Center"" Margin=""0,0,12,0"">Přechod</TextBlock><ComboBox Name=""Blend"" SelectedIndex=""2""><ComboBoxItem>Střih</ComboBoxItem><ComboBoxItem>0,125 s</ComboBoxItem><ComboBoxItem>0,25 s</ComboBoxItem><ComboBoxItem>0,5 s</ComboBoxItem><ComboBoxItem>1 s</ComboBoxItem><ComboBoxItem>2 s</ComboBoxItem><ComboBoxItem ToolTip=""Podle pohybu končetin. Spojené role mají společný krátký přechod."">Automaticky</ComboBoxItem></ComboBox></DockPanel>
<UniformGrid Columns=""2""><Button Name=""BuildMix"" Padding=""4,7"">▶ Náhled</Button><Button Name=""ToBlender"" Margin=""0"" Padding=""4,7"" Background=""{DynamicResource Pearl}"" Foreground=""#27143A"" ToolTip=""Otevře sestavu na referenční kostře v nové relaci"">Do Blenderu ↗</Button></UniformGrid>
</StackPanel></Border>
<TextBlock Name=""Foot"" TextWrapping=""Wrap"" Margin=""5,9,0,0"" DockPanel.Dock=""Bottom"" Style=""{StaticResource Hint}""/>
<ListBox Name=""Rows"" BorderThickness=""0"" Background=""Transparent"" Foreground=""#ECF2F9"" ScrollViewer.HorizontalScrollBarVisibility=""Disabled"" VirtualizingPanel.IsVirtualizing=""True"" VirtualizingPanel.VirtualizationMode=""Recycling"">
<ListBox.ItemTemplate><DataTemplate><StackPanel><TextBlock Text=""{Binding Display}"" FontWeight=""SemiBold"" TextTrimming=""CharacterEllipsis"" ToolTip=""{Binding Display}""/><TextBlock Text=""{Binding Info}"" TextTrimming=""CharacterEllipsis"" Margin=""0,3,0,0"" Style=""{StaticResource Hint}""/></StackPanel></DataTemplate></ListBox.ItemTemplate></ListBox>
</DockPanel></Border>
<DockPanel>
<Border DockPanel.Dock=""Bottom"" Padding=""18,12"" Background=""#E3291D45"" CornerRadius=""24"" Margin=""0,8,0,0""><StackPanel>
<DockPanel><TextBlock Name=""Timer"" DockPanel.Dock=""Right"" Width=""150"" TextAlignment=""Right"" Style=""{StaticResource Hint}""/><Slider Name=""Seek"" Maximum=""1"" IsMoveToPointEnabled=""True"" VerticalAlignment=""Center""/></DockPanel>
<DockPanel Margin=""0,9,0,0""><StackPanel DockPanel.Dock=""Right"" Orientation=""Horizontal""><Button Name=""GridBtn"">Mřížka</Button><Button Name=""Reset"">Celý záběr</Button></StackPanel>
<StackPanel Orientation=""Horizontal""><Button Name=""Play"" Width=""102"" Background=""{DynamicResource Pearl}"" Foreground=""#27143A"" FontWeight=""SemiBold"">Přehrát</Button><Button Name=""Back"">−1</Button><Button Name=""Next"">+1</Button><Button Name=""Repeat"">Smyčka</Button><ComboBox Name=""Rate"" SelectedIndex=""2""><ComboBoxItem>0,25×</ComboBoxItem><ComboBoxItem>0,5×</ComboBoxItem><ComboBoxItem>1×</ComboBoxItem><ComboBoxItem>1,5×</ComboBoxItem><ComboBoxItem>2×</ComboBoxItem></ComboBox></StackPanel></DockPanel></StackPanel></Border>
<Border DockPanel.Dock=""Top"" Padding=""20,14"" Background=""#DB291D45"" CornerRadius=""20"" Margin=""0,0,0,8""><DockPanel><Button Name=""Copy"" DockPanel.Dock=""Right"" VerticalAlignment=""Center"">Kopírovat ID</Button><StackPanel><TextBlock Name=""Title"" FontSize=""18"" FontWeight=""SemiBold"" TextTrimming=""CharacterEllipsis"" Text=""Vyber pohyb nebo model""/><TextBlock Name=""Sub"" TextTrimming=""CharacterEllipsis"" Margin=""0,4,0,0"" Style=""{StaticResource Hint}""/></StackPanel></DockPanel></Border>
<Border CornerRadius=""20"" Margin=""0,0,0,8"" Name=""Props"" DockPanel.Dock=""Top"" Background=""#DB291D45"" Padding=""14,8"" Visibility=""Collapsed""><StackPanel><DockPanel><Button Name=""Remove"" DockPanel.Dock=""Right"">Odebrat</Button><Button Name=""Place"" DockPanel.Dock=""Right"">Přidat</Button><TextBlock Style=""{StaticResource Hint}"" Text=""Rekvizita   ""/><ComboBox Name=""Match"" Margin=""0,0,8,0"" IsEditable=""True"" IsTextSearchEnabled=""False"" MaxDropDownHeight=""300"" DisplayMemberPath=""Display""/></DockPanel>
<UniformGrid Columns=""4"" Margin=""0,6,0,0""><DockPanel><TextBlock Text=""X  "" Style=""{StaticResource Hint}""/><Slider Name=""X"" Minimum=""-5"" Maximum=""5""/></DockPanel><DockPanel><TextBlock Text=""Y  "" Style=""{StaticResource Hint}""/><Slider Name=""Y"" Minimum=""-5"" Maximum=""5""/></DockPanel><DockPanel><TextBlock Text=""Z  "" Style=""{StaticResource Hint}""/><Slider Name=""Z"" Minimum=""-3"" Maximum=""3""/></DockPanel><DockPanel><TextBlock Text=""Úhel "" Style=""{StaticResource Hint}""/><Slider Name=""A"" Minimum=""-180"" Maximum=""180""/></DockPanel></UniformGrid>
</StackPanel></Border>
<Grid Name=""Stage"" ClipToBounds=""True""><Grid.Background><RadialGradientBrush Center=""0.5,0.46"" GradientOrigin=""0.5,0.46"" RadiusX=""0.72"" RadiusY=""0.8""><GradientStop Color=""#F1211935"" Offset=""0""/><GradientStop Color=""#EC0D091B"" Offset=""1""/></RadialGradientBrush></Grid.Background>

<Viewport3D Name=""World"" IsHitTestVisible=""False"" ClipToBounds=""False""/>
<StackPanel Margin=""18,14"" HorizontalAlignment=""Left"" VerticalAlignment=""Top"" IsHitTestVisible=""False""><TextBlock Name=""Status"" Background=""#BC25183D"" Foreground=""#C4FFF9"" TextWrapping=""Wrap""/><TextBlock Name=""PropInfo"" Margin=""0,4"" Style=""{StaticResource Hint}"" TextWrapping=""Wrap""/></StackPanel>
<Border Background=""#D8201634"" Padding=""12,7"" CornerRadius=""17"" VerticalAlignment=""Bottom"" HorizontalAlignment=""Center"" Margin=""0,12"" IsHitTestVisible=""False""><TextBlock Style=""{StaticResource Hint}"">Tažení • otáčení     Pravé tlačítko • posun     Kolečko • přiblížení</TextBlock></Border>
</Grid>
</DockPanel>
</DockPanel></Window>";
}
