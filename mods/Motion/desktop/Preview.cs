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

partial class Studio {
 public class Response {public Look look{get;set;}}
 public class Look {public string fit{get;set;} public string model{get;set;} public Outfit[] outfits{get;set;}}
 public class Outfit {public string label{get;set;} public Piece[] parts{get;set;}}
 public class Piece {public string guid{get;set;} public bool strands{get;set;} public string[][] skins{get;set;} public string drawable{get;set;} public string slot{get;set;} public string colour_tag{get;set;} public string item{get;set;}}
 static Look Decode(string json,string model){
  var result=new JavaScriptSerializer{MaxJsonLength=32000000}.Deserialize<Response>(json);
  if(result==null||result.look==null||result.look.model!=model||result.look.outfits==null||result.look.outfits.Length==0)
   throw new InvalidDataException("Neplatná sestava modelu.");
  return result.look;
 }
 static void EndWorker(Process p){
  try{if(p!=null&&!p.HasExited)p.Kill();}catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
 }
 static Look ReadLook(string model,CancellationToken cancel){
  if(!ValidPed(model))throw new InvalidDataException("Neplatný model.");
  string local=Path.Combine(Root,"Library","LooksHD",model+".json");
  if(File.Exists(local)){
   try{return Decode(File.ReadAllText(local),model);}
   catch(IOException){}catch(InvalidDataException){}catch(ArgumentException){}catch(InvalidOperationException){}
  }
  cancel.ThrowIfCancellationRequested();
  throw new InvalidDataException("Pro tuto položku chybí místní 3D sestava.");
 }
 static Dictionary<string,Item> PartsIndex(List<Item> items){
  var map=new Dictionary<string,Item>(StringComparer.OrdinalIgnoreCase);
  foreach(var x in items.Where(x=>x.Id.StartsWith("packs.rpf:")&&x.Group=="Postavy")){
   bool hi=x.Name.EndsWith("+hi",StringComparison.OrdinalIgnoreCase);
   var key=hi?x.Name.Substring(0,x.Name.Length-3):x.Name;
   if(hi||!map.ContainsKey(key))map[key]=x;
   if(System.Text.RegularExpressions.Regex.IsMatch(key,@"^[0-9]{6}_[0-9a-fA-F]{16}$"))map["@"+key.Substring(7)]=x;
  }
  return map;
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
 static bool Resolve(Dictionary<string,Item> map,Piece piece,out Item item){
  return map.TryGetValue(piece.drawable,out item)||(!string.IsNullOrEmpty(piece.guid)&&map.TryGetValue("@"+piece.guid,out item));
 }
 static Color SkinTone(Model3DGroup head,Color fallback){
  foreach(var model in head.Children.OfType<GeometryModel3D>()){
   var brush=((DiffuseMaterial)model.Material).Brush as ImageBrush;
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
 static string MapKey(Piece piece,Color tone){
  if(piece.skins==null)return "";
  string tint="";
  switch(piece.colour_tag??""){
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
  return string.Concat(piece.skins.Take(32).Select(pair=>" "+(pair==null?"0:0":safe(pair.ElementAtOrDefault(0))+":"+safe(pair.ElementAtOrDefault(1)))+":"+tint));
 }
 static bool HasMap(Model3DGroup model){
  return model.Children.OfType<GeometryModel3D>().Any(m=>((DiffuseMaterial)m.Material).Brush is ImageBrush);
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
  internal Model3DGroup Build(Item item,Piece piece,CancellationToken token){
   if(piece.slot=="head")tone=Color.FromRgb(202,160,135);
   var model=Shape(Fetch(item,piece,token),piece,tone,closedShoes);
   if(piece.slot=="head")tone=SkinTone(model,tone);
   return model;
  }
  bool closedShoes;
  internal void BeginOutfit(Outfit outfit){
   tone=Color.FromRgb(202,160,135);
   closedShoes=outfit.parts.Any(p=>p.slot=="feet"&&p.drawable!=null&&(p.drawable.StartsWith("boots")||p.drawable.StartsWith("shoessneakers")||p.drawable.StartsWith("shoesloafers")));
  }
  Part[] Fetch(Item item,Piece piece,CancellationToken token){
   string key=item.Id+MapKey(piece,tone);
   if((piece.strands||piece.slot=="hair"||piece.slot=="brows"||piece.slot=="lashes")&&new[]{"brows","hair","lashes","beard"}.Contains(piece.slot)){
    string name=piece.guid??piece.drawable;
    if(System.Text.RegularExpressions.Regex.IsMatch(name,@"\A[A-Za-z0-9_]{1,180}\z"))key="hair "+name+" "+piece.slot;
   }
   Part[] known;if(cache.TryGetValue(key,out known))return known;
   var bytes=Request(item,key,token);
   if(bytes.Length==0&&key.StartsWith("hair "))bytes=Request(item,item.Id+MapKey(piece,tone),token);
   if(bytes.Length==0)return new Part[0];
   var asset=Asset.Parse(new MemoryStream(bytes),token);
   if(memory+bytes.Length>64000000){cache.Clear();memory=0;}
   memory+=bytes.Length;
   return cache[key]=asset.Parts.ToArray();
  }
  byte[] Request(Item item,string command,CancellationToken token){
   if(!Item.Safe(item.Id))throw new InvalidDataException("Neplatné ID.");
   if(proc==null){
    proc=Process.Start(new ProcessStartInfo(Path.Combine(Root,"Engine","motionparts.exe")){UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true,RedirectStandardOutput=true,WorkingDirectory=Root});
    reader=new BinaryReader(proc.StandardOutput.BaseStream);
    proc.PriorityClass=ProcessPriorityClass.BelowNormal;
   }
   try{
    using(var reg=token.Register(()=>EndWorker(proc))){
     proc.StandardInput.WriteLine(command);proc.StandardInput.Flush();
     int n=reader.ReadInt32();
     if(n==0)return new byte[0];
     if(n<0||n>36000000)throw new InvalidDataException("Velikost dílu překročila limit.");
     var bytes=reader.ReadBytes(n);if(bytes.Length!=n)throw new EndOfStreamException();
     return bytes;
    }
   }catch{Dispose();throw;}
  }
 }
 static readonly string[] Slots={"head","hair","top","bottom","outer","feet","body upper","body lower","eyes","brows","beard","neck","dress","hat","bag","glasses","lashes","piercing","neckweartie","specssquare","teeth"};
 static readonly string[] Titles={"Hlava","Vlasy","Vršek","Spodek","Bunda","Obuv","Ruce","Nohy","Oči","Obočí","Vousy","Náhrdelník","Šaty","Klobouk","Taška","Brýle","Řasy","Piercing","Kravata","Brýle","Zuby"};
 static IEnumerable<Piece> Pieces(Outfit set){
  return Slots.SelectMany(slot=>set.parts.Where(p=>p.slot==slot&&!string.IsNullOrEmpty(p.drawable))).Take(16);
 }
 static MeshGeometry3D SmoothBody(MeshGeometry3D source,bool hideToes){
  var points=source.Positions;var indices=source.TriangleIndices;
  var sums=new Dictionary<Point3D,Vector3D>();
  var visible=new Int32Collection(indices.Count);
  for(int j=0;j<indices.Count;j+=3){
   var a=points[indices[j]];var b=points[indices[j+1]];var c=points[indices[j+2]];
   // Approximate the closed shoe mask in the adult rest pose.
   if(hideToes&&a.Z<-.92&&b.Z<-.92&&c.Z<-.92)continue;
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
 static Model3DGroup Shape(Part[] parts,Piece piece,Color tone,bool closedShoes){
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
   var geometry=(MeshGeometry3D)part.Shape.Geometry;
   if(piece.slot.StartsWith("body"))geometry=SmoothBody(geometry,closedShoes&&piece.slot=="body lower");
   model.Children.Add(new GeometryModel3D(geometry,mat){BackMaterial=mat});
  }
  model.Freeze();return model;
 }
 static Viewport3D View(Model3DGroup model){
  var view=new Viewport3D{ClipToBounds=true};
  var lights=new Model3DGroup();
  lights.Children.Add(new AmbientLight(Color.FromRgb(111,113,128)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(213,202,193),new Vector3D(.55,1,-.65)));
  lights.Children.Add(new DirectionalLight(Color.FromRgb(126,161,190),new Vector3D(-.6,-1,-.5)));
  view.Children.Add(new ModelVisual3D{Content=lights});
  view.Children.Add(new ModelVisual3D{Content=model});
  return view;
 }
 static void Frame(Viewport3D view,Model3DGroup model,double yaw,double zoom){
  var box=model.Bounds;if(box.IsEmpty)return;
  var center=new Point3D(box.X+box.SizeX/2,box.Y+box.SizeY/2,box.Z+box.SizeZ/2);
  var dir=new Vector3D(Math.Sin(yaw),-Math.Cos(yaw),.08);
  var ratio=view.ActualHeight>1?view.ActualWidth/view.ActualHeight:1;
  double span=Math.Max(.02,Math.Max(Math.Sqrt(box.SizeX*box.SizeX+box.SizeY*box.SizeY),box.SizeZ*ratio));
  view.Camera=new OrthographicCamera(center+dir*6,-dir,new Vector3D(0,0,1),span*1.14/zoom);
 }
 sealed class Preview {
  readonly UserControl win;
  readonly Grid screen;
  readonly StackPanel cards;
  readonly TextBlock status,heading;
  readonly ComboBox choice;
  readonly Studio studio;
  readonly PartsReader worker=new PartsReader();
  readonly SemaphoreSlim gate=new SemaphoreSlim(1);
  readonly Dictionary<string,Look> recent=new Dictionary<string,Look>();
  Dictionary<string,Item> index;
  CancellationTokenSource request;
  readonly Model3DGroup scene=new Model3DGroup();
  Model3DGroup focus,bones;
  readonly Button skeleton;
  readonly Viewport3D view;
  double yaw=.22,zoom=1,mouse;
  bool updating;
  internal Preview(UserControl window,Studio owner){
   win=window;studio=owner;screen=(Grid)win.FindName("Screen");cards=(StackPanel)win.FindName("Cards");
   status=(TextBlock)win.FindName("State");heading=(TextBlock)win.FindName("Active");choice=(ComboBox)win.FindName("Looks");
   skeleton=(Button)win.FindName("Bones");
   skeleton.Click+=(s,e)=>{if(bones!=null)Show(focus==bones?scene:bones);};
   focus=scene;view=View(scene);screen.Children.Add(view);
   screen.SizeChanged+=(s,e)=>FitView();
   screen.MouseLeftButtonDown+=(s,e)=>{mouse=e.GetPosition(screen).X;screen.CaptureMouse();};
   screen.MouseLeftButtonUp+=(s,e)=>screen.ReleaseMouseCapture();
   screen.MouseMove+=(s,e)=>{if(screen.IsMouseCaptured){double x=e.GetPosition(screen).X;yaw-=(x-mouse)*.012;mouse=x;FitView();}};
   screen.MouseWheel+=(s,e)=>{zoom=Math.Min(6,Math.Max(.5,zoom*Math.Pow(1.13,e.Delta/120.0)));FitView();};
   ((Button)win.FindName("Whole")).Click+=(s,e)=>Show(scene);
  }
  void FitView(){Frame(view,focus,yaw,zoom);}
  void Show(Model3DGroup g){
   skeleton.Content=g==bones?"Postava":"Kostra";focus=g;((ModelVisual3D)view.Children[1]).Content=g;zoom=1;yaw=.22;FitView();
  }
  void Card(Model3DGroup model,Piece part){
   var small=View(model);small.Width=108;small.Height=96;
   small.SizeChanged+=(s,e)=>Frame(small,model,.26,1);
   var stack=new StackPanel();stack.Children.Add(small);
   stack.Children.Add(new TextBlock{Text=Titles[Array.IndexOf(Slots,part.slot)],HorizontalAlignment=HorizontalAlignment.Center});
   var b=new Button{Content=stack,ToolTip=part.drawable,Margin=new Thickness(0,0,0,7)};
   b.Click+=(s,e)=>Show(model);cards.Children.Add(b);
  }
  internal async void Close(){
   if(request!=null)request.Cancel();
   await gate.WaitAsync();try{worker.Dispose();}finally{gate.Release();}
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
  internal async void Refresh(Person p,int variant,string wardrobeId=null){
   if(updating)return;
   if(request!=null)request.Cancel();
   request=null;bones=null;skeleton.IsEnabled=false;skeleton.ToolTip=null;cards.Children.Clear();scene.Children.Clear();Show(scene);heading.Text=status.Text="";
   if(p==null||variant<0)return;
   var cts=request=new CancellationTokenSource();var token=cts.Token;
   heading.Text=p.Title+"   /   "+(variant+1)+"   "+(variant==0?p.Summary:"");status.Text="Připravuji náhled…";
   try{
    await Task.Delay(350,token);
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
      string recipe=Path.Combine(Root,"Library","outfits.tsv");
      var row=File.Exists(recipe)?File.ReadLines(recipe).FirstOrDefault(s=>s.StartsWith(wardrobeId+"\t",StringComparison.OrdinalIgnoreCase)):null;
      match="   ·   bez shody";
      if(row!=null){
       var ids=row.Split('\t')[1].Split(new[]{','},StringSplitOptions.RemoveEmptyEntries);
       int hits;variant=BestMatch(look.outfits,ids,out hits);
       if(hits>0)match="   ·   "+(hits==ids.Length?"Všechny díly":"Podobná sada")+" "+hits+"/"+ids.Length;
      }
     }
     updating=true;
     try{
      choice.ItemsSource=look.outfits.Select((o,i)=>(i+1)+"   ·   "+o.label).ToArray();
      choice.SelectedIndex=variant<look.outfits.Length?variant:0;
     }finally{updating=false;}
     var outfit=look.outfits[choice.SelectedIndex];
     heading.Text=p.Title+match+"   /   "+outfit.label;
     if(index==null){
      var list=studio.models;
      index=await Task.Run(()=>PartsIndex(list.Count>0?list:Item.Load(Path.Combine(Root,"Library","models.tsv"),true)),token);
     }
     token.ThrowIfCancellationRequested();worker.BeginOutfit(outfit);
     int missed=0,mapped=0,hi=0;
     Item body;
     if(index.TryGetValue(ReferenceName(look,outfit),out body)){
      try{
       var sk=await Task.Run(()=>worker.Bones(body,token),token);
       token.ThrowIfCancellationRequested();
       bones=RigModel(sk.Points,sk.Edges,.009);
       skeleton.ToolTip=body.Name+"   ·   "+sk.Names.Length+" kostí   ·   hlavní vazby SKEL";
       skeleton.IsEnabled=true;
      }catch(InvalidDataException){skeleton.ToolTip="Kostra není dostupná.";}
     }
     foreach(var piece in Pieces(outfit)){
      token.ThrowIfCancellationRequested();
      Item item;if(!Resolve(index,piece,out item)){missed++;continue;}
      status.Text="Načítám díly   ·   "+piece.slot;
      var model=await Task.Run(()=>worker.Build(item,piece,token),token);
      token.ThrowIfCancellationRequested();
      if(model.Bounds.IsEmpty){missed++;continue;}
      if(HasMap(model))mapped++;if(item.Name.EndsWith("+hi"))hi++;
      scene.Children.Add(model);Card(model,piece);FitView();
     }
     status.Text=scene.Children.Count==0?"Bez geometrie. Zvol jinou variantu.":"Díly "+scene.Children.Count+"   ·   HD "+hi+"   ·   s texturou "+mapped+(missed>0?"   ·   chybí "+missed:"");
    }finally{gate.Release();}
   }catch(Exception e){if(request==cts)status.Text=token.IsCancellationRequested?"Vypršel čas náhledu. Vyber jinou variantu.":"Náhled nedostupný. "+e.Message;}
   finally{if(request==cts)request=null;cts.Dispose();}
  }
 }
}

partial class Studio {
 void CheckParts(){
  var people=File.ReadLines(Path.Combine(Root,"Library","cast.tsv")).Select(Person.Parse).ToList();
  Check(people.Count==2960&&people.All(p=>p!=null)&&people.Select(p=>p.Id).Distinct().Count()==people.Count,"catalog");
  var map=PartsIndex(Item.Load(Path.Combine(Root,"Library","models.tsv"),true));
  var reports=new List<string>();
  Check(map["cs_vicki_head_fr1_cau_000_m_full"].Name.EndsWith("+hi"),"prefer HD");
  Check(map["ambient_femalebody"].Id=="packs.rpf:26:255","normal detail fallback");
  int score;
  var cases=new[]{new Outfit{parts=new[]{new Piece{item="abc"}}},new Outfit{parts=new[]{new Piece{item="abc"},new Piece{item="DEF"}}}};
  Check(Preview.BestMatch(cases,new[]{"ABC","def","123"},out score)==1&&score==2,"wardrobe partial");
  Check(Preview.BestMatch(cases,new[]{"ABC","def"},out score)==1&&score==2,"wardrobe full");
  Check(people.Single(p=>p.Id=="cs_vicki").Matches("viki shorts"),"clothing search");
  using(var timer=new CancellationTokenSource(60000))
  using(var reader=new PartsReader()){
   foreach(string body in new[]{"ambient_femalebody","ambient_malebody","ambient_kidbody","ambient_infantbody"}){
    var sk=reader.Bones(map[body],timer.Token);
    Check(JointNames.All(n=>sk.Names.Contains(n))&&sk.Edges.Length>30,body+" bones");
    Check(RigModel(sk.Points,sk.Edges,.009).Bounds.SizeZ>.25,body+" pose");
    reports.Add(body+" "+sk.Names.Length+" bones "+sk.Edges.Length/2+" links");
   }
   foreach(string id in new[]{"cs_abe_gonzales","cs_mandy","cs_vicki","cs_ali","a_f_m_aa_corporate_formal_mixed_high_00"}){
    var watch=Stopwatch.StartNew();
    var person=people.Single(x=>x.Id==id);
    var look=ReadLook(person.Target,timer.Token);
    Check(look.outfits.Length==person.Count,id+" count");
    var scene=new Model3DGroup();
    reader.BeginOutfit(look.outfits[0]);int hits=0,textures=0;
    foreach(var piece in Pieces(look.outfits[0])){
     Item item;if(!Resolve(map,piece,out item))continue;
     var part=reader.Build(item,piece,timer.Token);
     if(HasMap(part))textures++;
     if(piece.slot=="head"&&(id=="cs_vicki"||id=="cs_mandy")){
      var head=(GeometryModel3D)part.Children[0];var geometry=(MeshGeometry3D)head.Geometry;
      Check(item.Name.EndsWith("+hi")&&HasMap(part)&&geometry.Positions.Count==8983&&geometry.TriangleIndices.Count==39960&&geometry.Normals.Count==8983&&geometry.TextureCoordinates.Count==8983,id+" HD");
      var image=(ImageBrush)((DiffuseMaterial)head.Material).Brush;
      Check(image.ImageSource.Width==1024,id+" face map");
     }
     if(piece.slot=="hair"&&(id=="cs_vicki"||id=="cs_mandy"||id=="cs_ali")){
      Check(!part.Bounds.IsEmpty&&part.Bounds.Z+part.Bounds.SizeZ>.68&&part.Bounds.Z+part.Bounds.SizeZ<.85,id+" hair");
      reports.Add(id+" hair "+part.Bounds);
     }
     if(id=="cs_vicki"&&piece.slot=="bottom")Check(item.Id=="packs.rpf:52:1217"&&!part.Bounds.IsEmpty,"guid fallback");
     if(!part.Bounds.IsEmpty){scene.Children.Add(part);hits++;}
    }
    if(id=="cs_vicki"||id=="cs_mandy")Check(hits>=11,id+" complete");
    Check(hits>=3&&scene.Bounds.SizeZ>.3,id+" geometry "+hits);
    var view=View(scene);Frame(view,scene,.2,1);Check(view.Camera!=null,"camera");
    Check(textures>0,id+" material");reports.Add(id+" textures="+textures+" pieces="+hits+" "+watch.ElapsedMilliseconds+" ms "+scene.Bounds);
   }
  }
  models=Item.Load(Path.Combine(Root,"Library","models.tsv"),true);
  var shell=CastWindow();var panel=new Preview(shell,this);
  var frame=new System.Windows.Threading.DispatcherFrame();
  var clock=new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromMilliseconds(100)};
  var elapsed=Stopwatch.StartNew();
  var cards=(StackPanel)shell.FindName("Cards");
  clock.Tick+=(s,e)=>{if(cards.Children.Count>=3||elapsed.Elapsed.TotalSeconds>65)frame.Continue=false;};
  System.Windows.Threading.Dispatcher.CurrentDispatcher.BeginInvoke(new Action(()=>{
   panel.Refresh(people.Single(x=>x.Id=="cs_mandy"),0);
   panel.Refresh(people.Single(x=>x.Id=="cs_vicki"),0,"BB09B05C");
  }));
  clock.Start();System.Windows.Threading.Dispatcher.PushFrame(frame);clock.Stop();
  panel.Close();
  Check(cards.Children.Count>=3&&((ComboBox)shell.FindName("Looks")).Items.Count==15,"cards "+((TextBlock)shell.FindName("State")).Text);
  reports.Add("cards "+cards.Children.Count);
  foreach(string actorId in new[]{"mandy","vicki"}){
   var clip=Asset.Fetch(Root,new Item{Id="9:54:0"},actorId,CancellationToken.None);
   Check(clip.Frames>1&&clip.HeadFrames.Count==clip.Data.Count&&clip.Parts.Last().Base.Count>20000,"clip hair");
   clip.Mount();
   foreach(double t in new[]{0.0,clip.Duration*.5,clip.Duration}){
    clip.Show(t);
    var head=clip.Parts[1].Mesh.Positions;
    var start=clip.Parts[1].Base[0];
    var predicted=clip.HeadFrames[clip.last].Transform(start);
    Check((predicted-head[0]).Length<.0001,actorId+" head transform");
    Check(clip.Group.Children.Last().Transform.Value==clip.HeadFrames[clip.last],actorId+" hair follows head");
   }
   reports.Add(actorId+" clip frames "+clip.Frames+" hair points "+clip.Parts.Last().Base.Count);
  }
  Cast("cs_vicki",null);Check(page!=null&&Window.GetWindow(page)==w,"cast inline");
  Wardrobe("cs_vicki#");Check(page.FindName("Looks") is ListBox&&Window.GetWindow(page)==w,"wardrobe inline");
  OpenView();Check(page.FindName("Zoom") is Button&&Window.GetWindow(page)==w,"live inline");Home();
  File.WriteAllLines(Path.Combine(Root,"parts.log"),reports.Concat(new[]{"PASS"}));
 }
}
