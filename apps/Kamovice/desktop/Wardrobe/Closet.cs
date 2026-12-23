using System;
using System.IO;
using System.Windows.Media.Imaging;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Media3D;

sealed partial class WardrobeController {
 sealed partial class Preview {
  Canvas anchors;
  Person person;
  Look currentLook;
  readonly Dictionary<string,Piece> changes=new Dictionary<string,Piece>();
  static readonly string[] Zones={"Hlava","Trup","Ruce","Nohy","Chodidla","Zápěstí"};
  static readonly string[][] Layers={
   new[]{"Brýle","Náušnice","Sluchátka","Čepice","Helmy","Masky","Piercing","Účesy","Vousy","Tetování"},
   new[]{"Trička","Košile","Mikiny","Bundy","Spodní prádlo","Plavky","Šaty","Náhrdelníky","Tašky","Tetování"},
   new[]{"Prstýnky","Hodinky","Náramky","Rukavice","Nehty","Tetování"},
   new[]{"Kalhoty","Šortky","Sukně","Spodní prádlo","Tetování"},
   new[]{"Obuv","Ponožky","Kotníkové řetízky","Nehty na nohou"},
   new[]{"Hodinky","Náramky","Prstýnky"}
  };


  static readonly string[] Icons={
   "M5,17 C6,7 13,1 23,2 L24,1 27,2 Q34,7 29,22 C21,19 14,15 5,17 Z M29,3 Q35,10 31,22 L40,23 Q43,9 29,3 Z M4,19 Q14,16 29,23 Q22,31 14,27 Q7,23 1,27 Q-1,25 4,19 Z",
   "M8,3 Q12,7 16,3 L19,4 23,9 19,12 17,10 17,22 7,22 7,10 5,12 1,9 5,4 Z M9,2 Q12,4 15,2 Q12,6 9,2",
   "M2,29 L5,26 7,10 Q9,6 11,10 L11,18 24,3 Q27,1 27,5 L17,17 18,18 31,4 Q35,2 34,6 L21,20 22,21 34,9 Q38,8 37,12 L25,24 26,25 34,17 Q38,16 37,20 L25,33 Q20,38 16,38 L13,42 Z",
   "M2,1 H24 V4 H2 Z M2,5 H6 Q6,10 2,11 Z M20,5 H24 V11 Q20,10 20,5 Z M7,5 H12 V12 L14,11 13,5 H19 Q19,11 24,12 L26,43 H17 L13,17 9,43 H0 L2,12 Q7,11 7,5 Z",
   "M1,16 L2,6 Q3,2 6,6 Q10,10 16,6 L15,2 Q17,0 20,4 L23,6 20,10 22,10 25,7 27,9 24,12 26,12 29,10 31,11 29,14 31,14 33,12 C37,15 46,13 46,18 Q40,23 24,19 Q15,16 1,17 Z M1,18 Q14,17 24,20 Q40,24 46,19 C46,27 28,25 19,23 L2,23 Z",
   "M7,6 L7,1 H17 V6 Q12,3 7,6 M7,18 Q12,21 17,18 L17,23 H7 Z M19,12 A7,7 0 1 1 5,12 A7,7 0 1 1 19,12 M17,12 A5,5 0 1 0 7,12 A5,5 0 1 0 17,12 M11,8 H12 V12 L15,13 14,14 11,13 Z",
   "M8,2 L4,5 1,20 5,21 7,10 7,22 11,22 11,13 7,7 9,6 Z M16,2 L20,5 23,20 19,21 17,10 17,22 13,22 13,13 17,7 15,6 Z M10,2 H14 L12,11 Z",
   "M8,5 Q12,-2 16,5 L20,7 23,20 19,21 17,12 17,22 7,22 7,12 5,21 1,20 4,7 Z M9,5 Q12,1 15,5 L12,7 Z M8,18 H16 L14,15 H10 Z"
  };
  System.Windows.Shapes.Path Glyph(int i,double size){
   var p=new System.Windows.Shapes.Path{Data=Geometry.Parse(Icons[i]),Fill=Paint(183,193,201),Stretch=Stretch.Uniform,Width=size,Height=size,RenderTransformOrigin=new Point(.5,.5)};
   if(i==5)p.RenderTransform=new RotateTransform(42);
   return p;
  }
  Button Glass(string title,object child){
   return new Button{Content=child,ToolTip=title,Margin=new Thickness(5),Padding=new Thickness(0),Style=(Style)win.FindResource("GlassKey")};
  }
  static string Layer(Piece p){
   var gear=GearOf(p);if(gear!=null)return gear.Group;
   string n=p.drawable??"",s=p.slot??"";
   if(n.StartsWith("piercings")||n.StartsWith("piercinginv")&&n.Contains("ear"))return "Náušnice";
   if(n.StartsWith("swimsuit"))return "Plavky";
   if(n.StartsWith("tapepasties")||n.StartsWith("bodicebustier")||n.StartsWith("lingerieteddy"))return "Spodní prádlo";
   if(n.StartsWith("helmet"))return "Helmy";
   if(s.StartsWith("anklets"))return "Kotníkové řetízky";
   if(s.StartsWith("toenails"))return "Nehty na nohou";
   if(s.StartsWith("rings"))return "Prstýnky";
   if(s.StartsWith("fingernails"))return "Nehty";
   if(s.StartsWith("specs")||s.StartsWith("shades")||s.StartsWith("goggles"))return "Brýle";
   if(s.StartsWith("headphones"))return "Sluchátka";
   if(s.StartsWith("socks"))return "Ponožky";
   switch(s){
    case "hair":return "Účesy";case "beard":return "Vousy";case "hat":return "Čepice";
    case "glasses":return "Brýle";case "piercing":return "Piercing";case "mask":return "Masky";
    case "gloves":return "Rukavice";case "bracelet":return "Náramky";case "watch":return "Hodinky";
    case "neck":case "neckweartie":return "Náhrdelníky";case "bag":return "Tašky";
    case "dress":return "Šaty";case "feet":return "Obuv";case "outer":return "Bundy";
    case "bottom":return n.StartsWith("undies")?"Spodní prádlo":n.StartsWith("skirt")?"Sukně":n.StartsWith("shorts")?"Šortky":"Kalhoty";
    case "top":return n.StartsWith("bra")?"Spodní prádlo":n.StartsWith("hood")?"Mikiny":n.StartsWith("shirt")?"Košile":"Trička";
    default:return null;
   }
  }
  static string Slot(Piece p){
   var gear=GearOf(p);if(gear!=null)return gear.Mount;
   var name=Layer(p);
   if(name=="Helmy")return "Čepice";
   if(name=="Spodní prádlo")return p.slot=="bottom"?"prádlo dolní":"prádlo horní";
   if(p.slot=="top"||p.slot=="bottom"||p.slot=="outer")return p.slot;
   return name;
  }
  // An outfit may have multiple pieces in one slot. Only hide the one clicked.
  HashSet<Piece> removed=new HashSet<Piece>(),appliedRemoved=new HashSet<Piece>();
  Piece Equipped(Piece part){
   return worn.Keys.FirstOrDefault(p=>p==part||(p.drawable==part.drawable&&Slot(p)==Slot(part)
    &&p.colour_tag==part.colour_tag&&GearKey(p)==GearKey(part)));
  }
  void TakeOff(Piece part){
   if(person==null||choice.SelectedIndex<0||!ready||request!=null)return;
   var on=Equipped(part);
   if(on==null||Slot(on)==null)return;
   var key=Slot(on);
   Piece replacement;
   if(changes.TryGetValue(key,out replacement)&&replacement==on){
    changes.Remove(key);
    foreach(var original in currentLook.outfits[choice.SelectedIndex].parts.Where(p=>Slot(p)==key))removed.Add(original);
   }else removed.Add(on);
   HideSwatch();
   ReloadLook();
  }
  Outfit Layered(Outfit original){
   if(changes.Count==0&&removed.Count==0)return original;
   var pieces=original.parts.Where(p=>!removed.Contains(p)&&(Slot(p)==null||!changes.ContainsKey(Slot(p))))
    .Concat(changes.Values.Where(p=>p!=null))
    .Where(p=>!(changes.ContainsKey("Šaty")&&(Slot(p)=="top"||Slot(p)=="bottom"))
      &&!(p.slot=="dress"&&(changes.ContainsKey("top")||changes.ContainsKey("bottom")))).ToArray();
   return new Outfit{label=original.label,parts=pieces};
  }
  void Wear(Piece p){
   if(person==null||choice.SelectedIndex<0||!ready||request!=null||Slot(p)==null||Equipped(p)!=null)return;
   HideSwatch();
   var hidden=removed.FirstOrDefault(part=>part==p||(Slot(part)==Slot(p)&&part.colour_tag==p.colour_tag&&GearKey(part)==GearKey(p)));
   if(hidden!=null&&!changes.ContainsKey(Slot(p))&&!changes.ContainsKey("Šaty")&&Slot(p)!="Šaty"){
    removed.Remove(hidden);ReloadLook();return;
   }
   string key=Slot(p);
   if(key=="Šaty"){changes.Remove("top");changes.Remove("bottom");}
   if(key=="top"||key=="bottom")changes.Remove("Šaty");
   removed.RemoveWhere(part=>Slot(part)==key);
   changes[key]=p;ReloadLook();
  }
  void ReloadLook(){
   if(person==null||choice.SelectedIndex<0)return;
   Refresh(person,choice.SelectedIndex,null,true);
  }
  readonly List<Button> markers=new List<Button>();
  readonly List<System.Windows.Shapes.Polyline> lines=new List<System.Windows.Shapes.Polyline>();
  readonly List<System.Windows.Shapes.Ellipse> dots=new List<System.Windows.Shapes.Ellipse>();
  TextBlock Txt(string key){return (TextBlock)win.FindName(key);}
  static SolidColorBrush Paint(byte r,byte g,byte b){return new SolidColorBrush(Color.FromRgb(r,g,b));}
  void InitZones(){
   anchors=(Canvas)win.FindName("Anchors");
   for(int i=0;i<Zones.Length;i++){
    panes.Add(new ZonePane(this));int k=i;
    var line=new System.Windows.Shapes.Polyline{Stroke=Brushes.AliceBlue,Opacity=.68,StrokeThickness=1.4,IsHitTestVisible=false};
    var dot=new System.Windows.Shapes.Ellipse{Width=6,Height=6,Fill=Brushes.LightCyan,Effect=new System.Windows.Media.Effects.DropShadowEffect{BlurRadius=8,ShadowDepth=0,Color=Colors.LightBlue},IsHitTestVisible=false};
    var mark=Glass(Zones[i],Glyph(i,45));mark.Name="Zone"+i;mark.Margin=new Thickness(0);
    mark.Effect=new System.Windows.Media.Effects.DropShadowEffect{ShadowDepth=3,BlurRadius=13,Opacity=.3};
    System.Windows.Automation.AutomationProperties.SetName(mark,Zones[i]);
    mark.Click+=(s,e)=>{OpenZone(k);};
    markers.Add(mark);lines.Add(line);dots.Add(dot);
    anchors.Children.Add(line);anchors.Children.Add(dot);anchors.Children.Add(mark);
   }
   tattooPane=new ZonePane(this);tattooPane.SetupInkTools();
   panes.Add(tattooPane);
   ((Button)win.FindName("TattooButton")).Click+=(s,e)=>{
    if(tattooPane.Visible)tattooPane.CloseZone();else tattooPane.OpenInk("Vše");
   };
   gearPane=new ZonePane(this);
   panes.Add(gearPane);
   ((Button)win.FindName("AttachmentButton")).Click+=(s,e)=>{
    if(gearPane.Visible)gearPane.CloseZone();else gearPane.OpenGear();
   };
   win.KeyDown+=(s,e)=>{
    if(e.Handled||e.Key!=System.Windows.Input.Key.Escape)return;
    var active=panes.Where(p=>p.Visible).OrderByDescending(p=>p.Order).FirstOrDefault();
    if(active!=null){active.CloseZone();e.Handled=true;}
   };
  }
  internal void PlaceZones(){
   if(focus!=scene||zoom>1.45||scene.Bounds.IsEmpty){anchors.Visibility=Visibility.Collapsed;return;}
   double w=screen.ActualWidth,h=screen.ActualHeight;
   if(w<1||h<1)return;
   anchors.Visibility=Visibility.Visible;
   var camera=view.Camera as OrthographicCamera;if(camera==null)return;
   var box=scene.Bounds;double scale=w/camera.Width;
   double size=box.SizeZ*scale;
   var right=new Vector3D(Math.Cos(yaw),Math.Sin(yaw),0);
   double cx=w*StageX,cy=h*PivotY;
   double[] xs={.05,-.08,.31,-.10,.10,.27},ys={-.445,-.22,-.03,.185,.46,-.08};
   double[] heights={-.286,-.246,.033,.185,.274,-.125};
   double gap=Math.Min(w*.206,Math.Max(142,h*.314));
   double sideLength=Math.Max(42,Math.Min(77,h*.10));
   for(int i=0;i<markers.Count;i++){
    int side=xs[i]>0?1:-1;
    double x=cx+xs[i]*size,y=cy+ys[i]*size;
    if(jointPoints!=null){
     var delta=jointPoints[i]-(camera.Position+camera.LookDirection);
     x=w/2+Vector3D.DotProduct(delta,right)*scale;
     y=h/2-Vector3D.DotProduct(delta,camera.UpDirection)*scale;
    }
    double mult=i==0?.76:i==4?.89:i==1||i==3?.90:1.04;
    double mx=cx+gap*side*mult,my=cy+heights[i]*h;
    if(side<0){
     foreach(var panel in ((Canvas)win.FindName("FloatLayer")).Children.OfType<Grid>()){
      if(!panel.IsVisible||panel.Name=="Widget"||Canvas.GetLeft(panel)>cx)continue;
      double edge=Canvas.GetLeft(panel)+panel.Width;
      if(edge+sideLength<cx-25&&Canvas.GetTop(panel)<my+sideLength/2&&Canvas.GetTop(panel)+panel.Height>my-sideLength/2)
       mx=Math.Max(mx,edge+sideLength/2+7);
     }
    }
    markers[i].Width=markers[i].Height=sideLength;
    Canvas.SetLeft(markers[i],mx-sideLength/2);Canvas.SetTop(markers[i],my-sideLength/2);
    Canvas.SetLeft(dots[i],x-3);Canvas.SetTop(dots[i],y-3);
    lines[i].Points=new PointCollection{new Point(x,y),new Point(x+(mx-side*sideLength/2-x)*(i==1?.66:.54),my),new Point(mx-side*sideLength/2,my)};
    bool show=playingPose==null&&Math.Abs(yaw)<.75&&Math.Abs(pitch)<.48&&Math.Abs(mx-x)>sideLength/2;
    lines[i].Visibility=dots[i].Visibility=show?Visibility.Visible:Visibility.Collapsed;
    markers[i].Background=panes[i].Visible?Paint(93,106,120):new SolidColorBrush(Color.FromArgb(188,57,64,69));
   }
  }
  Point3D[] jointPoints;
  void LinkBody(Reference sk){
   string[] names={"SKEL_Head","SKEL_Spine2","SKEL_L_Hand","SKEL_R_Calf","SKEL_L_Foot","SKEL_L_Hand"};
   var points=new Point3D[names.Length];
   for(int i=0;i<names.Length;i++){
    int n=Array.IndexOf(sk.Names,names[i]);if(n<0)return;
    points[i]=sk.Points[n];
   }
   points[0].Z+=.085;points[0].X+=.12;
   points[1].Z+=.20;points[3].Z+=.10;points[1].X-=.07;points[1].Y-=.085;
   points[2].X+=.045;points[2].Z-=.10;
   points[4].Z-=.035;points[4].X+=.06;points[4].Y-=.08;
   jointPoints=points;
  }
  readonly List<ZonePane> panes=new List<ZonePane>();
  void CloseZone(){foreach(var pane in panes)pane.CloseZone();}
  void OpenZone(int k,string start=null){
   var panel=panes[k];
   if(panel.Visible&&start==null)panel.CloseZone();else panel.OpenZone(k,start);
  }
  sealed partial class ZonePane {
   readonly Preview owner;
   readonly Grid win;
   readonly Canvas host;
   readonly Grid screen;
   readonly Border options;
   readonly WrapPanel tabs;
   readonly UniformGrid products;

