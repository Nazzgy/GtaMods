using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using System.Windows.Shapes;

sealed partial class GarageController {
 sealed class Pin {
  public string Key,Title;
  public Button Button;
  public Polyline Line;
  public Ellipse Dot;
  public Point3D Position;
  public Point Screen;
 }
 readonly List<Pin> pins=new List<Pin>();
 string zone;
 bool panelOpen,wholeCar;
 void InitPins(){
  pins.Clear();zone=null;panelOpen=false;wholeCar=false;
  AddPin("roof","Střecha a nosiče",.5,.45,.98,"M2 12 L5 7 H19 L22 12 H20 L18 9 H6 L4 12 Z M1 13 H23 V16 H20 V19 H17 V16 H7 V19 H4 V16 H1 Z M8 3 H16 V6 H8Z");
  AddPin("rear","Zadní část a výfuky",.5,.025,.32,"M2 5 H14 L21 10 V18 H9 L2 13 Z M11 14 A4 4 0 1 0 19 14 A4 4 0 1 0 11 14 M15 14 m-2 0 a2 2 0 1 0 4 0 a2 2 0 1 0 -4 0");
  AddPin("body","Karoserie a dveře",.99,.53,.46,"M2 10 L9 3 H20 V21 H2 Z M5 10 H18 V5 H10 Z M14 13 H18 V14.6 H14Z");
  AddPin("wheels","Kola, brzdy a podvozek",.985,.805,.24,"M12 1 A11 11 0 1 0 12 23 A11 11 0 1 0 12 1 M12 4 A8 8 0 1 1 12 20 A8 8 0 1 1 12 4 M11 5 H13 L14 10 L19 9 L19 11 L15 13 L17 18 L15 19 L12 15 L9 19 L7 18 L9 13 L5 11 L5 9 L10 10 Z");
  AddPin("cabin","Interiér a audio",.73,.58,.806,"M4 1 H9 Q10 1 10 3 V5 H4 Z M4 6 H10 L12 15 H20 Q22 15 22 17 V19 H10 Q7 19 6 16 Z M8 20 H20 V22 H8 Z");
  AddPin("engine","Motor, kapota a výkon",.5,.785,.65,"M7 3 H16 V5 H13 V7 H17 L19 10 H21 V8 H23 V18 H21 V16 H18 L16 20 H9 L6 17 H4 V14 H2 V17 H0 V8 H2 V11 H4 V8 H8 V7 H11 V5 H7 Z M12 8 L8 14 H11 L10 18 L15 12 H12Z");
  AddPin("lights","Světla, majáky a sirény",.837,.963,.47,"M14 4 Q3 5 2 12 Q3 19 14 20 Q17 12 14 4 Z M17 6 L23 4 V6 L17 8 Z M18 11 H24 V13 H18 Z M17 16 L23 18 V20 L17 18 Z");
  AddPin("front","Přední část a ochranné rámy",.5,.996,.295,"M1 7 L6 4 H18 L23 7 V17 H19 V20 H16 V17 H8 V20 H5 V17 H1 Z M3 9 V12 L8 13 V11 Z M21 9 L16 11 V13 L21 12 Z M9 10 H15 V14 H9Z");
  scene.Changed=PlacePins;
  Btn("Paint").Click+=(s,e)=>OpenZone("paint");
  Btn("Special").Click+=(s,e)=>OpenZone("special");
  Btn("AllParts").Click+=(s,e)=>OpenZone(null);
  Btn("CloseParts").Click+=BtnClose;
  Btn("CloseBuild").Click+=BtnClose;
  Btn("ZoneBuild").Click+=(s,e)=>Configure(zone);
  Btn("ShowPins").Click+=(s,e)=>{pinsHidden=!pinsHidden;Btn("ShowPins").Content=pinsHidden?"Ukázat ikony":"Skrýt ikony";PlacePins();};
  pinsHidden=false;
 }
 bool pinsHidden;
 void BtnClose(object sender,RoutedEventArgs e){ClosePanel();}
 void ClosePanel(){
  zone=null;panelOpen=false;
  Mode(false);
 }
 void OpenZone(string key){
  if(panelOpen&&((!building&&zone==key)||(building&&key!=null&&department==key))){ClosePanel();return;}
  if(key=="paint"||key=="special"||building&&key!=null){Configure(key);return;}
  zone=key;panelOpen=true;
  Mode(false);
 }
 void LayoutPanel(){
  var column=Get<Grid>("StudioView").ColumnDefinitions[2];
  column.MinWidth=panelOpen?(building?325:283):0;
  column.Width=panelOpen?new GridLength(building?35:30,GridUnitType.Star):new GridLength(0);
  Get<Border>("Browse").Visibility=!building&&panelOpen?Visibility.Visible:Visibility.Collapsed;
  Get<Border>("Configurator").Visibility=building?Visibility.Visible:Visibility.Collapsed;
  Select(Btn("Paint"),building&&department=="paint");
  Select(Btn("Special"),building&&zone=="special");
  PlacePins();
 }
 void AddPin(string key,string title,double x,double y,double z,string shape){
  var layer=Get<Canvas>("GaragePins");
  var icon=new Path{Data=Geometry.Parse(shape),Stretch=Stretch.Uniform,Fill=new SolidColorBrush(Color.FromRgb(183,193,201))};
  var b=new Button{Content=icon,ToolTip=title,Style=(Style)root.FindResource("GlassKey"),Margin=new Thickness(0),Padding=new Thickness(0)};
  System.Windows.Automation.AutomationProperties.SetName(b,title);
  b.Click+=(s,e)=>OpenZone(key);
  var line=new Polyline{Stroke=Brushes.AliceBlue,StrokeThickness=1.35,Opacity=.68,IsHitTestVisible=false,Points=new PointCollection{new Point(),new Point(),new Point()}};
  var dot=new Ellipse{Width=6,Height=6,Fill=Brushes.LightCyan,Effect=new System.Windows.Media.Effects.DropShadowEffect{BlurRadius=8,ShadowDepth=0,Color=Colors.LightBlue},IsHitTestVisible=false};
  Panel.SetZIndex(b,1);
  layer.Children.Add(line);layer.Children.Add(dot);layer.Children.Add(b);
  pins.Add(new Pin{Key=key,Title=title,Position=new Point3D(x,y,z),Button=b,Line=line,Dot=dot});
 }
 void PlacePins(){
  if(root==null)return;
  var layer=Get<Canvas>("GaragePins");
  var view=Get<Viewport3D>("Scene");
  var camera=view.Camera as PerspectiveCamera;
  double w=view.ActualWidth,h=view.ActualHeight;
  bool show=wholeCar&&!pinsHidden&&body!=null&&camera!=null&&w>0&&h>0;
  layer.Visibility=show?Visibility.Visible:Visibility.Collapsed;
  if(!show)return;
  var bounds=body.Bounds;
  var forward=camera.LookDirection;forward.Normalize();
  var right=Vector3D.CrossProduct(forward,camera.UpDirection);right.Normalize();
  var up=Vector3D.CrossProduct(right,forward);
  double focal=.5*w/Math.Tan(camera.FieldOfView*Math.PI/360);
  double side=Math.Min(76,Math.Min(h*.153,w*.09));
  foreach(var pin in pins){
   var p=pin.Position;
   var pos=bounds.Location+new Vector3D(bounds.SizeX*(forward.X>0?1-p.X:p.X),bounds.SizeY*p.Y,bounds.SizeZ*p.Z);
   Matrix3D hub;
   if(pin.Key=="wheels"&&mounts!=null&&mounts.TryGetValue(target.Bike||forward.X>0?"wheel_lf":"wheel_rf",out hub))
    pos=new Point3D(hub.OffsetX,hub.OffsetY,hub.OffsetZ);
   if(target.Bike){
    string joint=pin.Key=="rear"?"wheel_lr":pin.Key=="lights"?"headlight":pin.Key=="cabin"?"seat_dside_f":pin.Key=="front"?"forks_u":pin.Key=="roof"?"handlebars":null;
    if(joint!=null&&mounts.TryGetValue(joint,out hub))pos=new Point3D(hub.OffsetX,hub.OffsetY,hub.OffsetZ);
   }
   var delta=pos-camera.Position;
   double depth=Vector3D.DotProduct(delta,forward);
   double k=focal/Math.Max(.0001,depth);
   pin.Screen=new Point(w*.5+k*Vector3D.DotProduct(delta,right),h*.5-k*Vector3D.DotProduct(delta,up));
   bool onscreen=depth>0&&pin.Screen.X>0&&pin.Screen.X<w&&pin.Screen.Y>0&&pin.Screen.Y<h;
   pin.Line.Visibility=pin.Dot.Visibility=onscreen?Visibility.Visible:Visibility.Collapsed;
  }
  var ordered=pins.OrderBy(p=>p.Screen.X).ToArray();
  for(int s=0;s<2;s++){
   int row=0;
   foreach(var pin in ordered.Skip(4*s).Take(4).OrderBy(p=>p.Screen.Y)){
    double inset=Math.Max(Math.Min(w*.13,side*.95),w*.5-h*.96)+(row==0||row==3?side*.36:0);
    double x=s==0?inset:w-inset,y=(row+.5)*h/4;
    row++;
    var b=pin.Button;
    b.Width=b.Height=side;
    var path=(Path)b.Content;
    path.Width=path.Height=side*.57;
    bool active=zone==pin.Key;
    if(active)b.Background=ViewResources.Tide;else b.ClearValue(Control.BackgroundProperty);
    path.Fill=active?ViewResources.Ink:Brushes.LightGray;
    Canvas.SetLeft(b,x-side*.5);Canvas.SetTop(b,y-side*.5);
    Canvas.SetLeft(pin.Dot,pin.Screen.X-3);Canvas.SetTop(pin.Dot,pin.Screen.Y-3);
    pin.Line.Points[0]=pin.Screen;pin.Line.Points[1]=new Point(x+(pin.Screen.X-x)*.34,y);
    pin.Line.Points[2]=new Point(x+(s==0?1:-1)*side*.49,y);
    pin.Line.Opacity=active?.98:.64;
   }
  }
 }
}
