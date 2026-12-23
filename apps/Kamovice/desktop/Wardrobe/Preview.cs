using System;
using System.IO;
using System.Linq;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Media3D;

sealed partial class WardrobeController {
 public class Response {public Look look{get;set;}}
 public class Look {public string fit{get;set;} public string model{get;set;} public Outfit[] outfits{get;set;}}
 public class Outfit {public string label{get;set;} public Piece[] parts{get;set;}}
 public class Piece {public string parents{get;set;} public string guid{get;set;} public bool strands{get;set;} public string[][] skins{get;set;} public string drawable{get;set;} public string slot{get;set;} public string colour_tag{get;set;} public string item{get;set;}}
 static Look Decode(string json,string model){
  var result=new JavaScriptSerializer{MaxJsonLength=32000000}.Deserialize<Response>(json);
  if(result==null||result.look==null||result.look.model!=model||result.look.outfits==null||result.look.outfits.Length==0)
   throw new InvalidDataException("Neplatná sestava modelu.");
  if(model=="player_story000_01"||model=="player_story000_00"){
   foreach(var outfit in result.look.outfits){
    bool jason=outfit.parts.Any(p=>p.slot=="head"&&p.drawable=="player_story000_01_head_mr1_cau_000_m");
    bool lucia=outfit.parts.Any(p=>p.slot=="head"&&p.drawable=="player_story000_00_head_fr1_lat_000_m");
    // The exported catalog can label the same asset ID with a different body's mesh.
    // Keep the original skins, item IDs and outfit order.
    foreach(var p in outfit.parts){
     if(jason){
      if(p.slot=="body lower"&&p.drawable=="feet_mc1_000_nude_full")p.drawable="feet_mr1_000_nude_cull";
      if(p.slot=="eyes"&&p.drawable=="head_fr1_asi_000_m_eyes_full")p.drawable="player_story000_01_head_mr1_cau_000_m_eyes";
      if(p.slot=="teeth"&&p.drawable=="teethmodular_fr1_000_regular_ws00_full")p.drawable="teethmodular_mr1_000_regular_ws00_full";
     }
     if(lucia&&p.slot=="piercing"&&p.drawable=="bodypiercingsmulti_mr1_000_combo_ws00_full"){
      switch(p.guid){
       case "9206806bd896a18b":p.drawable="piercingshoop_fr1_001_ear_c_ws00_full";break;
       case "cf2efa539f15c650":p.drawable="piercingsdrop_fr1_000_ear_c_ws00_full";break;
       case "6fea5a7013b87487":p.drawable="piercingshoop_fr1_009_ear_c_ws00_full";break;
       case "f73bbcbc9b893773":p.drawable="piercingsstud_fr1_011_ear_c_ws00_full";break;
      }
     }
    }
   }
  }
  return result.look;
 }
 static void EndWorker(Process p){
  try{if(p!=null&&!p.HasExited)p.Kill();}catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
 }
 static Look ReadLook(string model,CancellationToken cancel){
  if(!ValidPed(model))throw new InvalidDataException("Neplatný model.");
  string local=Path.Combine(StudioPaths.Root,"Library","LooksHD",model+".json");
  string club=Path.Combine(StudioPaths.Root,"Library","StripClub",model+".json");
  if(File.Exists(club)){
   try{return Decode(File.ReadAllText(club),model);}
   catch(IOException){}catch(InvalidDataException){}catch(ArgumentException){}catch(InvalidOperationException){}
  }
  if(File.Exists(local)){
   try{return Decode(File.ReadAllText(local),model);}
   catch(IOException){}catch(InvalidDataException){}catch(ArgumentException){}catch(InvalidOperationException){}
  }
  cancel.ThrowIfCancellationRequested();
  throw new InvalidDataException("Pro tuto položku chybí místní 3D sestava.");
 }
 static Dictionary<string,Item> PartsIndex(IEnumerable<Item> items){
  var map=new Dictionary<string,Item>(StringComparer.OrdinalIgnoreCase);
  foreach(var x in items.Where(x=>x.Id.StartsWith("packs.rpf:")&&x.Group=="Postavy")){
   bool hi=x.Name.EndsWith("+hi",StringComparison.OrdinalIgnoreCase);
   var key=hi?x.Name.Substring(0,x.Name.Length-3):x.Name;
   if(hi||!map.ContainsKey(key))map[key]=x;
   if(System.Text.RegularExpressions.Regex.IsMatch(key,@"^[0-9]{6}_[0-9a-fA-F]{16}$")){var guid="@"+key.Substring(7);if(hi||!map.ContainsKey(guid))map[guid]=x;}
  }
  return map;
 }
 Task<Dictionary<string,Item>> partsIndex;
 public async Task<Dictionary<string,Item>> WardrobeIndex(){
  if(library.Models.Count==0)await library.EnsureLoaded();
  if(partsIndex==null||partsIndex.IsFaulted||partsIndex.IsCanceled)
   partsIndex=Task.Run(()=>PartsIndex(library.Models),library.Token);
  return await partsIndex;
 }
 static readonly string[] JointNames={"SKEL_Pelvis","SKEL_Spine2","SKEL_Head","SKEL_L_UpperArm","SKEL_R_UpperArm","SKEL_L_Thigh","SKEL_R_Thigh","SKEL_L_Calf","SKEL_R_Calf","SKEL_L_Foot","SKEL_R_Foot"};
 sealed class Reference {
  internal string[] Names;
  internal Point3D[] Points;
  internal int[] Edges;
  internal static Reference Parse(byte[] bytes){
   using(var r=new BinaryReader(new MemoryStream(bytes))){
    if(r.ReadUInt32()!=0x31474952)throw new InvalidDataException("Formát kostry.");
    int count=r.ReadInt32();if(count<1||count>4096)throw new InvalidDataException("Velikost kostry.");
    var names=new string[count];var pts=new Point3D[count];var edges=new List<int>();
    for(int i=0;i<count;i++){
     int parent=r.ReadInt16();names[i]=System.Text.Encoding.UTF8.GetString(r.ReadBytes(r.ReadUInt16()));
     pts[i]=new Point3D(r.ReadSingle(),r.ReadSingle(),r.ReadSingle());
     if(!((pts[i]-new Point3D()).Length<20)||parent>=i||parent< -1)throw new InvalidDataException("Neplatná vazba kostry.");
     if(parent>=0&&names[i].StartsWith("SKEL_",StringComparison.OrdinalIgnoreCase)){edges.Add(parent);edges.Add(i);}
    }
    return new Reference{Names=names,Points=pts,Edges=edges.ToArray()};
   }
  }
 }
 static string ReferenceName(Look look,Outfit outfit){
  var fit=look.fit??"";
  if(fit.Length==0){
   fit=outfit.parts.Where(x=>x.drawable!=null).SelectMany(x=>x.drawable.Split('_')).FirstOrDefault(x=>System.Text.RegularExpressions.Regex.IsMatch(x,@"^[fm][a-z]{1,2}[0-9]$"))??"";
  }
  if(fit.Length<2||!"fm".Contains(fit[0]))return "";
  return fit[1]=='k'?"ambient_kidbody":fit[1]=='i'?"ambient_infantbody":fit[0]=='m'?"ambient_malebody":"ambient_femalebody";
 }
 static string BodyFit(Look look,Outfit outfit){
  if(!string.IsNullOrEmpty(look.fit))return look.fit;
  return outfit.parts.Where(p=>p.drawable!=null&&(p.slot=="bottom"||p.slot=="top"||p.slot=="dress"||p.slot=="head"||p.slot=="outer"))
   .SelectMany(p=>p.drawable.Split('_')).Where(s=>System.Text.RegularExpressions.Regex.IsMatch(s,@"^[fm][a-z]{1,2}[0-9]$"))
   .GroupBy(s=>s).OrderByDescending(g=>g.Count()).Select(g=>g.Key).FirstOrDefault();
 }
 static bool ResolveWorn(Dictionary<string,Item> map,Piece piece,string fit,out Item item){
  // Some NPC outfits carry the compact body drawable alongside regular-size clothing.
  // Change only the mesh. Keep the character's skin, material IDs and tattoo UVs.
  if(fit=="fr1"&&(piece.drawable=="hand_fc1_000_nude_cull"||piece.drawable=="feet_fc1_000_nude_full")){
   var name=piece.slot=="body upper"?"hand_fr1_000_nude_cull":"feet_fr1_000_nude_cull";
   if(map.TryGetValue(name,out item))return true;
  }
  return Resolve(map,piece,out item);
 }
 static bool Resolve(Dictionary<string,Item> map,Piece piece,out Item item){
  return map.TryGetValue(piece.drawable,out item)||(!string.IsNullOrEmpty(piece.guid)&&map.TryGetValue("@"+piece.guid,out item));
 }
 static bool ResolveProduct(Dictionary<string,Item> map,Piece piece,out Item item){
  // Layered outfits include cut-down meshes, for example only the sleeves
  // under a jacket. Use the complete variant for the isolated product.
  var name=System.Text.RegularExpressions.Regex.Replace(piece.drawable,@"_(?:alt|cull)(?:_[0-9]+)?$","_full");
  return (name!=piece.drawable&&map.TryGetValue(name,out item))||Resolve(map,piece,out item);
 }
 static Color SkinTone(Model3DGroup head,Color fallback){
  foreach(var model in head.Children.OfType<GeometryModel3D>()){
   var brush=BaseBrush(model) as ImageBrush;
   var image=brush==null?null:brush.ImageSource as System.Windows.Media.Imaging.BitmapSource;
   if(image==null||image.Format!=PixelFormats.Bgra32)continue;
   int stride=checked(image.PixelWidth*4);
   var row=new byte[stride];
   long red=0,green=0,blue=0,n=0;
   for(int y=0;y<image.PixelHeight;y+=16){
    image.CopyPixels(new Int32Rect(0,y,image.PixelWidth,1),row,stride,0);
    for(int k=0;k<stride;k+=64){
     if(row[k+2]<40||row[k+2]<=row[k+1]||row[k+2]<=row[k])continue;
     red+=row[k+2];green+=row[k+1];blue+=row[k];n++;
    }
   }
   if(n>20)return Color.FromRgb((byte)(red/n),(byte)(green/n),(byte)(blue/n));
  }
  return fallback;
 }
 static readonly Lazy<Piece[]> WardData=new Lazy<Piece[]>(()=>{
  string file=Path.Combine(StudioPaths.Root,"Library","WardItems.jsonl");
  if(!File.Exists(file))return new Piece[0];
  var decoder=new JavaScriptSerializer();
  return File.ReadLines(file).Where(line=>line.Length>0).Select(line=>decoder.Deserialize<Piece>(line)).Where(p=>p!=null&&p.drawable!=null&&p.slot!=null).ToArray();
 });
 static readonly Lazy<Piece[]> ClubPieces=new Lazy<Piece[]>(()=>{
  var decoder=new JavaScriptSerializer();
  return OptionalCatalog("StripClub/Items.jsonl").Where(line=>line.Length>0).Select(line=>decoder.Deserialize<Piece>(line))
   .Where(p=>p!=null&&p.drawable!=null&&p.slot!=null).ToArray();
 });
 static readonly Lazy<ILookup<string,Piece>> Textured=new Lazy<ILookup<string,Piece>>(()=>WardData.Value.ToLookup(p=>p.drawable));
 static bool RealKey(string id){return id!=null&&id.Length==16&&id!="0000000000000000";}
 static string DetailKey(Piece p,int i,string[] pair){
  if(pair.Length==0)return "0";
  if(RealKey(pair.ElementAtOrDefault(1)))return pair[1];
  foreach(var other in Textured.Value[p.drawable].OrderByDescending(o=>o.item==p.item).ThenByDescending(o=>o.colour_tag==p.colour_tag)){
   if(other.skins==null||other.skins.Length<=i||other.guid!=null&&p.guid!=null&&other.guid!=p.guid)continue;
   var spec=other.skins[i];
   if(spec!=null&&spec.Length>1&&spec[0]==pair[0]&&RealKey(spec[1]))return spec[1];
  }
  // Some body variants reference the same skin material in a different shader slot.
  if(p.slot.StartsWith("body")&&pair.Length>0&&RealKey(pair[0])){
   foreach(var other in Textured.Value[p.drawable]){
    if(other.skins==null||other.guid!=null&&p.guid!=null&&other.guid!=p.guid)continue;
    foreach(var spec in other.skins)if(spec!=null&&spec.Length>1&&spec[0]==pair[0]&&RealKey(spec[1]))return spec[1];
   }
  }
  return "0";
 }
 static string MapKey(Piece piece,Color tone){
  string tag=piece.item!=null&&System.Text.RegularExpressions.Regex.IsMatch(piece.item,@"\A[0-9a-fA-F]{8}\z")?" @"+piece.item:" @-";
  if(piece.skins==null)return tag;
  string tint="";
  switch(piece.colour_tag??""){
   case "khaki":tint="8e8962";break;
   case "purple":tint="9564b9";break;
   case "brown":tint="895c49";break;
   case "red":tint="aa3543";break;
   case "yellow":tint="dfac3f";break;
   case "green":tint="4b7757";break;
   case "pink":tint="e188a1";break;
   case "navy":tint="293950";break;
   case "blue":tint="6383a4";break;
   case "black":tint="36353b";break;
   case "white":tint="e6dfd4";break;
   case "grey":tint="85868b";break;
   default:
    if(piece.slot.StartsWith("body"))tint=tone.R.ToString("x2")+tone.G.ToString("x2")+tone.B.ToString("x2");
    else if(!string.IsNullOrEmpty(piece.colour_tag)){
     try{var c=(Color)ColorConverter.ConvertFromString(piece.colour_tag.Replace(" ",""));tint=c.R.ToString("x2")+c.G.ToString("x2")+c.B.ToString("x2");}
     catch(FormatException){}catch(NotSupportedException){}
    }
    break;
  }
  Func<string,string> safe=x=>x!=null&&System.Text.RegularExpressions.Regex.IsMatch(x,@"\A[0-9a-fA-F]{16}\z")?x:"0";
  return tag+string.Concat(piece.skins.Take(32).Select((pair,i)=>" "+(pair==null?"0:0":safe(pair.ElementAtOrDefault(0))+":"+safe(DetailKey(piece,i,pair)))+":"+tint));
 }
 static Brush BaseBrush(GeometryModel3D model){
  var group=model.Material as MaterialGroup;
  var layer=(DiffuseMaterial)(group==null?model.Material:group.Children[0]);
  return layer.GetValue(Preview.UnderInk) as Brush??layer.Brush;
 }
 static bool HasMap(Model3DGroup model){
  return model.Children.OfType<GeometryModel3D>().Any(m=>BaseBrush(m) is ImageBrush);
 }


