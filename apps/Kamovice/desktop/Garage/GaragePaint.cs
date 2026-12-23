using System;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

sealed partial class GarageController {
 static int PaintOrder(string title){
  int order;return title.StartsWith("Paint ")&&int.TryParse(title.Substring(6),out order)?order:Int32.MaxValue;
 }
 string paintCache;
 void ReadPaintCache(){
  colors.Clear();knownSlots.Clear();paintCache=null;
  if(String.IsNullOrEmpty(paths.Runner)||String.IsNullOrEmpty(paths.Game))return;
  try{
   var folder=Path.Combine(StudioPaths.Root,"Local","Garage");
   var parts=Path.Combine(paths.Runner,"mods","Kerosene","vehicle_parts.txt");
   var levels=new FileInfo(Path.Combine(paths.Game,"levels.rpf"));
   if(!File.Exists(parts)||!levels.Exists)return;
   using(var hash=System.Security.Cryptography.SHA256.Create())
   using(var file=File.OpenRead(parts)){
    var version=BitConverter.ToString(hash.ComputeHash(file)).Replace("-","").Substring(0,20);
    paintCache=Path.Combine(folder,"paints-"+version+"-"+levels.LastWriteTimeUtc.Ticks+".tsv");
   }
   if(!File.Exists(paintCache)||new FileInfo(paintCache).Length>1024*1024)return;
   foreach(string record in File.ReadLines(paintCache)){
    if(!Regex.IsMatch(record,@"\A[A-F0-9]{8}\t[A-F0-9]{8}\t[A-F0-9]{6}\z"))continue;
    var row=record.Split('\t');
    if(!catalog.Paints.Contains(row[0])||!PaintSlots.Contains(row[1]))continue;
    knownSlots[row[0]]=row[1];colors[row[0]]=row[2];
   }
  }catch(IOException){}catch(UnauthorizedAccessException){}
 }
 bool WritePaintCache(){
  if(paintCache==null)return false;
  try{
   Directory.CreateDirectory(Path.GetDirectoryName(paintCache));
   File.WriteAllLines(paintCache,catalog.Paints.Where(IsPaint).Select(key=>key+"\t"+knownSlots[key]+"\t"+colors[key]));
   return true;
  }catch(IOException){return false;}catch(UnauthorizedAccessException){return false;}
 }
}
