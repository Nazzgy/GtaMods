using System;
using System.IO;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using System.Windows.Media.Imaging;

sealed partial class WardrobeController {
 sealed partial class Preview {
  ZonePane tattooPane;
  static readonly string[] InkFilters={"Vše","Hlava","Tělo","Ruce","Nohy","Delights 87","Vybrané"};
  static readonly string[] Delights={"399B6808","B4D519A0","FFCA7E82","87327A77","1C755E0F"};
  sealed class Stamp {
   internal string Region,Texture,Decoration;
   internal double Alpha;
   internal Matrix Zone,Uv;
   static double Number(string s){return double.Parse(s,CultureInfo.InvariantCulture);}
   static Matrix ReadMatrix(string[] f,int n){
    return new Matrix(Number(f[n]),Number(f[n+1]),Number(f[n+2]),Number(f[n+3]),Number(f[n+4]),Number(f[n+5]));
   }
   internal Stamp(string[] f){
    Decoration=f[2];Region=InkFilters[" HTAL".IndexOf(f[3])];Texture=f[4];
    Alpha=Math.Max(0,Math.Min(1,Number(f[6])));
    Zone=ReadMatrix(f,7);Uv=ReadMatrix(f,13);
   }
   internal string Skin{get{return Region=="Hlava"?"head":Region=="Nohy"?"body lower":"body upper";}}
  }
  sealed class Motif {
   internal string Id,Slot,Title,Areas,Search;
   internal List<Stamp> Layers=new List<Stamp>();
   internal bool Club{get{return Array.IndexOf(Delights,Id)>=0;}}
   internal static List<Motif> Read(){
    var labels=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
    string names=Path.Combine(Environment.GetEnvironmentVariable("MOTION_RUNNER")??"","mods","Kerosene","locales","en-US.ini");
    const string prefix="name.wardrobe_item.0X";
    if(File.Exists(names)){
     try{
      foreach(string line in File.ReadLines(names)){
       int pos=prefix.Length+8;
       if(line.Length>pos+1&&line.StartsWith(prefix,StringComparison.OrdinalIgnoreCase)&&line[pos]=='=')
        labels[line.Substring(prefix.Length,8)]=line.Substring(pos+1).Trim();
      }
     }catch(IOException){}catch(UnauthorizedAccessException){}
    }
    var all=new Dictionary<string,Motif>();
    foreach(string line in File.ReadLines(Path.Combine(StudioPaths.Root,"Library","Tattoos.tsv"))){
     string[] f=line.Split('\t');
     if(f.Length!=19||f[0].Length!=8||f[4].Length!=16||!"HTAL".Contains(f[3]))throw new InvalidDataException("Neplatný katalog tetování.");
     Motif m;
     if(!all.TryGetValue(f[0],out m)){
      m=new Motif{Id=f[0],Slot=f[1]};
      all.Add(m.Id,m);
     }
     m.Layers.Add(new Stamp(f));
    }
    foreach(var m in all.Values){
     var namesOfAreas=m.Layers.Select(a=>a.Region).Distinct().ToArray();
     m.Areas=string.Join(" · ",namesOfAreas);
     string label;
     m.Title=m.Club?"Delights 87 · "+(Array.IndexOf(Delights,m.Id)+1):
       labels.TryGetValue(m.Id,out label)?label:m.Id;
     m.Search=SearchKey(m.Title+" "+m.Areas+" "+m.Id+" "+string.Join(" ",m.Layers.Select(a=>a.Decoration)));
    }
    return all.Values.OrderByDescending(m=>m.Club).ThenByDescending(m=>labels.ContainsKey(m.Id)).ThenBy(m=>m.Title).ThenBy(m=>m.Id).ToList();
   }
  }
  static readonly Lazy<List<Motif>> Designs=new Lazy<List<Motif>>(Motif.Read);
  // Keep the game texture index open across filters and selections until the wardrobe closes.
  readonly Pictures inkReader=new Pictures();
  sealed class Pictures:IDisposable {
   readonly object sync=new object();
   bool disposed;
   Process proc;
   BinaryReader input;
   static readonly Dictionary<string,BitmapSource> thumbs=new Dictionary<string,BitmapSource>();
   static readonly Queue<string> order=new Queue<string>();
   internal static BitmapSource Cached(string key){
    BitmapSource old;
    lock(thumbs)return thumbs.TryGetValue(key,out old)?old:null;
   }
   internal BitmapSource Load(string texture,int size,CancellationToken cancel){
    lock(sync){
     cancel.ThrowIfCancellationRequested();
     if(disposed)throw new ObjectDisposedException("Tetování");
     try{return ReadPicture(texture,size);}
     catch(IOException){Stop();throw;}
    }
   }
   BitmapSource ReadPicture(string texture,int size){
    BitmapSource old;
    if(size==256)lock(thumbs)if(thumbs.TryGetValue(texture,out old))return old;
    if(proc==null){
     string dir=Environment.GetEnvironmentVariable("MOTION_GAME");
     if(!Directory.Exists(dir))throw new DirectoryNotFoundException("V Nastavení vyber složku hry.");
     proc=Process.Start(new ProcessStartInfo(Path.Combine(StudioPaths.Root,"Engine","inkreader.exe"),"\""+dir.TrimEnd('\\')+"\""){
      UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true,RedirectStandardOutput=true
     });
     input=new BinaryReader(proc.StandardOutput.BaseStream);
    }
    proc.StandardInput.WriteLine(size+" "+texture);
    proc.StandardInput.Flush();
    int w=input.ReadInt32(),h=input.ReadInt32();
    if(w<1||h<1||w>2048||h>2048)throw new InvalidDataException("Chybí textura "+texture+".");
    byte[] data=input.ReadBytes(w*h*4);
    if(data.Length!=w*h*4)throw new EndOfStreamException("Nedokončené načtení tetování.");
    // The mask maps have an empty red/blue channel. Retain the original alpha and coloured designs.
    int encoded=0,visible=0;
    for(int i=0;i<data.Length;i+=4){
     if(data[i+3]<32)continue;
     visible++;
     if(data[i]<20&&data[i+2]<20&&data[i+1]>85)encoded++;
    }
    bool mask=encoded>visible*.65;
    for(int i=0;i<data.Length;i+=4){
     byte red=data[i];data[i]=mask?(byte)47:data[i+2];data[i+1]=mask?(byte)34:data[i+1];data[i+2]=mask?(byte)31:red;
    }
    var pic=BitmapSource.Create(w,h,96,96,PixelFormats.Bgra32,null,data,w*4);
    pic.Freeze();
    if(size==256)lock(thumbs){
     if(!thumbs.ContainsKey(texture)){
      if(order.Count>=128)thumbs.Remove(order.Dequeue());
      order.Enqueue(texture);thumbs[texture]=pic;
     }
    }
    return pic;
   }
   public void Dispose(){
    lock(sync){disposed=true;Stop();}
   }
   void Stop(){
    if(proc==null)return;
    try{proc.StandardInput.Close();}catch(IOException){}
    finally{input.Dispose();proc.Dispose();proc=null;}
   }
  }
  readonly Dictionary<string,Motif> inkSelection=new Dictionary<string,Motif>();
  readonly Dictionary<string,BitmapSource> inkMaps=new Dictionary<string,BitmapSource>();
  // Arm islands share the same texels. Give one side its own repeat of
  // the base texture without changing vertex indices used by animation.
  static readonly DependencyProperty SeparateArms=DependencyProperty.RegisterAttached("SeparateArms",typeof(bool),typeof(Preview),new PropertyMetadata(false));
  static int RootIndex(int[] parents,int i){
   while(parents[i]!=i){parents[i]=parents[parents[i]];i=parents[i];}
   return i;
  }
  static MeshGeometry3D ArmTiles(MeshGeometry3D mesh){
   if((bool)mesh.GetValue(SeparateArms))return mesh;
   var uv=mesh.TextureCoordinates;var p=mesh.Positions;var ix=mesh.TriangleIndices;
   if(uv.Count!=p.Count||uv.Any(q=>q.X<0||q.X>1))return mesh;
   var parents=Enumerable.Range(0,p.Count).ToArray();
   for(int i=0;i+2<ix.Count;i+=3){
    int a=RootIndex(parents,ix[i]);
    parents[RootIndex(parents,ix[i+1])]=a;
    parents[RootIndex(parents,ix[i+2])]=a;
   }
   var skip=new bool[p.Count];
   for(int i=0;i<p.Count;i++)
    if(p[i].X>=0||uv[i].Y>.42)skip[RootIndex(parents,i)]=true;
   var mapped=uv.Clone();
   for(int i=0;i<p.Count;i++)
    if(!skip[RootIndex(parents,i)])mapped[i]=new Point(uv[i].X+1,uv[i].Y);
   mapped.Freeze();
   var result=mesh.CloneCurrentValue();result.TextureCoordinates=mapped;
   result.SetValue(SeparateArms,true);result.Freeze();
   return result;
  }

