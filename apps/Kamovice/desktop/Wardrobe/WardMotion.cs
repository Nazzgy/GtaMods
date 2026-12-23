using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Media3D;
using System.Windows.Threading;

sealed partial class WardrobeController {
 sealed partial class Preview {
  static string GarmentName(Piece p){
   string name=p.drawable.Split('_')[0];
   var gear=GearOf(p);if(gear!=null)name=gear.Title;
   switch(name){
    case "tanktopcropped":name="Krátké tílko";break;
    case "shortsjeans":name="Džínové šortky";break;
    case "shoesflipflops":name="Žabky";break;
    case "hatcapcasual":name="Kšiltovka";break;
    case "hatbeanie":name="Kulich";break;
    case "hatbucket":name="Klobouček";break;
    case "hatcowboy":name="Kovbojský klobouk";break;
    case "shoessneakers":name="Tenisky";break;
    case "brabikini":name="Bikiny";break;
    case "necklacependant":name="Řetízek s přívěskem";break;
    case "braceletchain":name="Řetízkový náramek";break;
    case "braceletbeaded":name="Korálkový náramek";break;
    case "braceletbangle":name="Pevný náramek";break;
    case "piercingsmulti":name="Sada piercingů";break;
    default:if(name.Length>0)name=char.ToUpper(name[0])+name.Substring(1);break;
   }
   string color=p.colour_tag;
   switch(color){
    case "orange":color="oranžová";break;case "navy":color="tmavě modrá";break;case "yellow":color="žlutá";break;
    case "brown":color="hnědá";break;case "khaki":color="khaki";break;case "purple":color="fialová";break;
    case "pink":color="růžová";break;case "black":color="černá";break;case "blue":color="modrá";break;
    case "silver":color="stříbrná";break;case "gold":color="zlatá";break;case "white":color="bílá";break;
    case "grey":color="šedá";break;case "red":color="červená";break;case "green":color="zelená";break;
   }
   return name+(string.IsNullOrEmpty(color)?"":"  ·  "+color);
  }
  ComboBox categories;
  ListBox inventory,clipList;
  TextBox query;
  FrameworkElement picker,transport;
  Button play,pause;
  sealed class Garment {
   public string Name {get;set;}
   public string Source {get;set;}
   internal int Variant;
   internal Piece Part;
  }
  Garment[] garments=new Garment[0];
  readonly List<string> meshKeys=new List<string>();
  readonly List<GeometryModel3D> moving=new List<GeometryModel3D>();
  readonly List<Model3DGroup> heads=new List<Model3DGroup>();
  string rig;
  bool ready,closed;
  readonly DispatcherTimer timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(25)};
  readonly Stopwatch elapsed=new Stopwatch();
  CancellationTokenSource pending;
  Asset animation;
  MatrixTransform3D head;
  readonly List<MeshGeometry3D> animated=new List<MeshGeometry3D>();
  Button Btn(string name){return (Button)win.FindName(name);}
  void ResetWard(){
   HideSwatch();
   inkSurfaces.Clear();StopMotion();ready=false;rig=null;meshKeys.Clear();moving.Clear();bodyMeshes.Clear();heads.Clear();
   garments=new Garment[0];categories.ItemsSource=null;inventory.ItemsSource=null;UpdatePlay();
  }
  void Inventory(Look look){
   garments=look.outfits.SelectMany((o,i)=>o.parts.Where(p=>Category(p)!=null&&!string.IsNullOrEmpty(p.drawable))
    .Select(p=>new Garment{Part=p,Variant=i,Name=GarmentName(p),
     Source="Varianta "+(i+1)+"   ·   "+o.label}))
    .GroupBy(g=>new{g.Part.slot,g.Part.item,g.Part.drawable,g.Part.colour_tag})
    .Select(g=>g.First()).OrderBy(g=>g.Name).ToArray();
   categories.ItemsSource=new[]{"Na postavě"}.Concat(garments.Select(g=>Category(g.Part)).Distinct().OrderBy(x=>x)).ToArray();
   categories.SelectedIndex=0;
  }
  // Weld duplicate seam positions once. Keep the original UVs and vertex order.
  sealed class BodyNormals {
   readonly int[] seam,tri;
   readonly Vector3D[] sums;
   internal BodyNormals(MeshGeometry3D mesh){
    var map=new Dictionary<Point3D,int>();
    seam=new int[mesh.Positions.Count];
    for(int i=0;i<seam.Length;i++){
     var p=mesh.Positions[i];int key;
     if(!map.TryGetValue(p,out key)){key=map.Count;map.Add(p,key);}
     seam[i]=key;
    }
    sums=new Vector3D[map.Count];tri=mesh.TriangleIndices.ToArray();
   }
   internal Vector3DCollection Build(Point3DCollection p){
    Array.Clear(sums,0,sums.Length);
    for(int j=0;j<tri.Length;j+=3){
     int a=tri[j],b=tri[j+1],c=tri[j+2];
     var n=Vector3D.CrossProduct(p[b]-p[a],p[c]-p[a]);
     sums[seam[a]]+=n;sums[seam[b]]+=n;sums[seam[c]]+=n;
    }
    for(int i=0;i<sums.Length;i++)if(sums[i].LengthSquared>1e-16)sums[i].Normalize();
    var normals=new Vector3DCollection(seam.Length);
    foreach(int i in seam)normals.Add(sums[i]);
    normals.Freeze();return normals;
   }
  }
  readonly Dictionary<int,BodyNormals> bodyMeshes=new Dictionary<int,BodyNormals>();
  Model3DGroup playingPose;
  void Track(Piece piece,Item item,Model3DGroup group){

   if(new[]{"Brýle","Masky","Sluchátka"}.Contains(Layer(piece))){heads.Add(group);return;}
   switch(piece.slot){
    case "head":case "hair":case "brows":case "beard":case "lashes":case "eyes":case "teeth":
    case "glasses":case "specssquare":case "hat":case "piercing":heads.Add(group);break;
    default:if(piece.slot.StartsWith("body")||piece.slot=="top"||piece.slot=="bottom"||piece.slot=="outer"||piece.slot=="dress")for(int i=0;i<group.Children.Count;i++)bodyMeshes.Add(moving.Count+i,new BodyNormals((MeshGeometry3D)((GeometryModel3D)group.Children[i]).Geometry));
     meshKeys.Add(piece.slot.Replace(' ','_')+"="+item.Id);moving.AddRange(group.Children.Cast<GeometryModel3D>());break;
   }
  }
  void UpdatePlay(){play.IsEnabled=ready&&clipList.SelectedItem!=null;}
  int searchVersion;
  async void FindClips(){
   int version=++searchVersion;
   string text=query.Text.Trim();
   clipList.ItemsSource=null;
   try{
    await Task.Delay(170);
    if(closed||version!=searchVersion||picker.Visibility!=Visibility.Visible)return;
    if(controller.library.Clips.Count==0){
     play.Content="Čekám na knihovnu…";
     await controller.library.EnsureLoaded();
     if(closed||version!=searchVersion||picker.Visibility!=Visibility.Visible)return;
    }
    var list=controller.library.Clips;
    IReadOnlyList<Item> hits=text.Length==0?list:(IReadOnlyList<Item>)(await Task.Run(()=>list.Where(i=>!i.Model&&i.Match(text)).OrderByDescending(i=>i.Id==text).ToList()));
    if(closed||version!=searchVersion)return;
    clipList.ItemsSource=hits;
    if(hits.Count>0)clipList.SelectedIndex=0;
    play.Content=hits.Count==0?"Žádná shoda":"Přehrát na postavě";
   }catch(Exception e){if(!closed)status.Text=e.Message;}
  }
  Border swatch;
  Grid swatchView;
  Piece shownPiece;
  CancellationTokenSource hover;
  internal void PositionSwatch(){
   if(swatch.Visibility!=Visibility.Visible)return;

   var layer=(Canvas)win.FindName("FloatLayer");
   var w=layer.ActualWidth;

   Canvas.SetLeft(swatch,System.Windows.Input.Mouse.GetPosition(layer).X<w/2?Math.Max(8,w-swatch.Width-32):32);
   Canvas.SetTop(swatch,Math.Max(8,(layer.ActualHeight-swatch.ActualHeight)/2));
  }
  internal void HideSwatch(){
   if(hover!=null){hover.Cancel();hover=null;}
   shownPiece=null;
   swatch.Visibility=Visibility.Collapsed;swatchView.Children.Clear();
  }
  void InitSwatch(){
   swatch=(Border)win.FindName("Swatch");swatchView=(Grid)win.FindName("SwatchView");
   swatch.SizeChanged+=(s,e)=>PositionSwatch();
   inventory.Loaded+=(s,e)=>{
    if(inventory.ItemContainerStyle!=null)return;
    var style=new Style(typeof(ListBoxItem),inventory.TryFindResource(typeof(ListBoxItem)) as Style);
    style.Setters.Add(new EventSetter(UIElement.MouseEnterEvent,new System.Windows.Input.MouseEventHandler((sender,args)=>{
     var g=((ListBoxItem)sender).Content as Garment;
     if(g!=null)ShowSwatch(g.Part,null);
    })));
    style.Setters.Add(new EventSetter(UIElement.MouseLeaveEvent,new System.Windows.Input.MouseEventHandler((sender,args)=>HideSwatch())));
    inventory.ItemContainerStyle=style;
   };
   inventory.IsVisibleChanged+=(s,e)=>{if(!inventory.IsVisible)HideSwatch();};
  }
  async void ShowSwatch(Piece part,Model3DGroup model){
   if(shownPiece==part||closed)return;
   HideSwatch();shownPiece=part;
   var source=hover=new CancellationTokenSource();
   var token=source.Token;
   var note=(TextBlock)win.FindName("SwatchStatus");
   try{
    await Task.Delay(165,token);
    ((TextBlock)win.FindName("SwatchName")).Text=GarmentName(part);
    ((TextBlock)win.FindName("SwatchTag")).Text=Category(part);
    note.Text="Načítám náhled…";swatch.Visibility=Visibility.Visible;PositionSwatch();
    if(model==null){
     await gate.WaitAsync(token);
     try{
      token.ThrowIfCancellationRequested();
      Item item;
      if(index!=null&&ResolveProduct(index,part,out item))model=await Task.Run(()=>worker.Build(item,part,token,false),token);
     }finally{gate.Release();}
    }
    token.ThrowIfCancellationRequested();
    if(model==null||model.Bounds.IsEmpty){note.Text="Náhled není k dispozici";return;}
    note.Text="";
    var thumb=View(model);
    Frame(thumb,model,ProductAngle(part),1);
    thumb.SizeChanged+=(s,e)=>Frame(thumb,model,ProductAngle(part),1);
    swatchView.Children.Add(thumb);
   }catch(OperationCanceledException){}
   catch(Exception){if(!token.IsCancellationRequested)note.Text="Náhled není k dispozici";}
   finally{if(hover==source)hover=null;source.Dispose();}
  }
  void InitWard(){
   categories=(ComboBox)win.FindName("Category");inventory=(ListBox)win.FindName("Inventory");
   InitSwatch();InitZones();
   categories.SelectionChanged+=(s,e)=>{
    HideSwatch();
    bool browse=categories.SelectedIndex>0;
    ((FrameworkElement)win.FindName("PiecesView")).Visibility=browse?Visibility.Collapsed:Visibility.Visible;
    ((FrameworkElement)win.FindName("Browse")).Visibility=browse?Visibility.Visible:Visibility.Collapsed;
    inventory.ItemsSource=browse?garments.Where(g=>Category(g.Part)==(string)categories.SelectedItem).ToList():null;
   };
   inventory.PreviewMouseRightButtonDown+=(s,e)=>{
    var source=e.OriginalSource as DependencyObject;
    var row=source==null?null:ItemsControl.ContainerFromElement(inventory,source) as ListBoxItem;
    var g=row==null?null:row.Content as Garment;
    if(g!=null){e.Handled=true;TakeOff(g.Part);}
   };
   inventory.SelectionChanged+=(s,e)=>{
    var g=inventory.SelectedItem as Garment;if(g==null)return;
    categories.SelectedIndex=0;
    Wear(g.Part);
   };
   picker=(FrameworkElement)win.FindName("Picker");transport=(FrameworkElement)win.FindName("Transport");
   query=(TextBox)win.FindName("ClipSearch");clipList=(ListBox)win.FindName("ClipList");
   play=Btn("PlayClip");pause=Btn("PauseClip");
   Btn("Gear").Click+=(s,e)=>{
    if(picker.Visibility==Visibility.Visible){picker.Visibility=Visibility.Collapsed;return;}
    picker.Visibility=Visibility.Visible;query.Focus();query.SelectAll();FindClips();
   };
   query.TextChanged+=(s,e)=>FindClips();
   picker.PreviewKeyDown+=(s,e)=>{
    if(e.Key==System.Windows.Input.Key.Escape){picker.Visibility=Visibility.Collapsed;e.Handled=true;}
    if(e.Key==System.Windows.Input.Key.Enter&&play.IsEnabled){Play();e.Handled=true;}
   };
   clipList.SelectionChanged+=(s,e)=>UpdatePlay();
   clipList.MouseDoubleClick+=(s,e)=>Play();
   play.Click+=(s,e)=>Play();
   Btn("StopClip").Click+=(s,e)=>StopMotion();
   pause.Click+=(s,e)=>{
    if(elapsed.IsRunning){elapsed.Stop();timer.Stop();pause.Content="Pokračovat";}
    else{elapsed.Start();timer.Start();pause.Content="Pauza";}
   };
   timer.Tick+=(s,e)=>DrawPose();
  }
  void StopMotion(){
   if(animation!=null){playingPose=null;poseBounds=Rect3D.Empty;offset=new Vector3D();zoom=1;pitch=.08;yaw=.22;FitView();}
   if(pending!=null){pending.Cancel();pending=null;}
   runningClip=null;timer.Stop();elapsed.Reset();animation=null;playingPose=null;animated.Clear();footPoses.Clear();head=null;
   transport.Visibility=Visibility.Collapsed;
   ((ModelVisual3D)view.Children[1]).Content=focus;
  }
  Item runningClip;
  void Play(){PlayItem(clipList.SelectedItem as Item);}
  async void PlayItem(Item item){
   if(!ready||item==null||!Item.Safe(item.Id))return;
   picker.Visibility=Visibility.Collapsed;Show(scene);runningClip=item;
   var now=(TextBlock)win.FindName("Now");
   transport.Visibility=Visibility.Visible;pause.Content="Pauza";pause.IsEnabled=false;
   now.Text="Načítám animaci…";now.ToolTip=item.Display;
   var source=pending=new CancellationTokenSource();
   var token=source.Token;
   try{
    var command="ward "+item.Id+" "+rig+" "+string.Join(" ",meshKeys);
    var asset=await Task.Run(()=>Asset.FetchCommand(StudioPaths.Root,command,token),token);
    if(token.IsCancellationRequested)return;
    if(asset.Duration<=0||asset.Data.Count<2||asset.HeadFrames.Count!=asset.Data.Count||asset.Parts.Count!=moving.Count)
     throw new InvalidDataException("Animace neodpovídá sestavě.");
    var pose=new Model3DGroup();
    for(int i=0;i<moving.Count;i++){
     var original=moving[i];
     var geo=(MeshGeometry3D)original.Geometry;
     if(geo.Positions.Count!=asset.Parts[i].Base.Count)throw new InvalidDataException("Geometrie sestavy se liší.");
     var mesh=new MeshGeometry3D{TriangleIndices=geo.TriangleIndices,TextureCoordinates=geo.TextureCoordinates};
     pose.Children.Add(new GeometryModel3D(mesh,original.Material){BackMaterial=original.BackMaterial});
     var flat=geo.GetValue(RestPositions) as Point3DCollection;
     if(flat!=null){
      footPoses[i]=Enumerable.Range(0,flat.Count).Where(k=>flat[k]!=geo.Positions[k])
       .GroupBy(k=>LimbProfile.Segment(flat[k])).Select(g=>new ShapePose(flat,geo.Positions,g.ToArray())).ToArray();
     }
     animated.Add(mesh);
    }
    head=new MatrixTransform3D();
    var face=new Model3DGroup{Transform=head};
    foreach(var group in heads)face.Children.Add(group);
    pose.Children.Add(face);
    animation=asset;playingPose=pose;
    var joints=asset.Joints[0];
    yaw=Math.Atan2(joints[9]-joints[12],joints[13]-joints[10])-Math.PI/2+.18;
    ((ModelVisual3D)view.Children[1]).Content=pose;
    now.Text=item.Display;pause.IsEnabled=true;elapsed.Start();DrawPose();FitView();timer.Start();
   }catch(Exception e){if(!token.IsCancellationRequested){StopMotion();status.Text="Animaci nelze přehrát. "+e.Message;status.ToolTip=status.Text;}}
   finally{if(pending==source)pending=null;source.Dispose();}
  }
  // Animation frames use the neutral mesh. Carry only the adjusted vertices
  // with each limb segment using three points on that mesh as a local frame.
  sealed class ShapePose {
   readonly int a,b,c;
   readonly int[] vertices;
   readonly Vector3D[] offsets;
   bool Frame(Point3DCollection p,out Vector3D x,out Vector3D y,out Vector3D z){
    x=p[b]-p[a];z=Vector3D.CrossProduct(x,p[c]-p[a]);y=new Vector3D();
    if(x.LengthSquared<1e-12||z.LengthSquared<1e-16)return false;
    x.Normalize();z.Normalize();y=Vector3D.CrossProduct(z,x);return true;
   }
   internal ShapePose(Point3DCollection flat,Point3DCollection fitted,int[] affected){
    vertices=affected;
    if(vertices.Length<3)return;
    a=vertices.OrderBy(i=>flat[i].Y).First();
    b=vertices.OrderByDescending(i=>(flat[i]-flat[a]).LengthSquared).First();
    c=vertices.OrderByDescending(i=>Vector3D.CrossProduct(flat[b]-flat[a],flat[i]-flat[a]).LengthSquared).First();
    Vector3D x,y,z;if(!Frame(flat,out x,out y,out z))return;
    offsets=new Vector3D[vertices.Length];
    for(int k=0;k<vertices.Length;k++){
     int i=vertices[k];var d=fitted[i]-flat[i];
     offsets[k]=new Vector3D(Vector3D.DotProduct(d,x),Vector3D.DotProduct(d,y),Vector3D.DotProduct(d,z));
    }
   }
   internal void Apply(Point3DCollection p){
    Vector3D x,y,z;if(offsets==null||!Frame(p,out x,out y,out z))return;
    for(int k=0;k<vertices.Length;k++){
     var d=offsets[k];p[vertices[k]]+=x*d.X+y*d.Y+z*d.Z;
    }
   }
  }
  readonly Dictionary<int,ShapePose[]> footPoses=new Dictionary<int,ShapePose[]>();
  void DrawPose(){
   var a=animation;if(a==null)return;
   int frame=Math.Min(a.Data.Count-1,(int)Math.Round((elapsed.Elapsed.TotalSeconds%a.Duration)*a.Fps/a.Stride));
   if(a.last==frame)return;
   var data=a.Data[frame];head.Matrix=a.HeadFrames[frame];
   for(int i=0;i<animated.Count;i++){
    var part=a.Parts[i];var positions=new Point3DCollection(part.Base.Count);
    int j=part.Start;
    for(int k=0;k<part.Base.Count;k++,j+=3)positions.Add(new Point3D(data[j],data[j+1],data[j+2]));
    ShapePose[] feet;
    if(footPoses.TryGetValue(i,out feet))foreach(var fit in feet)fit.Apply(positions);
    positions.Freeze();animated[i].Positions=positions;
    BodyNormals normals;if(bodyMeshes.TryGetValue(i,out normals))animated[i].Normals=normals.Build(positions);
   }
   a.last=frame;
  }
 }
}
