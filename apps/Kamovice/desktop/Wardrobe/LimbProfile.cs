using System;
using System.Linq;
using System.Windows.Media.Media3D;

sealed partial class WardrobeController {
 // Bind-pose centres in metres from the regular adult rigs. Approximate
 // the missing build morph as radial offsets, never a scale of bone lengths.
 sealed class LimbProfile {
  readonly Point3D shoulder,elbow,wrist,hip,knee,ankle;
  readonly double arm,leg;
  internal LimbProfile(Point3D s,Point3D e,Point3D w,Point3D h,Point3D k,Point3D a,double arms,double legs){
   shoulder=s;elbow=e;wrist=w;hip=h;knee=k;ankle=a;arm=arms;leg=legs;
  }
  static Vector3D Offset(Point3D p,Point3D start,Point3D middle,Point3D end,double strength,double radius){
   var upper=middle-start;var lower=end-middle;
   double u=Vector3D.DotProduct(p-start,upper)/upper.LengthSquared;
   double v=Vector3D.DotProduct(p-middle,lower)/lower.LengthSquared;
   if(u<=0||v>=1)return new Vector3D();
   var a=p-(start+upper*u);var b=p-(middle+lower*v);
   double blend=Ramp(.5+2*(u-1+v));
   var displacement=a*(1-blend)+b*blend;
   double r=displacement.Length;
   if(r>radius)return new Vector3D();
   // Taper at the shoulder/hip, joints and cuffs. Fit the same shell to fabric.
   double envelope=Ramp(u/.34)*Ramp((1-v)/.32)*(1-Ramp((r/radius-.69)/.31));
   double muscle=1-.46*Ramp((u-.65)/.35)*Ramp((.38-v)/.38);
   return displacement*(strength*envelope*muscle);
  }
  internal MeshGeometry3D Fit(MeshGeometry3D mesh,Piece part,Rect3D shoe){
   var bounds=mesh.Bounds;
   if(bounds.IsEmpty||bounds.Z>.56||bounds.Z+bounds.SizeZ< -.90)return mesh;
   // Closed shoes may include a snug sock. Taper skin inside its cuff.
   double cuff=shoe.IsEmpty?0:shoe.Z+shoe.SizeZ;
   bool covered=part.slot=="body lower"&&cuff<-.62&&cuff>-.88;
   var points=new Point3DCollection(mesh.Positions.Count);
   bool changed=false;
   foreach(var vertex in mesh.Positions){
    var p=vertex;
    int side=Math.Sign(p.X);p.X=Math.Abs(p.X);
    if(p.X>.15&&p.Z>-.035&&p.Z<.56){
     var delta=Offset(p,shoulder,elbow,wrist,arm,.14);
     p+=delta*Ramp((p.X-.15)/.075);
    }else if(p.Z<-.05&&p.Z>-.90&&p.X<.31){
     var delta=Offset(p,hip,knee,ankle,leg,.172);
     p+=delta*Ramp(p.X/.068);
     if(covered&&p.Z<cuff+.025){
      double inset=.10*Ramp((cuff+.025-p.Z)/.045)*Ramp((p.Z+.90)/.03);
      p.X+=(.152-p.X)*inset;
      p.Y+=((this==JasonBuild?.058:.043)-p.Y)*inset;
     }
    }
    p.X*=side;changed|=p!=vertex;points.Add(p);
   }
   if(!changed)return mesh;
   return new MeshGeometry3D{Positions=points,Normals=mesh.Normals,TextureCoordinates=mesh.TextureCoordinates,TriangleIndices=mesh.TriangleIndices};
  }
  internal static int Segment(Point3D p){
   int zone=p.Z<-.915?1:p.Z<-.50?2:p.Z<-.05?3:Math.Abs(p.X)<.39?4:5;
   return Math.Sign(p.X)*zone;
  }
 }
 static readonly LimbProfile JasonBuild=new LimbProfile(
  new Point3D(.186,.038,.451),new Point3D(.410,.007,.255),new Point3D(.563,-.139,.106),
  new Point3D(.093,-.008,-.038),new Point3D(.128,.006,-.482),new Point3D(.159,.063,-.902),.21,.105);
 static readonly LimbProfile LuciaBuild=new LimbProfile(
  new Point3D(.157,.015,.376),new Point3D(.361,-.013,.198),new Point3D(.516,-.161,.046),
  new Point3D(.092,-.004,-.093),new Point3D(.121,.009,-.510),new Point3D(.149,.064,-.920),.155,.125);
 static LimbProfile ProfileFor(Outfit outfit){
  var head=outfit.parts.FirstOrDefault(p=>p.slot=="head");
  if(head==null)return null;
  switch(head.drawable){
   case "player_story000_01_head_mr1_cau_000_m":return JasonBuild;
   case "player_story000_00_head_fr1_lat_000_m":return LuciaBuild;
   default:return null;
  }
 }
}
