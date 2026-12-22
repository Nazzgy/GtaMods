using System;
using System.IO;
using System.Linq;
using System.Diagnostics;
using System.Collections.Generic;
using System.Globalization;
using System.Web.Script.Serialization;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using Ellipse=System.Windows.Shapes.Ellipse;
using System.Windows.Threading;

sealed partial class WorldWorkspace {
 readonly PageHost pages;
 readonly StudioPaths paths;
 readonly LibrarySession library;
 AtlasPanel atlas;
 public WorldWorkspace(PageHost pages,StudioPaths paths,LibrarySession library){
  if(pages==null)throw new ArgumentNullException("pages");
  if(paths==null)throw new ArgumentNullException("paths");
  if(library==null)throw new ArgumentNullException("library");
  this.pages=pages;this.paths=paths;this.library=library;
 }
 // Validate the combined ABI before any workspace calls into the native viewer.
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]
 static extern IntPtr LoadLibraryEx(string path,IntPtr file,uint flags);
 [DllImport("kernel32.dll",ExactSpelling=true,CharSet=CharSet.Ansi)]
 static extern IntPtr GetProcAddress(IntPtr module,string symbol);
 [DllImport("kernel32.dll")] static extern bool FreeLibrary(IntPtr module);
 static readonly Lazy<bool> atlasBindings=new Lazy<bool>(CheckAtlasBindings);
 static bool CheckAtlasBindings(){
  string path=Path.Combine(StudioPaths.Root,"motion_atlas.dll");
  if(!File.Exists(path))return false;
  const uint searchDllDirectory=0x100,searchSystem32=0x800;
  var module=LoadLibraryEx(path,IntPtr.Zero,searchDllDirectory|searchSystem32);
  if(module==IntPtr.Zero)return false;
  foreach(string symbol in new[]{"atlas_run","atlas_visible","atlas_center","atlas_applied",
    "atlas_interiors","atlas_interiors_visible","atlas_unsaved","atlas_opal","atlas_adjust","atlas_readout","atlas_workspace","atlas_particles"}){
   if(GetProcAddress(module,symbol)==IntPtr.Zero){FreeLibrary(module);return false;}
  }
  // Keep the validated module loaded for the lifetime of the WPF and Atlas threads.
  return true;
 }
 static bool AtlasAvailable(){return atlasBindings.Value;}
 bool RequireAtlas(){
  if(AtlasAvailable())return true;
  if(Environment.GetCommandLineArgs().Contains("--atlas-check"))Application.Current.Shutdown(1);
  else ViewResources.OpalNotice(pages.Window,"Chybí kompatibilní motion_atlas.dll. Použij Kamovice.exe a motion_atlas.dll ze stejného sestavení.","Svět");
  return false;
 }
 void EnsureAtlasPanel(){
  if(atlas!=null)return;
  atlas=new AtlasPanel(this);
  pages.Window.Closing+=(sender,args)=>{
   if(!args.Cancel && atlas.Unsaved() && MessageBox.Show(pages.Window,"Zavřít Kamovice a zahodit neuložené změny interiéru?",
       "Kamovice",MessageBoxButton.YesNo,MessageBoxImage.Warning,MessageBoxResult.No)!=MessageBoxResult.Yes)args.Cancel=true;
  };
  pages.Window.Closed+=(sender,args)=>atlas.Shutdown();
 }
 public void OpenLanding(){
  EnsureAtlasPanel();
  if(pages.Current!=atlas)pages.Show(atlas,atlas.Release,Section.Projects,true);
  else pages.Highlight(Section.Projects);
  atlas.Landing();
 }
 public void OpenWorkspace(bool editor){
  if(!RequireAtlas())return;
  EnsureAtlasPanel();
  pages.Show(atlas,atlas.Release,Section.World,true);
  if(editor)atlas.Editor();else atlas.Workspace(false);
  atlas.Begin();
 }
 public bool TogglePrint(){return atlas!=null&&pages.Current==atlas&&atlas.TogglePrint();}
 public TextBox SearchBox(){return atlas!=null&&pages.Current==atlas?atlas.SearchBox():null;}
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_run(IntPtr parent);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_visible(int show);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_center(uint id,float x,float y,float z);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern uint atlas_applied();
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_interiors(int open);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_unsaved();
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_interiors_visible();
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_workspace(int files);
 sealed class AtlasHost:HwndHost {
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr parent,uint cmd);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr CreateWindowEx(int ex,string cls,string text,int style,int x,int y,int width,int height,IntPtr parent,IntPtr menu,IntPtr instance,IntPtr param);
  [DllImport("user32.dll")] static extern bool DestroyWindow(IntPtr h);

  [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);

  [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out RECT bounds);

  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);

  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int width,int height,uint flags);

  [StructLayout(LayoutKind.Sequential)] struct RECT {public int left,top,right,bottom;}
  [DllImport("user32.dll")] static extern IntPtr SetFocus(IntPtr window);
  [DllImport("user32.dll")] static extern IntPtr GetFocus();
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h,uint flags);
  [DllImport("user32.dll")] static extern bool IsChild(IntPtr parent,IntPtr h);
  public void FocusEditor(){
   if(!Attached||GetForegroundWindow()!=GetAncestor(box,2))return;
   var current=GetFocus();
   if(current!=child&&!IsChild(child,current))SetFocus(child);
  }
  // The embedded editor has a separate message loop. Give its window native
  // keyboard focus on a click, without taking it from the sidebar on hover.
  protected override IntPtr WndProc(IntPtr hwnd,int msg,IntPtr wParam,IntPtr lParam,ref bool handled){
   const int WM_PARENTNOTIFY=0x210,WM_SETCURSOR=0x20;
   int mouse=msg==WM_PARENTNOTIFY?(int)(wParam.ToInt64()&65535):
             msg==WM_SETCURSOR?(int)((lParam.ToInt64()>>16)&65535):0;
   if(mouse==0x201||mouse==0x204||mouse==0x207)
    Dispatcher.BeginInvoke(DispatcherPriority.Input,new Action(FocusEditor));
   return base.WndProc(hwnd,msg,wParam,lParam,ref handled);
  }
  IntPtr box,child;
  public IntPtr Container {get{return box;}}
  public bool Attached {get{return child!=IntPtr.Zero&&IsWindow(child)&&GetParent(child)==box;}}
  protected override HandleRef BuildWindowCore(HandleRef parent){
   box=CreateWindowEx(0,"STATIC","",0x56000000,0,0,1,1,parent.Handle,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero);
   return new HandleRef(this,box);
  }
  protected override void DestroyWindowCore(HandleRef handle){DestroyWindow(handle.Handle);box=IntPtr.Zero;}
  public bool Resize(){
   if(box==IntPtr.Zero)return false;
   bool first=!Attached;
   if(first)child=GetWindow(box,5);
   RECT b,r;if(!Attached||!GetClientRect(box,out b)||b.right<2||b.bottom<2||!GetClientRect(child,out r))return false;
   if(first||r.right!=b.right||r.bottom!=b.bottom)SetWindowPos(child,IntPtr.Zero,0,0,b.right,b.bottom,0x4014);
   if(!IsWindowVisible(child))return false;
   if(first)FocusEditor();
   return true;
  }
 }
 public class AtlasPoint {
  public string Name {get;set;} public int Room {get;set;}
  public double X {get;set;} public double Y {get;set;} public double Z {get;set;}
  public string XYZ {get{return String.Format(CultureInfo.InvariantCulture,"{0:0.000}, {1:0.000}, {2:0.000}",X,Y,Z);}}
  public override string ToString(){return Name;}
 }
 public class AtlasSite:AtlasPoint {public int InteriorId {get;set;} public string Layout {get;set;} public List<AtlasPoint> Objects {get;set;}}
 sealed class AtlasPanel:UserControl {
  readonly WorldWorkspace workspace;
  readonly AtlasHost host=new AtlasHost();
  readonly DispatcherTimer timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(300)};
  readonly TextBlock status=new TextBlock{VerticalAlignment=VerticalAlignment.Center,Foreground=Brushes.LightGray};
  readonly ComboBox sites=new ComboBox{Margin=new Thickness(0,6,0,8)};
  readonly TextBox query=new TextBox{Padding=new Thickness(6),ToolTip="Hledat název objektu"};
  readonly ListBox results=new ListBox{Margin=new Thickness(0,8,0,0),Background=Brushes.Transparent,Foreground=Brushes.White,BorderThickness=new Thickness(0)};
  readonly Canvas plot=new Canvas{Height=180,Background=new SolidColorBrush(Color.FromRgb(38,25,63)),ClipToBounds=true};
  readonly TextBlock coords=new TextBlock{Margin=new Thickness(0,8,0,6),Foreground=Brushes.PaleTurquoise};

  readonly StackPanel controls=new StackPanel();
  readonly DockPanel side=new DockPanel{Width=280,Margin=new Thickness(10)};
  readonly string profile=Path.Combine(StudioPaths.Root,"Local","Atlas");
  bool started,ready,editing;
  readonly Button interiors;
  volatile string ended;
  uint pending,serial;
  string targetXYZ;
  DateTime requested;
  DateTime checkDeadline=DateTime.UtcNow.AddMinutes(4);
  int checkStep;
  bool checking=Environment.GetCommandLineArgs().Contains("--atlas-check");
  static Button AddButton(Panel panel,string title,Action click){
   var b=new Button{Content=title,Margin=new Thickness(3),Padding=new Thickness(10,6,10,6),Background=new SolidColorBrush(Color.FromRgb(81,55,108)),Foreground=Brushes.White,BorderThickness=new Thickness(0)};
   b.ToolTip=title.StartsWith("Přejít")?"Přesunout kameru do vybraného interiéru":
    title.Contains("Projekty")?"Zpět na přehled projektů":
    title=="Kopírovat XYZ"?"Zkopírovat souřadnice do schránky":
    title=="Střed místa"?"Zaměřit kameru na střed vybraného místa":
    title=="Moje místa"?"Zobrazit uložené polohy":
    title=="Interiéry"?"Vyhledat interiér podle názvu nebo ID":"Zobrazit nebo skrýt panel interiérů";
   b.Click+=(s,e)=>click();panel.Children.Add(b);return b;
  }
  [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_opal(int enabled);
  [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_adjust(uint speed,uint hour);
  [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern uint atlas_readout();
  [DllImport("gdi32.dll")] static extern IntPtr CreateRoundRectRgn(int x,int y,int r,int b,int w,int h);
  [DllImport("gdi32.dll")] static extern int CombineRgn(IntPtr dest,IntPtr a,IntPtr b,int op);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr item);
  [DllImport("user32.dll")] static extern int SetWindowRgn(IntPtr hwnd,IntPtr region,bool repaint);
  Grid surface;
  DockPanel tools;
  Border oldBar;
  Border leftCard,rightCard,bottomCard;
  TextBox quick;
  ListBox shortList;
  TextBlock locationName,locationId,locationXYZ,placeType,speedText;
  Slider speed;
  bool compact,syncing;

  string lastClip;
  // The native viewport covers WPF. Reveal only opaque logo spans when its layout changes.
  bool RevealLogo(IntPtr region,int[] cut){
   int width=cut[2]-cut[0]-1,height=cut[3]-cut[1]-1;
   if(width<1||height<1)return true;
   var logo=workspace.pages.Logo;
   var bitmap=new System.Windows.Media.Imaging.RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32);
   var visual=new DrawingVisual();
   using(var dc=visual.RenderOpen()){
    dc.DrawRectangle(new VisualBrush(logo){AutoLayoutContent=false},null,new Rect(0,0,width,height));
   }
   bitmap.Render(visual);
   var pixels=new byte[width*height*4];bitmap.CopyPixels(pixels,width*4,0);
   var span=CreateRoundRectRgn(0,0,1,1,0,0);
   if(span==IntPtr.Zero)return false;
   try{
    for(int y=0;y<height;y++){
     int start=-1;
     for(int x=0;x<=width;x++){
      if(x<width&&pixels[4*(width*y+x)+3]>=100){if(start<0)start=x;continue;}
      if(start<0)continue;
      if(!SetRectRgn(span,cut[0]+start,cut[1]+y,cut[0]+x,cut[1]+y+1)||CombineRgn(region,region,span,4)==0)return false;
      start=-1;
     }
    }
    return true;
   }finally{DeleteObject(span);}
  }
  [DllImport("gdi32.dll")] static extern bool SetRectRgn(IntPtr region,int left,int top,int right,int bottom);
  void Cutouts(){
   if(host.Container==IntPtr.Zero||!IsVisible||!host.IsVisible||host.ActualWidth<10)return;
   var source=PresentationSource.FromVisual(host);if(source==null)return;
   var matrix=source.CompositionTarget.TransformToDevice;
   double scale=matrix.M11;
   int width=(int)Math.Ceiling(host.ActualWidth*scale),height=(int)Math.Ceiling(host.ActualHeight*scale);
   var holes=new List<int[]>();int diameter=compact?0:(int)Math.Round(40*scale);string key=host.Container+" "+width+" "+height+" "+diameter;
   if(compact)foreach(var panel in workspace.pages.HeaderOverlays.Concat(new FrameworkElement[]{leftCard,rightCard,bottomCard})){
    if(!panel.IsVisible||panel.ActualWidth<1)continue;
    var origin=panel.TranslatePoint(new Point(),host);var far=panel.TranslatePoint(new Point(panel.ActualWidth,panel.ActualHeight),host);
    int radius=(int)(Math.Min(60,panel.ActualHeight)*scale*(far.Y-origin.Y)/panel.ActualHeight);
    var cut=new[]{(int)Math.Round(origin.X*scale),(int)Math.Round(origin.Y*scale),(int)Math.Round(far.X*scale)+1,(int)Math.Round(far.Y*scale)+1,radius};
    if(panel==workspace.pages.Logo)cut[4]=-1;holes.Add(cut);key+=":"+string.Join(",",cut);
   }
   if(lastClip==key)return;
   var region=CreateRoundRectRgn(0,0,width+1,height+1,diameter,diameter);
   if(region==IntPtr.Zero)return;
   try{
    foreach(var cut in holes){
     if(cut[4]==-1){if(!RevealLogo(region,cut))return;continue;}
     var part=CreateRoundRectRgn(cut[0],cut[1],cut[2],cut[3],cut[4],cut[4]);
     if(part==IntPtr.Zero)return;
     try{if(CombineRgn(region,region,part,4)==0)return;}finally{DeleteObject(part);}
    }
    // Windows takes ownership only after a successful SetWindowRgn.
    if(SetWindowRgn(host.Container,region,true)!=0){region=IntPtr.Zero;lastClip=key;}
   }finally{if(region!=IntPtr.Zero)DeleteObject(region);}
  }
  Border FloatCard(UIElement child,double width,HorizontalAlignment x,VerticalAlignment y,Thickness pad){
   var box=new Border{Child=child,Width=width,HorizontalAlignment=x,VerticalAlignment=y,CornerRadius=new CornerRadius(30),Background=new SolidColorBrush(Color.FromArgb(242,38,27,60)),BorderThickness=new Thickness(1),BorderBrush=new SolidColorBrush(Color.FromArgb(83,255,255,255)),Padding=pad};
   surface.Children.Add(box);return box;
  }
  Border print;
  bool landing,bigPrint;
  AtlasPoint waiting;
  void PrintCard(){
   var path=Path.Combine(profile,"Leonida","0-0-0.jpg");
   if(!File.Exists(path))path=Path.Combine(StudioPaths.Root,"Library","Leonida.jpg");
   var map=new ImageBrush{Stretch=Stretch.UniformToFill};
   if(File.Exists(path))map.ImageSource=new System.Windows.Media.Imaging.BitmapImage(new Uri(path));
   print=new Border{Width=189,Height=216,CornerRadius=new CornerRadius(31),Background=map,BorderThickness=new Thickness(2),BorderBrush=new SolidColorBrush(Color.FromArgb(110,255,255,255)),HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Bottom,Margin=new Thickness(20,0,0,16),Cursor=System.Windows.Input.Cursors.Hand,ToolTip="Kliknutí přemístí kameru  ·  V zvětší mapu",Visibility=Visibility.Collapsed};
   var layer=new Grid();
   var marker=new TextBlock{Text="◉",FontSize=22,Foreground=Brushes.White,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(47,0,0,12)};
   layer.Children.Add(marker);
   var key=new Button{Content="V",ToolTip="Zvětšit mapu Leonidy (V)",Background=ViewResources.Glass(),Margin=new Thickness(0,0,10,9),Padding=new Thickness(10,5,10,5),HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Bottom};
   key.Click+=(s,e)=>TogglePrint();layer.Children.Add(key);print.Child=layer;surface.Children.Add(print);
   print.MouseLeftButtonDown+=(s,e)=>{
    var at=e.GetPosition(print);
    double scale=Math.Max(print.ActualWidth/2688,print.ActualHeight/3751);
    double x=((at.X-print.ActualWidth/2)/scale+1344-2021)/.1878;
    double y=((at.Y-print.ActualHeight/2)/scale+1875.5-2024)/-.1878;
    StartAt(new AtlasPoint{X=x,Y=y,Z=150});
   };
  }
  public bool TogglePrint(){
   if(!landing)return false;
   bigPrint=!bigPrint;
   print.Height=bigPrint?Math.Max(200,(surface.ActualHeight-112)/((ScaleTransform)print.LayoutTransform).ScaleY):216;
   print.Width=bigPrint?print.Height*2688/3751:189;
   print.HorizontalAlignment=bigPrint?HorizontalAlignment.Center:HorizontalAlignment.Left;
   bottomCard.Visibility=bigPrint?Visibility.Collapsed:Visibility.Visible;
   return true;
  }
  bool browsing;
  public void Landing(){
   if(editing)EditInterior(false);
   browsing=false;
   if(started&&ended==null)atlas_visible(0);
   timer.Stop();landing=true;waiting=null;compact=true;workspace.pages.Frame(true);
   tools.Visibility=Visibility.Collapsed;Background=Brushes.Transparent;
   leftCard.Visibility=rightCard.Visibility=bottomCard.Visibility=print.Visibility=Visibility.Visible;
   if(bigPrint)TogglePrint();LayoutFloat();
  }
  void StartAt(AtlasPoint point){
   if(landing){
    if(!workspace.RequireAtlas())return;
    waiting=point;Workspace(false);Begin();
    atlas_adjust((uint)Math.Round(speed.Value*10),0);
   }else MoveTo(point);
  }
  void BuildFloat(){
   var list=new DockPanel();
   var title=new TextBlock{Text="Interiéry",FontFamily=new FontFamily("Georgia"),FontSize=27,Margin=new Thickness(0,0,0,15)};
   DockPanel.SetDock(title,Dock.Top);list.Children.Add(title);
   shortList=new ListBox{Background=Brushes.Transparent,BorderThickness=new Thickness(0),Foreground=Brushes.White,FontSize=14,FontWeight=FontWeights.SemiBold};
   ScrollViewer.SetVerticalScrollBarVisibility(shortList,ScrollBarVisibility.Hidden);ScrollViewer.SetHorizontalScrollBarVisibility(shortList,ScrollBarVisibility.Disabled);
   shortList.ItemTemplate=(DataTemplate)System.Windows.Markup.XamlReader.Parse(@"<DataTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><DockPanel Height='32'><TextBlock DockPanel.Dock='Left' FontFamily='Segoe MDL2 Assets' VerticalAlignment='Center' Foreground='#BFFFF4' Margin='0,0,10,0'>&#xE774;</TextBlock><TextBlock DockPanel.Dock='Right' VerticalAlignment='Center'>›</TextBlock><TextBlock Text='{Binding ShortTitle}' VerticalAlignment='Center' TextTrimming='CharacterEllipsis' ToolTip='{Binding Meta}'/></DockPanel></DataTemplate>");
   list.Children.Add(shortList);leftCard=FloatCard(list,258,HorizontalAlignment.Left,VerticalAlignment.Top,new Thickness(19));
   shortList.SelectionChanged+=(s,e)=>UpdateCard();
   shortList.MouseDoubleClick+=(s,e)=>{if(ItemsControl.ContainerFromElement(shortList,e.OriginalSource as DependencyObject)!=null)Travel();};
   var details=new StackPanel();
   placeType=new TextBlock{FontFamily=new FontFamily("Consolas"),FontSize=13,FontWeight=FontWeights.Bold,Foreground=Brushes.PaleTurquoise};
   locationName=new TextBlock{FontFamily=new FontFamily("Georgia"),FontSize=26,Margin=new Thickness(0,9,0,7),TextTrimming=TextTrimming.CharacterEllipsis};
   locationId=new TextBlock{Foreground=Brushes.Lavender};
   locationXYZ=new TextBlock{Margin=new Thickness(0,25,0,25),FontSize=14,FontFamily=new FontFamily("Consolas")};
   details.Children.Add(placeType);details.Children.Add(locationName);details.Children.Add(locationId);details.Children.Add(locationXYZ);
   var line=new DockPanel();speedText=new TextBlock{Foreground=Brushes.Lavender};DockPanel.SetDock(speedText,Dock.Right);line.Children.Add(speedText);line.Children.Add(new TextBlock{Text="Rychlost",FontWeight=FontWeights.SemiBold});details.Children.Add(line);
   speed=new Slider{Minimum=.1,Maximum=7,Value=4,Margin=new Thickness(0,5,0,8),IsMoveToPointEnabled=true};
   speed.ValueChanged+=(s,e)=>{speedText.Text=speed.Value.ToString("0.#")+" m/s";if(!syncing&&!landing)atlas_adjust((uint)Math.Round(speed.Value*10),0);};
   speedText.Text="4 m/s";details.Children.Add(speed);
   var go=AddButton(details,"Přejít dovnitř     →",Travel);go.Background=ViewResources.Tide;go.Foreground=ViewResources.Ink;go.FontSize=15;go.Height=44;go.Margin=new Thickness(0);
   var edit=AddButton(details,"Upravit vybavení",()=>{
    if(!workspace.RequireAtlas())return;
    if(landing)waiting=shortList.SelectedItem as Entry;
    Editor();Begin();EditInterior(true);
   });
   edit.ToolTip="Otevřít editor vybavení interiéru a export VISE";
   edit.Margin=new Thickness(0,7,0,0);
   rightCard=FloatCard(details,286,HorizontalAlignment.Right,VerticalAlignment.Bottom,new Thickness(21,26,21,24));
   var row=new DockPanel();
   var key=new TextBlock{Text="Ctrl K",Foreground=Brushes.Lavender,VerticalAlignment=VerticalAlignment.Center};
   DockPanel.SetDock(key,Dock.Right);row.Children.Add(key);
   row.Children.Add(new TextBlock{Text="\uE721",FontFamily=new FontFamily("Segoe MDL2 Assets"),FontSize=17,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,10,0)});
   var slot=new Grid();
   quick=new TextBox{FontSize=15,Padding=new Thickness(6),Background=Brushes.Transparent,BorderBrush=Brushes.Transparent};
   var hint=new TextBlock{Text="Hledat interiér, místo nebo ID",Margin=new Thickness(7,0,0,0),VerticalAlignment=VerticalAlignment.Center,IsHitTestVisible=false,FontSize=14};
   slot.Children.Add(quick);slot.Children.Add(hint);row.Children.Add(slot);
   bottomCard=FloatCard(row,570,HorizontalAlignment.Center,VerticalAlignment.Bottom,new Thickness(19,9,19,9));bottomCard.Margin=new Thickness(0,0,0,16);
   quick.TextChanged+=(s,e)=>{hint.Visibility=quick.Text==""?Visibility.Visible:Visibility.Collapsed;FilterQuick();};
   quick.PreviewKeyDown+=(s,e)=>{if(e.Key==System.Windows.Input.Key.Enter){Travel();e.Handled=true;}else if(e.Key==System.Windows.Input.Key.Down){shortList.Focus();e.Handled=true;}};
   surface.SizeChanged+=(s,e)=>LayoutFloat();
   host.IsVisibleChanged+=(s,e)=>Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(Cutouts));host.SizeChanged+=(s,e)=>Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(Cutouts));
   PrintCard();FilterQuick();
  }
  void LayoutFloat(){
   double z=Math.Max(.78,Math.Min(1.6,Math.Min(surface.ActualWidth/1360,surface.ActualHeight/800)));
   foreach(var panel in new[]{leftCard,rightCard,bottomCard,print})panel.LayoutTransform=new ScaleTransform(z,z);
   double h=surface.ActualHeight/z;
   leftCard.Margin=new Thickness(20,Math.Max(94,Math.Min(140,h*.18)),0,0);
   leftCard.Height=Math.Min(322,Math.Max(180,h*.72-leftCard.Margin.Top-33));
   rightCard.Margin=new Thickness(0,0,20,Math.Max(85,Math.Min(140,h*.16)));
   bottomCard.Width=Math.Min(570,Math.Max(340,surface.ActualWidth/z-630));
  }
  void FilterQuick(){
   string q=Fold(quick.Text.Trim());if(q.StartsWith("id "))q=q.Substring(3).Trim();
   if(q.StartsWith("0x"))q=q.Substring(2);
   var words=q.Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
   string[] ids={"574209","88321","375297","132865","114433","645889"};
   var data=catalog.Where(a=>words.All(word=>a.Alias.Contains(word))).OrderBy(a=>a.LocalId==q&&q!=""?-1:Array.IndexOf(ids,a.LocalId)>=0?Array.IndexOf(ids,a.LocalId):a.Group=="Moje místa"?7:8).ThenBy(a=>a.Title).ToList();
   shortList.ItemsSource=data;
   if(data.Count>0){shortList.SelectedIndex=0;shortList.ScrollIntoView(data[0]);}
   UpdateCard();
  }
  void UpdateCard(){
   var a=shortList.SelectedItem as Entry;
   placeType.Text="INTERIÉR  /  "+(a==null?"HLEDÁNÍ":Fold(a.Title)=="mala garaz"?"GARÁŽ":a.Group.ToUpperInvariant());
   locationName.Text=a==null?"Bez výsledků":a.Title;locationName.ToolTip=locationName.Text;
   locationId.Text=a==null?"Zkus název nebo ID":a.LocalId==""?"ID nezjištěno":"ID "+a.LocalId;
   locationXYZ.Text=a==null?"":a.XYZ.Replace(", ","   ");
  }
  void Travel(){var a=shortList.SelectedItem as Entry;if(a!=null)StartAt(a);}
  void SyncFloat(){
   uint v=atlas_readout();bool big=(v&(1u<<29))!=0;
   var vis=big?Visibility.Collapsed:Visibility.Visible;
   workspace.pages.SetHeaderVisible(!big);
   leftCard.Visibility=rightCard.Visibility=bottomCard.Visibility=vis;
   if((v&65535)>0){

    double ms=(v&65535)/10.0;syncing=true;speed.Maximum=Math.Max(7,ms);speed.Value=ms;syncing=false;
   }
   if((v&(1u<<30))!=0&&!big){quick.Focus();quick.SelectAll();}
   Cutouts();
  }
  void FloatMode(bool on){
   landing=false;print.Visibility=Visibility.Collapsed;tools.Visibility=Visibility.Visible;Background=on?ViewResources.Glass():Brushes.Transparent;
   compact=on;atlas_opal(on?1:0);workspace.pages.Frame(on);
   oldBar.Visibility=on?Visibility.Collapsed:Visibility.Visible;
   leftCard.Visibility=rightCard.Visibility=bottomCard.Visibility=on?Visibility.Visible:Visibility.Collapsed;
   if(on){
    sideBox.Visibility=Visibility.Collapsed;
    LayoutFloat();Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(Cutouts));
   }else{
    lastClip=null;Dispatcher.BeginInvoke(DispatcherPriority.Loaded,new Action(Cutouts));
    sideBox.Visibility=Visibility.Visible;
   }
  }

  Border sideBox;
  Action<bool> selectSearch;
  public TextBox SearchBox(){
   if(browsing)return null;if(compact)return quick;sideBox.Visibility=Visibility.Visible;selectSearch(true);return find;
  }
  public bool Running {get{return started&&ended==null;}}
  public void Editor(){
   browsing=false;FloatMode(false);sideBox.Visibility=Visibility.Collapsed;
   atlas_workspace(0);workspace.pages.Highlight(Section.World);
  }
  public void Workspace(bool files){
   if(editing)EditInterior(false);
   browsing=files;
   if(files){pending=0;waiting=null;}
   FloatMode(!files);
   if(files)oldBar.Visibility=Visibility.Collapsed;
   atlas_workspace(files?1:0);workspace.pages.Highlight(Section.World);
   sideBox.Visibility=Visibility.Collapsed;
  }
  public AtlasPanel(WorldWorkspace owner){
   workspace=owner;Background=Brushes.Transparent;ViewResources.RoundSurface(plot);Foreground=Brushes.White;
   surface=new Grid();Content=surface;var root=new DockPanel();tools=root;surface.Children.Add(root);
   var top=new StackPanel{Orientation=Orientation.Horizontal,Margin=new Thickness(6)};
   oldBar=new Border{Child=top,Background=ViewResources.Glass(),CornerRadius=new CornerRadius(25),Margin=new Thickness(0,0,0,9),Padding=new Thickness(4,0,4,0)};DockPanel.SetDock(oldBar,Dock.Top);root.Children.Add(oldBar);
   AddButton(top,"‹  Projekty",owner.OpenLanding);
   interiors=AddButton(top,"Upravit vybavení",()=>EditInterior(!editing));
   interiors.ToolTip="Otevřít nebo zavřít editor vybavení interiéru a export VISE";
   interiors.IsEnabled=false;
   var places=AddButton(top,"Interiéry a místa",()=>{
    sideBox.Visibility=sideBox.IsVisible?Visibility.Collapsed:Visibility.Visible;
    host.FocusEditor();
   });
   places.ToolTip="Zobrazit nebo skrýt vyhledávání a uložená místa";
   top.Children.Add(status);
   sideBox=new Border{Child=side,Background=ViewResources.Glass(),CornerRadius=new CornerRadius(24),Margin=new Thickness(9,0,0,0)};DockPanel.SetDock(sideBox,Dock.Right);root.Children.Add(sideBox);root.Children.Add(host);
   DockPanel.SetDock(controls,Dock.Top);side.Children.Add(controls);side.Children.Add(results);
   controls.Children.Add(new TextBlock{Text="Moje místa",FontFamily=new FontFamily("Georgia"),FontSize=22,Margin=new Thickness(3,8,0,8)});
   controls.Children.Add(sites);controls.Children.Add(plot);controls.Children.Add(coords);
   var row=new StackPanel{Orientation=Orientation.Horizontal};controls.Children.Add(row);
   AddButton(row,"Kopírovat XYZ",()=>{try{if(coords.Text.Length>0)Clipboard.SetText(coords.Text);}catch(Exception e){status.Text=e.Message;}});
   AddButton(row,"Střed místa",CenterSite);
   controls.Children.Add(new TextBlock{Text="Hledat objekt",Margin=new Thickness(0,10,0,4)});
   controls.Children.Add(query);
   sites.SelectionChanged+=(o,e)=>{query.Clear();Filter();};query.TextChanged+=(o,e)=>Filter();
   results.SelectionChanged+=(o,e)=>Draw();plot.SizeChanged+=(o,e)=>Draw();
   timer.Tick+=(o,e)=>Tick();
   LoadSites();SetupInteriors();BuildFloat();
  }
  public bool Unsaved(){return started&&atlas_unsaved()!=0;}
  void EditInterior(bool open){
   if(open){
    sideBox.Visibility=Visibility.Collapsed;
    atlas_workspace(0);
   }
   atlas_interiors(open?1:0);
   editing=open;
   interiors.Content=open?"Zavřít editor vybavení":"Upravit vybavení";
   status.Text=open?"Vyber vybavení ve 3D  •  Del odebrat  •  Ctrl+Z zpět":"Atlas";
   host.FocusEditor();
  }
  sealed class Entry : AtlasPoint {
   public string Key, Alias, LocalId, Map, Title, Group;
   public int Rooms, Variants;
   public string ShortTitle {get{return Title=="Prodejce nelegálních zbraní"?"Prodejce zbraní":Title.StartsWith("Přívěs")?"Přívěs":Title;}} public string Caption {get{return Title;}}
   public string Meta {get{return (LocalId.Length>0?"ID "+LocalId+"   ·   ":"")+Group+"  ·  "+Math.Round(X)+" / "+Math.Round(Y);}}
  }
  static string Fold(string s){
   return new string((s??"").Normalize(System.Text.NormalizationForm.FormD).Where(c=>CharUnicodeInfo.GetUnicodeCategory(c)!=UnicodeCategory.NonSpacingMark).ToArray()).ToLowerInvariant().Replace('_',' ');
  }
  readonly List<Entry> catalog=new List<Entry>();
  readonly TextBox find=new TextBox{Background=new SolidColorBrush(Color.FromRgb(38,25,63)),Foreground=Brushes.White,CaretBrush=Brushes.PaleTurquoise,Padding=new Thickness(9,7,9,7),FontSize=14,BorderBrush=Brushes.SlateGray,ToolTip="Název, herní ID nebo kód mapy"};
  readonly ListBox matches=new ListBox{Background=Brushes.Transparent,Foreground=Brushes.White,BorderThickness=new Thickness(0),Margin=new Thickness(0,5,0,5)};
  readonly TextBlock info=new TextBlock{Foreground=Brushes.LightGray,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(2,7,2,7)};
  readonly TextBlock total=new TextBlock{Foreground=Brushes.PaleTurquoise,Margin=new Thickness(4,8,0,4)};
  readonly ComboBox order=new ComboBox{Margin=new Thickness(0,8,0,2),Padding=new Thickness(6)};
  Button enter;
  void FillCatalog(){
   var path=Path.Combine(StudioPaths.Root,"Library","Interiors.tsv");
   if(File.Exists(path))foreach(var line in File.ReadLines(path)){
    var f=line.Split('\t'); if(f.Length!=11)continue;
    double x,y,z;int rooms,variants;
    if(!double.TryParse(f[3],NumberStyles.Float,CultureInfo.InvariantCulture,out x)||!double.TryParse(f[4],NumberStyles.Float,CultureInfo.InvariantCulture,out y)||!double.TryParse(f[5],NumberStyles.Float,CultureInfo.InvariantCulture,out z)||!int.TryParse(f[6],out rooms)||!int.TryParse(f[7],out variants))continue;
    catalog.Add(new Entry{Title=f[0],Key=f[1],LocalId=f[2],X=x,Y=y,Z=z,Rooms=rooms,Variants=variants,Group=f[8],Map=f[9],Alias=Fold(line.Replace("\t"," "))+" "+Fold(f[10])});
   }
   foreach(AtlasSite s in sites.Items){
    var a=catalog.FirstOrDefault(e=>Fold(e.Title)==Fold(s.Name));
    if(a==null){a=new Entry{Title=s.Name,Group="Moje místa",Key=s.Layout??"",Map="",LocalId="",Variants=1,Alias=""};catalog.Add(a);}
    if(s.InteriorId>0&&a.LocalId=="")a.LocalId=s.InteriorId.ToString();
    a.X=s.X;a.Y=s.Y;a.Z=s.Z;a.Alias+=" "+Fold(s.Name+" "+s.Layout+" "+a.LocalId);
   }
  }
  void SelectEntry(){
   var a=matches.SelectedItem as Entry;
   enter.IsEnabled=a!=null;
   info.Text=a==null?"Zkus název bez diakritiky nebo jiné ID.":a.Caption+"\n"+(a.LocalId==""?"Herní ID nezjištěno":"ID při měření "+a.LocalId)+(a.Rooms>0?"   ·   Místností "+a.Rooms:"")+(a.Variants>1?"   ·   Variant "+a.Variants:"")+"\n"+(a.Key==""?"":"Model "+a.Key+"\n")+a.XYZ;
  }
  void Search(){
   string q=Fold(find.Text.Trim());
   if(q.StartsWith("id "))q=q.Substring(3).Trim();
   if(q.StartsWith("0x"))q=q.Substring(2);
   var words=q.Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
   bool number=q.Length>0&&q.All(char.IsDigit)&&q.Length<10&&!find.Text.Trim().StartsWith("0x",StringComparison.OrdinalIgnoreCase);
   var found=catalog.Where(a=>(order.SelectedIndex!=2||a.LocalId!="")&&(order.SelectedIndex!=3||a.Group=="Moje místa")&&(number?(a.LocalId==q||a.Key==q||a.Map==q):words.All(w=>a.Alias.Contains(w))));
   var list=found.OrderBy(a=>order.SelectedIndex==1?a.Group:"").ThenBy(a=>a.Title,StringComparer.Create(CultureInfo.GetCultureInfo("cs-CZ"),true)).ThenBy(a=>a.X).ToList();
   matches.ItemsSource=list;
   total.Text=list.Count+" z "+catalog.Count+" míst";
   if(list.Count>0){matches.SelectedIndex=0;matches.ScrollIntoView(list[0]);}
   SelectEntry();
  }
  void Jump(){
   var a=matches.SelectedItem as Entry;
   if(a!=null)MoveTo(a);
  }
  void SetupInteriors(){
   side.Width=336;
   var original=new DockPanel();
   side.Children.Remove(controls);side.Children.Remove(results);
   original.Children.Add(controls);original.Children.Add(results);
   var panel=new DockPanel();
   var tabs=new StackPanel{Orientation=Orientation.Horizontal,Margin=new Thickness(0,0,0,10)};
   DockPanel.SetDock(tabs,Dock.Top);side.Children.Add(tabs);
   var stack=new Grid();side.Children.Add(stack);stack.Children.Add(original);stack.Children.Add(panel);
   Button b=null,c=null;
   Action<bool> show=on=>{
    panel.Visibility=on?Visibility.Visible:Visibility.Collapsed;original.Visibility=on?Visibility.Collapsed:Visibility.Visible;
    b.Background=on?ViewResources.Tide:ViewResources.Slate;c.Background=on?ViewResources.Slate:ViewResources.Tide;b.Foreground=on?ViewResources.Ink:Brushes.White;c.Foreground=on?Brushes.White:ViewResources.Ink;
   };
   selectSearch=show;b=AddButton(tabs,"Interiéry",()=>show(true));c=AddButton(tabs,"Moje místa",()=>show(false));
   AddButton(tabs,"✕",()=>{sideBox.Visibility=Visibility.Collapsed;host.FocusEditor();}).ToolTip="Skrýt panel míst";
   var top=new StackPanel();DockPanel.SetDock(top,Dock.Top);panel.Children.Add(top);
   top.Children.Add(new TextBlock{Text="Název, herní ID nebo kód mapy",Margin=new Thickness(2,0,0,6)});
   top.Children.Add(find);top.Children.Add(order);
   foreach(var label in new[]{"Podle názvu  A–Z","Podle kategorie","Jen se známým herním ID","Uložená místa"})order.Items.Add(label);
   order.SelectedIndex=0;top.Children.Add(total);
   var foot=new StackPanel();DockPanel.SetDock(foot,Dock.Bottom);panel.Children.Add(foot);foot.Children.Add(info);
   enter=AddButton(foot,"Přejít dovnitř     ↵",Jump);enter.Background=ViewResources.Tide;enter.Foreground=ViewResources.Ink;
   matches.ItemTemplate=(DataTemplate)System.Windows.Markup.XamlReader.Parse(@"<DataTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><StackPanel Width='282' Margin='5,6'><TextBlock FontWeight='SemiBold' Text='{Binding Caption}' TextTrimming='CharacterEllipsis'/><TextBlock Margin='0,3,0,0' FontSize='11' Text='{Binding Meta}' Opacity='0.8'/></StackPanel></DataTemplate>");
   ScrollViewer.SetHorizontalScrollBarVisibility(matches,ScrollBarVisibility.Disabled);
   panel.Children.Add(matches);
   FillCatalog();show(true);
   matches.SelectionChanged+=(o,e)=>SelectEntry();find.TextChanged+=(o,e)=>Search();order.SelectionChanged+=(o,e)=>Search();
   find.PreviewKeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Down){matches.Focus();e.Handled=true;}};
   panel.PreviewKeyDown+=(o,e)=>{if(e.Key==System.Windows.Input.Key.Enter&&!order.IsDropDownOpen){Jump();e.Handled=true;}};
   matches.MouseDoubleClick+=(o,e)=>{if(ItemsControl.ContainerFromElement(matches,e.OriginalSource as DependencyObject)!=null)Jump();};
   Search();
  }

  void LoadSites(){
   var dir=Path.GetFullPath(Path.Combine(StudioPaths.Root,"..","Projects"));
   if(!Directory.Exists(dir))return;
   var json=new JavaScriptSerializer{MaxJsonLength=64000000};
   foreach(var file in Directory.GetFiles(dir,"*.motionworld",SearchOption.AllDirectories)){
    try{
     var site=json.Deserialize<AtlasSite>(File.ReadAllText(file));
     if(site==null||site.Objects==null)continue;
     site.Name=Path.GetFileNameWithoutExtension(file);
     if(site.Name=="VI13_POT_1_GFA_BESPOKE")site.Name="Doupě zlodějů aut";
     sites.Items.Add(site);
    }catch(Exception e){coords.Text="Chyba projektu";coords.ToolTip=e.Message;}
   }
   if(sites.Items.Count>0)sites.SelectedIndex=sites.Items.Count-1;

  }
  void Filter(){
   var site=sites.SelectedItem as AtlasSite;if(site==null)return;
   results.ItemsSource=site.Objects.Where(a=>a.Name!=null&&a.Name.IndexOf(query.Text.Trim(),StringComparison.OrdinalIgnoreCase)>=0).ToList();
   Draw();
  }
  void Draw(){
   var site=sites.SelectedItem as AtlasSite;if(site==null)return;
   var selected=results.SelectedItem as AtlasPoint;
   coords.Text=(selected??site).XYZ;
   plot.Children.Clear();var list=site.Objects;
   if(list.Count==0||plot.ActualWidth<32)return;
   double x=list.Min(p=>p.X),y=list.Min(p=>p.Y),dx=list.Max(p=>p.X)-x,dy=list.Max(p=>p.Y)-y;
   double scale=Math.Min((plot.ActualWidth-22)/Math.Max(dx,.01),158/Math.Max(dy,.01));
   foreach(var p in list){
    var match=p==selected;
    var active=query.Text.Length==0||p.Name.IndexOf(query.Text,StringComparison.OrdinalIgnoreCase)>=0;
    var dot=new Ellipse{Width=match?12:6,Height=match?12:6,Fill=match?Brushes.Gold:!active?Brushes.SlateGray:p.Room==2?Brushes.SandyBrown:Brushes.PaleTurquoise,Opacity=active?1:.22,ToolTip=p.Name+"   "+p.XYZ};
    Canvas.SetLeft(dot,plot.ActualWidth/2+(p.X-x-dx/2)*scale-dot.Width/2);
    Canvas.SetTop(dot,90-(p.Y-y-dy/2)*scale-dot.Height/2);Panel.SetZIndex(dot,match?2:active?1:0);
    dot.MouseLeftButtonDown+=(o,e)=>{if(!results.Items.Contains(p))query.Clear();results.SelectedItem=p;results.ScrollIntoView(p);};
    plot.Children.Add(dot);
   }
  }
  void CenterSite(){
   var site=sites.SelectedItem as AtlasSite;if(site==null)return;
   results.SelectedIndex=-1;Draw();MoveTo(site);
  }
  void MoveTo(AtlasPoint site){
   if(!started||ended!=null){status.Text="Mapa není dostupná";return;}
   if(atlas_center(++serial,(float)site.X,(float)site.Y,(float)site.Z)==0){status.Text="Neplatné souřadnice";return;}
   targetXYZ=site.XYZ;pending=serial;requested=DateTime.UtcNow;
   status.Text="Přesouvám kameru…";host.FocusEditor();
  }
  public void Begin(){
   if(started){atlas_visible(1);timer.Start();Dispatcher.BeginInvoke(new Action(host.FocusEditor));return;}
   status.Text="Načítám mapu…";timer.Start();
  }
  void Tick(){
   if(checking&&(ended!=null||DateTime.UtcNow>=checkDeadline)){
    timer.Stop();File.WriteAllText(Path.Combine(profile,"atlas-internal-check.txt"),ended??"Timed out at step "+checkStep);
    Application.Current.Shutdown(1);return;
   }
   if(checking&&checkStep==1&&atlas_interiors_visible()!=0){
    EditInterior(false);checkStep=2;
   }else if(checking&&checkStep==2&&atlas_interiors_visible()==0){
    File.WriteAllText(Path.Combine(profile,"atlas-internal-check.txt"),"PASS world camera, interior panel opened and closed");
    checking=false;workspace.pages.Window.Close();return;
   }
   if(ended!=null){timer.Stop();interiors.IsEnabled=false;status.Text=ended;return;}
   if(!started){
    IntPtr box=host.Container;if(box==IntPtr.Zero)return;
    workspace.SetEffectProfile();
    Environment.SetEnvironmentVariable("OPENRAGE_CONFIG_DIR",profile);
    var worker=new System.Threading.Thread(new System.Threading.ThreadStart(()=>{
     try{ended="Atlas ukončen ("+atlas_run(box)+")";}
     catch(Exception e){ended=e.Message;}
    }),16*1024*1024);
    worker.IsBackground=true;worker.SetApartmentState(System.Threading.ApartmentState.STA);
    worker.Start();started=true;
   }
   if(!host.Resize())return;
   if(compact)SyncFloat();
   else {
    uint flags=atlas_readout();
    if((flags&(1u<<31))!=0)workspace.OpenBrowser(false);
    if((flags&(1u<<30))!=0){
     if(sideBox.IsVisible){sideBox.Visibility=Visibility.Collapsed;host.FocusEditor();}
     else {var f=SearchBox();if(f!=null){f.Focus();f.SelectAll();}}
    }
   }
   if(waiting!=null){var dest=waiting;waiting=null;MoveTo(dest);}
   if(!ready){
    ready=true;interiors.IsEnabled=true;
    if(!editing)status.Text="Atlas  /  "+sites.Items.Count+" míst";
    host.FocusEditor();
    if(checking){
     sites.SelectedItem=sites.Items.Cast<AtlasSite>().FirstOrDefault(t=>t.Name=="Mala garaz");
     if(sites.SelectedItem!=null)CenterSite();
     else if(catalog.Count>0)MoveTo(catalog.FirstOrDefault(e=>e.Title=="Malá garáž")??catalog[0]);
     else MoveTo(new AtlasPoint{X=0,Y=0,Z=150});
    }
   }
   if(pending!=0&&atlas_applied()==pending){
    pending=0;status.Text="Kamera  /  "+targetXYZ;
    if(checking){
     Editor();EditInterior(true);checkStep=1;
    }
   }else if(pending!=0&&(DateTime.UtcNow-requested).TotalSeconds>15)status.Text="Čekám na načtení světa…";
  }
  public void Shutdown(){timer.Stop();if(started&&ended==null)atlas_visible(-1);}
  public void Release(){timer.Stop();workspace.pages.Frame(false);if(started&&ended==null)atlas_visible(0);}
 }
}
