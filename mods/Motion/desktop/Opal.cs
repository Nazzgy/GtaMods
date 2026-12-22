using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Markup;
using System.Windows.Shell;using System.Runtime.InteropServices;
partial class Studio {
 const string OpalStyles=@"<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
 <LinearGradientBrush x:Key='Pearl' StartPoint='0,0' EndPoint='1,0.6'><GradientStop Color='#ACFFF3' Offset='0'/><GradientStop Color='#EAC6FF' Offset='.56'/><GradientStop Color='#FFBAD8' Offset='1'/></LinearGradientBrush>
 <LinearGradientBrush x:Key='Sky' StartPoint='0,0' EndPoint='1,1'><GradientStop Color='#5058AA' Offset='0'/><GradientStop Color='#A961B2' Offset='.46'/><GradientStop Color='#378FAA' Offset='1'/></LinearGradientBrush>
 <Style TargetType='Button'><Setter Property='FocusVisualStyle' Value='{x:Null}'/>
 <Setter Property='BorderBrush' Value='Transparent'/><Setter Property='Background' Value='#583F75'/><Setter Property='Foreground' Value='White'/><Setter Property='Cursor' Value='Hand'/><Setter Property='Padding' Value='11,7'/><Setter Property='Margin' Value='0,0,5,0'/><Setter Property='FontWeight' Value='SemiBold'/>
 <Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'><Border Name='Pill' Background='{TemplateBinding Background}' CornerRadius='9' Padding='{TemplateBinding Padding}' BorderThickness='0'><ContentPresenter Name='ButtonContent' Margin='1' RenderTransformOrigin='0.5,0.5' HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>
 <ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='ButtonContent' Property='Opacity' Value='.85'/></Trigger><Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='ButtonContent' Property='RenderTransform'><Setter.Value><ScaleTransform ScaleX='1.05' ScaleY='1.05'/></Setter.Value></Setter></Trigger><Trigger Property='IsPressed' Value='True'><Setter TargetName='Pill' Property='Opacity' Value='.67'/></Trigger><Trigger Property='IsEnabled' Value='False'><Setter TargetName='Pill' Property='Opacity' Value='.45'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='TextBox'><Setter Property='Foreground' Value='White'/><Setter Property='CaretBrush' Value='#CAFEFF'/><Setter Property='Background' Value='#26193F'/><Setter Property='BorderBrush' Value='#746289'/><Setter Property='Padding' Value='10,7'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='TextBox'><Border Name='Search' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='10' Padding='{TemplateBinding Padding}'><ScrollViewer x:Name='PART_ContentHost'/></Border><ControlTemplate.Triggers><Trigger Property='IsKeyboardFocusWithin' Value='True'><Setter TargetName='Search' Property='BorderBrush' Value='#BFFFF4'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='ListBox'><Setter Property='Foreground' Value='White'/><Setter Property='Background' Value='#271B40'/><Setter Property='BorderThickness' Value='0'/></Style>
 <Style TargetType='ListBoxItem'><Setter Property='HorizontalContentAlignment' Value='Stretch'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ListBoxItem'><Border Name='Row' Background='Transparent' Padding='10,7' Margin='1' CornerRadius='9'><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='Row' Property='Background' Value='#504067'/></Trigger><Trigger Property='IsSelected' Value='True'><Setter TargetName='Row' Property='Background' Value='#70446F'/><Setter Property='Foreground' Value='#BCFFF3'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='ComboBoxItem'><Setter Property='Foreground' Value='White'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ComboBoxItem'><Border Name='Row' Padding='10,6' CornerRadius='10' Background='Transparent'><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property='IsSelected' Value='True'><Setter TargetName='Row' Property='Background' Value='#734574'/></Trigger><Trigger Property='IsHighlighted' Value='True'><Setter TargetName='Row' Property='Background' Value='#55426F'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='ComboBox'><Setter Property='Foreground' Value='White'/><Setter Property='MinWidth' Value='70'/><Setter Property='Padding' Value='10,6'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ComboBox'><Grid Name='Container'>
 <ToggleButton Focusable='False' ClickMode='Press' IsChecked='{Binding IsDropDownOpen,Mode=TwoWay,RelativeSource={RelativeSource TemplatedParent}}'><ToggleButton.Template><ControlTemplate TargetType='ToggleButton'><Border Background='#30204C' CornerRadius='9' BorderThickness='0'><TextBlock Text='⌄' VerticalAlignment='Center' HorizontalAlignment='Right' Foreground='#CDFCF7' Margin='0,0,9,3'/></Border></ControlTemplate></ToggleButton.Template></ToggleButton>
 <Border Padding='{TemplateBinding Padding}' Margin='0,0,16,0' IsHitTestVisible='False'><ContentPresenter Content='{TemplateBinding SelectionBoxItem}' ContentTemplate='{TemplateBinding SelectionBoxItemTemplate}' VerticalAlignment='Center'/></Border>
 <Popup Name='PART_Popup' Placement='Bottom' IsOpen='{TemplateBinding IsDropDownOpen}' AllowsTransparency='True' Focusable='False'><Border Background='#291D42' BorderBrush='#8C7AA9' BorderThickness='1' CornerRadius='14' Padding='4' MinWidth='{Binding ActualWidth,ElementName=Container}' MaxHeight='{TemplateBinding MaxDropDownHeight}'><ScrollViewer VerticalScrollBarVisibility='Auto' CanContentScroll='True'><ItemsPresenter/></ScrollViewer></Border></Popup></Grid></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='Slider'><Setter Property='MinHeight' Value='18'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Slider'><Grid><Track x:Name='PART_Track'><Track.DecreaseRepeatButton><RepeatButton Command='Slider.DecreaseLarge'><RepeatButton.Template><ControlTemplate TargetType='RepeatButton'><Border Background='#FF8AC8' Height='5' CornerRadius='3'/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Command='Slider.IncreaseLarge'><RepeatButton.Template><ControlTemplate TargetType='RepeatButton'><Border Background='#75628D' Height='5' CornerRadius='3'/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.IncreaseRepeatButton><Track.Thumb><Thumb Width='14' Height='14'><Thumb.Template><ControlTemplate TargetType='Thumb'><Ellipse Fill='#FF9AD6'/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='ToolTip'><Setter Property='Foreground' Value='White'/><Setter Property='MaxWidth' Value='400'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ToolTip'><Border Background='#302144' BorderBrush='#866C94' BorderThickness='1' Padding='12,8' CornerRadius='14'><ContentPresenter><ContentPresenter.Resources><Style TargetType='TextBlock'><Setter Property='TextWrapping' Value='Wrap'/></Style></ContentPresenter.Resources></ContentPresenter></Border></ControlTemplate></Setter.Value></Setter></Style>
 <Style TargetType='CheckBox'><Setter Property='Cursor' Value='Hand'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='CheckBox'>
 <StackPanel Orientation='Horizontal' Background='Transparent'><Border Name='Tick' Background='#302047' BorderBrush='#90739E' BorderThickness='1' Width='17' Height='17' CornerRadius='6'><Path Name='Mark' Stroke='#251A37' StrokeThickness='2' Data='M 3,8 L 6,11 L 12,4' Visibility='Hidden'/></Border><ContentPresenter VerticalAlignment='Center' Margin='6,0,0,0' RecognizesAccessKey='True'/></StackPanel>
 <ControlTemplate.Triggers><Trigger Property='IsChecked' Value='True'><Setter TargetName='Tick' Property='Background' Value='{StaticResource Pearl}'/><Setter TargetName='Mark' Property='Visibility' Value='Visible'/></Trigger><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='Tick' Property='BorderBrush' Value='#BCFFF9'/></Trigger><Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='Tick' Property='BorderBrush' Value='#FF91CE'/></Trigger><Trigger Property='IsEnabled' Value='False'><Setter Property='Opacity' Value='.45'/></Trigger></ControlTemplate.Triggers>
 </ControlTemplate></Setter.Value></Setter></Style>
 <ControlTemplate x:Key='PageArea' TargetType='RepeatButton'><Border Background='Transparent'/></ControlTemplate>
 <ControlTemplate x:Key='VerticalScroll' TargetType='ScrollBar'>
 <Track x:Name='PART_Track' Orientation='Vertical' IsDirectionReversed='true'>
 <Track.DecreaseRepeatButton><RepeatButton Focusable='False' Command='ScrollBar.PageUpCommand' Template='{StaticResource PageArea}'/></Track.DecreaseRepeatButton>
 <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType='Thumb'><Border Name='Grip' Margin='2' CornerRadius='5' Background='#967DAE'/><ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='Grip' Property='Background' Value='#FFACDC'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
 <Track.IncreaseRepeatButton><RepeatButton Focusable='False' Command='ScrollBar.PageDownCommand' Template='{StaticResource PageArea}'/></Track.IncreaseRepeatButton></Track></ControlTemplate>
<ControlTemplate x:Key='HorizontalScroll' TargetType='ScrollBar'>
 <Track x:Name='PART_Track' Orientation='Horizontal' IsDirectionReversed='false'>
 <Track.DecreaseRepeatButton><RepeatButton Focusable='False' Command='ScrollBar.PageLeftCommand' Template='{StaticResource PageArea}'/></Track.DecreaseRepeatButton>
 <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType='Thumb'><Border Name='Grip' Margin='2' CornerRadius='5' Background='#967DAE'/><ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='Grip' Property='Background' Value='#FFACDC'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
 <Track.IncreaseRepeatButton><RepeatButton Focusable='False' Command='ScrollBar.PageRightCommand' Template='{StaticResource PageArea}'/></Track.IncreaseRepeatButton></Track></ControlTemplate>
 <Style TargetType='ScrollBar'><Setter Property='Width' Value='11'/><Setter Property='Template' Value='{StaticResource VerticalScroll}'/><Style.Triggers><Trigger Property='Orientation' Value='Horizontal'><Setter Property='Width' Value='Auto'/><Setter Property='Height' Value='11'/><Setter Property='Template' Value='{StaticResource HorizontalScroll}'/></Trigger></Style.Triggers></Style>
 </ResourceDictionary>";
 const string OpalShell=@"<DockPanel xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml' xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' LastChildFill='True' Margin='0'>
 <Grid Name='Header' DockPanel.Dock='Top' Margin='20,0,20,0' Height='92'>
 <Border Background='Transparent' Margin='16,14,0,0' Width='204' Height='78' VerticalAlignment='Top' HorizontalAlignment='Left'><Image Stretch='Uniform' RenderOptions.BitmapScalingMode='HighQuality'/></Border>
 <Border CornerRadius='14' Background='#EE291D45' Margin='0,14,0,0' HorizontalAlignment='Center' VerticalAlignment='Top' Padding='5,3' BorderThickness='1' BorderBrush='Transparent'><StackPanel Orientation='Horizontal' Name='Sections'/></Border>
 <Border CornerRadius='14' Background='#EE291D45' Margin='0,14,16,0' HorizontalAlignment='Right' Padding='5,3' BorderThickness='1' BorderBrush='Transparent' VerticalAlignment='Top'><StackPanel Orientation='Horizontal'><StackPanel.Resources>
 <Style TargetType='Button'>
  <Setter Property='FocusVisualStyle' Value='{x:Null}'/>
  <Setter Property='Cursor' Value='Hand'/>
  <Setter Property='Foreground' Value='White'/>
  <Setter Property='Template'><Setter.Value>
   <ControlTemplate TargetType='Button'>
    <Border Background='Transparent' Padding='{TemplateBinding Padding}' BorderThickness='1'>
     <ContentPresenter Name='Glyph' TextElement.Foreground='{TemplateBinding Foreground}' HorizontalAlignment='Center' VerticalAlignment='Center'/>
    </Border>
    <ControlTemplate.Triggers>
     <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='Glyph' Property='TextElement.Foreground' Value='#ACFFF3'/></Trigger>
     <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='Glyph' Property='TextElement.Foreground' Value='#FF98CF'/></Trigger>
     <Trigger Property='IsPressed' Value='True'><Setter TargetName='Glyph' Property='Opacity' Value='.6'/></Trigger>
    </ControlTemplate.Triggers>
   </ControlTemplate>
  </Setter.Value></Setter>
 </Style>
</StackPanel.Resources>
<Button Name='Full' Padding='5' Margin='0' FontSize='16' FontFamily='Segoe MDL2 Assets' Background='Transparent' Content='&#xE740;' ToolTip='Celá obrazovka • F11'/>
<Button Name='Minimize' Padding='7' Margin='0' FontSize='12' FontFamily='Segoe MDL2 Assets' Background='Transparent' Content='&#xE921;' ToolTip='Minimalizovat'/>
<Button Name='Maximize' Padding='7' Margin='0' FontSize='12' FontFamily='Segoe MDL2 Assets' Background='Transparent' Content='&#xE922;' ToolTip='Maximalizovat'/>
<Button Name='CloseStudio' Padding='7' Margin='0' FontSize='12' FontFamily='Segoe MDL2 Assets' Foreground='#FFBAD8' Background='Transparent' Content='&#xE8BB;' ToolTip='Zavřít Kamovice'/></StackPanel></Border>
 </Grid></DockPanel>";
 Grid header; WindowState oldState;
 Button[] sections=new Button[9];
 void Highlight(int n){
  for(int i=0;i<sections.Length;i++){

   sections[i].Background=i==n?Brushes.LavenderBlush:Brushes.Transparent;
   sections[i].Foreground=i==n?Ink:Brushes.White;
  }
 }
 [DllImport("motion_atlas.dll",CallingConvention=CallingConvention.Cdecl)] static extern void atlas_workspace(int files);
 void OpenSection(int n){
  switch(n){
   case 0:Home();if(mode!="Clips"||live)Mode("Clips");break;
   case 1:OpenWorkspace(true);break;
   case 7:OpenLanding();break;
   case 8:OpenEffects();break;

   case 4:OpenBlender();break;
   case 2:Cast(lastCast??"cs_"+actor,null);break;
   case 3:Wardrobe();break;
   case 5:OpenView();break;
   case 6:OpalSettings();break;
  }
 }
 void OpenLanding(){
  if(atlas==null){atlas=new AtlasPanel(this);w.Closed+=(sender,args)=>atlas.Shutdown();}
  if(page!=atlas)ShowPage(atlas,atlas.Release);
  atlas.Visibility=Visibility.Visible;atlas.Landing();Highlight(7);
 }
 void Frame(bool scene){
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
 static Window CreateNotice(Window owner,string message,string title){
  var dialog=new Window{Title=title,Owner=owner,Width=462,WindowStyle=WindowStyle.None,ResizeMode=ResizeMode.NoResize,
   SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ShowInTaskbar=false,
   AllowsTransparency=true,Background=Brushes.Transparent,Foreground=Brushes.White,FontSize=14};
  dialog.Resources.MergedDictionaries.Add((ResourceDictionary)XamlReader.Parse(OpalStyles));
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
 static void OpalNotice(Window owner,string message,string title){
  CreateNotice(owner,message,title).ShowDialog();
 }
 void OpalSettings(){
  var block=new StackPanel{Width=640,VerticalAlignment=VerticalAlignment.Center};
  block.Children.Add(new TextBlock{Text="Nastavení",FontFamily=new FontFamily("Georgia"),FontSize=30});
  foreach(var pair in new[]{new[]{"Hra",game},new[]{"VODKA",runner},new[]{"Blender",blender}}){
   block.Children.Add(new TextBlock{Text=pair[0],Foreground=Brushes.PaleTurquoise,Margin=new Thickness(0,18,0,4)});
   block.Children.Add(new Border{Background=new SolidColorBrush(Color.FromArgb(110,27,17,45)),CornerRadius=new CornerRadius(16),Padding=new Thickness(13,9,13,9),Child=new TextBlock{Text=String.IsNullOrEmpty(pair[1])?"Nevybráno":pair[1],TextWrapping=TextWrapping.Wrap}});
  }
  var edit=new Button{Content="Změnit cesty",Background=Tide,Foreground=Ink,Margin=new Thickness(0,24,0,0)};
  edit.Click+=(s,e)=>{ChoosePaths();OpalSettings();};block.Children.Add(edit);
  var video=new Button{Content="Ze hry   /   Živý obraz",Margin=new Thickness(0,12,0,0)};
  video.Click+=(s,e)=>OpenView();block.Children.Add(video);
  var editor=new Button{Content="Rozšířený editor světa",Margin=new Thickness(0,12,0,0)};
  editor.Click+=(s,e)=>OpenSection(1);block.Children.Add(editor);
  var settings=new UserControl{Foreground=Brushes.White,Content=new Border{Child=new ScrollViewer{Content=block,VerticalScrollBarVisibility=ScrollBarVisibility.Auto},Padding=new Thickness(32),BorderThickness=new Thickness(1),BorderBrush=Slate,Background=Glass(),CornerRadius=new CornerRadius(28),HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center}};
  ShowPage(settings,null);Highlight(6);
 }
 static Brush Glass(){return new SolidColorBrush(Color.FromArgb(224,40,27,65));}
 static void RoundSurface(FrameworkElement element){
  element.SizeChanged+=(sender,args)=>{
   element.Clip=new RectangleGeometry(new Rect(args.NewSize),22,22);
  };
 }
 Grid opalRoot;
 void OpalInit(){

  WindowChrome.SetWindowChrome(w,chrome);
  var styles=(ResourceDictionary)XamlReader.Parse(OpalStyles);
  w.Resources.MergedDictionaries.Add(styles);
  w.Background=(Brush)styles["Sky"];Tide=(Brush)styles["Pearl"];
  w.Title="Kamovice";
  var shell=(DockPanel)XamlReader.Parse(OpalShell);var outer=new Grid();opalRoot=outer;w.Content=outer;
  header=(Grid)shell.FindName("Header");shell.Children.Remove(header);header.VerticalAlignment=VerticalAlignment.Top;
  outer.SizeChanged+=(s,e)=>{double z=Math.Max(.8,Math.Min(1.6,Math.Min(w.ActualWidth/1480,w.ActualHeight/825)));header.LayoutTransform=new ScaleTransform(z,z);chrome.CaptionHeight=62*z-6;if(pages.Margin.Top>0)pages.Margin=new Thickness(20,100*z,20,18);};outer.Children.Add(pages);outer.Children.Add(header);Frame(false);
  var logo=(Border)header.Children[0];
  using(var stream=typeof(Studio).Assembly.GetManifestResourceStream("Kamovice.png")){
   var png=new System.Windows.Media.Imaging.PngBitmapDecoder(stream,System.Windows.Media.Imaging.BitmapCreateOptions.PreservePixelFormat,System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
   ((Image)logo.Child).Source=png.Frames[0];
  }
  WindowChrome.SetIsHitTestVisibleInChrome(logo,true);
  logo.Cursor=Cursors.Hand;logo.ToolTip="Projekty";
  logo.MouseLeftButtonUp+=(s,e)=>{OpenLanding();e.Handled=true;};
  WindowChrome.SetIsHitTestVisibleInChrome(header.Children[1],true);
  WindowChrome.SetIsHitTestVisibleInChrome(header.Children[2],true);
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
  ((Border)header.Children[2]).SetBinding(FrameworkElement.HeightProperty,new System.Windows.Data.Binding("ActualHeight"){Source=header.Children[1]});
  ((Button)shell.FindName("Full")).Click+=(s,e)=>FullScreen();
  var photo=System.IO.Path.Combine(Root,"Library","Opal.jpg");
  if(System.IO.File.Exists(photo)){
   try{var img=new System.Windows.Media.Imaging.BitmapImage();img.BeginInit();img.CacheOption=System.Windows.Media.Imaging.BitmapCacheOption.OnLoad;img.UriSource=new Uri(photo);img.EndInit();img.Freeze();w.Background=new ImageBrush(img){Stretch=Stretch.UniformToFill};}
   catch(System.IO.IOException){w.Title+="  /  Pozadí nelze načíst";}
   catch(NotSupportedException){w.Title+="  /  Nepodporované pozadí";}
  }
  outer.Background=w.Background;
  w.Background=Ink;
  var menu=(StackPanel)shell.FindName("Sections");
  var labels=new[]{"Animace","Svět","Šatník","Postavy","Blender","Ze hry","Nastavení","Projekty","Efekty"};
  var icons=new[]{"M1,3 H17 V15 H1 Z M7,6 L12,9 7,12 Z","M9,1 A8,8 0 1 1 8.99,1 M1,9 H17 M9,1 Q2,9 9,17 Q16,9 9,1","M9,1 A3,3 0 1 1 8.99,1 M2,16 Q3,8 9,10 L16,16 Z","M6,2 Q9,6 12,2 L17,5 15,9 13,8 V17 H5 V8 L3,9 1,5 Z","M1,7 H7 L3,3 M7,7 L2,12 M7,7 L12,4 L7,1 M12,4 C21,5 19,17 11,17 C3,17 3,6 12,4 M14,11 A3,3 0 1 1 8,11 A3,3 0 1 1 14,11","M2,2 H16 V16 H2 Z","M1,5 H4 M9,5 H17 M1,13 H10 M15,13 H17 M6.5,2.5 A2.5,2.5 0 1 1 6.49,2.5 M12.5,10.5 A2.5,2.5 0 1 1 12.49,10.5","M1,4 Q1,3 2,3 H7 L9,5 H16 Q17,5 17,6 V14 Q17,15 16,15 H2 Q1,15 1,14 Z M1,7 H17","M7,2 Q7,9 1,10 Q7,11 7,17 Q8,11 14,10 Q8,9 7,2 Z M14,0 V6 M11,3 H17 M15,13 V17 M13,15 H17"};
  for(int i=0;i<labels.Length;i++){

   int index=i;
   var contentRow=new StackPanel{Orientation=Orientation.Horizontal};
   var icon=new System.Windows.Shapes.Path{Data=Geometry.Parse(icons[i==2?3:i]),StrokeThickness=1.35,Width=17,Height=17,Stretch=Stretch.Uniform,Margin=new Thickness(0,0,6,0)};
   icon.SetBinding(System.Windows.Shapes.Shape.StrokeProperty,new System.Windows.Data.Binding("Foreground"){RelativeSource=new System.Windows.Data.RelativeSource(System.Windows.Data.RelativeSourceMode.FindAncestor,typeof(Button),1)});
   contentRow.Children.Add(icon);
   contentRow.Children.Add(new TextBlock{Text=labels[i],FontSize=16});
   var b=new Button{Content=contentRow,Margin=new Thickness(1),Padding=new Thickness(10,6,10,6)};
   if(i==2)b.ToolTip="Postavy a šatník";if(i==5||i==3)b.Visibility=Visibility.Collapsed;
   b.Click+=(s,e)=>OpenSection(index);if(i==8){b.ToolTip="Efekty GTA VI · nové okno";menu.Children.Insert(2,b);}else if(i==7)menu.Children.Insert(2,b);else menu.Children.Add(b);sections[i]=b;
  }
  Highlight(0);
  w.PreviewKeyDown+=(s,e)=>{
   if(e.Key==Key.V&&Keyboard.Modifiers==ModifierKeys.None&&page!=null&&page==atlas&&!(Keyboard.FocusedElement is TextBox)&&atlas.TogglePrint()){e.Handled=true;return;}
   if(e.Key==Key.F11){FullScreen();e.Handled=true;return;}
   if(e.Key!=Key.K||Keyboard.Modifiers!=ModifierKeys.Control)return;
   var field=page==null?query:page==atlas?atlas.SearchBox():page.FindName("Search") as TextBox;
   if(field!=null){
    var people=page==null?null:page.FindName("PeopleButton") as Button;
    if(people!=null&&!field.IsVisible){people.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));page.UpdateLayout();}
    field.Focus();field.SelectAll();e.Handled=true;
   }
  };
 }
}