   string layer;
   CancellationTokenSource tiles;
   internal int Order{get{return Panel.GetZIndex(win);}}
   internal bool Visible{get{return win.Visibility==Visibility.Visible;}}
   Button Btn(string key){return (Button)win.FindName(key);}
   TextBlock Txt(string key){return (TextBlock)win.FindName(key);}
   internal ZonePane(Preview parent){
    owner=parent;screen=owner.screen;
    host=(Canvas)owner.win.FindName("FloatLayer");
    win=(Grid)((DataTemplate)owner.win.FindResource("WardZone")).LoadContent();
    host.Children.Add(win);
    options=(Border)win.FindName("Options");
    tabs=(WrapPanel)win.FindName("Subzones");products=(UniformGrid)win.FindName("Products");
    win.PreviewMouseDown+=(s,e)=>owner.controller.RaisePane(win);
    SetupWindow();
   Btn("CloseZone").Click+=(s,e)=>CloseZone();

   Btn("PrevTiles").Click+=(s,e)=>ChangePage(-1);
   Btn("NextTiles").Click+=(s,e)=>ChangePage(1);
   Btn("UndoLayer").Click+=(s,e)=>{
    if(BagCatalogOpen){if(bagKey==null)RenderTiles();else ShowBags(null);return;}
    if(!owner.ready||owner.request!=null)return;
    owner.removed.RemoveWhere(p=>Layer(p)==layer);
    if(layer=="Tetování"){owner.ClearInk();RenderTiles();return;}
    if(this==owner.gearPane){
     if(owner.request!=null)return;
     foreach(var gear in Equipment.Values.Where(g=>g.Group==layer))owner.changes.Remove(gear.Mount);
    }else foreach(var key in owner.changes.Where(k=>k.Value!=null&&Layer(k.Value)==layer).Select(k=>k.Key).ToArray())owner.changes.Remove(key);
    owner.ReloadLook();
   };

   }
  Grid zoneBox;
  TextBox itemSearch;
  CheckBox fitOnly,clubOnly;
  double? zx,zy;
  double zw=396,zh=650,categoryHeight=210;
  void PositionZone(){
   double w=screen.ActualWidth,h=screen.ActualHeight;
   if(w<1||h<1)return;
   zoneBox.Width=Math.Min(zw,Math.Max(1,w-16));
   zoneBox.Height=Math.Min(layer==null?categoryHeight:zh,Math.Max(1,h-16));
   Canvas.SetLeft(zoneBox,Math.Max(8,Math.Min(zx??(w-zoneBox.Width-24),w-zoneBox.Width-8)));
   Canvas.SetTop(zoneBox,Math.Max(8,Math.Min(zy??78,h-zoneBox.Height-8)));
  }
  // Keep the original item visible even across several consecutive resize events.
  int anchor,capacity=1;
  ScrollViewer viewport;
  readonly System.Windows.Threading.DispatcherTimer resizeTimer=new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromMilliseconds(105)};
  bool BagCatalogOpen {get{return this==owner.gearPane&&layer=="Tašky";}}
  bool SingleBag {get{return BagCatalogOpen&&bagKey!=null&&BagSkin.All.Count(b=>b.Key==bagKey)==1;}}
  int RowHeight {get{return layer=="Tetování"?117:BagCatalogOpen?(SingleBag?229:138):120;}}
  int Columns {get{return SingleBag?1:Math.Max(1,(int)(viewport.ActualWidth/(BagCatalogOpen?110:96)));}}
  int Capacity {get{return Columns*Math.Max(1,(int)(viewport.ActualHeight/RowHeight));}}
  void ChangePage(int step){
   anchor=Math.Max(0,anchor/capacity+step)*capacity;
   RenderTiles();
  }
  IEnumerable<T> TilePage<T>(T[] items){
   // The tab strip and the hint may wrap. Measure the actual space left between them and the pager.
   win.UpdateLayout();
   products.Columns=Columns;
   capacity=Capacity;
   anchor=Math.Min(anchor,Math.Max(0,items.Length-1));
   int page=anchor/capacity;
   int pages=Math.Max(1,(items.Length+capacity-1)/capacity);
   Btn("PrevTiles").IsEnabled=page>0;
   Btn("NextTiles").IsEnabled=page+1<pages;
   Txt("PageNumber").Text=(page+1)+" / "+pages;
   viewport.ScrollToTop();
   return items.Skip(page*capacity).Take(capacity);
  }
  void SetupWindow(){
   zoneBox=win;itemSearch=(TextBox)win.FindName("ItemSearch");fitOnly=(CheckBox)win.FindName("FitOnly");
   viewport=(ScrollViewer)win.FindName("TileViewport");
   viewport.SizeChanged+=(s,e)=>{
    resizeTimer.Stop();
    if(Visible&&layer!=null&&win.IsEnabled)resizeTimer.Start();
   };
   resizeTimer.Tick+=(s,e)=>{
    resizeTimer.Stop();
    if(Visible&&layer!=null&&win.IsEnabled&&(capacity!=Capacity||products.Columns!=Columns))RenderTiles();
   };
   screen.SizeChanged+=(s,e)=>PositionZone();
   foreach(string key in new[]{"ZoneGrip","ZoneRightSize","ZoneBottomSize","ZoneCornerSize"}){
    var thumb=(System.Windows.Controls.Primitives.Thumb)win.FindName(key);
    thumb.DragDelta+=(s,e)=>{
     zx=Canvas.GetLeft(zoneBox);zy=Canvas.GetTop(zoneBox);
     if(key=="ZoneGrip"){zx+=e.HorizontalChange;zy+=e.VerticalChange;}
     else{
      if(key!="ZoneBottomSize")zw=Math.Max(335,Math.Min(screen.ActualWidth-zx.Value-8,zoneBox.Width+e.HorizontalChange));
      if(key!="ZoneRightSize"){
       double next=Math.Min(screen.ActualHeight-zy.Value-8,zoneBox.Height+e.VerticalChange);
       if(layer==null)categoryHeight=Math.Max(210,next);else zh=Math.Max(388,next);
      }
     }
     PositionZone();
    };
    thumb.MouseDoubleClick+=(s,e)=>{zx=zy=null;zw=396;zh=650;categoryHeight=210;PositionZone();};
   }
   itemSearch.TextChanged+=(s,e)=>{if(layer!=null){anchor=0;RenderTiles();}};
   clubOnly=(CheckBox)win.FindName("ClubOnly");
   clubOnly.Click+=(s,e)=>{if(layer!=null){anchor=0;RenderTiles();}};
   fitOnly.Click+=(s,e)=>{if(layer!=null){anchor=0;RenderTiles();}};
   Btn("ClearItems").Click+=(s,e)=>itemSearch.Clear();
  }

