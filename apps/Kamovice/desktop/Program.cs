using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Threading;

static class Program {

 [STAThread] public static int Main(string[] args){
  bool test=args.Contains("--duo-test")||args.Contains("--mix-test")||args.Contains("--parts")||args.Contains("--library")||args.Contains("--test")||args.Contains("--verify")||args.Contains("--catalog");
  try{
   if(args.Contains("--catalog")){
    if(args.Length!=3||args[0]!="--catalog"||(args[1]!="--game"&&args[1]!="--indexes"))
     throw new ArgumentException("Expected --catalog (--game | --indexes) <directory>");
    string source=Path.GetFullPath(args[2]);
    Catalog.Prepare(StudioPaths.Root,source,CancellationToken.None,args[1]=="--indexes");
    return 0;
   }
   var app=new Application();
   var paths=new StudioPaths();
   bool checkAtlas=args.Contains("--atlas-check");
   if(!paths.Configure(test||checkAtlas))return 2;
   if(test&&!args.Contains("--library"))Catalog.Prepare(StudioPaths.Root,paths.Game,CancellationToken.None);
   using(var library=new LibrarySession(StudioPaths.Root,()=>paths.Game)){
    var studio=new Studio(paths,library);
    if(test){studio.RunCheck(args);return 0;}
    var window=studio.Window;
    if(checkAtlas){
     window.ShowActivated=false;
     window.ShowInTaskbar=false;
     window.WindowStartupLocation=WindowStartupLocation.Manual;
     window.WindowState=WindowState.Normal;
     window.Left=-26000;
     window.Top=-26000;
    }
    bool openAtlas=args.Contains("--atlas")||checkAtlas;
    window.Loaded+=(a,b)=>{
     if(openAtlas&&!checkAtlas)window.WindowState=WindowState.Maximized;
     studio.Start(openAtlas);
    };
    return app.Run(window);
   }
  }catch(Exception e){
   if(test||args.Contains("--atlas-check"))File.WriteAllText(Path.Combine(StudioPaths.Root,"test.txt"),e.ToString());
   else MessageBox.Show(e.Message,"Kamovice");
   return 1;
  }
 }
}
