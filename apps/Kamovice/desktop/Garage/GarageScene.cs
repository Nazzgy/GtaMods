using System;
using System.IO;
using System.Text;
using System.Diagnostics;
using System.Linq;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;

sealed class GarageReader : IDisposable {
 readonly object gate=new object();
 readonly string game;
 Process worker;
 bool stopped;
 public GarageReader(string folder){game=folder;}
 void Stop(){
  if(worker==null)return;
  try{if(!worker.HasExited)worker.Kill();}catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
  worker.Dispose();worker=null;
 }
 public void Dispose(){lock(gate){stopped=true;Stop();}}
 readonly SemaphoreSlim requests=new SemaphoreSlim(1);
 async Task<byte[]> Fetch(string command,CancellationToken cancel){
  await requests.WaitAsync(cancel);
  try{
   return await Task.Run(()=>{
    Process current;
    lock(gate){
     if(stopped)throw new OperationCanceledException();
     if(worker==null||worker.HasExited){
      Stop();
      var info=new ProcessStartInfo(Path.Combine(StudioPaths.Root,"Engine","motionparts.exe"),"garage"){
       WorkingDirectory=StudioPaths.Root,UseShellExecute=false,CreateNoWindow=true,
       RedirectStandardInput=true,RedirectStandardOutput=true,RedirectStandardError=true
      };
      if(!String.IsNullOrEmpty(game))info.EnvironmentVariables["MOTION_GAME"]=game;
      worker=Process.Start(info);
      worker.BeginErrorReadLine();
     }
     current=worker;
    }
    // Always drain a full reply even if the user has since selected another model.
    try{
     using(var timeout=new Timer(_=>{lock(gate){if(worker==current)Stop();}},null,60000,Timeout.Infinite)){
      current.StandardInput.WriteLine(command);current.StandardInput.Flush();
      var input=new BinaryReader(current.StandardOutput.BaseStream,Encoding.UTF8,true);
      int size=input.ReadInt32();
      if(size<0||size>160*1024*1024)throw new InvalidDataException("Neplatná velikost náhledu.");
      var bytes=input.ReadBytes(size);
      if(bytes.Length!=size)throw new EndOfStreamException();
      return bytes;
     }
    }catch{lock(gate){Stop();}throw;}
   },cancel);
  }finally{requests.Release();}
 }
 public async Task<string> VehicleId(string key,CancellationToken cancel){
  return Encoding.ASCII.GetString(await Fetch("hash "+key,cancel));
 }
 public async Task<Model3DGroup> Load(GarageCatalog.Piece piece,CancellationToken cancel,bool thumbnail=false){
  foreach(var item in new[]{piece.Mesh}.Concat(piece.Alternatives)){
   cancel.ThrowIfCancellationRequested();
   try{return await Load(item,cancel,thumbnail);}
   catch(InvalidDataException){ /* Some LOD entries have no drawable. */ }
  }
  throw new InvalidDataException("Žádná úroveň detailu tohoto dílu nemá dostupnou geometrii.");
 }
 public async Task<Model3DGroup> Load(Item item,CancellationToken cancel,bool thumbnail=false,string paint=null){
  string query=paint!=null?"paint "+item.Id+" "+paint:(thumbnail?"small ":"")+item.Id;
  var data=await Fetch(query,cancel).ConfigureAwait(false);
  return await Task.Run(()=>{
   if(data.Length==0)throw new InvalidDataException("Model nemá dostupnou geometrii.");
   var asset=Asset.Parse(new MemoryStream(data),cancel);
   if(!thumbnail){
    foreach(var piece in asset.Parts){
     var surface=new MaterialGroup();
     surface.Children.Add(piece.Shape.Material);
     // Use softer highlights on rubber and tighter reflections on glass and metal.
     uint tone=piece.MaterialTone;
     bool rubber=tone==0x232229,glass=tone==0x13181e,metal=tone==0x9ca1aa||tone==0x81858c;
     Color gloss=rubber?Color.FromRgb(12,13,16):glass?Color.FromRgb(105,120,143):
      metal?Color.FromRgb(122,126,133):Color.FromRgb(65,69,76);
     surface.Children.Add(new SpecularMaterial(new SolidColorBrush(gloss),rubber?11:glass?84:metal?47:38));
     piece.Shape=new GeometryModel3D(piece.Shape.Geometry,surface){BackMaterial=surface};
    }
   }
   asset.Mount();
   asset.Group.Freeze();
   if(asset.Group.Bounds.IsEmpty)throw new InvalidDataException("Prázdný model.");
   return asset.Group;
  },cancel).ConfigureAwait(false);
 }
 public async Task<Dictionary<string,Matrix3D>> Mounts(Item body,CancellationToken cancel){
  var data=await Fetch("mounts "+body.Id,cancel);
  var anchors=new Dictionary<string,Matrix3D>(StringComparer.OrdinalIgnoreCase);
  foreach(var row in Encoding.UTF8.GetString(data).Split('\n')){
   var pair=row.Split('|');
   if(pair.Length!=2)continue;
   var m=pair[1].Split(',').Select(s=>Double.Parse(s,CultureInfo.InvariantCulture)).ToArray();
   if(m.Length==16)anchors[pair[0]]=new Matrix3D(m[0],m[1],m[2],m[3],m[4],m[5],m[6],m[7],m[8],m[9],m[10],m[11],m[12],m[13],m[14],m[15]);
  }
  return anchors;
 }
}