  internal void Suspend(){
   if(tiles!=null){tiles.Cancel();tiles=null;}
   resizeTimer.Stop();products.Children.Clear();win.IsEnabled=false;
  }
  internal void Resume(){
   win.IsEnabled=true;if(Visible&&layer!=null)RenderTiles();
  }
  internal void CloseZone(){
   if(this==owner.tattooPane)owner.EndMove();
   resizeTimer.Stop();
   if(tiles!=null){tiles.Cancel();tiles=null;}
   zoneBox.Visibility=Visibility.Collapsed;layer=null;
   options.Visibility=Visibility.Collapsed;products.Children.Clear();owner.HideSwatch();
   if(owner.ready)owner.FitView();
  }
  internal void OpenZone(int k,string start=null){
   if(tiles!=null)tiles.Cancel();
   layer=null;itemSearch.Clear();products.Children.Clear();owner.HideSwatch();
   if(zx==null){
    var others=host.Children.OfType<Grid>().Where(p=>p!=win&&p.IsVisible&&p.Name!="Widget").ToArray();
    zx=screen.ActualWidth-zw-24;
    zy=78;
    foreach(var other in others.Where(p=>Canvas.GetLeft(p)+p.ActualWidth>zx.Value).OrderBy(p=>Canvas.GetTop(p))){
     double top=Canvas.GetTop(other);
     if(zy.Value+categoryHeight+10<=top)break;
     if(zy.Value<top+other.ActualHeight+12)zy=top+other.ActualHeight+12;
    }
    if(zy.Value+(this==owner.tattooPane||this==owner.gearPane?zh:categoryHeight)>screen.ActualHeight-8){
     int count=owner.panes.Count(p=>p.Visible);
     zx-=count*32;
     zy=174+count*54;
    }
   }
   zoneBox.Visibility=Visibility.Visible;
   ((FrameworkElement)win.FindName("Pager")).Visibility=((FrameworkElement)win.FindName("ItemFilter")).Visibility=Visibility.Collapsed;
   Txt("ZoneHint").Text="Vyber kategorii oblečení nebo doplňků.";

   owner.controller.RaisePane(win);options.Visibility=Visibility.Visible;Txt("ZoneName").Text=Zones[k];
   tabs.Children.Clear();
   foreach(string name in Layers[k]){
    var b=new Button{Content=name,FontSize=12,Padding=new Thickness(9,6,9,6),Margin=new Thickness(0,0,5,5)};
    b.Click+=(s,e)=>{
     if(name=="Tetování"){
      CloseZone();
      owner.tattooPane.OpenInk(new[]{"Hlava","Tělo","Ruce","Nohy"}[k]);
     }else ChooseLayer(name);
    };tabs.Children.Add(b);
   }
   PositionZone();owner.FitView();if(start!=null)ChooseLayer(start);
  }
  void ChooseLayer(string name){
   layer=null;itemSearch.Clear();layer=name;anchor=0;
   bagKey=null;
   Btn("UndoLayer").Content="Obnovit";
   if(this==owner.gearPane){
    fitOnly.Visibility=name=="Tašky"?Visibility.Collapsed:Visibility.Visible;
    Txt("ZoneName").Text="Attachmenty";
    Txt("InkCaption").Text="Hledat podle názvu, modelu nebo ID";
    Btn("UndoLayer").ToolTip="Vrátit původní výbavu v této kategorii";
   }
   ((FrameworkElement)win.FindName("Pager")).Visibility=Visibility.Visible;
   ((FrameworkElement)win.FindName("ItemFilter")).Visibility=Visibility.Visible;
   PositionZone();
   foreach(Button b in tabs.Children){
    bool active=(string)b.Content==name;
    if(this==owner.gearPane){
     b.Background=active?Paint(184,246,240):Paint(55,61,72);
     b.Foreground=active?Paint(30,34,48):Paint(244,239,255);
    }else b.Background=active?Paint(89,105,117):Paint(54,58,66);
   }
   RenderTiles();
  }

