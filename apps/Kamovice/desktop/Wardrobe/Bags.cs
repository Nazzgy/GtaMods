using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

sealed partial class WardrobeController {
 sealed partial class Preview {
  readonly Dictionary<string,BitmapSource> bagImages=new Dictionary<string,BitmapSource>();
  static async Task<BitmapSource> BagThumb(BagSkin skin,CancellationToken token){
   var path=skin.Cache;
   if(File.Exists(path)){
    try{
     using(var f=File.OpenRead(path)){
      var image=BitmapFrame.Create(f,BitmapCreateOptions.None,BitmapCacheOption.OnLoad);
      image.Freeze();return image;
     }
    }catch(IOException){}catch(FileFormatException){}catch(NotSupportedException){}catch(UnauthorizedAccessException){}
   }
   var asset=await Task.Run(()=>Asset.FetchCommand(StudioPaths.Root,skin.Command,token),token);
   token.ThrowIfCancellationRequested();
   asset.Mount();
   var box=asset.Group.Bounds;
   if(box.IsEmpty)throw new InvalidDataException("Chybí model tašky.");
   var bmp=Snapshot(asset.Group,480,480,box.SizeY>box.SizeX?1.35:.22,1.08);
   try{
    Directory.CreateDirectory(Path.GetDirectoryName(path));
    var encoder=new PngBitmapEncoder();encoder.Frames.Add(BitmapFrame.Create(bmp));
    using(var f=File.Create(path))encoder.Save(f);
   }catch(IOException){}catch(UnauthorizedAccessException){}
   return bmp;
  }
  sealed partial class ZonePane {
   string bagKey,bagSearch;
   int bagAnchor;
   void ShowBags(string key){
    if(key!=null){bagAnchor=anchor;bagSearch=itemSearch.Text;}
    bagKey=key;
    layer=null;itemSearch.Text=key==null?bagSearch:"";layer="Tašky";
    anchor=key==null?bagAnchor:0;
    RenderTiles();
   }
   async Task BagTiles(CancellationToken token){
    bool detail=bagKey!=null;
    string query=SearchKey(itemSearch.Text.Trim());
    var groups=BagSkin.All.GroupBy(x=>x.Key).ToDictionary(g=>g.Key,g=>g.ToArray());
    var options=detail?groups[bagKey]:BagSkin.All;
    var selected=detail?BagSkin.Selected(options):null;
    var filtered=options.Where(x=>SearchKey(x.Title+" "+x.Model+" "+x.Id+" "+x.Label+" "+x.Key).Contains(query));
    var entries=detail?filtered.ToArray():filtered.Select(x=>x.Key).Distinct().Select(k=>BagSkin.Selected(groups[k])).ToArray();
    Btn("UndoLayer").Content=detail?"‹ Tašky":"Obnovit";
    Btn("UndoLayer").ToolTip=detail?"Zpět na seznam tašek":"Znovu načíst přehled";
    Txt("ZoneName").Text=detail?selected.Title:"Tašky";
    Txt("InkCaption").Text=detail?"Hledat vzhled nebo ID":"Hledat tašku, vzhled nebo ID";
    Txt("ZoneHint").Text=entries.Length==0?"Nic nenalezeno. Zkus jiný název nebo ID.":
      detail?"Vybráno · "+selected.Label+"   /   Pouze v Kamovicích":
      "Tašky · "+entries.Length+"   /   Kliknutím zobrazíš vzhledy. Hru to nezmění.";
    var pending=new List<Func<Task>>();
    foreach(var skin in TilePage(entries)){
     int count=groups[skin.Key].Length;
     var card=new StackPanel();
     var picture=new Image{Height=detail && count==1?178:87,Stretch=Stretch.Uniform};
     RenderOptions.SetBitmapScalingMode(picture,BitmapScalingMode.HighQuality);
     card.Children.Add(picture);
     var name=new TextBlock{Text=detail?skin.Label:skin.Title,FontSize=12,FontWeight=FontWeights.SemiBold,TextAlignment=TextAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis};
     var info=new TextBlock{Text=detail?(selected==skin?"✓ Vybráno":skin.Id.ToUpperInvariant()):count==1?"1 vzhled":count<5?count+" vzhledy":count+" vzhledů",FontSize=11,Foreground=Paint(184,238,238),TextAlignment=TextAlignment.Center};
     card.Children.Add(name);card.Children.Add(info);
     var tile=owner.Glass(skin.Title,card);
     tile.HorizontalContentAlignment=HorizontalAlignment.Stretch;
     tile.Height=RowHeight-6;tile.Margin=new Thickness(3);tile.Padding=new Thickness(3,5,3,7);
     tile.Background=skin==selected?Paint(46,102,106):Paint(58,62,69);
     products.Children.Add(tile);
     tile.PreviewMouseRightButtonDown+=(s,e)=>{
      e.Handled=true;
      var variants=groups[skin.Key];
      if(BagSkin.Selected(variants)!=skin||skin==variants[0])return;
      if(!variants[0].Choose()){Txt("ZoneHint").Text="Volbu se nepodařilo uložit.";return;}
      RenderTiles();
     };
     tile.Click+=(s,e)=>{
      if(!detail){ShowBags(skin.Key);return;}
      if(!skin.Choose()){Txt("ZoneHint").Text="Volbu se nepodařilo uložit.";return;}
      RenderTiles();
     };
     pending.Add(async()=>{
      try{
       BitmapSource bmp;
       if(!owner.bagImages.TryGetValue(skin.Cache,out bmp)){
        bmp=await BagThumb(skin,token);token.ThrowIfCancellationRequested();
        owner.bagImages[skin.Cache]=bmp;
       }
       picture.Source=bmp;
       tile.ToolTip=skin.Title+"  ·  "+skin.Label+"  ·  "+skin.Id.ToUpperInvariant();
      }catch(OperationCanceledException){throw;}
      catch(Exception error){info.Text="Bez náhledu";tile.ToolTip=error.Message;}
     });
    }
    foreach(var load in pending){token.ThrowIfCancellationRequested();await load();}
   }
  }
 }
}
