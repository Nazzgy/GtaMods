using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shell;

enum Section { Animation, World, Wardrobe, Characters, Blender, Live, Settings, Projects, Effects, Garage }

// The host owns the WPF tree and page lifetime. Feature controllers own page content.
sealed class PageHost {
 readonly Window w;
 readonly Grid pages=new Grid();
 readonly UIElement home;
 Action releasePage;
 bool keepCurrent;
 public Window Window {get{return w;}}
 public FrameworkElement Logo {get;private set;}
 public IEnumerable<FrameworkElement> HeaderOverlays {get{return header.Children.Cast<FrameworkElement>();}}
 public void SetHeaderVisible(bool visible){header.Visibility=visible?Visibility.Visible:Visibility.Collapsed;}
 public UserControl Current {get;private set;}
 public Section Selected {get;private set;}
 public bool IsHome {get{return Current==null&&home.Visibility==Visibility.Visible;}}
 public event Action LeavingHome;

 public PageHost(Window window,Action<Section> navigate){
  w=window;
  ViewResources.Brand(w);
  home=(UIElement)w.Content;
  w.Content=null;
  pages.Children.Add(home);
  InitializeChrome(navigate);
  w.Closed+=(s,e)=>Home();
  // Let nested controls close their own panels before navigating away.
  w.KeyDown+=(s,e)=>{
   if(Current!=null&&e.Key==Key.Escape&&!e.Handled){Home();e.Handled=true;}
  };
  w.PreviewKeyDown+=(s,e)=>{
   if(e.Key==Key.F11){FullScreen();e.Handled=true;}
  };
 }

 public void Home(){
  var old=Current;
  if(old==null)return;
  var stop=releasePage;
  Current=null;
  releasePage=null;
  if(stop!=null)stop();
  if(keepCurrent)old.Visibility=Visibility.Collapsed;
  else pages.Children.Remove(old);
  home.Visibility=Visibility.Visible;
  Highlight(Section.Animation);
 }

 public void Show(UserControl next,Action stop,Section section,bool keepAlive=false){
  Home();
  if(LeavingHome!=null)LeavingHome();
  home.Visibility=Visibility.Collapsed;
  Current=next;
  releasePage=stop;
  keepCurrent=keepAlive;
  if(!pages.Children.Contains(next))pages.Children.Add(next);
  next.Visibility=Visibility.Visible;
  Highlight(section);
 }

