using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Media3D;

class Part {
 public uint MaterialTone;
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
   uint magic=r.ReadUInt32();if(magic!=0x314d4348&&magic!=0x324d4348&&magic!=0x334d4348&&magic!=0x344d4348&&magic!=0x354d4348&&magic!=0x364d4348&&magic!=0x374d4348&&magic!=0x384d4348)throw new InvalidDataException("Nepodporovaná verze náhledu HCM.");
   bool shared=magic==0x384d4348;
   bool layered=shared||magic==0x374d4348;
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
     int tw=r.ReadInt32();
     if(shared&&tw==-1){
      // A repeated material keeps its own UVs and shares the decoded bitmaps.
      int previous=Bound(r.ReadInt32(),m-1);
      var part=a.Parts[previous];
      brush=((DiffuseMaterial)part.Shape.Material).Brush;
      if(!(brush is ImageBrush))throw new InvalidDataException("Neplatný odkaz na texturu.");
      highlights=part.Highlights;
      var uv=new PointCollection(n);
      for(int k=0;k<n;k++)uv.Add(new Point(Num(r),Num(r)));
      geo.TextureCoordinates=uv;
     }else if(Bound(tw,2048)>0){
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
    a.Parts.Add(new Part{Start=a.Size*3,Base=pos,Shape=shape,MaterialTone=rgb,Highlights=highlights});a.Size+=n;indices+=ni;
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
