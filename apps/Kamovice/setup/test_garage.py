"""Exercise the garage without a runner, game files or a desktop session."""
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest


APP = Path(__file__).resolve().parents[1]
DESKTOP = APP / "desktop"


@unittest.skipUnless(os.name == "nt", "Requires the Windows .NET Framework compiler")
class GarageTests(unittest.TestCase):
    def test_game_catalog_and_command_boundaries(self):
        compiler = runpy.run_path(str(APP / "build.py"))["desktop_compiler"]()
        common = ("PageHost.cs", "StudioPaths.cs", "ViewResources.cs", "Checks.cs", "Asset.cs", "RigGeometry.cs")
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            probe = folder / "GarageCheck.cs"
            probe.write_text(r'''
using System;
using System.IO;
using System.Linq;
class GarageCheck {
 static void Check(bool ok,string reason){if(!ok)throw new Exception(reason);}
 static Item Row(string name,int index){
  return new Item{Group="Auta",Name=name,Id="levels.rpf:1:"+index,Path="vehicles_cars_muscle.rpf"};
 }
 static void Main(){
  Check(GarageCatalog.PartId("drafter_bonnet_01")=="ED948EDB","hood item ID");
  Check(GarageCatalog.PartId("RIM_MUSCLE_020")=="2420DDCD","case insensitive rim ID");
  Check(GarageCatalog.PartId("rim_motorbike_classic_001")=="9AF2CF26","motorcycle rim ID");
  Check(GarageController.PaintName("FF0000")=="Red"&&GarageController.PaintName("000000")=="Black","paint families");
  var dir=Directory.CreateDirectory("mods/Kerosene").FullName;
  File.WriteAllLines(Path.Combine(dir,"vehicles.txt"),new[]{
   "Muscle|coupe||title=Coupe","Police & Service|coupe||name=Service;presets=0x11111111",
   "Muscle|coupe_x||title=Coupe X","Trailers & Trains|traileradvert||title=Advert Trailer"});
  File.WriteAllLines(Path.Combine(dir,"vehicle_parts.txt"),new[]{
   "S|172FEB5A|Interior|Speakers","P|00000012|Speaker 1","P|ABCDFE12|Paint 20",
   "K|coupe|12345678|Pack|11111111,22222222","K|coupe_x|33333333|Pack|44444444"});
  File.WriteAllText(Path.Combine(dir,"vehicle_model_parts.txt"),"coupe|12,ABCDFE12");
  var rim=Row("rim_street_001_hi",6);
  rim.Path="vehicles_wheels.rpf";
  var cat=new GarageCatalog(new[]{rim,Row("rim_muscle_001_hi",7),Row("traileradvert_hi",8),Row("billboard_hi",9),Row("billboard_mod_roof_01_hi",10),Row("Coupe",0),Row("coupe_hi",1),Row("coupe_x",2),
   Row("coupe_x_bullbar_01_hi",3),Row("coupe_x_bullbar_01_mid",4),Row("coupe_dmg_mod_boot_02",5)},".");
  Check(!cat.Cars.Any(c=>c.Key=="traileradvert"||c.Key=="billboard"),"advert trailer outside road vehicle list");
  var a=cat.Cars.Single(c=>c.Key=="coupe");
  var b=cat.Cars.Single(c=>c.Key=="coupe_x");
  Check(a.Body.Id=="levels.rpf:1:1"&&a.Parts.Count==0,"body precedence, damage and prefix");
  Check(b.Parts.Single().Mesh.Id=="levels.rpf:1:3"&&b.Parts.Single().Anchor=="bullbar_attach","mesh selection");
  Check(b.Parts.Single().Zone=="front"&&b.Parts.Single().Alternatives.Single().Id=="levels.rpf:1:4","front and LOD");
  Check(cat.Wheels.Single().Anchor=="@rim"&&cat.Wheels.Single().Zone=="wheels","shared wheel archive scope");
  Check(a.Versions["11111111"].StartsWith("Service")&&!a.Versions.ContainsKey("44444444"),"preset scope");
  Check(a.Classes.Contains("Muscle")&&a.Audio.Count==1&&b.Audio.Count==0,"audio scope");
  Check(cat.Paints.SetEquals(new[]{"ABCDFE12"})&&!b.Options.Contains("ABCDFE12"),"global paint is separate");
  var id=Guid.NewGuid().ToString("N");var prefix="-|"+id+"|1700000000|";
  var cmd=prefix+"spawn|1E4C5B339626C217|087D0BC4|";
  Check(GarageController.ValidBuildCommand(cmd+"-"),"stock spawn");
  Check(GarageController.ValidBuildCommand(prefix+"inspect|00000012,ABCDFE12"),"inspect");
  Check(!GarageController.ValidBuildCommand(cmd+String.Join(",",Enumerable.Repeat("12345678",17))),"part bound");
  var reply="{\"garage\":\"123-2|"+id+"|read|1E4C5B339626C217|-|172FEB5A:00000012|-|-\"}";
  Check(GarageController.ParseReply(reply,id)[5]=="172FEB5A:00000012","slot read");
  Check(GarageController.ParseReply(reply,"old")==null,"ack isolation");
  var file=Path.Combine(dir,"KamoviceGarageCommand.luau");
  try{GarageController.WriteGarageCommand(dir,cmd+"-\ncode");throw new Exception("injection");}
  catch(InvalidDataException){}
  Check(!File.Exists(file),"no partial command");
  GarageController.WriteGarageCommand(dir,cmd+"-");
  Check(File.ReadAllText(file).Contains("kamovice.garage.v1"),"event name");
  File.WriteAllText(file,"-- unrelated");
  try{GarageController.WriteGarageCommand(dir,cmd+"-");throw new Exception("overwrite");}
  catch(IOException){}
  Check(File.ReadAllText(file)=="-- unrelated","foreign file preserved");
 }
}
''', encoding="utf-8")
            sources = [DESKTOP / name for name in common]
            for name in ("Library", "Garage"):
                sources.extend(sorted((DESKTOP / name).glob("*.cs")))
            subprocess.run([*compiler, "/nowarn:0649", "/out:GarageCheck.exe", probe, *sources],
                           cwd=folder, check=True, timeout=60)
            subprocess.run([folder / "GarageCheck.exe"], cwd=folder, check=True, timeout=20,
                           creationflags=subprocess.CREATE_NO_WINDOW)
