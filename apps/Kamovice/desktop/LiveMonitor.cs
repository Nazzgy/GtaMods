using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

sealed class LiveMonitor {
 readonly PageHost pages;
 readonly StudioPaths paths;
 readonly Window w;
 Window monitor;

 public LiveMonitor(PageHost pages,StudioPaths paths){
  this.pages=pages;
  this.paths=paths;
  w=pages.Window;
  w.Closed+=(s,e)=>{if(monitor!=null)monitor.Close();};
 }

 [StructLayout(LayoutKind.Sequential)] struct Box {public int x,y,r,b;}
 [StructLayout(LayoutKind.Sequential)] struct Thumb {public uint flags;public Box dest,src;public byte opacity;public int visible,client;}
 [StructLayout(LayoutKind.Sequential)] struct Dim {public int w,h;}
 [DllImport("dwmapi.dll")] static extern int DwmRegisterThumbnail(IntPtr dest,IntPtr src,out IntPtr id);
 [DllImport("dwmapi.dll")] static extern int DwmUnregisterThumbnail(IntPtr id);
 [DllImport("dwmapi.dll")] static extern int DwmQueryThumbnailSourceSize(IntPtr id,out Dim dim);
 [DllImport("dwmapi.dll")] static extern int DwmUpdateThumbnailProperties(IntPtr id,ref Thumb properties);
 static double[] ParseBounds(string s){
  var a=s.Split(',');if(a.Length!=4)return null;
  var b=new double[4];
  for(int i=0;i<4;i++)if(!double.TryParse(a[i],NumberStyles.Float,CultureInfo.InvariantCulture,out b[i])||!(b[i]>=0&&b[i]<=1))return null;
  return b[3]-b[1]>.02?b:null;
 }
 static Box Crop(double[] p,Dim dim,double zoom){
  double h=(p[3]-p[1])*dim.h*1.14/zoom;
  double x=(p[0]+p[2])*dim.w/2,y=p[1]*dim.h+h*.50-(p[3]-p[1])*dim.h*.07;
  return new Box{x=(int)Math.Max(0,x-h*.285),y=(int)Math.Max(0,y-h*.5),r=(int)Math.Min(dim.w,x+h*.285),b=(int)Math.Min(dim.h,y+h*.5)};
 }
 public static void TestWindowLink(){
  var src=new Window{Width=320,Height=240,ShowInTaskbar=false,WindowStyle=WindowStyle.None};
  var dst=new Window{Width=320,Height=240,ShowInTaskbar=false,WindowStyle=WindowStyle.None};
  IntPtr id=IntPtr.Zero;
  try{
   Marshal.ThrowExceptionForHR(DwmRegisterThumbnail(new WindowInteropHelper(dst).EnsureHandle(),new WindowInteropHelper(src).EnsureHandle(),out id));
   Dim dim;Marshal.ThrowExceptionForHR(DwmQueryThumbnailSourceSize(id,out dim));
   if(dim.w<1||dim.h<1)throw new Exception("DWM size");
   var t=new Thumb{flags=31,visible=1,opacity=255,client=1,src=Crop(ParseBounds("0.4,0.3,0.41,0.7"),dim,1),dest=new Box{x=0,y=0,r=90,b=160}};
   Marshal.ThrowExceptionForHR(DwmUpdateThumbnailProperties(id,ref t));
  }finally{if(id!=IntPtr.Zero)DwmUnregisterThumbnail(id);src.Close();dst.Close();}
 }