  sealed class Surface {
   internal string Slot;
   internal DiffuseMaterial Material;
   internal Brush Base;
   internal MeshGeometry3D Mesh;
   internal double Ratio;
   internal Geometry Positive,Negative;
  }
  readonly List<Surface> inkSurfaces=new List<Surface>();
  internal static readonly DependencyProperty UnderInk=DependencyProperty.RegisterAttached("UnderInk",typeof(Brush),typeof(Preview));
  static bool IsSkin(string slot){return slot=="head"||slot=="body upper"||slot=="body lower";}
  Model3DGroup PrepareSkin(string slot,Model3DGroup model){
   var result=model.IsFrozen?new Model3DGroup():model;
   foreach(var original in model.Children.OfType<GeometryModel3D>()){
    var geo=original;
    if(model.IsFrozen){
     var material=original.Material.CloneCurrentValue();
     geo=new GeometryModel3D(original.Geometry,material){BackMaterial=material,Transform=original.Transform};
     result.Children.Add(geo);
    }
    var mesh=geo.Geometry as MeshGeometry3D;
    if(mesh==null||mesh.TextureCoordinates.Count==0)continue;
    if(slot=="body upper")geo.Geometry=mesh=ArmTiles(mesh);
    var group=geo.Material as MaterialGroup;
    var surface=(group==null?geo.Material:group.Children[0]) as DiffuseMaterial;
    if(surface==null)continue;
    var clean=surface.GetValue(UnderInk) as Brush;
    if(clean==null){clean=surface.Brush;surface.SetValue(UnderInk,clean);}
    inkSurfaces.Add(new Surface{Slot=slot,Mesh=mesh,Material=surface,Base=clean});
   }
   return result;
  }
  int inkRevision;
  void ClearInk(){
   inkRevision++;inkSelection.Clear();inkMaps.Clear();placedInk.Clear();ActivateInk(null);
   foreach(var surface in inkSurfaces)surface.Material.Brush=surface.Base;
  }
  // Apply to the inverse tattoo matrix before clipping in the unit zone.
  // A centre outside the zone can still leave part of the decal inside.
  static bool TouchesInkZone(Matrix uv){
   var x = new Vector(uv.M11,uv.M12);
   var y = new Vector(uv.M21,uv.M22);
   var center = uv.Transform(new Point(.5,.5))-new Point(.5,.5);
   foreach(var axis in new[]{new Vector(1,0),new Vector(0,1),new Vector(-x.Y,x.X),new Vector(-y.Y,y.X)}){
    double span=Math.Abs(axis.X)+Math.Abs(axis.Y)+Math.Abs(Vector.Multiply(axis,x))+Math.Abs(Vector.Multiply(axis,y));
    if(2*Math.Abs(Vector.Multiply(axis,center))>=span*(1-1e-10))return false;
   }
   return true;
  }
  sealed class InkLayer {
   internal Stamp Stamp;
   internal Geometry Mask;
   internal int ArmTile=-1;
   internal Matrix Zone, Art;
   internal Point Center;
   internal InkLayer(Stamp stamp){
    Stamp=stamp;
    Zone=stamp.Zone;Art=stamp.Uv;
    if(!Zone.HasInverse)Zone=Matrix.Identity;
    if(!Art.HasInverse)Art=Matrix.Identity;
    Zone.Invert();Art.Invert();
    var center=Art.Transform(new Point(.5,.5));
    // Some projected layers refer to a secondary UV channel. Keep the
    // authored scale and rotation if the model exposes only its base map.
    if(!TouchesInkZone(Art)){
     Art.Translate(.5-center.X,.5-center.Y);
     center=new Point(.5,.5);
    }
    Center=Zone.Transform(center);
   }
  }
  static double SkinScale(Surface skin){
   if(skin==null)return 1;
   if(skin.Ratio>0)return skin.Ratio;
   var mesh=skin.Mesh;var ix=mesh.TriangleIndices;
   var p=mesh.Positions;var uv=mesh.TextureCoordinates;
   double xyz=0,tex=0;
   for(int i=0;i+2<ix.Count;i+=3){
    int a=ix[i],b=ix[i+1],c=ix[i+2];
    double area=Math.Abs(Vector.CrossProduct(uv[b]-uv[a],uv[c]-uv[a]));
    if(area<1e-10||area>.03)continue;
    xyz+=Vector3D.CrossProduct(p[b]-p[a],p[c]-p[a]).Length;
    tex+=area;
   }
   return skin.Ratio=tex>0&&xyz>0?Math.Sqrt(xyz/tex):1;
  }
  IEnumerable<InkLayer> InkLayers(Surface s){
   foreach(var m in inkSelection.Values){
    Placement target;
    if(!placedInk.TryGetValue(m,out target)){
     foreach(var a in m.Layers)if(a.Skin==s.Slot)yield return new InkLayer(a);
     continue;
    }
    if(s.Slot!=target.Skin)continue;
    var layers=m.Layers.Select(a=>new InkLayer(a)).ToArray();
    var center=new Point(layers.Average(a=>a.Center.X),layers.Average(a=>a.Center.Y));
    var source=layers[0].Stamp.Skin;
    double scale=source==s.Slot?1:SkinScale(inkSurfaces.FirstOrDefault(x=>x.Slot==source))/SkinScale(s);
    foreach(var layer in layers){
     if((bool)s.Mesh.GetValue(SeparateArms)&&target.Side!=0)layer.ArmTile=target.Side<0?1:0;
     else layer.Mask=LimbMask(s,target.Side);
     layer.Zone.Translate(-center.X,-center.Y);
     layer.Zone.Scale(scale,scale);
     layer.Zone.Translate(target.Target.X,target.Target.Y);
     yield return layer;
    }
   }
  }
  void RenderInk(){
   var square=new Rect(0,0,1,1);
   foreach(var s in inkSurfaces){
    var layers=InkLayers(s).ToArray();
    if(layers.Length==0){s.Material.Brush=s.Base;continue;}
    var drawing=new DrawingGroup();
    int tiles=layers.Any(x=>x.ArmTile>=0)?2:1;
    var bounds=new Rect(0,0,tiles,1);
    using(var dc=drawing.Open()){

     for(int tile=0;tile<tiles;tile++){
     dc.PushTransform(new TranslateTransform(tile,0));
     dc.PushClip(new RectangleGeometry(square));
     dc.DrawRectangle(s.Base,null,square);
     foreach(var layer in layers){
      if(layer.ArmTile>=0&&layer.ArmTile!=tile)continue;
      BitmapSource bitmap;
      if(!inkMaps.TryGetValue(layer.Stamp.Texture,out bitmap))continue;
      if(layer.Mask!=null)dc.PushClip(layer.Mask);
      dc.PushTransform(new MatrixTransform(layer.Zone));
      dc.PushClip(new RectangleGeometry(square));
      dc.PushTransform(new MatrixTransform(layer.Art));
      dc.PushOpacity(layer.Stamp.Alpha);
      dc.DrawImage(bitmap,square);
      dc.Pop();dc.Pop();dc.Pop();dc.Pop();
      if(layer.Mask!=null)dc.Pop();
     }
     dc.Pop();dc.Pop();
     }
    }
    var brush=new DrawingBrush(drawing){ViewboxUnits=BrushMappingMode.Absolute,Viewbox=bounds,ViewportUnits=BrushMappingMode.Absolute,Viewport=bounds,TileMode=TileMode.Tile};
    brush.Freeze();s.Material.Brush=brush;
   }
  }

