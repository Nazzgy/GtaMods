using System;
using System.Windows.Media;
using System.Windows.Media.Media3D;

static class RigGeometry {
 public static Model3DGroup Create(Point3D[] pts,int[] links,double radius){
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
}
