using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Media.Media3D;

sealed partial class GarageController {
 GarageCatalog.Car bikeOwner;
 Model3DGroup bikeTyre,bikeRim;

 // Catalog order matters. Try the next compatible mesh if a drawable is missing.
 async Task<Model3DGroup> BikeMesh(GarageCatalog.Car car,string anchor,CancellationToken cancel){
  foreach(var piece in car.BikeParts){
   if(piece.Anchor!=anchor||piece.Mesh==null)continue;
   cancel.ThrowIfCancellationRequested();
   try{
    var model=await reader.Load(piece,cancel);
    cancel.ThrowIfCancellationRequested();
    var b=model.Bounds;
    if(!b.IsEmpty&&b.SizeX>0&&b.SizeY>0&&b.SizeZ>0)return model;
   }catch(InvalidDataException){continue;}
   catch(IOException){break;}
  }
  return null;
 }

 async Task PrepareBike(GarageCatalog.Car car,CancellationToken cancel){
  if(!car.Bike||car==bikeOwner)return;
  var tyre=await BikeMesh(car,"@tyre",cancel);
  cancel.ThrowIfCancellationRequested();
  var rim=await BikeMesh(car,"@rim",cancel);
  cancel.ThrowIfCancellationRequested();
  // Commit a single pair together. A cancelled read must never mix vehicles.
  bikeTyre=tyre;bikeRim=rim;bikeOwner=car;
 }

 // Preview estimates in metres. Shared wheel meshes are normalized to a
 // unit rim diameter, and vehicle_model_parts supplies no physical sizes.
 static void BikeDimensions(string key,out double radius,out double frontWidth,out double rearWidth){
  switch(key){
   case "eboost":radius=.115;frontWidth=rearWidth=.052;break;
   case "nimbe":case "ragno":radius=.235;frontWidth=.095;rearWidth=.115;break;
   case "bmx":case "crusher":radius=.252;frontWidth=rearWidth=.055;break;
   case "cruiser":case "erode":radius=.335;frontWidth=rearWidth=.045;break;
   case "lombike":case "tribike":radius=.335;frontWidth=rearWidth=.028;break;
   case "scorcher":radius=.35;frontWidth=rearWidth=.057;break;
   case "aphid":case "manchez":case "enduro":case "sanchez":case "cliffhanger":
    radius=.33;frontWidth=.09;rearWidth=.12;break;
   case "avarus":case "nightblade2":case "pulsebike":case "sovereign107":case "zombieb":
    radius=.315;frontWidth=.115;rearWidth=.185;break;
   case "esskey":case "fcr":radius=.32;frontWidth=.105;rearWidth=.14;break;
   default:radius=.305;frontWidth=.12;rearWidth=.18;break;
  }
 }

 void AddBike(Model3DGroup composite){
  Matrix3D front,rear;
  if(target==null||!target.Bike||target!=bikeOwner||mounts==null||
     !mounts.TryGetValue("wheel_lf",out front)||!mounts.TryGetValue("wheel_lr",out rear))return;
  var tyre=bikeTyre;
  var rim=bikeRim;
  Fit fit;
  if(!building){
   if(fitted.TryGetValue("@tyre",out fit))tyre=fit.Model;
   if(fitted.TryGetValue("@rim",out fit))rim=fit.Model;
  }
  if(tyre==null&&rim==null)return;
  var pair=new Model3DGroup();
  if(tyre!=null)pair.Children.Add(tyre);
  if(rim!=null)pair.Children.Add(rim);
  pair.Freeze();
  var bounds=(tyre??rim).Bounds;
  if(bounds.IsEmpty||!(bounds.SizeX>0&&bounds.SizeY>0&&bounds.SizeZ>0))return;
  double radius,frontWidth,rearWidth;
  BikeDimensions(target.Key,out radius,out frontWidth,out rearWidth);
  // Align contact patches when the two hub heights differ. Both wheels
  // are centred, so the four-wheel left/right mirroring does not apply.
  double delta=(front.OffsetZ-rear.OffsetZ)*.5;
  if(!(Math.Abs(delta)<radius))return;
  double diameter=Math.Max(bounds.SizeY,bounds.SizeZ);
  AddBikeAxle(composite,pair,front,frontWidth/bounds.SizeX,2*(radius+delta)/diameter);
  AddBikeAxle(composite,pair,rear,rearWidth/bounds.SizeX,2*(radius-delta)/diameter);
 }

 static void AddBikeAxle(Model3DGroup composite,Model3DGroup pair,Matrix3D hub,double width,double radial){
  hub.ScalePrepend(new Vector3D(width,radial,radial));
  var wheel=new Model3DGroup{Transform=new MatrixTransform3D(hub)};
  wheel.Children.Add(pair);
  composite.Children.Add(wheel);
 }
}