 Grid header; WindowState oldState;
 readonly Button[] sections=new Button[Enum.GetValues(typeof(Section)).Length];
 public void Highlight(Section section){
  Selected=section;
  int n=(int)section;
  for(int i=0;i<sections.Length;i++){
   sections[i].Background=i==n?Brushes.LavenderBlush:Brushes.Transparent;
   sections[i].Foreground=i==n?ViewResources.Ink:Brushes.White;
  }
 }
 public void Frame(bool scene){
  pages.Margin=scene?new Thickness(0):new Thickness(20,100*header.LayoutTransform.Value.M11,20,18);
  header.Visibility=Visibility.Visible;
 }
 readonly WindowChrome chrome=new WindowChrome{
  CaptionHeight=70,ResizeBorderThickness=new Thickness(6),
  GlassFrameThickness=new Thickness(0),UseAeroCaptionButtons=false,CornerRadius=new CornerRadius(14)
 };
 void FullScreen(){
  if(w.WindowStyle==WindowStyle.None){w.WindowState=WindowState.Normal;w.WindowStyle=WindowStyle.SingleBorderWindow;WindowChrome.SetWindowChrome(w,chrome);w.WindowState=oldState;}
  else{oldState=w.WindowState;w.WindowState=WindowState.Normal;w.WindowStyle=WindowStyle.None;WindowChrome.SetWindowChrome(w,null);w.WindowState=WindowState.Maximized;}
 }
 void InitializeChrome(Action<Section> navigate){

  WindowChrome.SetWindowChrome(w,chrome);
  var styles=ViewResources.Styles;
  w.Resources.MergedDictionaries.Add(styles);
  w.Background=(Brush)styles["Sky"];
  w.Title="Kamovice";
  var shell=ViewResources.LoadView<DockPanel>("Shell.xaml");var outer=new Grid();w.Content=outer;
  header=(Grid)shell.FindName("Header");shell.Children.Remove(header);header.VerticalAlignment=VerticalAlignment.Top;
  outer.SizeChanged+=(s,e)=>{double z=Math.Max(.65,Math.Min(1.6,Math.Min(w.ActualWidth/1580,w.ActualHeight/825)));header.LayoutTransform=new ScaleTransform(z,z);chrome.CaptionHeight=62*z-6;if(pages.Margin.Top>0)pages.Margin=new Thickness(20,100*z,20,18);};outer.Children.Add(pages);outer.Children.Add(header);Frame(false);
  var logo=(Border)shell.FindName("Logo");
  var navigation=(Border)shell.FindName("Navigation");
  var actions=(Border)shell.FindName("WindowActions");
  Logo=logo;
  using(var stream=typeof(PageHost).Assembly.GetManifestResourceStream("Kamovice.png")){
   var png=new System.Windows.Media.Imaging.PngBitmapDecoder(stream,System.Windows.Media.Imaging.BitmapCreateOptions.PreservePixelFormat,System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
   ((Image)logo.Child).Source=png.Frames[0];
  }
  WindowChrome.SetIsHitTestVisibleInChrome(logo,true);
  logo.Cursor=Cursors.Hand;logo.ToolTip="Projekty";
  logo.MouseLeftButtonUp+=(s,e)=>{navigate(Section.Projects);e.Handled=true;};
  WindowChrome.SetIsHitTestVisibleInChrome(navigation,true);
  WindowChrome.SetIsHitTestVisibleInChrome(actions,true);
  var max=(Button)shell.FindName("Maximize");
  max.Click+=(s,e)=>{
   if(w.WindowStyle==WindowStyle.None)FullScreen();
   else w.WindowState=w.WindowState==WindowState.Maximized?WindowState.Normal:WindowState.Maximized;
  };
  w.StateChanged+=(s,e)=>{
   bool large=w.WindowState==WindowState.Maximized;
   max.Content=large?"\uE923":"\uE922";
   max.ToolTip=large?"Obnovit velikost":"Maximalizovat";
  };
  ((Button)shell.FindName("Minimize")).Click+=(s,e)=>w.WindowState=WindowState.Minimized;
  ((Button)shell.FindName("CloseStudio")).Click+=(s,e)=>w.Close();
  actions.SetBinding(FrameworkElement.HeightProperty,new System.Windows.Data.Binding("ActualHeight"){Source=navigation});
  ((Button)shell.FindName("Full")).Click+=(s,e)=>FullScreen();
  var photo=System.IO.Path.Combine(StudioPaths.Root,"Library","Opal.jpg");
  if(System.IO.File.Exists(photo)){
   try{var img=new System.Windows.Media.Imaging.BitmapImage();img.BeginInit();img.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;img.UriSource=new Uri(photo);img.EndInit();img.Freeze();w.Background=new ImageBrush(img){Stretch=Stretch.UniformToFill};}
   catch(System.IO.IOException){w.Title+="  /  Pozadí nelze načíst";}
   catch(NotSupportedException){w.Title+="  /  Nepodporované pozadí";}
  }
  outer.Background=w.Background;
  w.Background=ViewResources.Ink;
  var menu=(StackPanel)shell.FindName("Sections");
  var labels=new[]{"Animace","Svět","Šatník","Postavy","Blender","Ze hry","Nastavení","Projekty","Efekty","Garáž"};
  var icons=new[]{"M1,3 H17 V15 H1 Z M7,6 L12,9 7,12 Z","M9,1 A8,8 0 1 1 8.99,1 M1,9 H17 M9,1 Q2,9 9,17 Q16,9 9,1","M9,1 A3,3 0 1 1 8.99,1 M2,16 Q3,8 9,10 L16,16 Z","M6,2 Q9,6 12,2 L17,5 15,9 13,8 V17 H5 V8 L3,9 1,5 Z","M1,7 H7 L3,3 M7,7 L2,12 M7,7 L12,4 L7,1 M12,4 C21,5 19,17 11,17 C3,17 3,6 12,4 M14,11 A3,3 0 1 1 8,11 A3,3 0 1 1 14,11","M2,2 H16 V16 H2 Z","M1,5 H4 M9,5 H17 M1,13 H10 M15,13 H17 M6.5,2.5 A2.5,2.5 0 1 1 6.49,2.5 M12.5,10.5 A2.5,2.5 0 1 1 12.49,10.5","M1,4 Q1,3 2,3 H7 L9,5 H16 Q17,5 17,6 V14 Q17,15 16,15 H2 Q1,15 1,14 Z M1,7 H17","M7,2 Q7,9 1,10 Q7,11 7,17 Q8,11 14,10 Q8,9 7,2 Z M14,0 V6 M11,3 H17 M15,13 V17 M13,15 H17","M1,13 V8 L3,7 5,3 H13 L15,7 17,8 V13 H1 Z M3,13 V16 M15,13 V16 M3,7 H15 M4,10 H6 M12,10 H14"};
  for(int i=0;i<labels.Length;i++){
   Section section=(Section)i;
   var contentRow=new StackPanel{Orientation=Orientation.Horizontal};
   var icon=new System.Windows.Shapes.Path{Data=Geometry.Parse(icons[section==Section.Wardrobe?(int)Section.Characters:i]),StrokeThickness=1.35,Width=17,Height=17,Stretch=Stretch.Uniform,Margin=new Thickness(0,0,6,0)};
   icon.SetBinding(System.Windows.Shapes.Shape.StrokeProperty,new System.Windows.Data.Binding("Foreground"){RelativeSource=new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.FindAncestor,typeof(Button),1)});
   contentRow.Children.Add(icon);
   contentRow.Children.Add(new TextBlock{Text=labels[i],FontSize=16});
   var b=new Button{Content=contentRow,Margin=new Thickness(1),Padding=new Thickness(7,6,7,6)};
   if(section==Section.Wardrobe)b.ToolTip="Postavy a šatník";
   if(section==Section.Live||section==Section.Characters)b.Visibility=Visibility.Collapsed;
   b.Click+=(s,e)=>navigate(section);
   if(section==Section.Effects)b.ToolTip="Efekty na postavě  ·  Ctrl + K";
   if(section==Section.Effects||section==Section.Projects)menu.Children.Insert(2,b);
   else if(section==Section.Garage)menu.Children.Insert(5,b);
   else menu.Children.Add(b);
   sections[i]=b;
  }
  Highlight(Section.Animation);
 }
}
