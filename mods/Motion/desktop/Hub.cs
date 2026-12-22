using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Threading;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using System.Runtime.InteropServices;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

[assembly:System.Reflection.AssemblyTitle("Kamovice")]
[assembly:System.Reflection.AssemblyProduct("Kamovice")]
partial class Studio {
 static void Brand(Window window){
  using(var stream=typeof(Studio).Assembly.GetManifestResourceStream("Kamovice.ico")){
   var icon=new IconBitmapDecoder(stream,BitmapCreateOptions.PreservePixelFormat,BitmapCacheOption.OnLoad);
   window.Icon=icon.Frames.OrderBy(f=>Math.Abs(f.PixelWidth-48)).First();
   var image=window.FindName("Brand") as Image;
   if(image!=null)image.Source=window.Icon;
  }
 }
 Grid pages;
 UIElement home;
 UserControl page;
 Action releasePage;
 void Home(){
  if(page==null)return;
  var old=page;page=null;
  var stop=releasePage;releasePage=null;
  if(stop!=null)stop();
  if(old==atlas)old.Visibility=Visibility.Collapsed;else pages.Children.Remove(old);home.Visibility=Visibility.Visible;Highlight(0);
 }
 void ShowPage(UserControl next,Action stop){
  Home();SetPlaying(false);home.Visibility=Visibility.Collapsed;
  page=next;releasePage=stop;if(!pages.Children.Contains(next))pages.Children.Add(next);
 }
 void SetupHub(){
  Brand(w);
  home=(UIElement)w.Content;w.Content=null;
  pages=new Grid();pages.Children.Add(home);OpalInit();
  w.Closed+=(s,e)=>Home();
  // Let nested controls close their own panels before navigating away.
  w.KeyDown+=(s,e)=>{if(page!=null&&e.Key==System.Windows.Input.Key.Escape&&!e.Handled){Home();e.Handled=true;}};
  bind("Wardrobe",()=>Wardrobe());
  bind("Atlas",OpenAtlas);bind("ViewGame",OpenView);
  bind("Characters",()=>Cast(lastCast??"cs_"+actor,null));
  bind("Paths",OpalSettings);
 }
 void Wardrobe(string filter=null,string returnTo=null){Cast(returnTo??(filter==null?lastCast:filter.TrimEnd('#'))??"cs_"+actor,null);}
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
 static void TestWindowLink(){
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
 static void CheckCrop(){
  Check(StudioBounds.EndsWith(@"\MotionStudioPair.json"),"VISE storage name");
  var test=ReadBoxes(@"{""once"":true,""bounds"":""0.4,0.2,0.41,0.6|-"",""trip1"":true}");
  Check(test!=null&&ParseBounds(test[0])!=null&&test[1]=="-"&&ReadBoxes("{}")==null,"pair json");

  var src=Crop(ParseBounds("0.40,0.3,0.42,0.65"),new Dim{w=3440,h=1440},1);
  Check(src.x<1376&&src.r>1445&&src.y<432&&src.b>936,"crop");
  Check(ParseBounds("-")==null&&ParseBounds("0,NaN,0,1")==null,"invalid bounds");
  Check(Marshal.SizeOf(typeof(Thumb))==48,"DWM layout");
 }
 [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr handle);
 [DllImport("user32.dll",EntryPoint="GetForegroundWindow")] static extern IntPtr LiveForeground();
 [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
 [DllImport("user32.dll")] static extern void keybd_event(byte key,byte scan,uint flags,UIntPtr extra);
 static bool IsLiveGame(IntPtr hwnd){
  if(hwnd==IntPtr.Zero||IsIconic(hwnd)||string.IsNullOrEmpty(runner))return false;
  foreach(var proc in Process.GetProcessesByName("vodka"))using(proc){
   if(proc.MainWindowHandle==hwnd&&string.Equals(proc.MainModule.FileName,Path.Combine(runner,"vodka.exe"),StringComparison.OrdinalIgnoreCase))return true;
  }
  return false;
 }
 static async System.Threading.Tasks.Task<string> LiveShortcut(IntPtr hwnd,byte key){
  if(!IsLiveGame(hwnd))return "Nejdřív spusť hru a obnov její okno.";
  if(!SetForegroundWindow(hwnd))return "Aktivuj okno hry a použij zkratku.";
  await System.Threading.Tasks.Task.Delay(100);
  if(!IsLiveGame(hwnd)||LiveForeground()!=hwnd)return "Okno hry není aktivní.";
  foreach(int k in new int[]{16,17,18,91,92,key})if(GetAsyncKeyState(k)<0)return "Uvolni klávesy a zkus to znovu.";
  // The game samples held keys on each frame.
  try{
   keybd_event(17,0,0,UIntPtr.Zero);
   keybd_event(16,0,0,UIntPtr.Zero);
   keybd_event(key,0,0,UIntPtr.Zero);
   await System.Threading.Tasks.Task.Delay(125).ConfigureAwait(false);
  }finally{
   keybd_event(key,0,2,UIntPtr.Zero);
   keybd_event(16,0,2,UIntPtr.Zero);
   keybd_event(17,0,2,UIntPtr.Zero);
  }
  return null;
 }
 Window monitor;
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr handle,out Box rect);
 [DllImport("user32.dll")] static extern bool IsIconic(IntPtr handle);
 void OpenMonitor(){
  if(!LiveAvailable())return;
  if(monitor!=null){monitor.WindowState=WindowState.Normal;monitor.Activate();return;}
  var panel=new Window{Title="Kamovice  ·  Live",Icon=w.Icon,Width=740,Height=516,MinWidth=450,MinHeight=320,Background=Ink,Foreground=Brushes.White,WindowStartupLocation=WindowStartupLocation.CenterScreen};
  monitor=panel;
  panel.Resources.MergedDictionaries.Add((ResourceDictionary)XamlReader.Parse(OpalStyles));
  var root=new DockPanel{Margin=new Thickness(10)};
  panel.Content=root;
  var top=new DockPanel{Margin=new Thickness(0,0,0,8)};
  DockPanel.SetDock(top,Dock.Top);root.Children.Add(top);
  var pin=new Button{Content="Připnout",ToolTip="Zobrazovat okno nad ostatními aplikacemi"};
  DockPanel.SetDock(pin,Dock.Right);top.Children.Add(pin);
  pin.Click+=(s,e)=>{panel.Topmost=!panel.Topmost;pin.Content=panel.Topmost?"Odepnout":"Připnout";pin.Background=panel.Topmost?Tide:Slate;pin.Foreground=panel.Topmost?Ink:Brushes.White;};
  var options=new ComboBox{ItemsSource=new[]{"Celá hra","NPC · postava","NPC · detail","Ruční výřez"},SelectedIndex=0,Width=143,Margin=new Thickness(0,0,8,0)};
  DockPanel.SetDock(options,Dock.Right);top.Children.Add(options);
  top.Children.Add(new TextBlock{Text="●  LIVE",Foreground=Brushes.PaleTurquoise,FontWeight=FontWeights.Bold,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(6,0,0,0)});
  var note=new TextBlock{Foreground=Brushes.Thistle,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(5,6,5,0),FontSize=12};
  DockPanel.SetDock(note,Dock.Bottom);root.Children.Add(note);
  var help=new TextBlock{Text="Ve hře podrž Ctrl + Shift a stiskni F7 pro NPC uprostřed obrazu, F6 pro kameru nebo F10 pro návrat. F6 mění i pohled ve hře. Freecam · Num 8/2 vpřed a vzad, 4/6 otáčení, 7/1 náklon, 9/3 do stran, +/− výška.",TextWrapping=TextWrapping.Wrap,Foreground=Brushes.White,Margin=new Thickness(4)};
  var info=new Expander{Header="Ovládání kamery ve hře",Foreground=Brushes.PaleTurquoise,Content=help,Margin=new Thickness(4,5,0,0)};
  DockPanel.SetDock(info,Dock.Bottom);root.Children.Add(info);
  var actions=new System.Windows.Controls.Primitives.UniformGrid{Rows=1,Columns=3,Margin=new Thickness(0,8,0,0)};
  DockPanel.SetDock(actions,Dock.Bottom);root.Children.Add(actions);
  var frame=new Border{Background=new SolidColorBrush(Color.FromRgb(15,11,26)),CornerRadius=new CornerRadius(14)};
  root.Children.Add(frame);
  IntPtr thumb=IntPtr.Zero,source=IntPtr.Zero;
  var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(140)};
  var retry=DateTime.MinValue;
  var messageUntil=DateTime.MinValue;
  Action<string,string,byte,string> addAction=(glyph,title,key,hint)=>{
   string shortcut="Ctrl + Shift + F"+(key-111);
   var content=new StackPanel();
   var line=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Center};
   line.Children.Add(new TextBlock{FontFamily=new FontFamily("Segoe MDL2 Assets"),Text=glyph,FontSize=16,Foreground=Brushes.PaleTurquoise,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(0,0,7,0)});
   line.Children.Add(new TextBlock{Text=title,FontSize=13});
   content.Children.Add(line);
   content.Children.Add(new TextBlock{Text=shortcut,FontSize=11,Foreground=Brushes.Thistle,HorizontalAlignment=HorizontalAlignment.Center,Margin=new Thickness(0,3,0,0)});
   var btn=new Button{Content=content,Tag=shortcut,Background=Slate,ToolTip=hint+"\n"+shortcut,Padding=new Thickness(3,7,3,7),Margin=new Thickness(2,0,2,0)};
   System.Windows.Automation.AutomationProperties.SetName(btn,title+" "+shortcut);
   btn.Click+=async(s,e)=>{
    if(!actions.IsEnabled)return;
    actions.IsEnabled=false;
    try{
     var error=await LiveShortcut(source,key);
     if(error==null){
      if(key==0x76)options.SelectedIndex=1;
      if(key==0x79)options.SelectedIndex=0;
     }else{note.Text=error;messageUntil=DateTime.UtcNow.AddSeconds(3);}
    }catch(Exception ex){note.Text="Zkratku nelze odeslat. "+ex.Message;messageUntil=DateTime.UtcNow.AddSeconds(3);}
    finally{actions.IsEnabled=true;}
   };
   actions.Children.Add(btn);
  };
  addAction("\uE77B","Vybrat NPC",0x76,"Vybere NPC nejblíž středu obrazu a zapne sledování.");
  addAction("\uE722","Kamera",0x75,"Zepředu, zezadu, z boku a freecam. Mění i pohled ve hře.");
  addAction("\uE71A","Ukončit",0x79,"Ukončí sledování a obnoví herní kameru.");
  double zoom=1.5,cx=.5,cy=.5;
  Point mouse=new Point();
  frame.MouseWheel+=(s,e)=>{options.SelectedIndex=3;zoom=Math.Max(1,Math.Min(6,zoom*Math.Pow(1.15,e.Delta/120.0)));};
  frame.MouseLeftButtonDown+=(s,e)=>{options.SelectedIndex=3;mouse=e.GetPosition(frame);frame.CaptureMouse();};
  frame.MouseLeftButtonUp+=(s,e)=>frame.ReleaseMouseCapture();
  frame.MouseMove+=(s,e)=>{if(!frame.IsMouseCaptured)return;var m=e.GetPosition(frame);cx=Math.Max(0,Math.Min(1,cx-(m.X-mouse.X)/frame.ActualWidth/zoom));cy=Math.Max(0,Math.Min(1,cy-(m.Y-mouse.Y)/frame.ActualHeight/zoom));mouse=m;};
  Action clear=()=>{if(thumb!=IntPtr.Zero)DwmUnregisterThumbnail(thumb);thumb=source=IntPtr.Zero;};
  Action update=()=>{
   try{
    if(panel.WindowState==WindowState.Minimized||!panel.IsVisible){clear();return;}
    if(thumb==IntPtr.Zero){
     if(DateTime.UtcNow<retry||DateTime.UtcNow<messageUntil)return;
     retry=DateTime.UtcNow.AddSeconds(2);
     var handles=new List<IntPtr>();
     foreach(var proc in Process.GetProcessesByName("vodka"))using(proc){
      if(proc.MainWindowHandle!=IntPtr.Zero&&string.Equals(proc.MainModule.FileName,Path.Combine(runner,"vodka.exe"),StringComparison.OrdinalIgnoreCase))handles.Add(proc.MainWindowHandle);
     }
     if(handles.Count!=1){note.Text="Čekám na okno hry. Spusť ji v okně nebo bez rámečku.";return;}
     source=handles[0];
     Marshal.ThrowExceptionForHR(DwmRegisterThumbnail(new WindowInteropHelper(panel).Handle,source,out thumb));
    }
    Box src;
    if(!GetClientRect(source,out src)||IsIconic(source)||src.r<2||src.b<2){clear();note.Text="Obnov okno hry.";return;}
    int mode=options.SelectedIndex;
    string msg="Živý obraz hry   ·   Kolečko přiblíží, tažením posuneš výřez.";
    if(mode==1||mode==2){
     double[] coords=null;
     string stateFile=Path.Combine(runner,"scripts",".data","KamoviceLive.json");
     if((DateTime.UtcNow-File.GetLastWriteTimeUtc(stateFile)).TotalSeconds<2){
      var match=Regex.Match(File.ReadAllText(stateFile),@"""live""\s*:\s*""([0-4])\|([0-9.,\-]+)""");
      if(match.Success){
       coords=ParseBounds(match.Groups[2].Value);
       msg=new[]{"NPC · výřez","Zepředu","Zezadu","Z boku","Freecam"}[int.Parse(match.Groups[1].Value)]+"   ·   Ctrl + Shift + F10 ukončí sledování.";
      }
     }
     if(coords!=null)src=Crop(coords,new Dim{w=src.r,h=src.b},mode==1?1:1.9);
     else msg="Celá hra · Namiř na NPC a ve hře stiskni Ctrl + Shift + F7. Cíl musí být v záběru.";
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
  panel.Closed+=(s,e)=>{timer.Stop();clear();monitor=null;};
  panel.Show();
 }

 void OpenView(){LivePage(null);}
 void LivePage(string returnTo){

  SetPlaying(false);
  var win=(UserControl)XamlReader.Parse(ViewLayout);
  ((Button)win.FindName("Back")).Click+=(sender,arg)=>{if(returnTo!=null)Cast(returnTo,null);else Home();};
  var clock=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(240)};
  var note=(TextBlock)win.FindName("Note");
  var cards=new[]{(Border)win.FindName("Left"),(Border)win.FindName("Right")};
  var ids=new IntPtr[2];double zoom=1;
  Action clear=()=>{for(int i=0;i<2;i++){if(ids[i]!=IntPtr.Zero)DwmUnregisterThumbnail(ids[i]);ids[i]=IntPtr.Zero;}};
  Action update=()=>{
   try{
    if(w.WindowState==WindowState.Minimized||!win.IsVisible){clear();return;}
    if(String.IsNullOrEmpty(runner)){clear();note.Text="Pro živý přenos vyber v Nastavení přes Změnit cesty spouštěč vodka.exe.";return;}
    if((DateTime.UtcNow-File.GetLastWriteTimeUtc(StudioBounds)).TotalSeconds>4){clear();note.Text="Čekám na VISE. Ve hře použij Ctrl + Shift + F9 a namiř kameru na postavy.";return;}
    var a=ReadBoxes(File.ReadAllText(StudioBounds));if(a==null){clear();note.Text="Čekám na polohu obou postav.";return;}
    if(ids[0]==IntPtr.Zero){
     var handles=new List<IntPtr>();
     foreach(var proc in Process.GetProcessesByName("vodka"))using(proc){
      if(proc.MainWindowHandle!=IntPtr.Zero&&string.Equals(proc.MainModule.FileName,Path.Combine(runner,"vodka.exe"),StringComparison.OrdinalIgnoreCase))handles.Add(proc.MainWindowHandle);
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
  win.Loaded+=(sender,arg)=>{if(page!=win)return;clock.Tick+=(s,e)=>update();update();clock.Start();};
  EventHandler change=(sender,arg)=>{if(w.WindowState==WindowState.Minimized){clock.Stop();clear();}else clock.Start();};
  w.StateChanged+=change;ShowPage(win,()=>{w.StateChanged-=change;clock.Stop();clear();});Highlight(5);
 }
 const string ViewLayout=@"<UserControl xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation"" xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml"" Background=""Transparent"" Foreground=""#EFF8FF"" FontSize=""14""><Border Background=""#DF291D45"" CornerRadius=""25"" Padding=""20""><DockPanel>
 <DockPanel DockPanel.Dock=""Top""><Button Name=""Back"" DockPanel.Dock=""Right"" Padding=""12,5"" Margin=""10,0,0,0"">Zpět</Button><Button Name=""Zoom"" DockPanel.Dock=""Right"" Padding=""12,5"">Detail</Button><TextBlock Foreground=""White"" FontFamily=""Georgia"" FontSize=""24"">Živý obraz</TextBlock></DockPanel>
 <TextBlock Name=""Note"" DockPanel.Dock=""Bottom"" Margin=""0,14,0,0"" TextWrapping=""Wrap""/>
 <UniformGrid Columns=""2"" Margin=""0,12,0,0""><DockPanel Margin=""0,0,5,0""><TextBlock DockPanel.Dock=""Top"" Margin=""4,5"" Text=""Mandy""/><Border Name=""Left"" CornerRadius=""19"" Background=""#231732""><TextBlock VerticalAlignment=""Center"" HorizontalAlignment=""Center"" Foreground=""#A8BBD3"">Mimo záběr</TextBlock></Border></DockPanel>
 <DockPanel Margin=""5,0,0,0""><TextBlock DockPanel.Dock=""Top"" Margin=""4,5"" Text=""Viki""/><Border Name=""Right"" CornerRadius=""19"" Background=""#231732""><TextBlock VerticalAlignment=""Center"" HorizontalAlignment=""Center"" Foreground=""#A8BBD3"">Mimo záběr</TextBlock></Border></DockPanel></UniformGrid></DockPanel></Border></UserControl>";
}
