using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;

static class ViewResources {
 public static readonly Brush Ink=new SolidColorBrush(Color.FromRgb(39,20,58));
 public static readonly Brush Slate=new SolidColorBrush(Color.FromRgb(81,57,104));
 public static readonly ResourceDictionary Styles=LoadView<ResourceDictionary>("Styles.xaml");
 public static readonly Brush Tide=(Brush)Styles["Pearl"];

 public static T LoadView<T>(string name){
  using(var stream=typeof(ViewResources).Assembly.GetManifestResourceStream(name)){
   if(stream==null)throw new FileNotFoundException("Chybí rozložení okna "+name);
   return (T)XamlReader.Load(stream);
  }
 }
 public static void Brand(Window window){
  using(var stream=typeof(ViewResources).Assembly.GetManifestResourceStream("Kamovice.ico")){
   var icon=new IconBitmapDecoder(stream,BitmapCreateOptions.PreservePixelFormat,BitmapCacheOption.OnLoad);
   window.Icon=icon.Frames.OrderBy(f=>Math.Abs(f.PixelWidth-48)).First();
   var image=window.FindName("Brand") as Image;
   if(image!=null)image.Source=window.Icon;
  }
 }
 static Window CreateNotice(Window owner,string message,string title){
  var dialog=new Window{Title=title,Owner=owner,Width=462,WindowStyle=WindowStyle.None,ResizeMode=ResizeMode.NoResize,
   SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ShowInTaskbar=false,
   AllowsTransparency=true,Background=Brushes.Transparent,Foreground=Brushes.White,FontSize=14};
  dialog.Resources.MergedDictionaries.Add(LoadView<ResourceDictionary>("Styles.xaml"));
  var stack=new StackPanel();
  var heading=new TextBlock{Text=title,FontFamily=new FontFamily("Georgia"),FontSize=25,Margin=new Thickness(0,0,0,16)};
  heading.MouseLeftButtonDown+=(s,e)=>dialog.DragMove();
  Brand(dialog);
  var titleRow=new DockPanel();
  titleRow.Children.Add(new Image{Source=dialog.Icon,Width=36,Height=36,Margin=new Thickness(0,0,12,16)});
  titleRow.Children.Add(heading);
  stack.Children.Add(titleRow);
  stack.Children.Add(new TextBox{Text=message,IsReadOnly=true,TextWrapping=TextWrapping.Wrap,MaxHeight=280,Padding=new Thickness(14),VerticalScrollBarVisibility=ScrollBarVisibility.Auto});
  var ok=new Button{Content="Zavřít",IsDefault=true,IsCancel=true,Background=Tide,Foreground=Ink,Margin=new Thickness(0,20,0,0),Height=40};
  ok.Click+=(s,e)=>{if(dialog.IsVisible)dialog.Close();};
  stack.Children.Add(ok);
  dialog.Content=new Border{Child=stack,Background=new SolidColorBrush(Color.FromRgb(44,30,66)),BorderThickness=new Thickness(1),BorderBrush=Slate,CornerRadius=new CornerRadius(26),Padding=new Thickness(26)};
  return dialog;
 }
 public static void OpalNotice(Window owner,string message,string title){
  CreateNotice(owner,message,title).ShowDialog();
 }
 public static Brush Glass(){return new SolidColorBrush(Color.FromArgb(224,40,27,65));}
 public static void RoundSurface(FrameworkElement element){
  element.SizeChanged+=(sender,args)=>{
   element.Clip=new RectangleGeometry(new Rect(args.NewSize),22,22);
  };
 }
}
