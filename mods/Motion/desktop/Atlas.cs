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

partial class Studio {
 AtlasPanel atlas;
 void OpenAtlas(){
  if(atlas==null){
   atlas=new AtlasPanel(this);
   w.Closing+=(sender,args)=>{
    if(atlas.Unsaved() && MessageBox.Show(w,"Zavřít Motion a zahodit neuložené změny interiéru?",
        "Motion Studio",MessageBoxButton.YesNo,MessageBoxImage.Warning)!=MessageBoxResult.Yes)args.Cancel=true;
   };
   w.Closed+=(sender,args)=>atlas.Shutdown();
  }
  ShowPage(atlas,atlas.Release);
  atlas.Visibility=Visibility.Visible;
  atlas.Begin();
 }
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_run(IntPtr parent);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_visible(int show);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_center(uint id,float x,float y,float z);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern uint atlas_applied();
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_interiors(int open);
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern int atlas_unsaved();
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
 public class AtlasSite:AtlasPoint {public List<AtlasPoint> Objects {get;set;}}
 sealed class AtlasPanel:UserControl {
  readonly Studio studio;
  readonly AtlasHost host=new AtlasHost();
  readonly DispatcherTimer timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(300)};
  readonly TextBlock status=new TextBlock{VerticalAlignment=VerticalAlignment.Center,Foreground=Brushes.LightGray};
  readonly ComboBox sites=new ComboBox{Margin=new Thickness(0,6,0,8)};
  readonly TextBox query=new TextBox{Padding=new Thickness(6),ToolTip="Hledat název objektu"};
  readonly ListBox results=new ListBox{Margin=new Thickness(0,8,0,0),Background=Brushes.Transparent,Foreground=Brushes.White,BorderThickness=new Thickness(0)};
  readonly Canvas plot=new Canvas{Height=180,Background=new SolidColorBrush(Color.FromRgb(14,24,34)),ClipToBounds=true};
  readonly TextBlock coords=new TextBlock{Margin=new Thickness(0,8,0,6),Foreground=Brushes.Turquoise};

