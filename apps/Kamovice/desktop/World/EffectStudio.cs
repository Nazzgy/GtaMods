using System;
using System.IO;
using System.Linq;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Media3D;
using System.Windows.Threading;

sealed partial class WorldWorkspace {
 public Func<CancellationToken,Task<Tuple<string,Model3DGroup>>> EffectActor {get;set;}
 public Action ChangeActor {get;set;}
 public TextBox EffectSearch {get;private set;}
 void ShowEffects(){
  pages.Home();pages.Frame(false);
  var root=ViewResources.LoadView<UserControl>("Effects.xaml");
  var studio=new EffectStage(this,root);
  EffectSearch=(TextBox)root.FindName("Query");
  pages.Show(root,()=>{EffectSearch=null;studio.Close();},Section.Effects);
  studio.Start();
 }
 sealed class EffectStage {
  readonly WorldWorkspace owner;
  readonly UserControl root;
  readonly CancellationTokenSource life=new CancellationTokenSource();
  readonly DispatcherTimer timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(33)};
  readonly Stopwatch clock=new Stopwatch();
  readonly Grid stage;
  readonly Canvas canvas;
  readonly ComboBox families,anchor;
  readonly ListBox results;
  readonly Slider scale;
  readonly Image[] sprites=new Image[12];
  BitmapSource[] frames;
  Record[] records=new Record[0];
  Rect3D box;
  double height;
  Point custom=new Point(.5,.55);
  T Find<T>(string name) where T:class{return (T)root.FindName(name);}
  TextBlock Text(string name){return Find<TextBlock>(name);}
  Button Btn(string name){return Find<Button>(name);}
  public EffectStage(WorldWorkspace host,UserControl view){
   owner=host;root=view;stage=Find<Grid>("Stage");canvas=Find<Canvas>("Sprites");
   families=Find<ComboBox>("Families");anchor=Find<ComboBox>("Anchor");
   results=Find<ListBox>("Results");scale=Find<Slider>("Scale");box=Rect3D.Empty;
  }
  public void Start(){
   Btn("Catalog").Click+=(s,e)=>owner.OpenBrowser(true);
   Btn("Wardrobe").Click+=(s,e)=>owner.ChangeActor();
   anchor.ItemsSource=new[]{"U nohou","Pravá ruka","Levá ruka","Trup","Hlava","Vlastní bod"};
   anchor.SelectedIndex=0;
   for(int i=0;i<sprites.Length;i++){
    sprites[i]=new Image{Stretch=Stretch.Uniform};
    canvas.Children.Add(sprites[i]);
   }
   stage.SizeChanged+=(s,e)=>Frame();
   stage.MouseLeftButtonDown+=(s,e)=>{stage.CaptureMouse();Place(e.GetPosition(stage));};
   stage.MouseMove+=(s,e)=>{if(stage.IsMouseCaptured)Place(e.GetPosition(stage));};
   stage.MouseLeftButtonUp+=(s,e)=>stage.ReleaseMouseCapture();
   anchor.SelectionChanged+=(s,e)=>Draw();
   scale.ValueChanged+=(s,e)=>Draw();
   timer.Tick+=(s,e)=>Draw();
   Btn("Play").Click+=(s,e)=>Play(!clock.IsRunning);
   Btn("Reset").Click+=(s,e)=>{clock.Reset();Play(true);};
   families.SelectionChanged+=(s,e)=>Filter();
   owner.EffectSearch.TextChanged+=(s,e)=>Filter();
   results.SelectionChanged+=(s,e)=>Select(results.SelectedItem as Record);
   Play(false);
   LoadActor(life.Token);
   LoadEffects(life.Token);
  }
  public void Close(){timer.Stop();clock.Stop();life.Cancel();life.Dispose();}
  async void LoadActor(CancellationToken token){
   try{
    var model=await owner.EffectActor(token);
    if(token.IsCancellationRequested)return;
    var view=Find<Viewport3D>("ActorView");
    var lights=new Model3DGroup();
    lights.Children.Add(new AmbientLight(Color.FromRgb(88,83,100)));
    lights.Children.Add(new DirectionalLight(Color.FromRgb(208,194,182),new Vector3D(.78,1,-.83)));
    lights.Children.Add(new DirectionalLight(Color.FromRgb(130,192,218),new Vector3D(-.6,-1,-.5)));
    lights.Children.Add(new DirectionalLight(Color.FromRgb(90,78,109),new Vector3D(-1,.8,-.25)));
    view.Children.Add(new ModelVisual3D{Content=lights});
    view.Children.Add(new ModelVisual3D{Content=model.Item2});
    box=model.Item2.Bounds;
    Text("Actor").Text=model.Item1+"    /    Kliknutím umístíš efekt";
    Frame();
   }catch(Exception e){if(!token.IsCancellationRequested)Text("Actor").Text="Postava se nenačetla. "+e.Message;}
  }
  async void LoadEffects(CancellationToken token){
   try{
    var rows=await owner.ReadIndex(true,token);
    if(token.IsCancellationRequested)return;
    records=rows.Where(r=>r.Pictures!=null&&r.Pictures.Length>0).ToArray();
    families.ItemsSource=new[]{"Všechny kategorie"}.Concat(records.Select(r=>r.Family).Distinct().OrderBy(x=>x)).ToArray();
    families.SelectedIndex=0;
   }catch(Exception e){if(!token.IsCancellationRequested)Text("Count").Text=e.Message;}
  }
  void Filter(){
   var terms=owner.EffectSearch.Text.Split(new[]{' ','_'},StringSplitOptions.RemoveEmptyEntries);
   var rows=records.Where(r=>(families.SelectedIndex<=0||r.Family==(string)families.SelectedItem)
    &&terms.All(t=>(r.Name+" "+r.Family).IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0))
    .OrderByDescending(r=>r.Name=="light_flame_fire_campfire").ThenBy(r=>r.Title).ToArray();
   Text("Count").Text=records.Length==0?"Chybí textury. Otevři katalog.":rows.Length==0?"Zkus jiný název nebo kategorii.":"S náhledem   "+rows.Length+"   /   "+records.Length;
   results.ItemsSource=rows;
   if(rows.Length>0){results.SelectedIndex=0;results.ScrollIntoView(rows[0]);}
   else Select(null);
  }
  void Select(Record row){
   var strip=Find<WrapPanel>("Textures");strip.Children.Clear();
   Play(false);clock.Reset();
   Text("Message").Text="";
   Text("Title").Text=row==null?"Vyber efekt":row.Title;
   Text("Title").ToolTip=row==null?null:row.Name;
   frames=null;
   foreach(var sprite in sprites)sprite.Source=null;
   Play(false);
   if(row==null)return;
   foreach(var file in row.Pictures){
    try{
     var bitmap=new BitmapImage();
     bitmap.BeginInit();bitmap.CacheOption=BitmapCacheOption.OnLoad;
     bitmap.UriSource=new Uri(file,UriKind.Absolute);bitmap.EndInit();bitmap.Freeze();
     var sequence=PrepareSprites(bitmap,file);
     var image=sequence[sequence.Length/2];
     var button=new Button{Content=new Image{Source=image,Width=41,Height=34},Padding=new Thickness(4),ToolTip="Textura "+(strip.Children.Count+1)};
     strip.Children.Add(button);
     button.Click+=(s,e)=>UseTexture(strip,button,sequence);
     if(strip.Children.Count==1||sequence.Length>1&&frames.Length==1)UseTexture(strip,button,sequence);
    }catch(IOException){continue;}catch(NotSupportedException){continue;}catch(FileFormatException){continue;}
   }
   if(strip.Children.Count==0)Text("Message").Text="Textury nelze přečíst. Vyber jiný efekt.";
  }
  // The index normally includes a representative frame. Two portrait
  // layouts used by flame effects are still full sheets in that cache.
  static BitmapSource[] PrepareSprites(BitmapSource bitmap,string file){
   var fields=Path.GetFileNameWithoutExtension(file).Split('-');
   if(fields.Length!=4||fields[1]!="5"&&fields[1]!="6")return new[]{bitmap};
   int w=bitmap.PixelWidth,h=bitmap.PixelHeight;
   int columns=fields[1]!="6"?1:fields[2]=="64"&&w==2*h?16:fields[2]=="32"&&w==512&&h==512?8:1;
   if(w>2048||h>2048)return new[]{bitmap};
   var converted=new FormatConvertedBitmap(bitmap,PixelFormats.Bgra32,null,0);
   var pixels=new byte[checked(w*h*4)];converted.CopyPixels(pixels,w*4,0);
   // Additive textures use black for empty space. Ramp textures retain
   // the intensity mask in alpha, which is faint with source-over blending.
   for(int i=0;i<pixels.Length;i+=4){
    int a=pixels[i+3];
    if(fields[1]=="5"){
     int peak=Math.Max(pixels[i],Math.Max(pixels[i+1],pixels[i+2]));
     if(peak>0)for(int c=0;c<3;c++)pixels[i+c]=(byte)(pixels[i+c]*255/peak);
     a=a*peak/255;
    }else if(fields[3]!="0000000000000000")a=Math.Min(255,a*3);
    pixels[i+3]=(byte)a;
   }
   var sprite=BitmapSource.Create(w,h,96,96,PixelFormats.Bgra32,null,pixels,w*4);
   sprite.Freeze();
   if(columns==1||w%columns!=0||h%4!=0)return new[]{sprite};
   var result=new BitmapSource[columns*4];
   for(int i=0;i<result.Length;i++){
    result[i]=new CroppedBitmap(sprite,new Int32Rect(i%columns*w/columns,i/columns*h/4,w/columns,h/4));
    result[i].Freeze();
   }
   return result;
  }
  void UseTexture(WrapPanel panel,Button button,BitmapSource[] sequence){
   frames=sequence;
   foreach(Button b in panel.Children)b.Background=b==button?ViewResources.Tide:ViewResources.Slate;
   foreach(var sprite in sprites)sprite.Source=frames[0];
   clock.Reset();Play(true);
  }
  void Play(bool play){
   bool ready=sprites[0].Source!=null;
   Btn("Play").IsEnabled=Btn("Reset").IsEnabled=ready;
   if(play&&ready){clock.Start();timer.Start();}else{timer.Stop();clock.Stop();}
   Btn("Play").Content=clock.IsRunning?"Pauza":"Přehrát";Draw();
  }
  void Frame(){
   double w=stage.ActualWidth,h=stage.ActualHeight;
   if(w<1||h<1)return;
   height=.88*h;
   if(!box.IsEmpty){
    var center=new Point3D(box.X+box.SizeX/2,box.Y+box.SizeY/2,box.Z+box.SizeZ/2);
    var width=Math.Max(box.SizeX*1.35,box.SizeZ*w/height);
    height=box.SizeZ*w/width;
    Find<Viewport3D>("ActorView").Camera=new OrthographicCamera(center+new Vector3D(0,-5,0),new Vector3D(0,1,0),new Vector3D(0,0,1),width);
   }
   Find<FrameworkElement>("Floor").Margin=new Thickness(0,0,0,(h-height)/2-20);
   Draw();
  }
  void Place(Point p){
   if(height<1)return;
   custom=new Point((p.X-stage.ActualWidth/2)/height,(p.Y-stage.ActualHeight/2)/height);
   anchor.SelectedIndex=5;Draw();
  }
  // The index contains representative sprites, not the engine's particle curves.
  void Draw(){
   var row=results.SelectedItem as Record;
   if(row==null||height<1||sprites[0].Source==null)return;
   var pos=anchor.SelectedIndex;
   double hand=box.IsEmpty?.31:.46*box.SizeX/box.SizeZ;
   double x=stage.ActualWidth/2+height*(pos==1?-hand:pos==2?hand:pos==5?custom.X:0);
   double y=stage.ActualHeight/2+height*(pos==0?.48:pos==3?-.17:pos==4?-.42:pos==5?custom.Y:-.095);
   double radius=height*.19*scale.Value;
   bool falling=row.Family=="Voda a déšť",floaty=row.Family=="Kouř a pára";
   bool burst=row.Family=="Jiskry a záblesky"||row.Family=="Prach a úlomky"||row.Family=="Zbraně a zásahy";
   double now=clock.Elapsed.TotalSeconds/Math.Max(.45,Math.Min(3,row.Seconds));
   for(int i=0;i<sprites.Length;i++){
    double t=(now+i*.618)%1,angle=i*2.4;
    double dx=Math.Cos(angle)*(.24+t*(burst?.95:.2));
    double dy=burst?Math.Sin(angle)*t+.55*t*t:falling?t*t-.65:-t*.98;
    if(pos==0&&falling)dy-=.35;
    double size=radius*(burst?.26:floaty?.75+t*.82:1-t*.58);
    var s=sprites[i];
    if(frames.Length>1){
     s.Source=frames[(int)(t*frames.Length)];
     dx=.78*Math.Cos(angle);dy=-.27-.13*t;size=radius*1.35;
    }
    s.Width=s.Height=size;s.Opacity=Math.Sin(t*Math.PI)*(floaty?.38:.86);
    Canvas.SetLeft(s,x+radius*dx-size/2);Canvas.SetTop(s,y+radius*dy-size/2);
   }
  }
 }
}