  async void RenderTiles(){
   if(tiles!=null)tiles.Cancel();
   var source=tiles=new CancellationTokenSource();var token=source.Token;
   products.Children.Clear();owner.HideSwatch();
   Btn("NextTiles").IsEnabled=Btn("PrevTiles").IsEnabled=false;
   Txt("PageNumber").Text="";Txt("ZoneHint").Text="Načítám díly…";
   try{
    if(layer=="Tetování"){await InkTiles(token);return;}
    if(BagCatalogOpen){await BagTiles(token);return;}
    if(owner.index==null||owner.currentLook==null||owner.choice.SelectedIndex<0||owner.choice.SelectedIndex>=owner.currentLook.outfits.Length)return;
    bool gear=this==owner.gearPane;
    string fit=BodyFit(owner.currentLook,owner.currentLook.outfits[owner.choice.SelectedIndex]);
    if(owner.extra==null||owner.extra.IsFaulted)
     owner.extra=Task.Run(()=>owner.Catalog().ToLookup(Layer));
    var catalog=await owner.extra;
    token.ThrowIfCancellationRequested();
    var own=owner.garments.Select(g=>g.Part).ToArray();
    string query=SearchKey(itemSearch.Text.Trim());
    IEnumerable<Piece> options=own.Concat(catalog[layer]);
    if(clubOnly.IsChecked==true)options=ClubPieces.Value.Where(p=>{Item asset;return Resolve(owner.index,p,out asset);});
    if(gear)options=options.Where(p=>GearOf(p)!=null).Concat(owner.worn.Keys.Where(p=>GearOf(p)!=null));
    var all=options.Where(p=>Layer(p)==layer&&(fitOnly.IsChecked!=true||(FitTag(p)==fit||own.Contains(p)))&&
     (query.Length==0||SearchKey(GarmentName(p)+" "+p.drawable+" "+p.item+" "+p.parents).Contains(query)))
     .GroupBy(p=>new{p.drawable,p.colour_tag,p.item}).Select(g=>g.First())
     .OrderByDescending(p=>FitTag(p)==fit).ThenBy(p=>p.drawable).ThenBy(p=>p.colour_tag).ToArray();
    if(gear)all=all.GroupBy(GearKey).Select(g=>g.OrderByDescending(p=>!string.IsNullOrEmpty(p.colour_tag)).First())
      .OrderByDescending(p=>FitTag(p)==fit).ThenByDescending(p=>p.item=="13939910").ThenByDescending(p=>p.drawable.StartsWith("holsterslegtactical")).ThenBy(GarmentName).ThenBy(p=>p.item).ToArray();
    int count=all.Length;
    Txt("ZoneHint").Text=count==0?"Žádné odpovídající díly.":count+" variant   ·   Levým přidáš, pravým sundáš.";
    if(gear)Txt("ZoneHint").Text=count>0?"Počet dílů "+count+"   ·   Levým přidáš, pravým sundáš."+(fitOnly.IsChecked==true?"":"   ◇ Jen náhled"):
     fitOnly.IsChecked==true?"Bez shody. Pro náhled dalších typů těla vypni Jen pro mě.":"Žádné odpovídající díly.";
    foreach(var part in TilePage(all)){
     token.ThrowIfCancellationRequested();
     var title=GarmentName(part);
     bool fits=FitTag(part)==fit||own.Contains(part);
     var parts=part.drawable.Split('_');
     var code=parts.Length>2?parts[2]:"";
     var labels=title.Split(new[]{"  ·  "},StringSplitOptions.None);
     var holder=new StackPanel();
     var frame=new Grid{Width=76,Height=70};
     holder.Children.Add(frame);
     holder.Children.Add(new TextBlock{Text=(fits?"":"◇ ")+labels[0]+" "+code+"\n"+(labels.Length>1?labels[1]:FitTag(part)),Width=84,Height=31,TextWrapping=TextWrapping.NoWrap,FontSize=11,TextTrimming=TextTrimming.CharacterEllipsis,TextAlignment=TextAlignment.Center,Margin=new Thickness(0,4,0,0)});
     var button=owner.Glass(title+"  ·  "+part.drawable+(fits?"":"  ·  Jen náhled"),holder);button.Margin=new Thickness(2);button.Height=RowHeight-4;button.Padding=new Thickness(2,4,2,4);button.IsEnabled=false;
     button.Tag=part;button.CommandParameter=fits;
     if(gear){
      var label=(TextBlock)holder.Children[1];
      label.Text=(fits?"":"◇ ")+labels[0]+"\n"+(labels.Length>1?labels[1]:"ID "+part.item.ToUpperInvariant());
     }
     products.Children.Add(button);
     MarkTile(button,part);
     string thumbKey=part.guid+"|"+part.colour_tag+"|"+GearKey(part);
     BitmapSource snapshot;
     if(!owner.thumbnails.TryGetValue(thumbKey,out snapshot)){
     Item item;Model3DGroup model=null;
     if(ResolveProduct(owner.index,part,out item)){
      await owner.gate.WaitAsync(token);
      try{
       token.ThrowIfCancellationRequested();
       // A resize or search cancels the page. Let the current item finish so
       // the worker does not have to reopen the game archives for the next page.
       using(var limit=new CancellationTokenSource())
       using(token.Register(()=>limit.CancelAfter(2500))){
        model=await Task.Run(()=>owner.worker.Build(item,part,limit.Token,false),token);
       }
      }catch(InvalidDataException){}finally{owner.gate.Release();}
     }
     token.ThrowIfCancellationRequested();
     if(model==null||model.Bounds.IsEmpty){frame.Children.Add(new TextBlock{Text="Bez náhledu",VerticalAlignment=VerticalAlignment.Center});continue;}
     snapshot=Snapshot(model,228,228,ProductAngle(part),1.06);
     owner.RememberThumb(thumbKey,snapshot);
     }
     var thumb=new Image{Source=snapshot,Stretch=Stretch.Uniform};
     RenderOptions.SetBitmapScalingMode(thumb,BitmapScalingMode.HighQuality);
     frame.Children.Add(thumb);
     button.IsEnabled=true;
     button.Click+=(s,e)=>{if(fits)owner.Wear(part);};
     button.PreviewMouseRightButtonDown+=(s,e)=>{e.Handled=true;owner.TakeOff(part);};
    }
   }catch(OperationCanceledException){}
   catch(Exception e){if(!token.IsCancellationRequested)Txt("ZoneHint").Text=e.Message;}
   finally{if(tiles==source)tiles=null;source.Dispose();}
  }


  }
  static string CatalogSlot(string n){
   if(n.StartsWith("rings"))return n;
   if(n.StartsWith("jacket")||n.StartsWith("coat"))return "outer";
   if(n.StartsWith("shirt")||n.StartsWith("tshirt")||n.StartsWith("tanktop")||n.StartsWith("hood")||n.StartsWith("brab")||n.StartsWith("bras"))return "top";
   if(n.StartsWith("shorts")||n.StartsWith("pants")||n.StartsWith("skirt")||n.StartsWith("undies"))return "bottom";
   if(n.StartsWith("shoes")||n.StartsWith("boots"))return "feet";
   if(n.StartsWith("socks")||n.StartsWith("fingernails")||n.StartsWith("headphones"))return n;
   if(n.StartsWith("dress"))return "dress";
   if(n.StartsWith("necklace"))return "neck";
   if(n.StartsWith("bagstrap"))return "bag";
   if(n.StartsWith("goggles")||n.StartsWith("shades")||n.StartsWith("specs"))return "glasses";
   if(n.StartsWith("hat")||n.StartsWith("helmet"))return "hat";
   if(n.StartsWith("mask"))return "mask";
   foreach(var slot in new[]{"watch","bracelet","gloves","piercing","hair","beard"})if(n.StartsWith(slot))return slot;
   return null;
  }
  Task<ILookup<string,Piece>> extra;
  // Keep only small rendered thumbnails, never a second set of 3D models.
  readonly Dictionary<string,BitmapSource> thumbnails=new Dictionary<string,BitmapSource>();
  readonly Queue<string> thumbOrder=new Queue<string>();
  void RememberThumb(string key,BitmapSource picture){
   if(thumbnails.ContainsKey(key))return;
   if(thumbOrder.Count>=160)thumbnails.Remove(thumbOrder.Dequeue());
   thumbOrder.Enqueue(key);thumbnails.Add(key,picture);
  }
  static string FitTag(Piece part){
   var f=part.drawable.Split('_');return f.Length<2?"":f[1];
  }
  Piece[] Catalog(){
   var result=new List<Piece>();
   var named=new HashSet<string>();
   foreach(var piece in ExtraGear.Value.Concat(WardData.Value).Concat(ClubPieces.Value)){
    Item model;
    if(Layer(piece)==null||!Resolve(index,piece,out model))continue;
    result.Add(piece);named.Add(piece.drawable);
   }
   foreach(string key in index.Keys){
    int i=key.IndexOf('_');if(i<=0||key.StartsWith("@")||named.Contains(key)||key.EndsWith("_fp"))continue;
    var name=key.Substring(0,i);var slot=CatalogSlot(name);if(slot==null)continue;
    result.Add(new Piece{slot=slot,drawable=key,colour_tag="",item=key});
   }
   return result.ToArray();
  }
 }
}