 sealed class PartsReader:IDisposable {
  Process proc;
  BinaryReader reader;
  readonly Dictionary<string,Part[]> cache=new Dictionary<string,Part[]>();
  long memory;
  public void Dispose(){
   if(proc==null)return;
   EndWorker(proc);reader.Dispose();proc.Dispose();proc=null;
  }
  internal Reference Bones(Item item,CancellationToken token){
   return Reference.Parse(Request(item,"rig "+item.Id,token));
  }
  Color tone=Color.FromRgb(202,160,135);
  internal Model3DGroup Build(Item item,Piece piece,CancellationToken token,bool mounted=true){
   if(piece.slot=="head")tone=Color.FromRgb(202,160,135);
   var model=Shape(Fetch(item,piece,token,mounted),piece,tone,mounted&&closedShoes?footwear:Rect3D.Empty,mounted&&raisedShoes?footwear:Rect3D.Empty,mounted?profile:null);
   if(!mounted)return model;
   if(piece.slot=="feet")footwear=model.Bounds;
   if(piece.slot=="head"){tone=SkinTone(model,tone);skull=model.Bounds;}
   if(piece.slot=="hair"&&coveredHair&&!skull.IsEmpty)return TuckHair(model);
   return model;
  }
  internal string bodyRig;
  bool closedShoes,raisedShoes;
  LimbProfile profile;
  Rect3D footwear=Rect3D.Empty,skull=Rect3D.Empty;
  bool coveredHair;
  Model3DGroup TuckHair(Model3DGroup hair){
   var result=new Model3DGroup();
   double mid=skull.X+skull.SizeX/2,back=skull.Y+skull.SizeY/2;
   double crown=skull.Z+skull.SizeZ;
   foreach(GeometryModel3D strand in hair.Children){
    var geo=(MeshGeometry3D)strand.Geometry;
    var pts=new Point3DCollection(geo.Positions.Count);
    foreach(var v in geo.Positions){
     double t=Math.Max(0,Math.Min(1,(v.Z-crown+.21)/.095));
     double f=1-.43*t*t*(3-2*t);
     pts.Add(new Point3D(mid+(v.X-mid)*f,back+(v.Y-back)*f,Math.Min(v.Z,crown-.016)));
    }
    var mesh=new MeshGeometry3D{Positions=pts,Normals=geo.Normals,TextureCoordinates=geo.TextureCoordinates,TriangleIndices=geo.TriangleIndices};
    result.Children.Add(new GeometryModel3D(mesh,strand.Material){BackMaterial=strand.BackMaterial});
   }
   result.Freeze();return result;
  }
  internal void ReuseFootwear(Model3DGroup model){footwear=model.Bounds;}
  internal void BeginOutfit(Outfit outfit,bool edit=false){
   if(!edit){
   tone=Color.FromRgb(202,160,135);
   footwear=skull=Rect3D.Empty;}
   coveredHair=outfit.parts.Any(p=>p.slot=="hat"&&p.drawable!=null&&(p.drawable.StartsWith("helmet")||p.drawable.StartsWith("hat")&&!p.drawable.StartsWith("hatvisor")));
   footwear=Rect3D.Empty;
   profile=ProfileFor(outfit);
   raisedShoes=outfit.parts.Any(p=>p.slot=="feet"&&p.drawable!=null&&
    (p.drawable.StartsWith("shoescourts_fr1_")||p.drawable.StartsWith("shoessandals_fr1_"))&&
    (p.drawable.Contains("_hh_")||p.drawable.Contains("_mh_")));
   closedShoes=outfit.parts.Any(p=>p.slot=="feet"&&p.drawable!=null&&(p.drawable.StartsWith("boots")||p.drawable.StartsWith("shoes")&&!p.drawable.StartsWith("shoesflipflops")&&!p.drawable.StartsWith("shoessandals")&&!p.drawable.StartsWith("shoescourts")&&!p.drawable.StartsWith("shoesslippers")));
  }
  Part[] Fetch(Item item,Piece piece,CancellationToken token,bool mounted){
   string material=piece.slot=="head"?"face":piece.slot.StartsWith("body")?"skin":piece.drawable.StartsWith("shortsjeans")?"denim":piece.slot=="top"||piece.slot=="bottom"||piece.slot=="outer"||piece.slot=="dress"?"cloth":"plain";
   if(Preview.GearOf(piece)!=null)material="gear";
   string key=item.Id+" "+material+MapKey(piece,tone);
   if(mounted&&piece.slot=="watch"&&bodyRig!=null)key="watch "+bodyRig+" "+key;
   if((piece.strands||piece.slot=="hair"||piece.slot=="brows"||piece.slot=="lashes")&&new[]{"brows","hair","lashes","beard"}.Contains(piece.slot)){
    string name=piece.guid??piece.drawable;
    if(System.Text.RegularExpressions.Regex.IsMatch(name,@"\A[A-Za-z0-9_]{1,180}\z"))key="hair "+name+" "+piece.slot;
   }
   Part[] known;if(cache.TryGetValue(key,out known))return known;
   var bytes=Request(item,key,token);
   if(bytes.Length==0&&key.StartsWith("hair "))bytes=Request(item,item.Id+" plain"+MapKey(piece,tone),token);
   if(bytes.Length==0)return new Part[0];
   var asset=Asset.Parse(new MemoryStream(bytes),token);
   if(memory+bytes.Length>160000000){cache.Clear();memory=0;}
   memory+=bytes.Length;
   return cache[key]=asset.Parts.ToArray();
  }
  byte[] Request(Item item,string command,CancellationToken token){
   if(!Item.Safe(item.Id))throw new InvalidDataException("Neplatné ID.");
   if(proc==null){
    proc=Process.Start(new ProcessStartInfo(Path.Combine(StudioPaths.Root,"Engine","motionparts.exe")){UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true,RedirectStandardOutput=true,WorkingDirectory=StudioPaths.Root});
    reader=new BinaryReader(proc.StandardOutput.BaseStream);
    proc.PriorityClass=ProcessPriorityClass.BelowNormal;
   }
   try{
    using(var reg=token.Register(()=>EndWorker(proc))){
     proc.StandardInput.WriteLine(command);proc.StandardInput.Flush();
     int n=reader.ReadInt32();
     if(n==0)return new byte[0];
     if(n<0||n>96000000)throw new InvalidDataException("Velikost dílu překročila limit.");
     var bytes=reader.ReadBytes(n);if(bytes.Length!=n)throw new EndOfStreamException();
     return bytes;
    }
   }catch{Dispose();throw;}
  }
 }
 static readonly string[] Slots={"head","hair","top","bottom","outer","feet","body upper","body lower","eyes","brows","beard","neck","dress","hat","bag","glasses","lashes","piercing","neckweartie","specssquare","teeth","watch","bracelet"};
 static IEnumerable<Piece> Pieces(Outfit set){
  return Slots.SelectMany(slot=>set.parts.Where(p=>p.slot==slot&&!string.IsNullOrEmpty(p.drawable))).Take(16);
 }
 static MeshGeometry3D SmoothBody(MeshGeometry3D source,Rect3D shoe){
  var points=source.Positions;var indices=source.TriangleIndices;
  double sole=shoe.IsEmpty?0:shoe.Z;
  double collar=shoe.IsEmpty?0:sole+Math.Min(.108,shoe.SizeZ*.69);
  double toe=shoe.IsEmpty?0:shoe.Y+shoe.SizeY*.54;
  var sums=new Dictionary<Point3D,Vector3D>();
  var visible=new Int32Collection(indices.Count);
  for(int j=0;j<indices.Count;j+=3){
   var a=points[indices[j]];var b=points[indices[j+1]];var c=points[indices[j+2]];
   // Preserve the ankle where low shoes end. Hide toes below the shoe's own collar.
   if(!shoe.IsEmpty){
    double cut=(a.Y+b.Y+c.Y)/3<toe?collar:sole+Math.Min(.079,shoe.SizeZ*.49);
    if(a.Z<cut&&b.Z<cut&&c.Z<cut)continue;
   }
   var normal=Vector3D.CrossProduct(b-a,c-a);
   for(int k=j;k<j+3;k++){
    int i=indices[k];visible.Add(i);
    Vector3D old;sums.TryGetValue(points[i],out old);sums[points[i]]=old+normal;
   }
  }
  var normals=new Vector3DCollection(points.Count);
  foreach(var point in points){
   Vector3D n;if(sums.TryGetValue(point,out n)&&n.LengthSquared>1e-16)n.Normalize();else n=new Vector3D(0,0,1);
   normals.Add(n);
  }
  return new MeshGeometry3D{Positions=points,Normals=normals,TriangleIndices=visible,TextureCoordinates=source.TextureCoordinates};
 }
 static double Ramp(double x){
  x=Math.Max(0,Math.Min(1,x));return x*x*(3-2*x);
 }
 // FR1 neutral feet are flat. Fit just the ankle-to-toe region to the measured
 // toe box and sole of open heels, in metres, without changing the cached mesh.
 static MeshGeometry3D FitHeels(MeshGeometry3D source,Rect3D shoe){
  if(shoe.Z> -1.03||shoe.Z< -1.13||shoe.SizeY<.18||shoe.SizeY>.32)return source;
  double rise=-1.013-shoe.Z,shorten=shoe.Y+.012+.159;
  double taper=Math.Max(0,Math.Min(.12,(.206-shoe.SizeX*.5)/.053));
  var points=new Point3DCollection(source.Positions.Count);
  foreach(var original in source.Positions){
   var p=original;
   if(p.Z< -.915){
    double weight=Ramp((-.915-p.Z)/.055);
    double ball=Ramp((.065-p.Y)/.145);
    double toe=Ramp((-.08-p.Y)/.079);
    p.X-=weight*taper*(p.X-Math.Sign(p.X)*.153);
    p.Y+=weight*shorten*Math.Max(0,Math.Min(1,(.075-p.Y)/.16));
    p.Z-=weight*(rise*ball+.006*toe);
   }
   points.Add(p);
  }
  return new MeshGeometry3D{Positions=points,Normals=source.Normals,TextureCoordinates=source.TextureCoordinates,TriangleIndices=source.TriangleIndices};
 }
 static readonly DependencyProperty RestPositions=DependencyProperty.RegisterAttached("RestPositions",typeof(Point3DCollection),typeof(WardrobeController));
 static bool FootPart(Piece piece){return piece.slot=="body lower"||piece.slot.StartsWith("toenails");}
 static Model3DGroup Shape(Part[] parts,Piece piece,Color tone,Rect3D shoe,Rect3D heel,LimbProfile profile){
  var model=new Model3DGroup();Color color=Color.FromRgb(138,170,193);
  if(piece.slot=="hair")color=piece.drawable.Contains("hairlob_fr1_008")?Color.FromRgb(120,76,45):Color.FromRgb(53,34,27);
  else if(piece.slot=="brows"||piece.slot=="beard"||piece.slot=="lashes")color=Color.FromRgb(52,36,32);
  else if(piece.slot=="head"||piece.slot.StartsWith("body"))color=tone;
  else if(!string.IsNullOrEmpty(piece.colour_tag)){
   try{color=(Color)ColorConverter.ConvertFromString(piece.colour_tag.Replace(" ",""));}catch(FormatException){}catch(NotSupportedException){}
  }
  var material=new DiffuseMaterial(new SolidColorBrush(color));
  foreach(var part in parts)if(part.Base.Count>6){
   var mat=((DiffuseMaterial)part.Shape.Material).Brush is ImageBrush?part.Shape.Material:material;
   bool metal=piece.slot=="watch"||piece.slot=="bracelet"||piece.slot=="neck"||piece.slot=="piercing"||piece.slot.StartsWith("rings");
   // The separate, very thin watch crystal sits over the printed dial.
   var bounds=part.Shape.Bounds;
   if(piece.slot=="watch"&&parts.Length>1&&part!=parts[0]&&
      bounds.SizeX<.05&&bounds.SizeY<.05&&bounds.SizeZ<.05&&
      part.Base.Count<parts[0].Base.Count/3){
    mat=new DiffuseMaterial(new SolidColorBrush(Color.FromArgb(14,202,225,249)));
   }else if(part.Highlights!=null){
    var finish=new MaterialGroup();
    finish.Children.Add(mat);
    foreach(var highlight in part.Highlights)finish.Children.Add(highlight);
    mat=finish;
   }else if(metal){
    var finish=new MaterialGroup();
    finish.Children.Add(mat);
    finish.Children.Add(new SpecularMaterial(new SolidColorBrush(Color.FromRgb(115,111,105)),37));
    mat=finish;
   }
   var geometry=(MeshGeometry3D)part.Shape.Geometry;
   var original=geometry;
   if(profile!=null)geometry=profile.Fit(geometry,piece,shoe);
   if(!heel.IsEmpty&&FootPart(piece))geometry=FitHeels(geometry,heel);
   if(piece.slot.StartsWith("body")||piece.slot=="top"||piece.slot=="bottom"||piece.slot=="dress"||piece.slot=="outer")geometry=SmoothBody(geometry,piece.slot=="body lower"?shoe:Rect3D.Empty);
   if(geometry.Positions!=original.Positions)geometry.SetValue(RestPositions,original.Positions);
   model.Children.Add(new GeometryModel3D(geometry,mat){BackMaterial=mat});
  }
  model.Freeze();return model;
 }
 static Viewport3D View(Model3DGroup model){
  var view=new Viewport3D{ClipToBounds=true};
  var lights=new Model3DGroup();
  lights.Children.Add(new AmbientLight(Color.FromRgb(82,80,95)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(207,195,186),new Vector3D(.78,1,-.83)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(150,174,214),new Vector3D(-.6,-1,-.5)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(74,76,94),new Vector3D(-1,.8,-.25)));
  view.Children.Add(new ModelVisual3D{Content=lights});
  view.Children.Add(new ModelVisual3D{Content=model});
  return view;
 }
 static double ProductAngle(Piece piece){
  if(piece.drawable.StartsWith("holstersleg"))return -1.14;
  if(piece.drawable.StartsWith("backpack"))return 2.85;
  switch(piece.slot){
   case "feet":return 1.08;
   case "hat":return .36;
   case "bracelet":return .55;
   case "watch":case "glasses":case "neck":return 0;
   default:return piece.slot.StartsWith("rings")?-.65:.06;
  }
 }
 static void Frame(Viewport3D view,Model3DGroup model,double yaw,double zoom){
  var box=model.Bounds;if(box.IsEmpty)return;
  var center=new Point3D(box.X+box.SizeX/2,box.Y+box.SizeY/2,box.Z+box.SizeZ/2);
  double slope=yaw==0?0:Math.Abs(yaw)>.3?.24:.06;
  var dir=new Vector3D(Math.Sin(yaw),-Math.Cos(yaw),slope);
  var ratio=view.ActualHeight>1?view.ActualWidth/view.ActualHeight:1;
  var horizontal=Math.Abs(Math.Cos(yaw))*box.SizeX+Math.Abs(Math.Sin(yaw))*box.SizeY;
  var depth=Math.Abs(Math.Sin(yaw))*box.SizeX+Math.Abs(Math.Cos(yaw))*box.SizeY;
  double span=Math.Max(.005,Math.Max(horizontal,(box.SizeZ+slope*depth)*ratio/Math.Sqrt(1+slope*slope)));
  view.Camera=new OrthographicCamera(center+dir*6,-dir,new Vector3D(0,0,1),span*1.14/zoom);
 }
 sealed partial class Preview {
  readonly UserControl win;
  readonly Grid screen;
  readonly System.Windows.Controls.Primitives.UniformGrid cards;
  readonly TextBlock status,heading;
  readonly ComboBox choice;
  readonly WardrobeController controller;
  readonly PartsReader worker=new PartsReader();
  readonly SemaphoreSlim gate=new SemaphoreSlim(1);
  readonly Dictionary<string,Look> recent=new Dictionary<string,Look>();
  Dictionary<string,Item> index;
  CancellationTokenSource request;
  readonly Model3DGroup scene=new Model3DGroup();
  Model3DGroup focus,bones;
  readonly Button skeleton;
  readonly Viewport3D view;
  double yaw=.22,zoom=1,pitch=.08;
  Point mouse;
  Vector3D offset;
  bool pan;
  Rect3D poseBounds=Rect3D.Empty;
  bool updating; internal bool Updating {get{return updating;}}
  internal Preview(UserControl window,WardrobeController owner,Dictionary<string,Item> readyIndex=null){
   win=window;controller=owner;index=readyIndex;screen=(Grid)win.FindName("Screen");cards=(System.Windows.Controls.Primitives.UniformGrid)win.FindName("Cards");
   status=(TextBlock)win.FindName("State");heading=(TextBlock)win.FindName("Active");choice=(ComboBox)win.FindName("Looks");
   skeleton=(Button)win.FindName("Bones");
   skeleton.Click+=(s,e)=>{if(bones!=null)Show(focus==bones?scene:bones);};
   focus=scene;view=View(scene);ClubBackground();screen.Children.Add(view);InitWard();
   var piecesView=(ScrollViewer)win.FindName("PiecesView");
   piecesView.SizeChanged+=(s,e)=>cards.Columns=Math.Max(1,(int)(piecesView.ActualWidth/103));
   screen.SizeChanged+=(s,e)=>FitView();
   screen.MouseDown+=(s,e)=>{
    if(BeginMove(e)){e.Handled=true;return;}
    if(e.ChangedButton!=System.Windows.Input.MouseButton.Left&&e.ChangedButton!=System.Windows.Input.MouseButton.Right)return;
    mouse=e.GetPosition(screen);pan=e.ChangedButton==System.Windows.Input.MouseButton.Right;
    screen.CaptureMouse();e.Handled=true;
   };
   screen.LostMouseCapture+=(s,e)=>{if(dragInk)EndMove();};
   screen.MouseUp+=(s,e)=>{
    if(dragInk&&e.ChangedButton==System.Windows.Input.MouseButton.Left){
     MoveInk(e.GetPosition(view),true);EndMove();e.Handled=true;
    }
    if(screen.IsMouseCaptured)screen.ReleaseMouseCapture();
   };
   screen.MouseMove+=(s,e)=>{
    if(!screen.IsMouseCaptured)return;
    if(dragInk){MoveInk(e.GetPosition(view),false);return;}
    var current=e.GetPosition(screen);var d=current-mouse;mouse=current;
    DragView(d,pan);
   };
   screen.MouseWheel+=(s,e)=>{ZoomView(e.GetPosition(screen),e.Delta);e.Handled=true;};
   ((Button)win.FindName("Whole")).Click+=(s,e)=>Show(scene);
  }
  double StageX{get{double w=Math.Max(1,screen.ActualWidth),h=screen.ActualHeight;
   double center=Math.Max(.42,Math.Min(.557,1-1.05*h/w));
   return !panes.Any(p=>p.Visible)?center:Math.Min(center,Math.Max(.27,1-(405+.33*h)/w));}}
  readonly ImageBrush extension=new ImageBrush{ViewportUnits=BrushMappingMode.Absolute,Stretch=Stretch.Fill};
  readonly Border clubPanel=new Border{IsHitTestVisible=false};
  readonly ImageBrush club=new ImageBrush{ViewportUnits=BrushMappingMode.Absolute,Stretch=Stretch.Fill};
  readonly System.Windows.Shapes.Ellipse shadow=new System.Windows.Shapes.Ellipse{
   IsHitTestVisible=false,HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Top,
   Fill=new RadialGradientBrush(Color.FromArgb(195,22,9,13),Color.FromArgb(0,22,9,13))
  };
  void ClubBackground(){
   using(var stream=typeof(WardrobeController).Assembly.GetManifestResourceStream("Club.jpg")){
    club.ImageSource=System.Windows.Media.Imaging.BitmapFrame.Create(stream,System.Windows.Media.Imaging.BitmapCreateOptions.None,System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
   }
   using(var stream=typeof(WardrobeController).Assembly.GetManifestResourceStream("ClubWide.png")){
    extension.ImageSource=System.Windows.Media.Imaging.BitmapFrame.Create(stream,System.Windows.Media.Imaging.BitmapCreateOptions.None,System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
   }
   screen.Background=extension;
   clubPanel.Background=club;screen.Children.Add(clubPanel);
   screen.Children.Add(new Border{Background=new SolidColorBrush(Color.FromArgb(38,13,7,18)),IsHitTestVisible=false});
   screen.Children.Add(shadow);
   screen.SizeChanged+=(s,e)=>LayoutClub();
   LayoutClub();
  }
  void LayoutClub(){
   double w=screen.ActualWidth,h=screen.ActualHeight;
   if(w<=0||h<=0)return;
   double ratio=club.ImageSource.Width/club.ImageSource.Height;
   double pw=Math.Min(w,ratio*h);
   double x=w-pw;
   extension.Viewport=new Rect(0,0,w,h);
   extension.Viewbox=new Rect(0,0,Math.Max(.001,Math.Min(1,.31*w/Math.Max(1,x))),1);
   club.Viewport=new Rect(x,0,pw,h);
   var edge=new LinearGradientBrush{StartPoint=new Point(0,0),EndPoint=new Point(1,0)};
   edge.GradientStops.Add(new GradientStop(Colors.Transparent,x/w));
   edge.GradientStops.Add(new GradientStop(Colors.Black,(x+pw*.025)/w));
   clubPanel.OpacityMask=x>1?edge:null;
  }
  double PivotY{get{return playingPose==null?.54:.56;}}
  void DragView(Vector d,bool translate){
   if(translate)offset-=ScreenDelta(d.X,d.Y);
   else{yaw-=d.X*.009;pitch=Math.Max(-1.54,Math.Min(1.54,pitch+d.Y*.008));}
   FitView();
  }
  void ZoomView(Point p,int delta){
   double before=zoom;zoom=Math.Min(14,Math.Max(.5,zoom*Math.Pow(1.15,delta/120.0)));
   offset+=ScreenDelta(p.X-screen.ActualWidth*StageX,p.Y-screen.ActualHeight*PivotY)*(1-before/zoom);
   FitView();
  }
  Vector3D ScreenDelta(double dx,double dy){
   var camera=view.Camera as OrthographicCamera;
   if(camera==null||view.ActualWidth<1)return new Vector3D();
   var right=new Vector3D(Math.Cos(yaw),Math.Sin(yaw),0);
   return (dx*right-dy*camera.UpDirection)*(camera.Width/view.ActualWidth);
  }
  void FitView(){
   if(playingPose!=null&&poseBounds.IsEmpty)poseBounds=playingPose.Bounds;
   var box=playingPose==null?focus.Bounds:poseBounds;
   if(box.IsEmpty||view.ActualWidth<1||view.ActualHeight<1)return;
   var center=new Point3D(box.X+box.SizeX/2,box.Y+box.SizeY/2,box.Z+box.SizeZ/2)+offset;
   var right=new Vector3D(Math.Cos(yaw),Math.Sin(yaw),0);
   var dir=new Vector3D(Math.Sin(yaw)*Math.Cos(pitch),-Math.Cos(yaw)*Math.Cos(pitch),Math.Sin(pitch));
   var up=Vector3D.CrossProduct(dir,right);
   var span=Math.Max(.02,Math.Max(Math.Sqrt(box.SizeX*box.SizeX+box.SizeY*box.SizeY),box.SizeZ*view.ActualWidth/view.ActualHeight));
   double cameraWidth=span*1.14/(zoom*(playingPose==null?.76:.70));
   double w=view.ActualWidth,h=view.ActualHeight;
   view.Camera=new OrthographicCamera(center+dir*6+right*(cameraWidth*(.5-StageX))+up*((PivotY-.5)*cameraWidth*h/w),-dir,up,cameraWidth);
   double scale=w/cameraWidth;
   shadow.Width=h*.31*zoom;shadow.Height=h*.052*zoom;
   shadow.Visibility=focus==scene&&zoom<2&&Math.Abs(pitch)<.42?Visibility.Visible:Visibility.Collapsed;
   shadow.Margin=new Thickness(w*StageX-Vector3D.DotProduct(offset,right)*scale-shadow.Width/2,
    h*PivotY+(box.SizeZ*.5*Math.Cos(pitch)+Vector3D.DotProduct(offset,up))*scale-shadow.Height/2,0,0);
   if(anchors!=null&&ready)PlaceZones();
  }
  void Show(Model3DGroup g,Piece product=null){
   StopMotion();skeleton.Content=g==bones?"Postava":"Kostra";focus=g;((ModelVisual3D)view.Children[1]).Content=g;zoom=1;
   yaw=product==null?.22:ProductAngle(product);
   pitch=product==null?.08:yaw==0?0:yaw>.3?.24:.06;offset=new Vector3D();poseBounds=Rect3D.Empty;FitView();
  }
  static string Category(Piece p){return Layer(p);}
  readonly System.Runtime.CompilerServices.ConditionalWeakTable<Model3DGroup,ImageSource> cardImages=new System.Runtime.CompilerServices.ConditionalWeakTable<Model3DGroup,ImageSource>();
  // A watch worn on the rig has a different orientation from its catalogue model.
  readonly System.Runtime.CompilerServices.ConditionalWeakTable<Model3DGroup,Model3DGroup> looseProducts=new System.Runtime.CompilerServices.ConditionalWeakTable<Model3DGroup,Model3DGroup>();
  void Card(Model3DGroup model,Piece part){
    Model3DGroup loose;
    if(model!=null&&looseProducts.TryGetValue(model,out loose))model=loose;

    string group=Category(part);
    if(group==null)return;
    var contents=new StackPanel();
    var pad=new Grid{Height=70};
    if(model!=null){
     var thumb=new Image{Source=cardImages.GetValue(model,m=>Snapshot(m,208,164,ProductAngle(part),1.04)),Stretch=Stretch.Uniform};
     RenderOptions.SetBitmapScalingMode(thumb,BitmapScalingMode.HighQuality);
     pad.Children.Add(thumb);
    }else pad.Children.Add(new TextBlock{Text="Bez náhledu",FontSize=11,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center});
    contents.Children.Add(pad);
    contents.Children.Add(new TextBlock{Text=group,TextAlignment=TextAlignment.Center,FontSize=12,Foreground=Brushes.White,TextTrimming=TextTrimming.CharacterEllipsis,Margin=new Thickness(0,4,0,1)});
    var tile=new Button{Content=contents,Background=Paint(66,47,85),Padding=new Thickness(4),Margin=new Thickness(3),IsEnabled=model!=null,Tag=part};
    System.Windows.Automation.AutomationProperties.SetName(tile,group+" • "+GarmentName(part));
    tile.SizeChanged+=(s,e)=>{contents.Width=Math.Max(1,tile.ActualWidth-12);pad.Height=Math.Max(54,contents.Width*.79);};
    tile.ToolTip=GarmentName(part)+"  ·  Pravým sundat  ·  Prostředním zobrazit detail";
    tile.Click+=(s,e)=>{if(focus!=scene)Show(scene);Wear(part);};
    tile.PreviewMouseRightButtonDown+=(s,e)=>{e.Handled=true;TakeOff(part);};
    tile.PreviewMouseDown+=(s,e)=>{
     if(e.ChangedButton!=System.Windows.Input.MouseButton.Middle)return;
     e.Handled=true;Show(focus==model?scene:model,focus==model?null:part);
    };
    cards.Children.Add(tile);

  }
  internal async void Close(){
   closed=true;inkRevision++;if(portraitRequest!=null)portraitRequest.Cancel();else portraitReader.Dispose();CloseZone();HideSwatch();StopMotion();
   if(request!=null)request.Cancel();
   if(person!=null&&!scene.Bounds.IsEmpty){controller.lastCast=person.Id;controller.KeepActor(person,scene);}
   await Task.Run(()=>inkReader.Dispose());await gate.WaitAsync();try{worker.Dispose();}finally{gate.Release();}
  }
  internal static int BestMatch(Outfit[] choices,string[] ids,out int hits){
   int best=0;hits=0;
   for(int i=0;i<choices.Length;i++){
    var items=new HashSet<string>(choices[i].parts.Select(x=>x.item),StringComparer.OrdinalIgnoreCase);
    int score=ids.Count(x=>items.Contains(x));
    if(score>hits){best=i;hits=score;}
   }
   return best;
  }
  Dictionary<string,Piece> applied=new Dictionary<string,Piece>();
  void UndoFailedEdit(){
   changes.Clear();removed=new HashSet<Piece>(appliedRemoved);
   foreach(var pair in applied)changes.Add(pair.Key,pair.Value);
  }
  string wornFit;
  LimbProfile wornProfile;
  Dictionary<Piece,Model3DGroup> worn=new Dictionary<Piece,Model3DGroup>();
  internal async void Refresh(Person p,int variant,string wardrobeId=null,bool edit=false){
   if(updating)return;
   if(request!=null)request.Cancel();
   bool reuse=ready&&p!=null&&person==p&&variant>=0&&rig!=null;
   var resume=reuse?runningClip:null;
   if(!edit){changes.Clear();removed.Clear();appliedRemoved.Clear();applied.Clear();ClearInk();}
   if(!reuse){
   applied.Clear();worn.Clear();
   foreach(var panel in panes)panel.Suspend();
   jointPoints=null;person=p;anchors.Visibility=Visibility.Collapsed;ResetWard();
   request=null;bones=null;skeleton.IsEnabled=false;skeleton.ToolTip=null;cards.Children.Clear();scene.Children.Clear();Show(scene);heading.Text=status.Text="";
   if(p==null||variant<0)return;
   }
   var cts=request=new CancellationTokenSource();var token=cts.Token;
   if(!reuse){heading.Text=p.Title+"   /   "+(variant+1)+"   "+(variant==0?p.Summary:"");status.Text="Připravuji náhled…";}
   try{
    if(!reuse&&!recent.ContainsKey(p.Target))await Task.Delay(70,token);
    await gate.WaitAsync(token);
    try{
     token.ThrowIfCancellationRequested();
     cts.CancelAfter(60000);
     Look look;
     if(!recent.TryGetValue(p.Target,out look)){
      var target=p.Target;
      look=await Task.Run(()=>ReadLook(target,token),token);
      token.ThrowIfCancellationRequested();
      if(recent.Count>=8)recent.Clear();recent[target]=look;
     }
     string match="";
     if(wardrobeId!=null){
      string recipe=Path.Combine(StudioPaths.Root,"Library","outfits.tsv");
      var row=File.Exists(recipe)?File.ReadLines(recipe).FirstOrDefault(s=>s.StartsWith(wardrobeId+"\t",StringComparison.OrdinalIgnoreCase)):null;
      match="   ·   bez shody";
      if(row!=null){
       var ids=row.Split('\t')[1].Split(new[]{','},StringSplitOptions.RemoveEmptyEntries);
       int hits;variant=BestMatch(look.outfits,ids,out hits);
       if(hits>0)match="   ·   "+(hits==ids.Length?"Všechny díly":"Podobná sada")+" "+hits+"/"+ids.Length;
      }
     }
     if(!edit){
     updating=true;
     try{
      choice.ItemsSource=look.outfits.Select((o,i)=>(i+1)+"   ·   "+o.label).ToArray();
      choice.SelectedIndex=variant<look.outfits.Length?variant:0;
     }finally{updating=false;}
     controller.variants[p.Id]=choice.SelectedIndex;}
     var outfit=look.outfits[choice.SelectedIndex];
     currentLook=look;
     var fit=BodyFit(look,outfit);
     outfit=Layered(outfit);
     int edits=changes.Count+removed.Count;
     var nextHeading=edits>0?"Vlastní kombinace   ·   "+edits+(edits==1?" změna":edits<5?" změny":" změn"):outfit.label+match;if(!reuse)Inventory(look);
     if(index==null)index=await controller.WardrobeIndex();
     token.ThrowIfCancellationRequested();worker.BeginOutfit(outfit,reuse);worker.bodyRig=reuse?rig:null;
     int missed=0,mapped=0,hi=0,substitutes=0,pixels=0;
     Item body;
     if(!reuse&&index.TryGetValue(ReferenceName(look,outfit),out body)){
      try{
       var sk=await Task.Run(()=>worker.Bones(body,token),token);
       token.ThrowIfCancellationRequested();
       LinkBody(sk);worker.bodyRig=rig=body.Id;bones=RigGeometry.Create(sk.Points,sk.Edges,.009);
       skeleton.ToolTip=body.Name+"   ·   "+sk.Names.Length+" kostí   ·   hlavní vazby SKEL";
       skeleton.IsEnabled=true;
      }catch(InvalidDataException){skeleton.ToolTip="Kostra není dostupná.";}
     }
     var next=new Dictionary<Piece,Model3DGroup>();
     var parts=VisibleParts(outfit).ToArray();
     Func<Piece,Piece> priorPart=piece=>worn.Keys.FirstOrDefault(prior=>prior==piece||
      prior.slot==piece.slot&&prior.drawable==piece.drawable&&prior.guid==piece.guid&&prior.item==piece.item&&prior.colour_tag==piece.colour_tag&&
      (piece.skins??new string[0][]).SelectMany(a=>a??new string[0]).SequenceEqual((prior.skins??new string[0][]).SelectMany(a=>a??new string[0])));
     Func<string,bool> changed=slot=>reuse&&(parts.Count(o=>o.slot==slot)!=worn.Keys.Count(o=>o.slot==slot)||
      parts.Any(o=>o.slot==slot&&priorPart(o)==null));
     var profile=ProfileFor(outfit);
     bool shoeChanged=changed("feet"),hatChanged=changed("hat"),skinChanged=changed("head")||fit!=wornFit;
     foreach(var piece in parts){
      token.ThrowIfCancellationRequested();
      Item item;if(!ResolveWorn(index,piece,fit,out item)){missed++;continue;}
      var existing=priorPart(piece);
      var model=existing==null?null:worn[existing];
      if(model==null||profile!=wornProfile||skinChanged&&(piece.slot=="head"||piece.slot.StartsWith("body"))||shoeChanged&&FootPart(piece)||hatChanged&&piece.slot=="hair"){
       if(!reuse)status.Text="Načítám díly   ·   "+piece.slot;
       model=await Task.Run(()=>worker.Build(item,piece,token),token);
       Item product;
       if(!model.Bounds.IsEmpty&&Category(piece)!=null&&ResolveProduct(index,piece,out product)&&(piece.slot=="watch"||product.Id!=item.Id)){
        var loose=await Task.Run(()=>worker.Build(product,piece,token,false),token);
        if(!loose.Bounds.IsEmpty)looseProducts.Add(model,loose);
       }
      }else if(piece.slot=="feet")worker.ReuseFootwear(model);
      token.ThrowIfCancellationRequested();
      if(model.Bounds.IsEmpty){missed++;continue;}
      if(HasMap(model)){
       bool tinted=false;
       foreach(var geo in model.Children.OfType<GeometryModel3D>()){
        var brush=BaseBrush(geo) as ImageBrush;
        if(brush!=null&&(bool)brush.GetValue(Asset.PreviewTint)){tinted=true;continue;}
        var bitmap=brush==null?null:brush.ImageSource as System.Windows.Media.Imaging.BitmapSource;
        if(bitmap!=null)pixels=Math.Max(pixels,Math.Max(bitmap.PixelWidth,bitmap.PixelHeight));
       }
       if(tinted)substitutes++;else mapped++;
      }else if(!piece.strands)substitutes++;
      if(item.Name.EndsWith("+hi"))hi++;
      next[piece]=model;
     }
     token.ThrowIfCancellationRequested();
     if(edit&&changes.Values.Any(part=>part!=null&&!next.ContainsKey(part))){
      UndoFailedEdit();status.Text="Díl nelze zobrazit. Původní sestava zůstala na postavě.";return;
     }
     if(reuse){
      if(animation!=null||pending!=null)StopMotion();
      if(focus!=scene){focus=scene;((ModelVisual3D)view.Children[1]).Content=scene;}
      inkSurfaces.Clear();meshKeys.Clear();moving.Clear();bodyMeshes.Clear();heads.Clear();
     }
     heading.Text=nextHeading;cards.Children.Clear();
     for(int i=scene.Children.Count-1;i>=0;i--)
      if(!next.Values.Contains(scene.Children[i]))scene.Children.RemoveAt(i);
     foreach(var piece in parts){
      Model3DGroup model;Item item;
      if(next.TryGetValue(piece,out model)&&ResolveWorn(index,piece,fit,out item)){
       if(IsSkin(piece.slot)){
        model=PrepareSkin(piece.slot,model);
        next[piece]=model;
       }
       if(!scene.Children.Contains(model))scene.Children.Add(model);
       Track(piece,item,model);
      }
      Card(model,piece);
     }
     wornProfile=profile;wornFit=fit;applied=new Dictionary<string,Piece>(changes);appliedRemoved=new HashSet<Piece>(removed);worn=next;
     foreach(var pane in panes)pane.MarkEquipped();RenderInk();FitView();
     if(!reuse)foreach(var panel in panes)panel.Resume();
     ready=rig!=null&&meshKeys.Count>0;
     UpdatePlay();
     if(cards.Children.Count==0)cards.Children.Add(new TextBlock{Text="Tato varianta nemá samostatné díly oblečení.",TextWrapping=TextWrapping.Wrap});status.Text=scene.Children.Count==0?"Bez geometrie. Zvol jinou variantu.":"Díly "+scene.Children.Count+"   ·   HD "+hi+"   ·   s texturou "+mapped+(substitutes>0?"   ·   náhradní materiál "+substitutes:"")+(pixels>0?"   ·   max. "+pixels+" px":"")+(missed>0?"   ·   chybí "+missed:"");
     if(!scene.Bounds.IsEmpty){PlaceZones();if(resume!=null)PlayItem(resume);}
    }finally{gate.Release();}
   }catch(Exception e){if(request==cts&&edit)UndoFailedEdit();if(request==cts)status.Text=token.IsCancellationRequested?"Vypršel čas náhledu. Vyber jinou variantu.":"Náhled nedostupný. "+e.Message;}
   finally{if(request==cts)request=null;cts.Dispose();}
  }
 }
}

sealed partial class WardrobeController {
 public void CheckParts(){
  var people=File.ReadLines(Path.Combine(StudioPaths.Root,"Library","cast.tsv")).Select(Person.Parse).ToList();
  Checks.Require(people.Count==2960&&people.All(p=>p!=null)&&people.Count(p=>p.Source=="Local")==2631&&people.Select(p=>p.Id).Distinct().Count()==people.Count,"reference cast");
  var sets=File.ReadAllLines(Path.Combine(StudioPaths.Root,"Library","wardrobe.tsv"));
  Checks.Require(sets.Count(x=>x.Contains("cs_mandy"))==3&&sets.Count(x=>x.Contains("cs_vicki"))==2,"reference wardrobe");
  var map=PartsIndex(Item.Load(Path.Combine(StudioPaths.Root,"Library","models.tsv"),true));
  var reports=new List<string>();
  Checks.Require(map["cs_vicki_head_fr1_cau_000_m_full"].Name.EndsWith("+hi"),"prefer HD");
  Checks.Require(map["ambient_femalebody"].Id=="packs.rpf:26:255","normal detail fallback");
  int score;
  var cases=new[]{new Outfit{parts=new[]{new Piece{item="abc"}}},new Outfit{parts=new[]{new Piece{item="abc"},new Piece{item="DEF"}}}};
  Checks.Require(Preview.BestMatch(cases,new[]{"ABC","def","123"},out score)==1&&score==2,"wardrobe partial");
  Checks.Require(Preview.BestMatch(cases,new[]{"ABC","def"},out score)==1&&score==2,"wardrobe full");
  Checks.Require(people.Single(p=>p.Id=="cs_vicki").Matches("viki shorts"),"clothing search");
  using(var timer=new CancellationTokenSource(60000))
  using(var reader=new PartsReader()){
   foreach(string body in new[]{"ambient_femalebody","ambient_malebody","ambient_kidbody","ambient_infantbody"}){
    var sk=reader.Bones(map[body],timer.Token);
    Checks.Require(JointNames.All(n=>sk.Names.Contains(n))&&sk.Edges.Length>30,body+" bones");
    Checks.Require(RigGeometry.Create(sk.Points,sk.Edges,.009).Bounds.SizeZ>.25,body+" pose");
    reports.Add(body+" "+sk.Names.Length+" bones "+sk.Edges.Length/2+" links");
   }
   foreach(string id in new[]{"cs_abe_gonzales","cs_mandy","cs_vicki","cs_ali","a_f_m_aa_corporate_formal_mixed_high_00"}){
    var watch=Stopwatch.StartNew();
    var person=people.Single(x=>x.Id==id);
    var look=ReadLook(person.Target,timer.Token);
    Checks.Require(look.outfits.Length==person.Count,id+" count");
    var scene=new Model3DGroup();
    reader.BeginOutfit(look.outfits[0]);int hits=0,textures=0;
    foreach(var piece in Pieces(look.outfits[0])){
     Item item;if(!Resolve(map,piece,out item))continue;
     var part=reader.Build(item,piece,timer.Token);
     if(HasMap(part))textures++;
     if(piece.slot=="head"&&(id=="cs_vicki"||id=="cs_mandy")){
      var head=(GeometryModel3D)part.Children[0];var geometry=(MeshGeometry3D)head.Geometry;
      Checks.Require(item.Name.EndsWith("+hi")&&HasMap(part)&&geometry.Positions.Count==8983&&geometry.TriangleIndices.Count==39960&&geometry.Normals.Count==8983&&geometry.TextureCoordinates.Count==8983,id+" HD");
      var image=(ImageBrush)BaseBrush(head);
      Checks.Require(image.ImageSource.Width>=1024&&image.ImageSource.Width<=2048,id+" face map");
     }
     if(piece.slot=="hair"&&(id=="cs_vicki"||id=="cs_mandy"||id=="cs_ali")){
      Checks.Require(!part.Bounds.IsEmpty&&part.Bounds.Z+part.Bounds.SizeZ>.68&&part.Bounds.Z+part.Bounds.SizeZ<.85,id+" hair");
      reports.Add(id+" hair "+part.Bounds);
     }
     if(id=="cs_vicki"&&piece.slot=="bottom")Checks.Require(item.Id=="packs.rpf:52:1217"&&!part.Bounds.IsEmpty,"guid fallback");
     if(!part.Bounds.IsEmpty){scene.Children.Add(part);hits++;}
    }
    if(id=="cs_vicki"||id=="cs_mandy")Checks.Require(hits>=11,id+" complete");
    Checks.Require(hits>=3&&scene.Bounds.SizeZ>.3,id+" geometry "+hits);
    var view=View(scene);Frame(view,scene,.2,1);Checks.Require(view.Camera!=null,"camera");
    Checks.Require(textures>0,id+" material");reports.Add(id+" textures="+textures+" pieces="+hits+" "+watch.ElapsedMilliseconds+" ms "+scene.Bounds);
   }
  }
  var shell=CastWindow();var panel=new Preview(shell,this,map);
  var frame=new System.Windows.Threading.DispatcherFrame();
  var clock=new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromMilliseconds(100)};
  var elapsed=Stopwatch.StartNew();
  var cards=(System.Windows.Controls.Primitives.UniformGrid)shell.FindName("Cards");
  clock.Tick+=(s,e)=>{if(cards.Children.Count>=3||elapsed.Elapsed.TotalSeconds>65)frame.Continue=false;};
  System.Windows.Threading.Dispatcher.CurrentDispatcher.BeginInvoke(new Action(()=>{
   panel.Refresh(people.Single(x=>x.Id=="cs_mandy"),0);
   panel.Refresh(people.Single(x=>x.Id=="cs_vicki"),0,"BB09B05C");
  }));
  clock.Start();System.Windows.Threading.Dispatcher.PushFrame(frame);clock.Stop();
  panel.Close();
  Checks.Require(cards.Children.Count>=3&&((ComboBox)shell.FindName("Looks")).Items.Count==15,"cards "+((TextBlock)shell.FindName("State")).Text);
  reports.Add("cards "+cards.Children.Count);
  foreach(string actorId in new[]{"mandy","vicki"}){
   var clip=Asset.Fetch(StudioPaths.Root,new Item{Id="9:54:0"},actorId,CancellationToken.None);
   Checks.Require(clip.Frames>1&&clip.HeadFrames.Count==clip.Data.Count&&clip.Parts.Last().Base.Count>20000,"clip hair");
   clip.Mount();
   foreach(double t in new[]{0.0,clip.Duration*.5,clip.Duration}){
    clip.Show(t);
    var head=clip.Parts[1].Mesh.Positions;
    var start=clip.Parts[1].Base[0];
    var predicted=clip.HeadFrames[clip.last].Transform(start);
    Checks.Require((predicted-head[0]).Length<.0001,actorId+" head transform");
    Checks.Require(clip.Group.Children.Last().Transform.Value==clip.HeadFrames[clip.last],actorId+" hair follows head");
   }
   reports.Add(actorId+" clip frames "+clip.Frames+" hair points "+clip.Parts.Last().Base.Count);
  }
  Open("cs_vicki");Checks.Require(pages.Current!=null&&Window.GetWindow(pages.Current)==pages.Window,"cast inline");
  Open("cs_vicki");Checks.Require(pages.Current.FindName("SetList") is ListBox&&Window.GetWindow(pages.Current)==pages.Window,"wardrobe inline");
  File.WriteAllLines(Path.Combine(StudioPaths.Root,"parts.log"),reports.Concat(new[]{"PASS"}));
 }
}
