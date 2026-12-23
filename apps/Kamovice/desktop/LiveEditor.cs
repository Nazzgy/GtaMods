using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;

sealed class LiveEditor {
 readonly string scripts;
 internal readonly UserControl View;
 T Find<T>(string name) where T:class{return View.FindName(name) as T;}
 sealed class Choice {
  internal string Id,Title,Clip;
  public override string ToString(){return Title;}
 }
 readonly TextBlock actor,status;
 readonly ComboBox looks,layers,clips;
 readonly Button wear,remove,play;
 readonly TextBox query;
 readonly Dictionary<string,string> names=new Dictionary<string,string>();
 readonly Dictionary<string,List<Choice>> catalog=new Dictionary<string,List<Choice>>();
 readonly Dictionary<string,string> pieces=new Dictionary<string,string>();
 readonly StackPanel controls;
 string token,previous,waiting,selection;
 DateTime until;
 bool allowed;
 CancellationTokenSource search;
 static readonly Regex State=new Regex(@"""npc""\s*:\s*""([0-9]+-[0-9]+)\|([0-9A-F]{16})\|([0-9A-F]{8})\|([0-9a-f]+)\|([a-zA-Z]+)\|([0-9A-F,]*)""");
 static readonly Regex Safe=new Regex(@"\A[a-zA-Z0-9_@.+:/\-]{1,245}\z");
 static readonly Dictionary<string,string> Messages=new Dictionary<string,string>{
  {"ready","Připojeno"},{"view","Nyní jen sledování. Vyber volně se pohybující NPC mimo misi."},
  {"applied","Hra přijala změnu oblečení."},{"invalid","Hra tuto změnu nepřijala. Zkus jinou sestavu."},
  {"stopped","Animace skončila."},{"playing","Hra přijala animaci."},{"missing","Tuto animaci nelze spustit."},
  {"reset","Původní vzhled obnoven."},{"loading","Načítám ve hře…"},{"noBackup","Nelze uložit původní vzhled. Oblečení zůstalo stejné."},
  {"restoreFailed","Obnova se nezdařila. Zkus ji znovu."},{"error","VISE hlásí chybu. Podrobnosti jsou ve vise.log."},
  {"timeout","Hra nestihla načíst data."}
 };
 static IEnumerable<string[]> Resource(string name){
  using(var reader=new StreamReader(typeof(LiveEditor).Assembly.GetManifestResourceStream(name))){
   string row;
   while((row=reader.ReadLine())!=null)yield return row.Split('\t');
  }
 }
 public LiveEditor(string runner){
  scripts=Path.Combine(runner,"scripts");
  View=ViewResources.LoadView<UserControl>("LiveEditor.xaml");
  actor=Find<TextBlock>("Actor");status=Find<TextBlock>("Status");controls=Find<StackPanel>("Controls");
  looks=Find<ComboBox>("Looks");layers=Find<ComboBox>("Layers");clips=Find<ComboBox>("Clips");
  query=Find<TextBox>("Query");play=Find<Button>("Play");wear=Find<Button>("Wear");remove=Find<Button>("Remove");
  List<Choice> list=null;
  foreach(var row in Resource("LiveLooks.tsv")){
   if(row[0][0]=='@'){
    string id=row[0].Substring(1);
    names[id]=row[1];list=catalog[id]=new List<Choice>();
   }else list.Add(new Choice{Id=row[0],Title=row[1]});
  }
  foreach(var row in Resource("LivePieces.tsv"))pieces[row[0]]=row[1];
  wear.Click+=(s,e)=>Send("wear",((Choice)looks.SelectedItem).Id);
  remove.Click+=(s,e)=>Send("remove",((Choice)layers.SelectedItem).Id);
  Find<Button>("Restore").Click+=(s,e)=>Send("reset");
  Find<Button>("StopClip").Click+=(s,e)=>Send("stop");
  play.Click+=(s,e)=>{
   var item=clips.SelectedItem as Choice;
   if(item!=null)Send("play",item.Id,item.Clip,Find<CheckBox>("Loop").IsChecked==true?"1":"0");
  };
  foreach(var combo in new[]{looks,layers,clips})combo.SelectionChanged+=(s,e)=>{
   var item=combo.SelectedItem as Choice;
   combo.ToolTip=item==null?null:item.Title+"\n"+item.Id+(item.Clip==null?"":"   /   "+item.Clip);
  };
  foreach(var combo in new[]{looks,layers,clips}){
   var template=new DataTemplate();
   var label=new FrameworkElementFactory(typeof(TextBlock));
   label.SetBinding(TextBlock.TextProperty,new System.Windows.Data.Binding("."));
   label.SetValue(TextBlock.TextTrimmingProperty,TextTrimming.CharacterEllipsis);
   label.SetValue(FrameworkElement.MaxWidthProperty,235.0);
   label.SetBinding(FrameworkElement.ToolTipProperty,new System.Windows.Data.Binding("."));
   template.VisualTree=label;combo.ItemTemplate=template;
  }
  query.TextChanged+=(s,e)=>Search();
  play.IsEnabled=false;
  View.Loaded+=(s,e)=>{if(search==null)Search();};
 }
 // Bound results and cancel stale searches instead of keeping the entire animation library resident.
 async void Search(){
  if(search!=null){search.Cancel();search.Dispose();}
  var source=search=new CancellationTokenSource();
  var cancel=source.Token;
  var count=Find<TextBlock>("Count");
  play.IsEnabled=false;clips.ItemsSource=null;
  count.Text="Hledám animace…";
  var terms=query.Text.Trim().Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
  try{
   await Task.Delay(230,cancel);
   var found=await Task.Run(()=>{
    var result=new List<Choice>();
    foreach(string row in File.ReadLines(Path.Combine(StudioPaths.Root,"Library","cliplist.tsv"))){
     cancel.ThrowIfCancellationRequested();
     if(!terms.All(t=>row.IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0))continue;
     var f=row.Split('\t');if(f.Length<7)continue;
     string clip=f[2].Split('•').Last().Trim();
     if(!Safe.IsMatch(f[1])||!Safe.IsMatch(clip))continue;
     result.Add(new Choice{Id=f[1],Clip=clip,Title=f[2]+"   ·   "+f[6]});
     if(result.Count>=150)break;
    }
    return result;
   },cancel);
   if(cancel.IsCancellationRequested)return;
   clips.ItemsSource=found;clips.SelectedIndex=found.Count>0?0:-1;
   play.IsEnabled=found.Count>0;
   count.Text=found.Count==150?"Prvních 150  ·  Upřesni hledání, třeba tanec":found.Count+" výsledků";
  }catch(OperationCanceledException){}
  catch(IOException){count.Text="Nelze načíst Library/cliplist.tsv.";}
  catch(UnauthorizedAccessException){count.Text="Katalog animací není přístupný.";}

 }
 void SetLayers(string ids){
  var current=ids.Split(',').Distinct().Where(pieces.ContainsKey).ToArray();
  bool upper=current.Any(i=>pieces[i][0]=='U'),lower=current.Any(i=>pieces[i][0]=='L');
  var list=new List<Choice>();
  foreach(string id in current){
   string kind=pieces[id];
   if(kind[0]=='A'||(kind[0]=='T'&&upper)||(kind[0]=='B'&&lower)||(kind[0]=='D'&&upper&&lower))
    list.Add(new Choice{Id=id,Title=kind.Substring(1)+"  ·  "+id});
  }
  remove.IsEnabled=list.Count>0;
  if(list.Count==0)list.Add(new Choice{Title="Žádný odebratelný díl"});
  layers.ItemsSource=list;layers.SelectedIndex=0;
 }
 public bool Update(string json){
  var m=State.Match(json);
  if(!m.Success){
   controls.IsEnabled=false;
   if(previous!=null){
    previous=null;actor.Text="Vyber NPC";actor.ToolTip=null;
    looks.ItemsSource=layers.ItemsSource=null;status.Text="Čekám na živý obraz NPC. Ve hře použij * na numerické klávesnici.";
   }
   return false;
  }
  bool changed=token!=m.Groups[1].Value;
  string mid=m.Groups[2].Value,code=m.Groups[5].Value;
  if(previous==null||changed){
   token=m.Groups[1].Value;waiting=null;
   allowed=catalog.ContainsKey(mid);
   actor.Text=allowed?names[mid]:"NPC  ·  "+mid.Substring(8);
   actor.ToolTip=mid+"   /   "+m.Groups[3].Value;
   looks.ItemsSource=allowed?catalog[mid]:null;wear.IsEnabled=allowed;
   looks.SelectedIndex=allowed?Math.Max(0,catalog[mid].FindIndex(x=>x.Id==m.Groups[3].Value)):-1;
   selection=null;
  }
  if(selection!=m.Groups[6].Value){selection=m.Groups[6].Value;SetLayers(selection);}
  if(waiting!=null&&m.Groups[4].Value==waiting)waiting=null;
  if(waiting!=null&&DateTime.UtcNow>=until){waiting=null;status.Text="Chybí potvrzení VISE. Zkontroluj, zda hra běží.";}
  if(previous!=m.Value){
   previous=m.Value;
   status.Text=allowed&&code=="ready"?"Připojeno   ·   "+looks.Items.Count+" sestav   ·   "+m.Groups[3].Value:!allowed?"Model mimo katalog. Dostupné je sledování.":Messages.ContainsKey(code)?Messages[code]:"Čekám na VISE.";
  }
  controls.IsEnabled=allowed&&code!="view"&&waiting==null&&code!="loading";
  return changed;
 }
 const string Marker="-- Kamovice Live command v1";
 internal static void WriteCommand(string dir,string data){
  if(data.Length>600||data.Split('|').Any(f=>!Safe.IsMatch(f)))throw new InvalidDataException("Neplatná data Live.");
  var file=Path.Combine(dir,"KamoviceLiveCommand.luau");
  var temp=Path.Combine(dir,Guid.NewGuid().ToString("N")+".tmp");
  // Only an inert data literal varies. The VISE watcher loads the completed file atomically.
  string code=Marker+"\nlocal sent=false\nvise.on_tick(function()\n if sent then return end\n sent=true\n vise.events.emit(\"kamovice.live.v1\",\""+data+"\")\nend)\n";
  try{
   File.WriteAllText(temp,code,new UTF8Encoding(false));
   if(File.Exists(file)){
    if(File.ReadLines(file).FirstOrDefault()!=Marker)throw new IOException("Soubor příkazů patří jinému skriptu.");
    File.Replace(temp,file,null);
   }else File.Move(temp,file);
  }finally{if(File.Exists(temp))File.Delete(temp);}
 }
 void Send(params string[] fields){
  if(token==null||(!controls.IsEnabled&&fields[0]!="end"))return;
  try{
   var id=Guid.NewGuid().ToString("N");
   var now=DateTimeOffset.UtcNow.ToUnixTimeSeconds();
   WriteCommand(scripts,token+"|"+id+"|"+now+"|"+String.Join("|",fields));
   waiting=id;until=DateTime.UtcNow.AddSeconds(8);controls.IsEnabled=false;status.Text="Čekám na potvrzení hry…";
  }catch(Exception e){status.Text="Příkaz neodeslán. "+e.Message;}
 }
 public void Close(){
  if(search!=null){search.Cancel();search.Dispose();}
  if(token!=null)Send("end");
 }
}