sealed class GarageScene {
 readonly Viewport3D view;
 readonly ModelVisual3D visible=new ModelVisual3D();
 double yaw,pitch,zoom;
 public GarageScene(Viewport3D viewport){
  view=viewport;
  var lights=new Model3DGroup();
  lights.Children.Add(new AmbientLight(Color.FromRgb(115,111,135)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(195,184,172),new Vector3D(-1,-2,-3)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(105,155,175),new Vector3D(1,1,-.3)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(55,57,65),new Vector3D(-.1,1,-1.7)));
  view.Children.Add(new ModelVisual3D{Content=lights});
  view.Children.Add(visible);
  Reset();
 }
 public void Bind(Grid surface){
  Point start=new Point();
  surface.MouseLeftButtonDown+=(s,e)=>{start=e.GetPosition(surface);surface.CaptureMouse();};
  surface.MouseMove+=(s,e)=>{
   if(!surface.IsMouseCaptured)return;
   var p=e.GetPosition(surface);
   yaw+=(p.X-start.X)*.012;pitch=Math.Max(-1.5,Math.Min(1.5,pitch+(p.Y-start.Y)*.01));start=p;
   Camera();
  };
  surface.MouseLeftButtonUp+=(s,e)=>surface.ReleaseMouseCapture();
  surface.MouseWheel+=(s,e)=>{zoom=Math.Max(.5,Math.Min(5,zoom*Math.Pow(1.12,e.Delta/120.0)));Camera();};
  surface.SizeChanged+=(s,e)=>Camera();
 }
 public Action Changed;
 public void Reset(){yaw=.93;pitch=.31;zoom=1;Camera();}
 public void Show(Model3D model){visible.Content=model;Camera();}
 void Camera(){
  if(visible.Content==null){if(Changed!=null)Changed();return;}
  var b=visible.Content.Bounds;
  if(b.IsEmpty)return;
  var center=b.Location+new Vector3D(b.SizeX,b.SizeY,b.SizeZ)*.5;
  double distance=Math.Max(.01,Math.Max(b.SizeX,Math.Max(b.SizeY,b.SizeZ)))*1.62/zoom;
  double ratio=view.ActualWidth/Math.Max(view.ActualHeight,1);
  distance*=Math.Max(Changed==null?1:1.13,ratio*(b.SizeZ>Math.Max(b.SizeX,b.SizeY)*.5?1:Changed==null?.6:.51));
  var eye=distance*new Vector3D(Math.Sin(yaw)*Math.Cos(pitch),Math.Cos(yaw)*Math.Cos(pitch),Math.Sin(pitch));
  view.Camera=new PerspectiveCamera(center+eye,-eye,new Vector3D(0,0,1),44){NearPlaneDistance=.001};
  if(Changed!=null)Changed();
 }
 public static bool HasTexture(Model3DGroup mesh){
  foreach(var geo in mesh.Children.OfType<GeometryModel3D>()){
   var group=geo.Material as MaterialGroup;
   var material=(group==null?geo.Material:group.Children.FirstOrDefault()) as DiffuseMaterial;
   if(material!=null&&material.Brush is ImageBrush)return true;
  }
  return false;
 }
 public static BitmapSource Thumbnail(Model3D part,bool rim){
  var viewport=new Viewport3D();
  var size=new Size(152,96);
  viewport.Measure(size);viewport.Arrange(new Rect(size));
  var scene=new GarageScene(viewport);
  if(rim){scene.yaw=-1.38;scene.pitch=.06;scene.zoom=1.28;}
  scene.Show(part);
  var picture=new RenderTargetBitmap(152,96,96,96,PixelFormats.Pbgra32);
  picture.Render(viewport);picture.Freeze();
  return picture;
 }
}
