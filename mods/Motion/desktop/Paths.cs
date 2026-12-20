using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using Microsoft.Win32;
using System.Windows;

partial class Studio {
 static string runner,game,blender;
 static string StudioBounds {get{return Path.Combine(runner,"scripts",".data","MotionStudioPair.json");}}
 static string PosePath {get{return Path.Combine(runner,"scripts",".data","MotionStudioPose.json");}}
 static string BlenderPath {get{
   if(!File.Exists(blender)){
    var d=new OpenFileDialog{Title="Vyber Blender",Filter="Blender|blender.exe"};
    if(d.ShowDialog()!=true)throw new OperationCanceledException("Blender nebyl vybrán.");
    blender=d.FileName; SavePaths();
   }
   return blender;
 }}
 static string SettingsFile {get{return Path.Combine(Root,"Local","paths.json");}}
 static void SavePaths(){
   Directory.CreateDirectory(Path.GetDirectoryName(SettingsFile));
   File.WriteAllText(SettingsFile,new JavaScriptSerializer().Serialize(new {game=game,runner=runner,blender=blender}));
 }
 static string Existing(string path,string file){
   if(String.IsNullOrEmpty(path)||!Path.IsPathRooted(path))return null;
   if(File.Exists(Path.Combine(path,file)))return path;
   if(File.Exists(Path.Combine(path,"game",file)))return Path.Combine(path,"game");
   return null;
 }
 static string FindBlender(){
   string pf=Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
   string parent=Path.Combine(pf,"Blender Foundation");
   if(Directory.Exists(parent)){
     foreach(var d in Directory.GetDirectories(parent,"Blender*").OrderByDescending(s=>s))
       if(File.Exists(Path.Combine(d,"blender.exe")))return Path.Combine(d,"blender.exe");
   }
   var steam=Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam","SteamPath",null) as string;
   if(!string.IsNullOrEmpty(steam))return Path.Combine(steam,"steamapps","common","Blender","blender.exe");
   return "";
 }
 static string Pick(string title,string file){
   var d=new OpenFileDialog{Title=title,Filter=file+"|"+file,FileName=file};
   return d.ShowDialog()==true?Path.GetDirectoryName(d.FileName):null;
 }
 static bool Configure(bool test,bool reset){
   var ser=new JavaScriptSerializer();
   string cfg=Path.Combine(Environment.GetEnvironmentVariable("GTAMODS_VODKA_SETTINGS")??Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),"app.skuza.vodka"),"launcher-config.json");
   if(!reset&&File.Exists(SettingsFile)){
    var local=ser.Deserialize<Dictionary<string,string>>(File.ReadAllText(SettingsFile));
    game=Existing(local["game"],"packs.rpf");runner=Existing(local["runner"],"vodka.exe");blender=local["blender"];
   }
   if(!reset&&File.Exists(cfg)&&(runner==null||game==null)){
    var data=ser.Deserialize<Dictionary<string,object>>(File.ReadAllText(cfg));
    object raw; if(data.TryGetValue("paths",out raw)){
     var paths=raw as Dictionary<string,object>;
     object value;
     if(paths!=null&&paths.TryGetValue("larpExe",out value))runner=runner??Existing(Path.GetDirectoryName((string)value),"vodka.exe");
     if(paths!=null&&paths.TryGetValue("gameDir",out value))game=game??Existing((string)value,"packs.rpf");
    }
   }
   if(!File.Exists(blender))blender=FindBlender();
   string r=runner,g=game;
   if(reset||runner==null){if(test)return false;r=Pick("Vyber spouštěč VODKA","vodka.exe");if(r==null)return false;}
   if(reset||game==null){if(test)return false;g=Pick("Vyber packs.rpf ve složce hry","packs.rpf");if(g==null)return false;}
   foreach(var f in new[]{"packs.rpf","anim.rpf","levels.rpf","data.rpf"})
    if(!File.Exists(Path.Combine(g,f)))throw new FileNotFoundException("Ve složce hry chybí "+f);
   runner=r;game=g;

   Environment.SetEnvironmentVariable("MOTION_GAME",game);
   Environment.SetEnvironmentVariable("MOTION_RUNNER",runner);
   if(!test)SavePaths();
   return true;
 }
 void ChoosePaths(){
   try{
    if(Configure(false,true)){
     var b=new OpenFileDialog{Title="Vyber Blender",Filter="Blender|blender.exe"};
     if(b.ShowDialog()==true){blender=b.FileName;SavePaths();}
     MessageBox.Show(w,"Cesty uloženy. Pro načtení nových dat restartuj Studio.","Motion Studio");
    }
   }catch(Exception e){MessageBox.Show(w,e.Message,"Motion Studio");}
 }
}