  async Task SetInk(Motif m,bool add){
   if(!ready||request!=null)return;
   int version=inkRevision;
   Motif existing;
   bool on=inkSelection.TryGetValue(m.Slot,out existing)&&existing==m;
   if(on==add){if(on)ActivateInk(m);return;}
   version=++inkRevision;
   if(!add)inkSelection.Remove(m.Slot);
   else{
    var keys=m.Layers.Select(a=>a.Texture).Distinct().Where(k=>!inkMaps.ContainsKey(k)).ToArray();
    var maps=await Task.Run(()=>{
     return keys.ToDictionary(k=>k,k=>inkReader.Load(k,1024,CancellationToken.None));
    });
    if(closed||version!=inkRevision||!ready||request!=null)return;
    foreach(var pair in maps)inkMaps[pair.Key]=pair.Value;
    inkSelection[m.Slot]=m;
   }
   if(existing!=null)placedInk.Remove(existing);
   if(add||activeInk==existing)ActivateInk(add?m:inkSelection.Values.LastOrDefault());
   var used=new HashSet<string>(inkSelection.Values.SelectMany(o=>o.Layers).Select(a=>a.Texture));
   foreach(var k in inkMaps.Keys.Where(k=>!used.Contains(k)).ToArray())inkMaps.Remove(k);
   RenderInk();
  }
  sealed partial class ZonePane {
   string inkFilter="Vše";
   internal void OpenInk(string filter){
    if(zx==null){zw=465;zh=618;}
    products.VerticalAlignment=VerticalAlignment.Top;
    OpenZone(1);
    Txt("ZoneName").Text="Tetování";
    ((FrameworkElement)win.FindName("InkCaption")).Visibility=Visibility.Visible;
    tabs.Children.Clear();
    fitOnly.Visibility=clubOnly.Visibility=Visibility.Collapsed;
    itemSearch.ToolTip="Hledat název, část těla nebo herní ID";
    Btn("UndoLayer").ToolTip="Odebrat všechna tetování přidaná v náhledu";
    foreach(string caption in InkFilters){
     string name=caption;
     var b=new Button{Content=name,FontSize=12,Padding=new Thickness(9,6,9,6),Margin=new Thickness(0,0,5,5)};
     b.Click+=(s,e)=>{inkFilter=name;anchor=0;RenderTiles();};
     tabs.Children.Add(b);
    }
    inkFilter=filter;
    ChooseLayer("Tetování");Btn("UndoLayer").Content="Smazat vše";UpdateInkTools();
   }
   void Hint(int count){
    Txt("ZoneHint").Text=count==0?"Žádné odpovídající tetování.":"Položky  "+count+"     ·     Vybráno  "+owner.inkSelection.Count+"     ·     Levým přidáš, pravým odebereš";
   }
   async Task InkTiles(CancellationToken token){
    foreach(Button tab in tabs.Children){
     bool selected=(string)tab.Content==inkFilter;
     tab.Background=selected?Paint(188,244,240):Paint(55,58,70);
     tab.Foreground=selected?Paint(32,22,49):Brushes.White;
    }
    var designs=Designs.IsValueCreated?Designs.Value:await Task.Run(()=>Designs.Value,token);
    token.ThrowIfCancellationRequested();
    string q=SearchKey(itemSearch.Text.Trim().Replace("0x","").Replace("0X",""));
    var items=designs.Where(m=>(inkFilter=="Vše"||m.Layers.Any(a=>a.Region==inkFilter)||
     inkFilter=="Delights 87"&&m.Club||inkFilter=="Vybrané"&&owner.inkSelection.ContainsValue(m))&&
     (q.Length==0||m.Search.Contains(q))).ToArray();
    int count=items.Length;
    Hint(count);
    var list=TilePage(items).ToArray();
    var cards=new Dictionary<Motif,Button>();
    var images=new Dictionary<Motif,Image>();
    foreach(var motif in list){
     var m=motif;
     var stack=new StackPanel{Width=76};
     var picture=new Image{Stretch=Stretch.Uniform,Height=66,Margin=new Thickness(3)};
     var tile=new Border{Background=Paint(230,219,210),CornerRadius=new CornerRadius(8),Child=picture};
     stack.Children.Add(tile);
     var label=new TextBlock{Text=m.Title,Foreground=Brushes.White,TextAlignment=TextAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis,Margin=new Thickness(0,5,0,0),FontSize=11};
     stack.Children.Add(label);
     var button=new Button{Content=stack,Padding=new Thickness(6),Margin=new Thickness(3),HorizontalContentAlignment=HorizontalAlignment.Stretch,Height=RowHeight-6,Tag=m.Id};
     button.Background=owner.inkSelection.ContainsValue(m)?Paint(106,73,125):Paint(53,58,68);
     button.ToolTip=m.Title+"  ·  "+m.Areas+"  ·  "+m.Id+"\nCtrl + pravý klik zkopíruje ID";
     Func<bool,Task> select=async add=>{
      if(!owner.ready||owner.request!=null){Txt("ZoneHint").Text="Počkej na načtení postavy.";return;}
      try{
       Txt("ZoneHint").Text="Načítám motiv…";
       await owner.SetInk(m,add);
       if(token.IsCancellationRequested)return;
       if(inkFilter=="Vybrané"){RenderTiles();return;}
       foreach(var pair in cards)pair.Value.Background=owner.inkSelection.ContainsValue(pair.Key)?Paint(106,73,125):Paint(53,58,68);
       Hint(count);
       if(owner.inkSelection.ContainsValue(m)&&!m.Layers.Any(a=>owner.inkSurfaces.Any(o=>o.Slot==a.Skin)))
        Txt("ZoneHint").Text="Tato postava nemá pro motiv dostupnou vrstvu kůže.";
      }catch(Exception ex){if(!token.IsCancellationRequested)Txt("ZoneHint").Text=ex.Message;}
     };
     button.Click+=async(s,e)=>await select(true);
     button.PreviewMouseRightButtonDown+=async(s,e)=>{
      e.Handled=true;
      if((System.Windows.Input.Keyboard.Modifiers&System.Windows.Input.ModifierKeys.Control)==0){
       await select(false);return;
      }
      try{Clipboard.SetText(m.Id);Txt("ZoneHint").Text="Zkopírováno  ·  "+m.Id;}
      catch(System.Runtime.InteropServices.COMException){Txt("ZoneHint").Text="Schránka je obsazená. ID "+m.Id;}
     };
     cards[m]=button;images[m]=picture;products.Children.Add(button);
    }
    var reader=owner.inkReader;
    {
     foreach(var m in list){
      token.ThrowIfCancellationRequested();
      try{
       var key=m.Layers.First().Texture;
       var thumb=Pictures.Cached(key)??await Task.Run(()=>reader.Load(key,256,token),token);
       token.ThrowIfCancellationRequested();
       images[m].Source=thumb;
      }catch(InvalidDataException ex){cards[m].ToolTip=ex.Message;cards[m].IsEnabled=false;Txt("ZoneHint").Text=ex.Message;}
     }
    }
   }
  }
 }
}
