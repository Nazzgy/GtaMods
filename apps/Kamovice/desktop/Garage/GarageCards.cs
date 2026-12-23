using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

sealed partial class GarageController {
 FrameworkElement Icon(string key){
  var pin=pins.FirstOrDefault(p=>p.Key==key);
  if(pin!=null)return new System.Windows.Shapes.Path{Data=((System.Windows.Shapes.Path)pin.Button.Content).Data,
   Fill=ViewResources.Tide,Height=23,Width=26,Stretch=Stretch.Uniform};
  string glyph=key=="special"?"★":key=="audio"?"♫":key=="paint"?"◒":key=="finish"?"◩":key=="unknown"?"?":"✦";
  return new TextBlock{Text=glyph,FontSize=22,Foreground=ViewResources.Tide,HorizontalAlignment=HorizontalAlignment.Center};
 }
 Button Card(string title,string subtitle,FrameworkElement visual,bool active,bool product){
  var panel=new StackPanel();
  panel.Children.Add(visual);
  panel.Children.Add(new TextBlock{Text=(active?"✓  ":"")+title,TextAlignment=TextAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis,
   TextWrapping=TextWrapping.Wrap,MaxHeight=36,LineHeight=17,FontSize=13,FontWeight=FontWeights.SemiBold,Foreground=Brushes.White,Margin=new Thickness(0,4,0,1)});
  panel.Children.Add(new TextBlock{Text=subtitle,TextAlignment=TextAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis,
   FontSize=11,Foreground=active?Brushes.White:new SolidColorBrush(Color.FromRgb(188,185,211))});
  var button=new Button{Style=(Style)root.FindResource("ShelfCard"),Content=panel,Padding=new Thickness(5,7,5,7),
    Margin=new Thickness(3),MinHeight=product?95:81,Background=active?new SolidColorBrush(Color.FromRgb(59,95,98)):new SolidColorBrush(Color.FromRgb(54,44,78))};
  System.Windows.Automation.AutomationProperties.SetName(button,title);
  return button;
 }
 static Color FromRgb(string rgb){return (Color)ColorConverter.ConvertFromString("#"+rgb);}
 static Border Swatch(string rgb){
  var gloss=new LinearGradientBrush{StartPoint=new Point(.1,0),EndPoint=new Point(.85,1)};
  gloss.GradientStops.Add(new GradientStop(Color.FromArgb(78,255,255,255),0));
  gloss.GradientStops.Add(new GradientStop(Colors.Transparent,.36));
  gloss.GradientStops.Add(new GradientStop(Colors.Transparent,.65));
  gloss.GradientStops.Add(new GradientStop(Color.FromArgb(82,0,0,0),1));
  return new Border{Height=41,CornerRadius=new CornerRadius(8),Background=new SolidColorBrush(FromRgb(rgb)),Child=new Border{Background=gloss,CornerRadius=new CornerRadius(8)}};
 }
 string PaintChannel(string id){
  string slot=knownSlots[id];
  return slot=="FDB508CB"?"Primary":slot=="5A3D8325"?"Pearlescent":"Secondary";
 }
 internal static string PaintName(string rgb){
  Color c=FromRgb(rgb);
  double r=c.R,g=c.G,b=c.B,hi=Math.Max(r,Math.Max(g,b)),lo=Math.Min(r,Math.Min(g,b)),diff=hi-lo;
  if(hi<25)return "Black";
  if(diff<13)return hi>224?"White":hi>160?"Silver":hi<85?"Charcoal":"Grey";
  double h=60*(hi==r?(g-b)/diff:hi==g?2+(b-r)/diff:4+(r-g)/diff);
  if(h<0)h+=360;
  if(h>12&&h<48&&hi<155)return "Brown";
  if(h>12&&h<50&&lo>125)return "Beige";
  string tone=h<14||h>=348?"Red":h<40?"Orange":h<65?"Yellow":h<158?"Green":h<187?"Teal":h<255?"Blue":h<296?"Purple":"Pink";
  return (hi<128?"Dark ":lo>130?"Light ":"")+tone;
 }
 void DrawSamples(Panel shelf){
  Txt("ShopCount").Text="VZORNÍK   /   JEN 3D NÁHLED";
  var reset=new Button{Content="Vrátit původní lak",Margin=new Thickness(3),Padding=new Thickness(3),FontSize=11};
  reset.Click+=(s,e)=>{trial=null;RefreshPaint();Options();};shelf.Children.Add(reset);
  foreach(string rgb in "101218 535965 B9C2CE F8F6F1 592541 AA1534 D52C33 F36623 FAB531 FAE15F A5D837 328451 114234 159A9D 76DFE8 508FD1 2548AB 1A224B 6439AB B59CFF DE469D 692D24 B78454".Split(' ')){
   var b=Card(PaintName(rgb),"#"+rgb,Swatch(rgb),trial==rgb,true);
   b.Click+=(s,e)=>{trial=rgb;RefreshPaint();Options();BuildNote();};
   shelf.Children.Add(b);
  }
 }
}
