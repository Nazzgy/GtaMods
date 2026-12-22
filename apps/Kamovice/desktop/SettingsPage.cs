using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

static class SettingsPage {
 public static void Show(PageHost pages,StudioPaths paths,Action<Section> navigate){
  var block=new StackPanel{Width=640,VerticalAlignment=VerticalAlignment.Center};
  block.Children.Add(new TextBlock{Text="Nastavení",FontFamily=new FontFamily("Georgia"),FontSize=30});
  foreach(var pair in new[]{new[]{"Hra",paths.Game},new[]{"VODKA",paths.Runner},new[]{"Blender",paths.Blender}}){
   block.Children.Add(new TextBlock{Text=pair[0],Foreground=Brushes.PaleTurquoise,Margin=new Thickness(0,18,0,4)});
   block.Children.Add(new Border{Background=new SolidColorBrush(Color.FromArgb(110,27,17,45)),CornerRadius=new CornerRadius(16),Padding=new Thickness(13,9,13,9),Child=new TextBlock{Text=String.IsNullOrEmpty(pair[1])?"Nevybráno":pair[1],TextWrapping=TextWrapping.Wrap}});
  }
  var edit=new Button{Content="Změnit cesty",Background=ViewResources.Tide,Foreground=ViewResources.Ink,Margin=new Thickness(0,24,0,0)};
  edit.Click+=(s,e)=>{paths.ChoosePaths(pages.Window);Show(pages,paths,navigate);};block.Children.Add(edit);
  var video=new Button{Content="Ze hry   /   Živý obraz",Margin=new Thickness(0,12,0,0)};
  video.Click+=(s,e)=>navigate(Section.Live);block.Children.Add(video);
  var editor=new Button{Content="Rozšířený editor světa",Margin=new Thickness(0,12,0,0)};
  editor.Click+=(s,e)=>navigate(Section.World);block.Children.Add(editor);
  var settings=new UserControl{Foreground=Brushes.White,Content=new Border{Child=new ScrollViewer{Content=block,VerticalScrollBarVisibility=ScrollBarVisibility.Auto},Padding=new Thickness(32),BorderThickness=new Thickness(1),BorderBrush=ViewResources.Slate,Background=ViewResources.Glass(),CornerRadius=new CornerRadius(28),HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center}};
  pages.Show(settings,null,Section.Settings);
 }
}
