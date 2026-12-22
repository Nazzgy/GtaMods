using System;
using System.IO;
using System.Diagnostics;
using System.Linq;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Web.Script.Serialization;

sealed partial class AnimationController {
 readonly List<Item> playlist=new List<Item>();
 int generation;
 int prepared=-1;
 bool making;
 static string Args(Item[] items,string who,int blend,bool ik){
  if(items.Length<1||items.Length>12||items.Any(i=>i.Model||!Item.Safe(i.Id))||blend< -1||blend>48||!(who=="mandy"||who=="vicki"))throw new InvalidDataException("Neplatná sestava.");
  return "mix "+items[0].Id+" "+who+" "+(blend==-1?"auto":blend.ToString(System.Globalization.CultureInfo.InvariantCulture))+" "+(ik?"1":"0")+" "+string.Join(" ",items.Skip(1).Select(x=>x.Id));
 }
 int FadeFrames(){return new[]{0,3,6,12,24,48,-1}[D("Blend").SelectedIndex];}
 bool UseIK(){return C<CheckBox>("IK").IsChecked==true;}
 void QueueChanged(int index){
  generation++;prepared=-1;
  if(making&&active!=null)active.Cancel();
  making=false;
  D("Order").ItemsSource=playlist.Select((x,i)=>(i+1)+".  "+x.Display+"   ·   "+x.Id).ToArray();
  D("Order").SelectedIndex=Math.Min(index,playlist.Count-1);
  L("QueueCount").Text="Sestava   "+playlist.Count+" / 12";
  if(current==null&&main!=null&&main.Sequence.Count!=0){SetPlaying(false);L("Status").Text="Sestava změněna. Spusť nový náhled.";}
  QueueButtons();
 }
 void QueueButtons(){
  int i=D("Order").SelectedIndex;
  B("Earlier").IsEnabled=i>0;B("Later").IsEnabled=i>=0&&i<playlist.Count-1;
  B("DropClip").IsEnabled=i>=0;
  B("AddClip").IsEnabled=playlist.Count<12&&current!=null&&!current.Model&&!live;
  B("BuildMix").IsEnabled=playlist.Count>0;
  B("BuildMix").Content=making?"Zrušit":"▶ Náhled";
  B("ToBlender").IsEnabled=!making&&playlist.Count>0;
 }
 void MoveClip(int step){
  int i=D("Order").SelectedIndex,j=i+step;
  if(i<0||j<0||j>=playlist.Count)return;
  var clip=playlist[i];playlist.RemoveAt(i);playlist.Insert(j,clip);QueueChanged(j);
 }
 void SetupQueue(){
  bind("AddClip",()=>{if(current==null||current.Model||playlist.Count>=12)return;playlist.Add(current);QueueChanged(playlist.Count-1);});
  bind("Earlier",()=>MoveClip(-1));bind("Later",()=>MoveClip(1));
  bind("DropClip",()=>{int i=D("Order").SelectedIndex;if(i>=0){playlist.RemoveAt(i);QueueChanged(i);}});
  bind("BuildMix",()=>{if(making){StopMix();L("Status").Text="Příprava zrušena.";return;}PrepareMix(false);});
  bind("ToBlender",()=>PrepareMix(true));
  D("Order").SelectionChanged+=(s,e)=>QueueButtons();
  D("Blend").SelectionChanged+=(s,e)=>QueueChanged(D("Order").SelectedIndex);
  C<CheckBox>("IK").Click+=(s,e)=>{
   QueueChanged(D("Order").SelectedIndex);
   if(current!=null&&!current.Model&&!live)Select(current,true);
  };
  QueueChanged(-1);
 }
 void StopMix(){
  if(making&&active!=null)active.Cancel();making=false;prepared=-1;QueueButtons();
 }
 async void PrepareMix(bool send){
  if(playlist.Count==0||making)return;
  var clipsNow=playlist.ToArray();
  int version=generation;
  if(active!=null)active.Cancel();
  var source=active=new CancellationTokenSource();
  string who=actor;
  making=true;QueueButtons();SetPlaying(false);RemoveProp();
  try{
   if(prepared!=version||main==null||main.Sequence.Count==0){
    live=false;mark("Live",false);current=null;
    ignore=true;rows.SelectedIndex=-1;ignore=false;QueueButtons();
    var command=Args(clipsNow,who,FadeFrames(),UseIK());
    L("Status").Text="Spojuji "+clipsNow.Length+" klipů…";
    main=null;content.Children.Clear();
    bool duo=Together()&&clipsNow.All(i=>i.Grouped);
    if(Together()&&!duo&&clipsNow.Any(i=>i.Grouped))throw new InvalidDataException("Sestava obsahuje i sólo. Vypni Spojit role, nebo vyber jen párové klipy.");
    int fade=FadeFrames();bool ik=UseIK();
    if(duo)L("Status").Text="Spojuji role…";
    var data=await Task.Run(()=>duo?DuoAsset(clipsNow,who,fade,ik,source.Token):Asset.FetchCommand(StudioPaths.Root,command,source.Token),source.Token);
    if(source.IsCancellationRequested||version!=generation||active!=source)return;
    if(data.Starts.Length!=clipsNow.Length)throw new InvalidDataException("Nesouhlasí počet klipů.");
    main=data;main.Mount();content.Children.Add(data.Group);prepared=version;
    floor.Transform=new System.Windows.Media.Media3D.TranslateTransform3D(0,0,data.Group.Bounds.Z);
    S("Seek").Maximum=data.Duration;Seek(0);yaw=data.Partner==null?3.55:1.3;elev=.16;Fit();
    L("Title").Text="Sestava   ·   "+clipsNow.Length+" klipů";
    L("Sub").Text=string.Join("  →  ",clipsNow.Select(i=>i.Display));L("Sub").ToolTip=L("Sub").Text;
    L("Status").Text=(data.Partner==null?"":DuoText(data)+"   ·   ")+(UseIK()?"IK zapnuto":"IK vypnuto")+"   ·   "+data.Frames+" snímků při 24 fps"+(data.Stride>1?"   ·   náhled po "+data.Stride+" snímcích":"");
   }
   if(send){
    if(source.IsCancellationRequested||!pages.IsHome)return;
    var file=Path.Combine(Path.GetTempPath(),"MotionStudio-"+Guid.NewGuid().ToString("N")+".json");
    var data=main;bool solve=UseIK();
    await Task.Run(()=>WriteSequence(file,data,clipsNow,solve),source.Token);
    if(source.IsCancellationRequested||!pages.IsHome||active!=source){File.Delete(file);return;}
    var start=new ProcessStartInfo(paths.BlenderPath,"--factory-startup --disable-autoexec --python \""+Path.Combine(StudioPaths.Root,"Blender","Sequence.py")+"\" -- \""+file+"\""){UseShellExecute=false};
    try{using(var child=Process.Start(start)){}}
    catch{File.Delete(file);throw;}
    L("Status").Text="Spouštím Blender se sestavou na referenční kostře.";
   }else if(pages.IsHome){Seek(0);SetPlaying(true);}
  }catch(Exception e){if(active==source&&!source.IsCancellationRequested)L("Status").Text="Sestava • "+e.Message;}
  finally{if(active==source){making=false;QueueButtons();}}
 }
 static void WriteSequence(string file,Asset data,Item[] items,bool ik){
  if(data.Sequence.Count!=data.Frames||data.Starts.Length!=items.Length)throw new InvalidDataException("Neúplná sestava.");
  var helper=data.Partner==null?null:data.Partner.Partner;
  var payload=new{helper=helper==null?null:helper.Sequence,helperName=helper==null?null:helper.Lead,fps=24,ik=ik,starts=data.Starts,names=items.Select(i=>i.Display).ToArray(),poses=data.Sequence,actor=data.Lead,other=data.Partner==null?null:data.Partner.Lead,partner=data.Partner==null?null:data.Partner.Sequence};
  string json=new JavaScriptSerializer{MaxJsonLength=16000000}.Serialize(payload);
  using(var f=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None))
  using(var writer=new StreamWriter(f))writer.Write(json);
 }

 public void TestMix(){
  var catalog=Item.Load(Path.Combine(StudioPaths.Root,"Library","cliplist.tsv"),false);
  D("Blend").SelectedIndex=6;
  Checks.Require(FadeFrames()==-1,"automatic selection");
  var transition=new[]{"48:29:1","179:1479:0"}.Select(id=>catalog.First(i=>i.Id==id)).ToArray();
  var preview=Asset.FetchCommand(StudioPaths.Root,Args(transition,"vicki",FadeFrames(),true),CancellationToken.None);
  Checks.Require(preview.Starts.Length==2&&preview.Starts[1]>=46&&preview.Starts[1]<=67&&preview.Frames==preview.Starts[1]+144,"automatic overlap");
  File.WriteAllText(Path.Combine(StudioPaths.Root,"transition.log"),"PASS overlap "+(70-preview.Starts[1]));
  D("Blend").SelectedIndex=2;
  var chosen=new[]{"9:54:0","159:156:16","9:75:2"}.Select(id=>catalog.First(i=>i.Id==id)).ToArray();
  foreach(var clip in chosen){current=clip;QueueButtons();B("AddClip").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));}
  Checks.Require(playlist.SequenceEqual(chosen)&&D("Order").SelectedIndex==2,"selection");
  MoveClip(-1);Checks.Require(playlist[1]==chosen[2],"order");MoveClip(1);
  Checks.Require(playlist.SequenceEqual(chosen),"restore");
  var loaded=Asset.FetchCommand(StudioPaths.Root,Args(playlist.ToArray(),"vicki",6,true),CancellationToken.None);
  Checks.Require(loaded.Starts.SequenceEqual(new[]{0,90,123})&&loaded.Frames==219,"timeline "+string.Join(",",loaded.Starts)+" frames "+loaded.Frames);
  Checks.Require(loaded.Sequence.Count==219&&loaded.Sequence.All(f=>f.Length==45),"samples");
  loaded.Mount();loaded.Show(loaded.Duration);Checks.Require(loaded.last==loaded.Data.Count-1,"last");
  foreach(var frame in loaded.Sequence){
   foreach(var pair in new[]{new[]{3,11},new[]{11,13},new[]{4,12},new[]{12,14},new[]{5,7},new[]{7,9},new[]{6,8},new[]{8,10}}){
    double d=Math.Sqrt(Enumerable.Range(0,3).Sum(i=>Math.Pow(frame[pair[0]*3+i]-frame[pair[1]*3+i],2)));
    Checks.Require(d>.07&&d<.85,"limb "+d);
   }
  }
  var testDir=Path.Combine(StudioPaths.Root,"checks-"+Guid.NewGuid().ToString("N"));
  Directory.CreateDirectory(testDir);
  WriteSequence(Path.Combine(testDir,"mix.json"),loaded,chosen,true);
  var cut=Asset.FetchCommand(StudioPaths.Root,Args(chosen,"mandy",0,false),CancellationToken.None);
  Checks.Require(cut.Starts.SequenceEqual(new[]{0,96,135})&&cut.Frames==231,"hard cuts");
  WriteSequence(Path.Combine(testDir,"cut.json"),cut,chosen,false);
  var single=Asset.Fetch(StudioPaths.Root,chosen[1],"vicki",CancellationToken.None,true);
  single.Mount();single.Show(single.Duration*.5);
  Checks.Require(single.Frames==40&&Math.Abs(single.Duration-1.633)<.001&&single.HeadFrames.Count==single.Data.Count&&!single.Group.Bounds.IsEmpty,"single IK "+single.Frames+" frames "+single.Duration);
  var custom=Asset.FetchCommand(StudioPaths.Root,Args(new[]{catalog.First(x=>x.Id=="vise:hc_sit"),catalog.First(x=>x.Id=="vise:hc_rise")},"mandy",6,true),CancellationToken.None);
  Checks.Require(custom.Starts.SequenceEqual(new[]{0,80})&&custom.Frames==166,"VISE join");
  File.WriteAllText(Path.Combine(StudioPaths.Root,"check-dir.txt"),testDir);
  File.WriteAllText(Path.Combine(StudioPaths.Root,"mix.log"),"PASS single IK, VISE join, hard cut, order, 3 clips, 2 overlaps, 219 poses, 8 limb lengths, last frame, stride "+loaded.Stride);
 }
}
