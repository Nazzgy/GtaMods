using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using System.Threading.Tasks;

static class DesktopChecks {
 public static void Run(string[] args,PageHost pages,LibrarySession library,
                        AnimationController animation,WardrobeController wardrobe,LiveMonitor live){
  if(args.Contains("--duo-test"))animation.TestDuo();
  else if(args.Contains("--mix-test"))animation.TestMix();
  else if(args.Contains("--parts")){
   wardrobe.CheckParts();
   live.OpenPage();
   Checks.Require(pages.Current.FindName("Zoom") is Button&&Window.GetWindow(pages.Current)==pages.Window,"live inline");
   pages.Home();
  }else if(args.Contains("--library")){
   var frame=new DispatcherFrame();
   var check=pages.Window.Dispatcher.InvokeAsync<Task>(()=>CheckLibrary(library,animation,wardrobe)).Task.Unwrap();
   check.GetAwaiter().OnCompleted(()=>frame.Continue=false);
   Dispatcher.PushFrame(frame);
   check.GetAwaiter().GetResult();
  }else if(args.Contains("--verify"))animation.VerifyLive();
  else{
   live.CheckCrop();
   LiveMonitor.TestWindowLink();
   Checks.Require(pages.Window.Icon!=null&&((Image)pages.Window.FindName("Brand")).Source!=null,"icon");
   wardrobe.Test();
   live.OpenPage();
   Checks.Require(pages.Selected==Section.Live&&Window.GetWindow(pages.Current)==pages.Window,"live page");
   pages.Home();
   Checks.Require(pages.IsHome&&pages.Selected==Section.Animation,"home");
   CheckNavigation(pages);
   animation.Test();
   pages.Window.Close();
   File.WriteAllText(Path.Combine(StudioPaths.Root,"test.txt"),"PASS navigation, Cast UI, filters, outfit and clip mapping, local catalog, icon, DWM bounds, Wardrobe XAML, HCM1 animation, frame seek, corruption checks, UI scenes, actors, category and search");
  }
 }

 static void CheckNavigation(PageHost pages){
  int released=0;
  var cached=new UserControl();
  var transient=new UserControl();
  pages.Show(cached,()=>released++,Section.Projects,true);
  pages.Show(transient,()=>released++,Section.Settings);
  Checks.Require(released==1&&cached.Visibility==Visibility.Collapsed&&cached.Parent!=null,"retain hidden page");
  pages.Show(cached,()=>released++,Section.World,true);
  Checks.Require(released==2&&transient.Parent==null&&cached.Visibility==Visibility.Visible,"restore retained page");
  pages.Home();
  pages.Home();
  Checks.Require(released==3&&pages.IsHome,"single release per visit");
 }

 static async Task CheckLibrary(LibrarySession library,AnimationController animation,WardrobeController wardrobe){
  await animation.CheckLibrary();
  Checks.Require(library.Models.Count==Catalog.ModelCount&&library.Clips.Count==Catalog.ClipCount,"catalog sizes");
  Checks.Require(library.Clips[0].Match("SOFA")&&library.Models[0].Match("mandy"),"featured items");
  var parts=await wardrobe.WardrobeIndex();
  Checks.Require(ReferenceEquals(parts,await wardrobe.WardrobeIndex()),"shared wardrobe index");
  var ws=WardrobeController.OptionalCatalog("wardrobe.tsv").ToArray();
  Checks.Require(ws.All(x=>x.Split('\t').Length==4),"wardrobe");
  File.WriteAllText(Path.Combine(StudioPaths.Root,"library.log"),"PASS "+library.Models.Count+" "+library.Clips.Count+" "+ws.Length+" "+GC.GetTotalMemory(true));
 }
}
