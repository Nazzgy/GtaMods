using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Media.Media3D;

sealed partial class WardrobeController {
 // Keep just the last assembled outfit, without holding the wardrobe controls or renderer.
 string effectId,effectName;
 Model3DGroup effectBody;
 void KeepActor(Person actor,Model3DGroup scene){
  if(actor==null||scene.Bounds.IsEmpty)return;
  var snapshot=new Model3DGroup();
  foreach(var part in scene.Children)snapshot.Children.Add(part.IsFrozen?part:(Model3D)part.GetCurrentValueAsFrozen());
  snapshot.Freeze();
  effectBody=snapshot;effectId=actor.Id;effectName=actor.Title;
 }
 public async Task<Tuple<string,Model3DGroup>> ActorForEffects(string id,CancellationToken cancel){
  if(effectBody!=null&&effectId==id)return Tuple.Create(effectName,effectBody);
  var map=await WardrobeIndex();
  var actor=File.ReadLines(Path.Combine(StudioPaths.Root,"Library","cast.tsv")).Select(Person.Parse)
    .FirstOrDefault(p=>p!=null&&p.Id==id&&p.Source=="Local");
  if(actor==null)throw new InvalidDataException("Vyber v Šatníku postavu s 3D náhledem.");
  int variant;variants.TryGetValue(id,out variant);
  var model=await Task.Run(()=>{
   var set=ReadLook(actor.Target,cancel);
   var outfit=set.outfits[variant>=0&&variant<set.outfits.Length?variant:0];
   var fit=BodyFit(set,outfit);
   var result=new Model3DGroup();
   using(var reader=new PartsReader()){
    reader.BeginOutfit(outfit);
    Item item;
    if(map.TryGetValue(ReferenceName(set,outfit),out item))reader.bodyRig=item.Id;
    foreach(var piece in Preview.VisibleParts(outfit)){
     cancel.ThrowIfCancellationRequested();
     if(!ResolveWorn(map,piece,fit,out item))continue;
     var part=reader.Build(item,piece,cancel);
     if(!part.Bounds.IsEmpty)result.Children.Add(part);
    }
   }
   if(result.Bounds.IsEmpty)throw new InvalidDataException("Chybí model. Vyber jinou postavu v Šatníku.");
   result.Freeze();return result;
  },cancel);
  cancel.ThrowIfCancellationRequested();
  KeepActor(actor,model);
  return Tuple.Create(actor.Title,effectBody);
 }
}