 static string[] ReadBoxes(string json){
  var match=Regex.Match(json,@"""bounds""\s*:\s*""([0-9.,|\-]+)""");
  if(!match.Success)return null;
  var parts=match.Groups[1].Value.Split('|');
  return parts.Length==2?parts:null;
 }
 public void CheckCrop(){
  Checks.Require(paths.StudioBounds.EndsWith(@"\MotionStudioPair.json"),"VISE storage name");
  var test=ReadBoxes(@"{""once"":true,""bounds"":""0.4,0.2,0.41,0.6|-"",""trip1"":true}");
  Checks.Require(test!=null&&ParseBounds(test[0])!=null&&test[1]=="-"&&ReadBoxes("{}")==null,"pair json");

  var src=Crop(ParseBounds("0.40,0.3,0.42,0.65"),new Dim{w=3440,h=1440},1);
  Checks.Require(src.x<1376&&src.r>1445&&src.y<432&&src.b>936,"crop");
  Checks.Require(ParseBounds("-")==null&&ParseBounds("0,NaN,0,1")==null,"invalid bounds");
  Checks.Require(Marshal.SizeOf(typeof(Thumb))==48,"DWM layout");
 }
 [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr handle);
 [DllImport("user32.dll",EntryPoint="GetForegroundWindow")] static extern IntPtr LiveForeground();
 [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
 [DllImport("user32.dll")] static extern void keybd_event(byte key,byte scan,uint flags,UIntPtr extra);
 bool IsLiveGame(IntPtr hwnd){
  if(hwnd==IntPtr.Zero||IsIconic(hwnd)||string.IsNullOrEmpty(paths.Runner))return false;
  foreach(var proc in Process.GetProcessesByName("vodka"))using(proc){
   if(proc.MainWindowHandle==hwnd&&string.Equals(proc.MainModule.FileName,Path.Combine(paths.Runner,"vodka.exe"),StringComparison.OrdinalIgnoreCase))return true;
  }
  return false;
 }
 const byte SelectNpcKey=0x6A; // VK_MULTIPLY
 async System.Threading.Tasks.Task<string> LiveShortcut(IntPtr hwnd,byte key){
  if(!IsLiveGame(hwnd))return "Nejdřív spusť hru a obnov její okno.";
  if(!SetForegroundWindow(hwnd))return "Aktivuj okno hry a použij zkratku.";
  await System.Threading.Tasks.Task.Delay(100);
  if(!IsLiveGame(hwnd)||LiveForeground()!=hwnd)return "Okno hry není aktivní.";
  foreach(int k in new int[]{16,17,18,91,92,key})if(GetAsyncKeyState(k)<0)return "Uvolni klávesy a zkus to znovu.";
  // The game samples held keys on each frame.
  try{
   if(key!=SelectNpcKey)keybd_event(17,0,0,UIntPtr.Zero);
   if(key!=SelectNpcKey)keybd_event(16,0,0,UIntPtr.Zero);
   keybd_event(key,0,0,UIntPtr.Zero);
   await System.Threading.Tasks.Task.Delay(125).ConfigureAwait(false);
  }finally{
   keybd_event(key,0,2,UIntPtr.Zero);
   if(key!=SelectNpcKey)keybd_event(16,0,2,UIntPtr.Zero);
   if(key!=SelectNpcKey)keybd_event(17,0,2,UIntPtr.Zero);
  }
  return null;
 }
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr handle,out Box rect);
 [DllImport("user32.dll")] static extern bool IsIconic(IntPtr handle);
 public void OpenMonitor(){
  if(!paths.LiveAvailable(w))return;
  if(monitor!=null){monitor.WindowState=WindowState.Normal;monitor.Activate();return;}
  var panel=new Window{Title="Kamovice  ·  Live",Icon=w.Icon,Width=1010,Height=680,MinWidth=650,MinHeight=415,Background=ViewResources.Ink,Foreground=Brushes.White,WindowStartupLocation=WindowStartupLocation.CenterScreen};
  monitor=panel;
  panel.Resources.MergedDictionaries.Add(ViewResources.LoadView<ResourceDictionary>("Styles.xaml"));
  var root=new DockPanel{Margin=new Thickness(10)};
  panel.Content=root;
  var top=new DockPanel{Margin=new Thickness(0,0,0,8)};
  DockPanel.SetDock(top,Dock.Top);root.Children.Add(top);
  var editor=new LiveEditor(paths.Runner);
  var toggle=new Button{Content="Skrýt úpravy",ToolTip="Šatník a animace sledované postavy",Margin=new Thickness(7,0,0,0)};
  DockPanel.SetDock(toggle,Dock.Right);top.Children.Add(toggle);
  toggle.Click+=(s,e)=>{
   bool hide=editor.View.Visibility==Visibility.Visible;
   editor.View.Visibility=hide?Visibility.Collapsed:Visibility.Visible;
   toggle.Content=hide?"Upravit NPC":"Skrýt úpravy";
   panel.MinWidth=hide?480:650;
  };
  var pin=new Button{Content="Připnout",ToolTip="Zobrazovat okno nad ostatními aplikacemi"};
  DockPanel.SetDock(pin,Dock.Right);top.Children.Add(pin);
  pin.Click+=(s,e)=>{panel.Topmost=!panel.Topmost;pin.Content=panel.Topmost?"Odepnout":"Připnout";pin.Background=panel.Topmost?ViewResources.Tide:ViewResources.Slate;pin.Foreground=panel.Topmost?ViewResources.Ink:Brushes.White;};
  var options=new ComboBox{ItemsSource=new[]{"Celá hra","NPC · postava","NPC · detail","Ruční výřez"},SelectedIndex=0,Width=143,Margin=new Thickness(0,0,8,0)};
  DockPanel.SetDock(options,Dock.Right);top.Children.Add(options);
  top.Children.Add(new TextBlock{Text="●  LIVE",Foreground=Brushes.PaleTurquoise,FontWeight=FontWeights.Bold,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(6,0,0,0)});
  var note=new TextBlock{Foreground=Brushes.Thistle,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(5,6,5,0),FontSize=12};
  DockPanel.SetDock(note,Dock.Bottom);root.Children.Add(note);
  var help=new TextBlock{Text="Hvězdička na numerické klávesnici vybere NPC. Ctrl + Shift + F6 změní kameru, Ctrl + Shift + F10 ukončí sledování. F6 mění i pohled ve hře. Freecam · Num 8/2 vpřed a vzad, 4/6 otáčení, 7/1 náklon, 9/3 do stran, +/− výška.",TextWrapping=TextWrapping.Wrap,Foreground=Brushes.White,Margin=new Thickness(4)};
  var info=new Expander{Header="Ovládání kamery ve hře",Foreground=Brushes.PaleTurquoise,Content=help,Margin=new Thickness(4,5,0,0)};
  DockPanel.SetDock(info,Dock.Bottom);root.Children.Add(info);
  var actions=new System.Windows.Controls.Primitives.UniformGrid{Rows=1,Columns=3,Margin=new Thickness(0,8,0,0)};
  DockPanel.SetDock(actions,Dock.Bottom);root.Children.Add(actions);
  var frame=new Border{Background=new SolidColorBrush(Color.FromRgb(15,11,26)),CornerRadius=new CornerRadius(14)};
  editor.View.Width=304;editor.View.Margin=new Thickness(10,0,0,0);
  DockPanel.SetDock(editor.View,Dock.Right);root.Children.Add(editor.View);
  root.Children.Add(frame);
  IntPtr thumb=IntPtr.Zero,source=IntPtr.Zero;
  var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(140)};
  var retry=DateTime.MinValue;
  var messageUntil=DateTime.MinValue;
  Action<string,string,byte,string> addAction=(glyph,title,key,hint)=>{
   string shortcut=key==SelectNpcKey?"Num *":"Ctrl + Shift + F"+(key-111);
   var content=new StackPanel();
   var line=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Center};
   line.Children.Add(new TextBlock{FontFamily=new FontFamily("Segoe MDL2 Assets"),Text=glyph,FontSize=16,Foreground=Brushes.PaleTurquoise,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,7,0)});
   line.Children.Add(new TextBlock{Text=title,FontSize=13});
   content.Children.Add(line);
   content.Children.Add(new TextBlock{Text=shortcut,FontSize=11,Foreground=Brushes.Thistle,HorizontalAlignment=HorizontalAlignment.Center,Margin=new Thickness(0,3,0,0)});
   var btn=new Button{Content=content,Tag=shortcut,Background=ViewResources.Slate,ToolTip=hint+"\n"+shortcut,Padding=new Thickness(3,7,3,7),Margin=new Thickness(2,0,2,0)};
   System.Windows.Automation.AutomationProperties.SetName(btn,title+" "+shortcut);
   btn.Click+=async(s,e)=>{
    if(!actions.IsEnabled)return;
    actions.IsEnabled=false;
    try{
     var error=await LiveShortcut(source,key);
     if(error==null){
      if(key==SelectNpcKey)options.SelectedIndex=1;
      if(key==0x79)options.SelectedIndex=0;
     }else{note.Text=error;messageUntil=DateTime.UtcNow.AddSeconds(3);}
    }catch(Exception ex){note.Text="Zkratku nelze odeslat. "+ex.Message;messageUntil=DateTime.UtcNow.AddSeconds(3);}
    finally{actions.IsEnabled=true;}
   };
   actions.Children.Add(btn);
  };
  addAction("\uE77B","Vybrat NPC",SelectNpcKey,"Vybere oslovené NPC, cíl zaměření nebo postavu uprostřed obrazu.");
  addAction("\uE722","Kamera",0x75,"Zepředu, zezadu, z boku a freecam. Mění i pohled ve hře.");
  addAction("\uE71A","Ukončit",0x79,"Ukončí sledování a obnoví herní kameru.");
  double zoom=1.5,cx=.5,cy=.5;
  Point mouse=new Point();
  frame.MouseWheel+=(s,e)=>{options.SelectedIndex=3;zoom=Math.Max(1,Math.Min(6,zoom*Math.Pow(1.15,e.Delta/120.0)));};
  frame.MouseLeftButtonDown+=(s,e)=>{options.SelectedIndex=3;mouse=e.GetPosition(frame);frame.CaptureMouse();};
  frame.MouseLeftButtonUp+=(s,e)=>frame.ReleaseMouseCapture();
  frame.MouseMove+=(s,e)=>{if(!frame.IsMouseCaptured)return;var m=e.GetPosition(frame);cx=Math.Max(0,Math.Min(1,cx-(m.X-mouse.X)/frame.ActualWidth/zoom));cy=Math.Max(0,Math.Min(1,cy-(m.Y-mouse.Y)/frame.ActualHeight/zoom));mouse=m;};
  Action clear=()=>{editor.Update("");if(thumb!=IntPtr.Zero)DwmUnregisterThumbnail(thumb);thumb=source=IntPtr.Zero;};
  Action update=()=>{
   try{
    if(panel.WindowState==WindowState.Minimized||!panel.IsVisible){clear();return;}
    if(thumb==IntPtr.Zero){
     if(DateTime.UtcNow<retry||DateTime.UtcNow<messageUntil)return;
     retry=DateTime.UtcNow.AddSeconds(2);
     var handles=new List<IntPtr>();
     foreach(var proc in Process.GetProcessesByName("vodka"))using(proc){
      if(proc.MainWindowHandle!=IntPtr.Zero&&string.Equals(proc.MainModule.FileName,Path.Combine(paths.Runner,"vodka.exe"),StringComparison.OrdinalIgnoreCase))handles.Add(proc.MainWindowHandle);
     }
     if(handles.Count!=1){note.Text="Čekám na okno hry. Spusť ji v okně nebo bez rámečku.";return;}
     source=handles[0];
     Marshal.ThrowExceptionForHR(DwmRegisterThumbnail(new WindowInteropHelper(panel).Handle,source,out thumb));
    }
    Box src;
    if(!GetClientRect(source,out src)||IsIconic(source)||src.r<2||src.b<2){clear();note.Text="Obnov okno hry.";return;}
    string stateFile=Path.Combine(paths.Runner,"scripts",".data","KamoviceLive.json");
    string json="";
    if((DateTime.UtcNow-File.GetLastWriteTimeUtc(stateFile)).TotalSeconds<3)json=File.ReadAllText(stateFile);
    if(editor.Update(json))options.SelectedIndex=1;
    int mode=options.SelectedIndex;
    string msg="Živý obraz hry   ·   Kolečko přiblíží, tažením posuneš výřez.";
    if(mode==1||mode==2){
     double[] coords=null;
     if(json.Length>0){
      var match=Regex.Match(json,@"""live""\s*:\s*""([0-4])\|([0-9.,\-]+)""");
      if(match.Success){
       coords=ParseBounds(match.Groups[2].Value);
       msg=new[]{"NPC · výřez","Zepředu","Zezadu","Z boku","Freecam"}[int.Parse(match.Groups[1].Value)]+"   ·   Ctrl + Shift + F10 ukončí sledování.";
      }
     }
     if(coords!=null)src=Crop(coords,new Dim{w=src.r,h=src.b},mode==1?1:1.9);
     else msg="Celá hra · Namiř na NPC a ve hře stiskni * na numerické klávesnici. Cíl musí být v záběru.";
    }else if(mode==3){
     int sw=(int)(src.r/zoom),sh=(int)(src.b/zoom);
     int left=Math.Max(0,Math.Min(src.r-sw,(int)(cx*src.r)-sw/2)),y=Math.Max(0,Math.Min(src.b-sh,(int)(cy*src.b)-sh/2));
     src=new Box{x=left,y=y,r=left+sw,b=y+sh};
    }
    var dpi=PresentationSource.FromVisual(panel).CompositionTarget.TransformToDevice;
    var at=dpi.Transform(frame.TranslatePoint(new Point(),panel));
    double width=frame.ActualWidth*dpi.M11-8,height=frame.ActualHeight*dpi.M22-8;
    if(width<2||height<2){clear();return;}
    double a=src.r-src.x,b=src.b-src.y,scale=Math.Min(width/a,height/b);
    int dx=(int)(at.X+4+(width-a*scale)/2),dy=(int)(at.Y+4+(height-b*scale)/2);
    var t=new Thumb{flags=31,visible=1,opacity=255,client=1,src=src,dest=new Box{x=dx,y=dy,r=dx+(int)(a*scale),b=dy+(int)(b*scale)}};
    Marshal.ThrowExceptionForHR(DwmUpdateThumbnailProperties(thumb,ref t));if(DateTime.UtcNow>=messageUntil)note.Text=msg;
   }catch(Exception err){clear();note.Text="Obnovuji přenos · "+err.Message;}
  };
  timer.Tick+=(s,e)=>update();
  panel.Loaded+=(s,e)=>{update();timer.Start();};
  panel.Closed+=(s,e)=>{timer.Stop();editor.Close();clear();monitor=null;};
  panel.Show();
 }

 public void OpenPage(Action back=null){
  var win=ViewResources.LoadView<UserControl>("Monitor.xaml");
  ((Button)win.FindName("Back")).Click+=(sender,arg)=>{if(back!=null)back();else pages.Home();};
  var clock=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(240)};
  var note=(TextBlock)win.FindName("Note");
  var cards=new[]{(Border)win.FindName("Left"),(Border)win.FindName("Right")};
  var ids=new IntPtr[2];double zoom=1;
  Action clear=()=>{for(int i=0;i<2;i++){if(ids[i]!=IntPtr.Zero)DwmUnregisterThumbnail(ids[i]);ids[i]=IntPtr.Zero;}};
  Action update=()=>{
   try{
    if(w.WindowState==WindowState.Minimized||!win.IsVisible){clear();return;}
    if(String.IsNullOrEmpty(paths.Runner)){clear();note.Text="Pro živý přenos vyber v Nastavení přes Změnit cesty spouštěč vodka.exe.";return;}
    if((DateTime.UtcNow-File.GetLastWriteTimeUtc(paths.StudioBounds)).TotalSeconds>4){clear();note.Text="Čekám na VISE. Ve hře použij Ctrl + Shift + F9 a namiř kameru na postavy.";return;}
    var a=ReadBoxes(File.ReadAllText(paths.StudioBounds));if(a==null){clear();note.Text="Čekám na polohu obou postav.";return;}
    if(ids[0]==IntPtr.Zero){
     var handles=new List<IntPtr>();
     foreach(var proc in Process.GetProcessesByName("vodka"))using(proc){
      if(proc.MainWindowHandle!=IntPtr.Zero&&string.Equals(proc.MainModule.FileName,Path.Combine(paths.Runner,"vodka.exe"),StringComparison.OrdinalIgnoreCase))handles.Add(proc.MainWindowHandle);
     }
     if(handles.Count!=1){note.Text="Čekám na jedno okno hry.";return;}
     for(int i=0;i<2;i++)Marshal.ThrowExceptionForHR(DwmRegisterThumbnail(new WindowInteropHelper(w).Handle,handles[0],out ids[i]));
    }
    int present=0;
    var dpi=PresentationSource.FromVisual(win).CompositionTarget.TransformToDevice;
    for(int i=0;i<2;i++){
     Dim d;Marshal.ThrowExceptionForHR(DwmQueryThumbnailSourceSize(ids[i],out d));
     var p=ParseBounds(a[i]);var t=new Thumb{flags=8,visible=0};
     if(p!=null&&d.w>0&&d.h>0&&cards[i].ActualWidth>10&&cards[i].ActualHeight>10){
      t.src=Crop(p,d,zoom);
      var at=dpi.Transform(cards[i].TranslatePoint(new Point(),w));
      double width=cards[i].ActualWidth*dpi.M11,h=cards[i].ActualHeight*dpi.M22;
      double sw=t.src.r-t.src.x,sh=t.src.b-t.src.y,scale=Math.Min(width/sw,h/sh);
      double x=at.X+(width-sw*scale)/2,y=at.Y+(h-sh*scale)/2;
      t.dest=new Box{x=(int)x,y=(int)y,r=(int)(x+sw*scale),b=(int)(y+sh*scale)};
      t.flags=31;t.opacity=255;t.visible=1;t.client=1;present++;
     }
     Marshal.ThrowExceptionForHR(DwmUpdateThumbnailProperties(ids[i],ref t));
    }
    note.Text=present==2?"Živý výřez hlavní kamery   •   2 / 2":"V záběru "+present+" / 2   •   namiř kameru tak, aby byly vidět hlavy i chodidla.";
   }catch(Exception e){clear();note.Text="Přenos pozastaven. "+e.Message;}
  };
  ((Button)win.FindName("Zoom")).Click+=(sender,arg)=>{zoom=zoom==1?1.8:1;((Button)sender).Content=zoom==1?"Detail":"Celá postava";update();};
  win.Loaded+=(sender,arg)=>{if(pages.Current!=win)return;clock.Tick+=(s,e)=>update();update();clock.Start();};
  EventHandler change=(sender,arg)=>{if(w.WindowState==WindowState.Minimized){clock.Stop();clear();}else clock.Start();};
  w.StateChanged+=change;pages.Show(win,()=>{w.StateChanged-=change;clock.Stop();clear();},Section.Live);
 }
}
