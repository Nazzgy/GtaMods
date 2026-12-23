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
using System.Windows.Media.Media3D;

sealed partial class WardrobeController {
 sealed partial class Preview {
  internal static IEnumerable<Piece> VisibleParts(Outfit outfit){
   return Slots.SelectMany(slot=>outfit.parts.Where(o=>o.slot==slot&&!string.IsNullOrEmpty(o.drawable)))
    .Concat(outfit.parts.Where(o=>!Slots.Contains(o.slot)&&Layer(o)!=null&&!string.IsNullOrEmpty(o.drawable)));
  }

  readonly PartsReader portraitReader=new PartsReader();
  readonly Dictionary<ClosetSet,BitmapSource> portraits=new Dictionary<ClosetSet,BitmapSource>();
  readonly Queue<ClosetSet> queue=new Queue<ClosetSet>();
  ListBox presetList;
  CancellationTokenSource portraitRequest;
  bool rendering;
  Dictionary<string,Item> portraitIndex;
  Dictionary<string,string[]> recipes;
  Look lastPortrait;

  internal void WatchPresets(ListBox list){
   presetList=list;
   list.IsVisibleChanged+=(s,e)=>{
    if(!list.IsVisible){if(portraitRequest!=null)portraitRequest.Cancel();}
    else RenderPortraits();
   };
  }
  internal BitmapSource Portrait(ClosetSet row){
   BitmapSource result;
   if(!portraits.TryGetValue(row,out result)&&!closed&&!queue.Contains(row)){
    queue.Enqueue(row);RenderPortraits();
   }
   return result;
  }
  bool IsCurrent(ClosetSet row){
   var item=presetList.ItemContainerGenerator.ContainerFromItem(row) as ListBoxItem;
   return item!=null&&item.IsVisible&&item.Content==row;
  }
  async void RenderPortraits(){
   if(rendering||closed||!presetList.IsVisible||queue.Count==0)return;
   rendering=true;
   var cts=portraitRequest=new CancellationTokenSource();
   var token=cts.Token;
   try{
    await Task.Delay(130,token);
    while(!closed&&queue.Count>0){
     token.ThrowIfCancellationRequested();
     var row=queue.Peek();
     if(!IsCurrent(row)||portraits.ContainsKey(row)){queue.Dequeue();continue;}
     BitmapSource picture=null;
     try{
      if(portraitIndex==null)portraitIndex=index??await controller.WardrobeIndex();
      var group=await Task.Run(()=>PortraitModel(row,token),token);
      token.ThrowIfCancellationRequested();
      if(!group.Bounds.IsEmpty&&IsCurrent(row))picture=Snapshot(group,152,196,.18,1.03);
     }catch(OperationCanceledException){throw;}
     catch(Exception ex){if(!token.IsCancellationRequested)System.Diagnostics.Debug.WriteLine(ex.Message);}
     token.ThrowIfCancellationRequested();
     queue.Dequeue();
     if(!IsCurrent(row))continue;
     if(portraits.Count>=192)portraits.Remove(portraits.Keys.First());
     portraits[row]=picture;
     row.Completed(picture!=null);
    }
   }catch(OperationCanceledException){}
   finally{
    portraitRequest=null;cts.Dispose();rendering=false;
    if(closed)portraitReader.Dispose();else if(queue.Count>0)RenderPortraits();
   }
  }
  static BitmapSource Snapshot(Model3DGroup group,int width,int height,double angle,double zoom){
   var viewport=View(group);
   var size=new Size(width,height);
   viewport.Width=width;viewport.Height=height;
   viewport.Measure(size);viewport.Arrange(new Rect(size));Frame(viewport,group,angle,zoom);
   viewport.UpdateLayout();
   var bitmap=new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32);
   bitmap.Render(viewport);bitmap.Freeze();return bitmap;
  }
  Model3DGroup PortraitModel(ClosetSet row,CancellationToken token){
   if(lastPortrait==null||lastPortrait.model!=row.Target)lastPortrait=ReadLook(row.Target,token);
   var look=lastPortrait;int variant=row.Variant;
   if(row.Key!=null){
    if(recipes==null){
     recipes=new Dictionary<string,string[]>(StringComparer.OrdinalIgnoreCase);
     string file=Path.Combine(StudioPaths.Root,"Library","outfits.tsv");
     if(File.Exists(file))foreach(string line in File.ReadLines(file)){
      var fields=line.Split('\t');
      if(fields.Length>1&&!recipes.ContainsKey(fields[0]))recipes.Add(fields[0],fields[1].Split(new[]{','},StringSplitOptions.RemoveEmptyEntries));
     }
    }
    int hits;string[] ids;
    if(recipes.TryGetValue(row.Key,out ids))variant=BestMatch(look.outfits,ids,out hits);
   }
   var outfit=look.outfits[variant<look.outfits.Length?variant:0];
   var model=new Model3DGroup();Item body;
   var fit=BodyFit(look,outfit);
   portraitReader.BeginOutfit(outfit);
   portraitReader.bodyRig=portraitIndex.TryGetValue(ReferenceName(look,outfit),out body)?body.Id:null;
   foreach(var part in VisibleParts(outfit)){
    token.ThrowIfCancellationRequested();
    Item item;if(!ResolveWorn(portraitIndex,part,fit,out item))continue;
    var piece=portraitReader.Build(item,part,token);
    if(!piece.Bounds.IsEmpty)model.Children.Add(piece);
   }
   model.Freeze();return model;
  }
 }
}
