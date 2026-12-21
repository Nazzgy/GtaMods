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

partial class Studio {
 static void Brand(Window window){
  var drawing=new DrawingGroup();
  using(var pen=drawing.Open()){
   pen.DrawRoundedRectangle(Brushes.MidnightBlue,null,new Rect(0,0,48,48),10,10);
   pen.DrawGeometry(Brushes.Turquoise,null,Geometry.Parse("M8,36 L8,12 15,12 24,25 33,12 40,12 40,36 33,36 33,24 24,36 15,24 15,36 Z"));
  }
  window.Icon=new DrawingImage(drawing);
  var image=window.FindName("Brand") as Image;
  if(image!=null)image.Source=window.Icon;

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
  if(old==atlas)old.Visibility=Visibility.Collapsed;else pages.Children.Remove(old);home.Visibility=Visibility.Visible;
 }
 void ShowPage(UserControl next,Action stop){
  Home();SetPlaying(false);home.Visibility=Visibility.Collapsed;
  page=next;releasePage=stop;if(!pages.Children.Contains(next))pages.Children.Add(next);
 }
 void SetupHub(){
  Brand(w);
  home=(UIElement)w.Content;w.Content=null;
  pages=new Grid();pages.Children.Add(home);w.Content=pages;
  w.Closed+=(s,e)=>Home();
  w.PreviewKeyDown+=(s,e)=>{if(page!=null&&e.Key==System.Windows.Input.Key.Escape&&!e.Handled){Home();e.Handled=true;}};
  bind("Wardrobe",()=>Wardrobe());
  if(File.Exists(Path.Combine(Root,"motion_atlas.dll")))bind("Atlas",OpenAtlas);
  else B("Atlas").Visibility=Visibility.Collapsed;
  bind("ViewGame",OpenView);
  bind("Characters",()=>Cast(lastCast??"cs_"+actor,null));
  bind("Paths",ChoosePaths);
 }
 void Wardrobe(string filter=null,string returnTo=null){
  try{
   var entries=File.ReadLines(Path.Combine(Root,"Library","wardrobe.tsv")).Select(s=>s.Split('\t')).Where(a=>a.Length==4).ToList();
   var win=(UserControl)XamlReader.Parse(WardLayout);
   ((Button)win.FindName("Back")).Click+=(sender,arg)=>{if(returnTo!=null)Cast(returnTo,null);else Home();};
   var query=(TextBox)win.FindName("Search");
   var list=(ListBox)win.FindName("Looks");
   var description=(TextBlock)win.FindName("Detail");
   var status=(TextBlock)win.FindName("Worn");
   var total=(TextBlock)win.FindName("Total");
   var label=(TextBlock)win.FindName("Label");
   string[] chosen=null;
   var results=entries;
   status.Text="Místní katalog  ·  "+entries.Count+" sestav";
   Action search=()=>{
    var terms=query.Text.Trim().Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
    results=entries.Where(a=>terms.All(t=>a.Any(f=>f.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0))).ToList();
    list.ItemsSource=results.Select(a=>a[1]+"   ·   "+a[0]).ToList();
    total.Text=results.Count+" / "+entries.Count;
    if(results.Count>0)list.SelectedIndex=0;
   };
   list.SelectionChanged+=(sender,arg)=>{
    chosen=list.SelectedIndex>=0?results[list.SelectedIndex]:null;
    label.Text=chosen==null?"Vyber outfit":chosen[1];
    description.Text=chosen==null?"":chosen[2]+"\n\n"+chosen[3].Replace(" | ","\n");
   };
   query.TextChanged+=(sender,arg)=>search();

   ((Button)win.FindName("CopyLook")).Click+=(sender,arg)=>{if(chosen!=null)try{Clipboard.SetText(chosen[0]);}catch(ExternalException){status.Text="Schránka není dostupná.";}};
   ((Button)win.FindName("LookPreview")).Click+=(sender,arg)=>{
    if(chosen==null)return;
    var name=chosen[2].Split('#')[0];
    if(!ValidPed(name)){status.Text="Tento outfit nemá přiřazený pojmenovaný model.";return;}
    Cast(name,chosen[0]);
   };
   foreach(var id in new[]{"Mandy","Vicki","All"}){var key=id;((Button)win.FindName(key)).Click+=(sender,arg)=>query.Text=key=="All"?"":"cs_"+key.ToLowerInvariant();}
   query.Text=filter??"";search();ShowPage(win,null);
  }catch(Exception e){MessageBox.Show(w,e.Message,"Wardrobe");}
 }
 const string WardLayout=@"<UserControl xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation"" xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml"" Background=""#101722"" Foreground=""#E7EFF7"" FontSize=""14"">
 <UserControl.Resources><Style TargetType=""Button""><Setter Property=""Padding"" Value=""10,5""/><Setter Property=""Margin"" Value=""4,0""/></Style></UserControl.Resources>
 <DockPanel Margin=""20""><StackPanel DockPanel.Dock=""Top""><DockPanel><Button Name=""Back"" DockPanel.Dock=""Right"" Padding=""12,5"" Margin=""10,0,0,0"">Zpět</Button><TextBlock Foreground=""#6BE4CB"" FontSize=""23"" FontWeight=""SemiBold"">Wardrobe Studio</TextBlock></DockPanel><TextBlock Name=""Worn"" Margin=""0,9,0,15""/>
 <DockPanel Margin=""0,0,0,12""><StackPanel DockPanel.Dock=""Right"" Orientation=""Horizontal""><Button Name=""Mandy"">Mandy</Button><Button Name=""Vicki"">Viki</Button><Button Name=""All"">Vše</Button><TextBlock Margin=""10,6"" Name=""Total""/></StackPanel><TextBox Name=""Search"" Padding=""7"" ToolTip=""Hledat název, model, část oděvu nebo ID""/></DockPanel></StackPanel>
 <TextBlock DockPanel.Dock=""Bottom"" TextWrapping=""Wrap"" Foreground=""#A0B4CA"" Margin=""0,14,0,0"">Katalog ukazuje složení outfitu. Ve hře otevři Pauza → Wardrobe → Outfits. Výběr zde nemění oblečení hráče ani NPC.</TextBlock>
 <Grid><Grid.ColumnDefinitions><ColumnDefinition Width=""*""/><ColumnDefinition Width=""1.1*""/></Grid.ColumnDefinitions>
 <ListBox Name=""Looks"" Background=""#F0F6FA"" Padding=""6"" ScrollViewer.HorizontalScrollBarVisibility=""Disabled"" VirtualizingPanel.VirtualizationMode=""Recycling""/>
 <DockPanel Grid.Column=""1"" Margin=""18,0,0,0""><StackPanel DockPanel.Dock=""Bottom"" Orientation=""Horizontal""><Button Name=""LookPreview"" ToolTip=""Otevře výběr postavy a odpovídající sadu, pokud je dostupná"">Náhled postavy</Button><Button Name=""CopyLook"">Kopírovat ID</Button></StackPanel>
 <TextBlock DockPanel.Dock=""Top"" Name=""Label"" FontSize=""20"" FontWeight=""SemiBold"" TextWrapping=""Wrap"" Margin=""0,0,0,8""/><ScrollViewer VerticalScrollBarVisibility=""Auto""><TextBlock Name=""Detail"" TextWrapping=""Wrap"" LineHeight=""23""/></ScrollViewer></DockPanel></Grid></DockPanel></UserControl>";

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
  w.StateChanged+=change;ShowPage(win,()=>{w.StateChanged-=change;clock.Stop();clear();});
 }
 const string ViewLayout=@"<UserControl xmlns=""http://schemas.microsoft.com/winfx/2006/xaml/presentation"" xmlns:x=""http://schemas.microsoft.com/winfx/2006/xaml"" Background=""#101722"" Foreground=""#EFF8FF"" FontSize=""14""><DockPanel Margin=""16"">
 <DockPanel DockPanel.Dock=""Top""><Button Name=""Back"" DockPanel.Dock=""Right"" Padding=""12,5"" Margin=""10,0,0,0"">Zpět</Button><Button Name=""Zoom"" DockPanel.Dock=""Right"" Padding=""12,5"">Detail</Button><TextBlock Foreground=""#6BE4CB"" FontWeight=""SemiBold"" FontSize=""20"">VISE   /   Živý obraz</TextBlock></DockPanel>
 <TextBlock Name=""Note"" DockPanel.Dock=""Bottom"" Margin=""0,14,0,0"" TextWrapping=""Wrap""/>
 <UniformGrid Columns=""2"" Margin=""0,12,0,0""><DockPanel Margin=""0,0,5,0""><TextBlock DockPanel.Dock=""Top"" Margin=""4,5"" Text=""Mandy""/><Border Name=""Left"" Background=""#1C2838""><TextBlock VerticalAlignment=""Center"" HorizontalAlignment=""Center"" Foreground=""#A8BBD3"">Mimo záběr</TextBlock></Border></DockPanel>
 <DockPanel Margin=""5,0,0,0""><TextBlock DockPanel.Dock=""Top"" Margin=""4,5"" Text=""Viki""/><Border Name=""Right"" Background=""#1C2838""><TextBlock VerticalAlignment=""Center"" HorizontalAlignment=""Center"" Foreground=""#A8BBD3"">Mimo záběr</TextBlock></Border></DockPanel></UniformGrid></DockPanel></UserControl>";
}
