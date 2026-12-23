using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Media3D;

sealed partial class WardrobeController {
 sealed partial class Preview {
  // Overrides belong to this preview. Never alter the shared game catalogue.
  sealed class Placement {
   internal string Skin;
   internal Point Target;
   internal int Side;
  }
  readonly Dictionary<Motif,Placement> placedInk=new Dictionary<Motif,Placement>();
  Motif activeInk;
  bool placing,dragInk;
  Point lastInkPoint;
  void EndMove(){
   placing=dragInk=false;
   screen.Cursor=null;
   if(tattooPane!=null)tattooPane.UpdateInkTools();
  }
  void ActivateInk(Motif m){
   activeInk=m;
   EndMove();
  }
  void ResetPlacement(){
   if(activeInk!=null&&placedInk.Remove(activeInk))RenderInk();
   EndMove();
  }
  bool BeginMove(MouseButtonEventArgs e){
   if(e.ChangedButton!=MouseButton.Left||activeInk==null||!tattooPane.Visible||
      (!placing&&(Keyboard.Modifiers&ModifierKeys.Shift)==0))return false;
   if(!ready||request!=null||focus!=scene)return false;
   dragInk=true;
   screen.CaptureMouse();
   screen.Cursor=Cursors.Cross;
   MoveInk(e.GetPosition(view),true);
   return true;
  }
  void MoveInk(Point pt,bool force){
   if(!force&&(lastInkPoint-pt).LengthSquared<4)return;
   lastInkPoint=pt;
   var target=SkinAt(pt);
   if(target==null||activeInk==null)return;
   placedInk[activeInk]=target;
   RenderInk();
  }
  // Limit a moved design to its chosen limb. Neighbouring UV islands may
  // sit a few pixels apart even when their vertices are on opposite legs.
  static Geometry LimbMask(Surface surface,int side){
   if(side==0)return null;
   var cached=side>0?surface.Positive:surface.Negative;
   if(cached!=null)return cached;
   var mesh=surface.Mesh;var ix=mesh.TriangleIndices;
   var p=mesh.Positions;var uv=mesh.TextureCoordinates;
   var mask=new StreamGeometry{FillRule=FillRule.Nonzero};
   using(var g=mask.Open()){
    for(int i=0;i+2<ix.Count;i+=3){
     int a=ix[i],b=ix[i+1],c=ix[i+2];
     if((p[a].X+p[b].X+p[c].X)*side<=0)continue;
     var x=uv[a];var y=uv[b];var z=uv[c];
     bool pos=Vector.CrossProduct(y-x,z-x)>0;
     g.BeginFigure(x,true,true);g.LineTo(pos?y:z,false,false);g.LineTo(pos?z:y,false,false);
    }
   }
   mask.Freeze();
   if(side>0)surface.Positive=mask;else surface.Negative=mask;
   return mask;
  }
  Placement SkinAt(Point pt){
   Placement result=null;
   double nearest=double.PositiveInfinity;
   VisualTreeHelper.HitTest(view,null,hit=>{
    var ray=hit as RayMeshGeometry3DHitTestResult;
    if(ray==null||ray.DistanceToRayOrigin>=nearest)return HitTestResultBehavior.Continue;
    var geo=ray.ModelHit as GeometryModel3D;
    if(geo==null)return HitTestResultBehavior.Continue;
    var group=geo.Material as MaterialGroup;
    var material=group==null?geo.Material:group.Children[0];
    var surface=inkSurfaces.FirstOrDefault(s=>s.Material==material);
    if(surface==null)return HitTestResultBehavior.Continue;
    var uv=ray.MeshHit.TextureCoordinates;
    if(uv.Count!=ray.MeshHit.Positions.Count)return HitTestResultBehavior.Continue;
    var a=uv[ray.VertexIndex1];var b=uv[ray.VertexIndex2];var c=uv[ray.VertexIndex3];
    if(Math.Abs(Vector.CrossProduct(b-a,c-a))<1e-12)return HitTestResultBehavior.Continue;
    var center=a+(b-a)*ray.VertexWeight2+(c-a)*ray.VertexWeight3;
    nearest=ray.DistanceToRayOrigin;
    var rest=surface.Mesh.Positions;
    var contact=rest[ray.VertexIndex1]+(rest[ray.VertexIndex2]-rest[ray.VertexIndex1])*ray.VertexWeight2+(rest[ray.VertexIndex3]-rest[ray.VertexIndex1])*ray.VertexWeight3;
    int side=(surface.Slot=="body lower"&&contact.Z<-.19)||(surface.Slot=="body upper"&&Math.Abs(contact.X)>.235)?Math.Sign(contact.X):0;
    result=new Placement{Side=side,Skin=surface.Slot,Target=new Point(center.X-Math.Floor(center.X),center.Y-Math.Floor(center.Y))};
    return HitTestResultBehavior.Continue;
   },new PointHitTestParameters(pt));
   return result;
  }

  sealed partial class ZonePane {
   internal void SetupInkTools(){
    var move=Btn("MoveInk");
    move.Click+=(s,e)=>{
     if(owner.placing)owner.EndMove();
     else if(owner.activeInk!=null){
      owner.placing=true;
      owner.screen.Cursor=Cursors.Cross;
      UpdateInkTools();
     }
    };
    Btn("HomeInk").Click+=(s,e)=>owner.ResetPlacement();
    UpdateInkTools();
   }
   internal void UpdateInkTools(){
    var active=owner.activeInk;
    ((FrameworkElement)win.FindName("InkTools")).Visibility=active==null?Visibility.Collapsed:Visibility.Visible;
    if(active==null)return;
    Btn("MoveInk").Content=owner.placing?"Zrušit přesun":"Přesunout";
    Btn("HomeInk").IsEnabled=owner.placedInk.ContainsKey(active);
    Txt("InkTarget").Text=owner.placing?"Táhni po kůži":active.Title;
    Txt("InkTarget").ToolTip=active.Title;
   }
  }
 }
}
