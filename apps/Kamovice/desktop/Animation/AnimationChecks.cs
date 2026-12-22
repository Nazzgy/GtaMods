using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

sealed partial class AnimationController {
 public void VerifyLive(){
  GoLive();Checks.Require(connected&&rig.Children.Count>0,"VISE");
  Connect();
  var clips=Item.Load(Path.Combine(StudioPaths.Root,"Library","cliplist.tsv"),false);
  var models=Item.Load(Path.Combine(StudioPaths.Root,"Library","models.tsv"),true);
  Checks.Require(clips.Count>=Catalog.ClipCount-2&&models.Count>=Catalog.ModelCount,"catalogue");
  foreach(var key in new[]{"mandy","vicki","9:54:0","levels.rpf:1449:2","vise:hc_rise","159:156:16","levels.rpf:21:14","46:35:0","levels.rpf:1602:411","154:84:0","levels.rpf:955:204","9:75:2","levels.rpf:1940:1"}){
   var item=models.Concat(clips).First(x=>x.Id==key);
   var a=Task.Run(()=>Asset.Fetch(StudioPaths.Root,item,key=="9:54:0"?"vicki":"mandy",CancellationToken.None)).Result;
   a.Mount();Checks.Require(a.Group.Bounds.SizeZ>.03,"height "+key);
   if(!item.Model){Checks.Require(a.Frames>=2&&!a.Data[0].SequenceEqual(a.Data[a.Data.Count/2]),"motion "+key);a.Show(a.Duration*.5);Checks.Require(a.Joints.Count==a.Data.Count,"joint count");
    main=a;live=false;TickPose();Checks.Require(shared.ReadInt32(0)>0,"Blender pose");}
   File.AppendAllText(Path.Combine(StudioPaths.Root,"verify.txt"),key+" "+a.Size+" "+a.Frames+" "+a.Group.Bounds+Environment.NewLine);
  }
  File.AppendAllText(Path.Combine(StudioPaths.Root,"verify.txt"),"PASS");
 }

 static byte[] Mock(int index){
  using(var ms=new MemoryStream())using(var w=new BinaryWriter(ms)){
   w.Write(0x314d4348); w.Write(1);w.Write(3);w.Write(3);w.Write(0x336699);
   for(int i=0;i<9;i++)w.Write((float)(i%4));
   w.Write(0);w.Write(1);w.Write(index);w.Write(3);w.Write(30f);
   for(int f=0;f<3;f++)for(int i=0;i<9;i++)w.Write((float)(i+f));
   return ms.ToArray();
  }
 }
 public async Task CheckLibrary(){
  var load=library.EnsureLoaded();
  Checks.Require(load==library.EnsureLoaded(),"shared catalog load");
  query.Text="sofa";
  await load;
  Checks.Require(mode=="Clips"&&query.Text=="sofa"&&rows.Items.Count>0,"keep active search during startup");
 }

 public void Test(){
  Checks.Require(Item.Classify("vehicle_car",false)=="Auta","car");
  Checks.Require(Item.Classify("vehicle_boat",false)=="Lodě a voda","boat");
  Checks.Require(Item.Classify("lying_sofa_onleft",false)=="Spánek a leh","sofa");
  var payload=Mock(2);
  var model=Task.Run(()=>Asset.Parse(new MemoryStream(payload),CancellationToken.None)).Result;
  Checks.Require(model.Frames==3&&model.Size==3,"decode");
  model.Mount();main=model;content.Children.Add(model.Group);Fit();
  Seek(.04);Checks.Require(model.Parts[0].Mesh.Positions[0].X==1,"timeline");
  Seek(42);Checks.Require(model.Parts[0].Mesh.Positions[0].X==2,"last");
  bool caught=false;
  try{Asset.Parse(new MemoryStream(Mock(3)),CancellationToken.None);}catch(InvalidDataException){caught=true;}
  Checks.Require(caught,"mesh bounds");
  caught=false;
  try{Asset.Parse(new MemoryStream(payload,0,payload.Length-1),CancellationToken.None);}catch(EndOfStreamException){caught=true;}
  Checks.Require(caught,"truncated frame");
  var sample=new Item{Id="1:2:3",Name="lying_sofa",Path="lying_sofa",Category="Spánek a leh"};
  Mode("Scenes");query.Text="sofa";Filter(new[]{sample});Checks.Require(rows.Items.Count==1,"search");
  Mode("Models");Checks.Require(rows.Items.Count==0,"switch");
  Actor("vicki");Checks.Require(actor=="vicki","actor");
 }
}