  readonly StackPanel controls=new StackPanel();
  readonly DockPanel side=new DockPanel{Width=280,Margin=new Thickness(10)};
  readonly string profile=Path.Combine(Root,"Local","Atlas");
  bool started,ready,editing;
  readonly Button interiors;
  volatile string ended;
  uint pending,serial;
  string targetXYZ;
  DateTime requested;
  static Button AddButton(Panel panel,string title,Action click){
   var b=new Button{Content=title,Margin=new Thickness(3),Padding=new Thickness(10,6,10,6),Background=new SolidColorBrush(Color.FromRgb(34,52,70)),Foreground=Brushes.White,BorderThickness=new Thickness(0)};
   b.Click+=(s,e)=>click();panel.Children.Add(b);return b;
  }
  public AtlasPanel(Studio s){
   studio=s;Background=new SolidColorBrush(Color.FromRgb(19,30,43));Foreground=Brushes.White;
   var root=new DockPanel();Content=root;
   var top=new StackPanel{Orientation=Orientation.Horizontal,Margin=new Thickness(6)};
   DockPanel.SetDock(top,Dock.Top);root.Children.Add(top);
   AddButton(top,"‹ Motion",s.Home);
   interiors=AddButton(top,"Interiéry",ToggleInteriors);
   interiors.IsEnabled=false;
   Button places=null;
   Action toggle=()=>{
    side.Visibility=side.Visibility==Visibility.Visible?Visibility.Collapsed:Visibility.Visible;
    places.Content=side.Visibility==Visibility.Visible?"Moje místa  ▶":"◀  Moje místa";
    host.FocusEditor();
   };
   places=AddButton(top,"Moje místa  ▶",toggle);
   top.Children.Add(status);
   DockPanel.SetDock(side,Dock.Right);root.Children.Add(side);root.Children.Add(host);
   DockPanel.SetDock(controls,Dock.Top);side.Children.Add(controls);side.Children.Add(results);
   controls.Children.Add(new TextBlock{Text="MOJE MÍSTA",FontWeight=FontWeights.SemiBold});
   controls.Children.Add(sites);controls.Children.Add(plot);controls.Children.Add(coords);
   var row=new StackPanel{Orientation=Orientation.Horizontal};controls.Children.Add(row);
   AddButton(row,"Kopírovat XYZ",()=>{try{if(coords.Text.Length>0)Clipboard.SetText(coords.Text);}catch(Exception e){status.Text=e.Message;}});
   AddButton(row,"Střed místa",CenterSite);
   controls.Children.Add(new TextBlock{Text="Hledat objekt",Margin=new Thickness(0,10,0,4)});
   controls.Children.Add(query);
   sites.SelectionChanged+=(o,e)=>{query.Clear();Filter();};query.TextChanged+=(o,e)=>Filter();
   results.SelectionChanged+=(o,e)=>Draw();plot.SizeChanged+=(o,e)=>Draw();
   timer.Tick+=(o,e)=>Tick();
   LoadSites();
  }
  public bool Unsaved(){
   if(!ready||ended!=null)return false;
   try{return atlas_unsaved()!=0;}catch(EntryPointNotFoundException){return false;}
  }
  void ToggleInteriors(){
   try{
    atlas_interiors(editing?0:1);
    editing=!editing;
    interiors.Content=editing?"Zavřít editor interiéru":"Interiéry";
    status.Text=editing?"Vyber vybavení ve 3D  •  Del odebrat  •  Ctrl+Z zpět":"Atlas";
    host.FocusEditor();
   }catch(EntryPointNotFoundException){
    status.Text="Pro úpravu interiéru je potřeba novější motion_atlas.dll.";
   }
  }
  void LoadSites(){
   var dir=Path.GetFullPath(Path.Combine(Root,"..","Projects"));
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
   else side.Visibility=Visibility.Collapsed;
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
    var dot=new Ellipse{Width=match?12:6,Height=match?12:6,Fill=match?Brushes.Gold:!active?Brushes.SlateGray:p.Room==2?Brushes.SandyBrown:Brushes.Turquoise,Opacity=active?1:.22,ToolTip=p.Name+"   "+p.XYZ};
    Canvas.SetLeft(dot,plot.ActualWidth/2+(p.X-x-dx/2)*scale-dot.Width/2);
    Canvas.SetTop(dot,90-(p.Y-y-dy/2)*scale-dot.Height/2);Panel.SetZIndex(dot,match?2:active?1:0);
    dot.MouseLeftButtonDown+=(o,e)=>{if(!results.Items.Contains(p))query.Clear();results.SelectedItem=p;results.ScrollIntoView(p);};
    plot.Children.Add(dot);
   }
  }
  void CenterSite(){
   var site=sites.SelectedItem as AtlasSite;if(site==null)return;
   results.SelectedIndex=-1;Draw();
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
   if(ended!=null){timer.Stop();status.Text=ended;return;}
   if(!started){
    IntPtr box=host.Container;if(box==IntPtr.Zero)return;
    Environment.SetEnvironmentVariable("OPENRAGE_CONFIG_DIR",profile);
    var worker=new System.Threading.Thread(new System.Threading.ThreadStart(()=>{
     try{ended="Atlas ukončen ("+atlas_run(box)+")";}
     catch(Exception e){ended=e.Message;}
    }),16*1024*1024);
    worker.IsBackground=true;worker.SetApartmentState(System.Threading.ApartmentState.STA);
    worker.Start();started=true;
   }
   if(!host.Resize())return;
   if(!ready){
    ready=true;interiors.IsEnabled=true;status.Text="Atlas  /  "+sites.Items.Count+" míst";host.FocusEditor();

   }
   if(pending!=0&&atlas_applied()==pending){
    pending=0;status.Text="Kamera  /  "+targetXYZ;

   }else if(pending!=0&&(DateTime.UtcNow-requested).TotalSeconds>15)status.Text="Čekám na načtení světa…";
  }
  public void Shutdown(){timer.Stop();if(started&&ended==null)atlas_visible(-1);}
  public void Release(){timer.Stop();if(started&&ended==null)atlas_visible(0);}
 }
}
