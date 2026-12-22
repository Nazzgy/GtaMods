using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using Microsoft.Win32;
using System.Windows;

sealed class StudioPaths {
 public static readonly string Root=AppDomain.CurrentDomain.BaseDirectory;
 public string Game {get{return game;}}
 public string Runner {get{return runner;}}
 public string Blender {get{return blender;}}
 string runner,game,blender;
 public string StudioBounds {get{return Path.Combine(runner,"scripts",".data","MotionStudioPair.json");}}
 public string PosePath {get{return Path.Combine(runner,"scripts",".data","MotionStudioPose.json");}}
 public string BlenderPath {get{
   if(!File.Exists(blender)){
    var d=new OpenFileDialog{Title="Vyber Blender",Filter="Blender|blender.exe"};
    if(d.ShowDialog()!=true)throw new OperationCanceledException("Blender nebyl vybrán.");
    blender=d.FileName; SavePaths();
   }
   return blender;
 }}
 static string SettingsFile {get{return Path.Combine(Root,"Local","paths.json");}}
 void SavePaths(){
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
 static Dictionary<string,object> TrySettings(string path){
  try{
   if(File.Exists(path))return new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(path));
  }catch(IOException){}catch(UnauthorizedAccessException){}catch(ArgumentException){}catch(InvalidOperationException){}catch(FormatException){}
  return null;
 }
 static string Setting(Dictionary<string,object> fields,string key){
  object value;return fields!=null&&fields.TryGetValue(key,out value)?value as string:null;
 }
 static string OptionalFolder(string path,string file,bool fromExe=false){
  if(String.IsNullOrWhiteSpace(path))return null;
  try{return Existing(fromExe?Path.GetDirectoryName(path):path,file);}
  catch(ArgumentException){return null;}catch(IOException){return null;}catch(NotSupportedException){return null;}
 }
 public bool Configure(bool test,bool reset=false){
   if(!reset){
    var local=TrySettings(SettingsFile);
    game=OptionalFolder(Setting(local,"game"),"packs.rpf")??OptionalFolder(Environment.GetEnvironmentVariable("MOTION_GAME"),"packs.rpf");
    runner=OptionalFolder(Setting(local,"runner"),"vodka.exe");
    blender=Setting(local,"blender");
    if(runner==null||game==null){
     var cfg=TrySettings(Path.Combine(Environment.GetEnvironmentVariable("GTAMODS_VODKA_SETTINGS")??Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),"app.skuza.vodka"),"launcher-config.json"));
     object raw;
     if(cfg!=null&&cfg.TryGetValue("paths",out raw)){
      var paths=raw as Dictionary<string,object>;
      runner=runner??OptionalFolder(Setting(paths,"larpExe"),"vodka.exe",true);
      game=game??OptionalFolder(Setting(paths,"gameDir"),"packs.rpf");
     }
    }
   }
   if(!File.Exists(blender))blender=FindBlender();
   string r=runner,g=game;

   if(reset||game==null){if(test)return false;g=Pick("Vyber packs.rpf ve složce hry","packs.rpf");if(g==null)return false;}
   foreach(var f in new[]{"packs.rpf","anim.rpf","levels.rpf","data.rpf"})
    if(!File.Exists(Path.Combine(g,f)))throw new FileNotFoundException("Ve složce hry chybí "+f);
   if(reset&&!test)r=Pick("Volitelně vyber vodka.exe pro propojení se hrou. Zrušit ponechá současné nastavení.","vodka.exe")??r;
   runner=r??"";
   game=Path.GetFullPath(g);
   if(game.Length>Path.GetPathRoot(game).Length)game=game.TrimEnd(Path.DirectorySeparatorChar,Path.AltDirectorySeparatorChar);

   foreach(var folder in new[]{"gta6_names","gta6_script_names"}){
    string variable="OPENRAGE_"+folder.ToUpperInvariant();
    string path=Path.Combine(Root,"Engine","OpenRage",folder);
    if(Directory.Exists(path)&&string.IsNullOrEmpty(Environment.GetEnvironmentVariable(variable)))
     Environment.SetEnvironmentVariable(variable,path);
   }
   Environment.SetEnvironmentVariable("MOTION_GAME",game);
   Environment.SetEnvironmentVariable("MOTION_RUNNER",runner);
   if(!test)SavePaths();
   return true;
 }
 public bool LiveAvailable(Window w){
   if(!String.IsNullOrEmpty(runner)&&File.Exists(Path.Combine(runner,"vodka.exe")))return true;
   ViewResources.OpalNotice(w,"Pro živý přenos vyber v Nastavení přes Změnit cesty spouštěč vodka.exe.","Kamovice");
   return false;
 }
 public void ChoosePaths(Window w){
   try{
    if(Configure(false,true)){
     var b=new OpenFileDialog{Title="Vyber Blender",Filter="Blender|blender.exe"};
     if(b.ShowDialog()==true){blender=b.FileName;SavePaths();}
     ViewResources.OpalNotice(w,"Cesty uloženy. Pro načtení nových dat restartuj Kamovice.","Kamovice");
    }
   }catch(Exception e){ViewResources.OpalNotice(w,e.Message,"Kamovice");}
 }
}
