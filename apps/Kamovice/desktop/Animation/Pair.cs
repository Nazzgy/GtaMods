using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;

sealed partial class AnimationController {
 bool Together(){return C<CheckBox>("Duo").IsChecked==true;}
 static string RoleName(string who){return who=="mandy"?"Mandy":"Viki";}
 static string Other(string who){return who=="mandy"?"vicki":"mandy";}
 void Arrest(){
  if(library.Clips.Count==0){L("Status").Text="Ještě načítám knihovnu.";return;}
  Mode("Clips");C<CheckBox>("Duo").IsChecked=true;
  Actor("mandy");QueueChanged(D("Order").SelectedIndex);
  D("Category").SelectedItem="Zatčení";
  var x=rows.Items.Cast<Item>().FirstOrDefault(i=>i.Id=="106:325:2");
  if(x!=null){rows.SelectedItem=x;rows.ScrollIntoView(x);}
 }
 static Asset DuoAsset(Item[] selected,string first,int fade,bool solve,CancellationToken cancel){
  var lead=selected.Select(c=>c.Primary).ToArray();
  var follow=lead.Select(c=>c.Partner).ToArray();
  bool trio=lead.Any(c=>c.Trio);
  if(trio&&!lead.All(c=>c.Trio))throw new InvalidDataException("Pro tři postavy vyber jen klipy označené Trojice.");
  Args(lead,first,fade,solve);Args(follow,Other(first),fade,solve);
  Func<Item[],string,string> command=(set,who)=>{
   var keys=set.Select((x,i)=>x.Id+"/"+follow[i].Id.Split(':').Last()).ToArray();
   return "pair "+keys[0]+" "+who+" "+(fade==-1?"auto":fade.ToString(System.Globalization.CultureInfo.InvariantCulture))+" "+(solve?"1":"0")+" "+string.Join(" ",keys.Skip(1));
  };
  var a=Asset.FetchCommand(StudioPaths.Root,command(lead,first),cancel);cancel.ThrowIfCancellationRequested();
  var b=Asset.FetchCommand(StudioPaths.Root,command(follow,Other(first)),cancel);
  if(a.Frames!=b.Frames||!a.Starts.SequenceEqual(b.Starts))throw new InvalidDataException("Role nemají stejnou délku.");
  if(trio){
   var helpers=lead.Select(i=>i.Helper).ToArray();
   Args(helpers,first,fade,solve);cancel.ThrowIfCancellationRequested();
   var h=Asset.FetchCommand(StudioPaths.Root,command(helpers,first),cancel);
   if(h.Frames!=a.Frames||!h.Starts.SequenceEqual(a.Starts))throw new InvalidDataException("Nesouhlasí čas třetí role.");
   h.Lead=RoleName(first)+" 2";b.Partner=h;
  }
  a.Partner=b;a.Lead=RoleName(first);b.Lead=RoleName(Other(first));return a;
 }
 static string DuoText(Asset a){if(a.Partner.Partner!=null)return a.Lead+" + "+a.Partner.Partner.Lead+"   ·   zatýkaná "+a.Partner.Lead;return a.Lead+"   +   "+a.Partner.Lead+"   ·   obě role";}
 public void TestDuo(){
  var all=Item.Load(Path.Combine(StudioPaths.Root,"Library","cliplist.tsv"),false);
  var enter=all.Single(x=>x.Id=="106:46:12");var arrest=all.Single(x=>x.Id=="106:122:2");
  Checks.Require(enter.Partner.Id=="106:46:15"&&arrest.Partner.Id=="106:122:3"&&arrest.Partner.Partner==arrest,"arrest roles");
  Checks.Require(all.Single(i=>i.Id=="vise:hc_sit").Partner==null,"solo");
  Checks.Require(all.All(i=>i.Partner==null||i.Partner.Partner==i&&i.Partner.Second!=i.Second&&i.Partner.Path==i.Path&&i.Ticks==i.Partner.Ticks),"symmetric pairs");
  var clipsNow=new[]{enter,arrest.Partner};
  var a=DuoAsset(clipsNow,"mandy",6,true,CancellationToken.None);
  a.Mount();Checks.Require(a.Frames==360&&a.Starts[1]==88,"timeline "+a.Frames);
  Checks.Require(a.Partner.Lead=="Viki"&&a.Lead=="Mandy","roles");
  double max=0,min=100;
  for(int i=0;i<a.Frames;i++){
   var l=a.Sequence[i];var r=a.Partner.Sequence[i];
   double distance=Math.Sqrt(Enumerable.Range(0,3).Sum(j=>Math.Pow(l[j]-r[j],2)));
   max=Math.Max(max,distance);min=Math.Min(min,distance);
   if(i==0)Checks.Require(distance>1.5&&distance<2.1,"starting offset "+distance);
  }
  Checks.Require(min>.12&&max<4,"pair separation "+min+" "+max);
  foreach(var at in new[]{0.0,1.8,5.0,8.0,a.Duration}){
   a.Show(at);Checks.Require(Math.Abs(a.last*a.Stride-a.Partner.last*a.Partner.Stride)<=Math.Max(a.Stride,a.Partner.Stride),"sync");
  }
  var path=Path.Combine(StudioPaths.Root,"pair-"+Guid.NewGuid().ToString("N")+".json");
  WriteSequence(path,a,clipsNow,true);
  var choices=all.Where(i=>i.Category=="Zatčení").OrderBy(i=>i.Rank).ToArray();
  Checks.Require(choices.First().Id=="106:325:2"&&choices.Count(i=>i.Trio)==9&&enter.Category=="Zatčení","category");
  var helperClip=all.Single(i=>i.Id=="106:234:12");
  Checks.Require(helperClip.Primary.Id=="106:234:13"&&helperClip.Primary.Partner.Id=="106:234:14","three roles");
  var three=DuoAsset(new[]{helperClip},"mandy",0,true,CancellationToken.None);
  three.Mount();three.Show(4);
  Checks.Require(three.Frames==177&&three.Partner.Lead=="Viki"&&three.Partner.Partner.Lead=="Mandy 2"&&three.Partner.Partner.last>0,"trio playback");
  WriteSequence(Path.ChangeExtension(path,"three.json"),three,new[]{helperClip},true);
  File.WriteAllText(Path.Combine(StudioPaths.Root,"duo.log"),"PASS category="+choices.Length+" trio="+three.Frames+" "+"PASS pairs="+all.Count(x=>x.Second)+" frames="+a.Frames+" separation="+min+".."+max+"\n"+path);
 }
}
