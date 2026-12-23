using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Text.RegularExpressions;
using System.Globalization;
sealed partial class WardrobeController {
 readonly PageHost pages;
 readonly LibrarySession library;
 readonly Action<string> livePage;
 string lastCast;
 readonly Dictionary<string,int> variants=new Dictionary<string,int>();

 public WardrobeController(PageHost pages,LibrarySession library,Action<string> livePage){
  if(pages==null)throw new ArgumentNullException("pages");
  if(library==null)throw new ArgumentNullException("library");
  if(livePage==null)throw new ArgumentNullException("livePage");
  this.pages=pages;this.library=library;this.livePage=livePage;
 }
 public string LastCast{get{return lastCast;}}
 public void ResetSelection(){lastCast=null;}


 static bool ValidPed(string s){return s!=null&&Regex.IsMatch(s,@"\A[a-zA-Z0-9_]{1,120}\z")&&s.Contains("_");}
 class Person {
  public string Id,Target,Group,Title,Source,Summary;
  public int Count;
  public string Label{get{return Title;}}
  public string Info{get{return Id+"   ·   "+(Source=="Local"?Count+"×":"bez sestavy");}}
  public static Person Parse(string line){
   var f=line.Split('\t');int n;
   if((f.Length!=6&&f.Length!=7)||!ValidPed(f[0])||!ValidPed(f[1])||!int.TryParse(f[4],out n)||n<0||n>10000||(n==0&&f[5]!="Index"))return null;
   return new Person{Id=f[0],Target=f[1],Group=f[2],Title=f[3],Count=n,Source=f[5],Summary=f.Length>6?f[6]:""};
  }
  public bool Matches(string filter){return filter.Split(' ').All(t=>(Title+" "+Id+" "+Target+" "+Group+" "+Summary).IndexOf(t,StringComparison.OrdinalIgnoreCase)>=0);}
 }
 static UserControl CastWindow(){
  var panel=ViewResources.LoadView<UserControl>("Cast.xaml");
  ViewResources.RoundSurface((Grid)panel.FindName("Screen"));
  return panel;
 }
 static string ClipKey(Item i){
  if(i==null||i.Model||i.Id.StartsWith("vise:"))return null;
  var key=i.Path+"/"+i.Name.Split('•').Last().Trim();
  return Regex.IsMatch(key,@"\A[\w@.+-]+/[\w@.+-]+\z")?key:null;
 }
 public static IEnumerable<string> OptionalCatalog(string file){
  var path=Path.Combine(StudioPaths.Root,"Library",file);
  return File.Exists(path)?File.ReadLines(path):Enumerable.Empty<string>();
 }
 void TestCast(){
  var p=Person.Parse("cs_mandy\tped_0xd7c0cdff\tStory Characters\tMandy\t9\tLocal");
  Checks.Require(p.Matches("mandy story")&&!p.Matches("vicki")&&p.Count==9,"Mandy outfit");
  Checks.Require(!ValidPed("cs_x --exit")&&Person.Parse("#comment")==null&&ValidPed("cs_vicki"),"ped validation");
  Checks.Require(ClipKey(new Item{Path="ambient@idle",Name="Scéna • base",Id="1:2:3"})=="ambient@idle/base","clip");
  var catalog=OptionalCatalog("cast.tsv").Select(Person.Parse);
  Checks.Require(catalog.All(x=>x!=null&&(x.Source=="Index"||x.Source=="Local")),"portable catalog");
  var test=CastWindow();Checks.Require(test.FindName("ClubFilter") is ComboBox&&ClubRoles["ped_0xc880f4cb"][0]=="Nine1Nine"&&!ClubRoles.ContainsKey("cs_mandy"),"club filters");
   Checks.Require(test.FindName("Jason") is Button&&test.FindName("Lucia") is Button,"protagonist shortcuts");
   Checks.Require(test.FindName("People") is ListBox&&test.FindName("Screen") is Grid,"cast template");new Preview(test,this).Close();
 }
 public void Test(){
  TestCast();
  var test=CastWindow();
  var preview=new Preview(test,this);
  pages.Show(test,preview.Close,Section.Wardrobe);
  Checks.Require(pages.Current==test&&Window.GetWindow(test)==pages.Window,"wardrobe page");
  var picker=(Border)test.FindName("Picker");picker.Visibility=Visibility.Visible;
  var search=(TextBox)test.FindName("ClipSearch");
  var handle=new System.Windows.Interop.WindowInteropHelper(pages.Window).EnsureHandle();
  var escape=new System.Windows.Input.KeyEventArgs(System.Windows.Input.Keyboard.PrimaryDevice,System.Windows.Interop.HwndSource.FromHwnd(handle),0,System.Windows.Input.Key.Escape);
  escape.RoutedEvent=System.Windows.Input.Keyboard.PreviewKeyDownEvent;search.RaiseEvent(escape);
  if(!escape.Handled){escape.RoutedEvent=System.Windows.Input.Keyboard.KeyDownEvent;search.RaiseEvent(escape);}
  Checks.Require(pages.Current==test&&Window.GetWindow(test)==pages.Window&&picker.Visibility==Visibility.Collapsed,"Escape closes the clip picker and keeps the outfit");
 }
 public TextBox SearchBox(){
  var current=pages.Current;
  if(current==null)return null;
  var field=current.FindName("Search") as TextBox;
  if(field==null)return null;
  var people=current.FindName("PeopleButton") as Button;
  if(people!=null&&!field.IsVisible){people.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));current.UpdateLayout();}
  return field;
 }
 int paneZ;
 void RaisePane(FrameworkElement pane){Panel.SetZIndex(pane,++paneZ);}
 void DressWidget(UserControl win,Preview preview){
  var layer=(Canvas)win.FindName("FloatLayer");
  var widget=(Grid)win.FindName("Widget");
  var grip=(System.Windows.Controls.Primitives.Thumb)win.FindName("Grip");
  double x=27,y=77;
  Action position=()=>{
   Canvas.SetLeft(widget,Math.Max(8,Math.Min(x,layer.ActualWidth-widget.ActualWidth-8)));
   Canvas.SetTop(widget,Math.Max(8,Math.Min(y,layer.ActualHeight-widget.ActualHeight-8)));
  };
  widget.SetValue(Panel.ZIndexProperty,int.MaxValue-1);
  layer.SizeChanged+=(s,e)=>position();widget.SizeChanged+=(s,e)=>position();
  grip.DragDelta+=(s,e)=>{x=Canvas.GetLeft(widget)+e.HorizontalChange;y=Canvas.GetTop(widget)+e.VerticalChange;position();};
  grip.MouseDoubleClick+=(s,e)=>{x=27;y=77;position();};
  DressPanel(win,preview,"Worn","ClothesButton",364,502);
  DressPanel(win,preview,"Preset","PresetButton",362,580);
  DressPanel(win,preview,"Cast","PeopleButton",336,488);
 }
 void DressPanel(UserControl win,Preview preview,string name,string button,double initialW,double initialH){
  var layer=(Canvas)win.FindName("FloatLayer");
  var panel=(Grid)win.FindName(name+"Box");var widget=(Grid)win.FindName("Widget");
  var toggle=(Button)win.FindName(button);
  double width=initialW,height=initialH,x=0,y=0;
  bool placed=false;
  Action position=()=>{
   if(!panel.IsVisible||layer.ActualWidth<1)return;
   panel.Width=Math.Min(width,Math.Max(1,layer.ActualWidth-16));
   panel.Height=Math.Min(height,Math.Max(1,layer.ActualHeight-16));
   Canvas.SetLeft(panel,Math.Max(8,Math.Min(x,layer.ActualWidth-panel.Width-8)));
   Canvas.SetTop(panel,Math.Max(8,Math.Min(y,layer.ActualHeight-panel.Height-8)));
   preview.PositionSwatch();preview.PlaceZones();
  };
  Action place=()=>{
   x=Canvas.GetLeft(widget);y=Canvas.GetTop(widget)+56;
   var other=layer.Children.OfType<Grid>().Where(p=>p!=panel&&p!=widget&&p.IsVisible).ToArray();
   if(other.Length>0)x=layer.ActualWidth-width-24;
   if(other.Any(p=>Math.Abs(Canvas.GetLeft(p)-x)<width-10)){x=Canvas.GetLeft(widget)+other.Length*36;y+=other.Length*34;}
   placed=true;position();
  };
  layer.SizeChanged+=(s,e)=>position();
  panel.PreviewMouseDown+=(s,e)=>RaisePane(panel);
  Action<bool> show=visible=>{
   preview.HideSwatch();
   panel.Visibility=visible?Visibility.Visible:Visibility.Collapsed;
   toggle.Background=visible?new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromRgb(104,63,107)):System.Windows.Media.Brushes.Transparent;
   if(!visible){preview.PlaceZones();return;}
   RaisePane(panel);
   if(!placed)place();else position();
   if(name=="Cast"){
    var list=(ListBox)win.FindName("People");
    if(list.SelectedItem!=null)list.ScrollIntoView(list.SelectedItem);
   }
  };
  toggle.Click+=(s,e)=>show(!panel.IsVisible);
  ((Button)win.FindName(name+"Close")).Click+=(s,e)=>show(false);
  foreach(string key in new[]{"Grip","RightSize","BottomSize","CornerSize"}){
   var thumb=(System.Windows.Controls.Primitives.Thumb)win.FindName(name+key);
   thumb.DragDelta+=(s,e)=>{
    x=Canvas.GetLeft(panel);y=Canvas.GetTop(panel);
    if(key=="Grip"){x+=e.HorizontalChange;y+=e.VerticalChange;}
    else{
     if(key!="BottomSize")width=Math.Max(295,Math.Min(layer.ActualWidth-x-8,panel.Width+e.HorizontalChange));
     if(key!="RightSize")height=Math.Max(355,Math.Min(layer.ActualHeight-y-8,panel.Height+e.VerticalChange));
    }
    position();
   };
   thumb.MouseDoubleClick+=(s,e)=>{width=initialW;height=initialH;place();};
  }
 }
 class ClosetSet : System.ComponentModel.INotifyPropertyChanged {
  public Preview Owner;
  public event System.ComponentModel.PropertyChangedEventHandler PropertyChanged;
  public System.Windows.Media.Imaging.BitmapSource Picture{get{return Owner.Portrait(this);}}
  public string Hint{get;set;}
  internal void Completed(bool found){
   Hint=found?"":"Bez náhledu";
   var changed=PropertyChanged;
   if(changed!=null){
    changed(this,new System.ComponentModel.PropertyChangedEventArgs("Picture"));
    changed(this,new System.ComponentModel.PropertyChangedEventArgs("Hint"));
   }
  }
  public string Actor,Key,Group,Target,Club;
  public int Variant;
  public string Title{get;set;}
  public string Info{get;set;}
  public string Details{get;set;}
 }
 const string StripClub="Strip club";
 static readonly Dictionary<string,string[]> ClubRoles=new Dictionary<string,string[]>(StringComparer.OrdinalIgnoreCase){
  {"ped_0xc880f4cb",new[]{"Nine1Nine","Klubový outfit"}},
  {"s_f_y_aa_dancernine1nine_00",new[]{"Nine1Nine","Tanečnice"}},
  {"s_f_y_aa_dancernine1ninecuban_00",new[]{"Nine1Nine","Tanečnice · Cuban"}},
  {"s_f_y_aa_bartendernine1nine_00",new[]{"Nine1Nine","Bar"}},
  {"ped_0xb26357cb",new[]{"JOH","Tanečnice"}},
  {"ped_0xe61db54c",new[]{"Delights","Tanečnice · B"}},
  {"s_f_x_pg_stripclubdancers_00",new[]{"Delights","Tanečnice"}},
  {"s_f_x_pg_stripclubbarstaff_00",new[]{"Delights","Bar"}},
  {"s_m_x_pg_stripclubdelights_00",new[]{"Delights","Personál"}},
  {"cs_delights_bartender",new[]{"Delights","Barman"}},
  {"cs_delights_bouncer",new[]{"Delights","Ochranka"}},
  {"cs_delights_dj",new[]{"Delights","DJ"}},
 };
 static string ClubName(Person actor){
  string[] role;
  return ClubRoles.TryGetValue(actor.Id,out role)?role[0]+"  ·  "+role[1]:actor.Title;
 }
 static string DressGroup(string group){
  switch(group){
   case "Military & Coast Guard":case "Security & Guards":case "SWAT & Tactical":case "Police & Law":case "Fire & Medical":return "Uniformy";
   case "Food & Drink":case "Service & Workers":case "Trades & Labor":case "Shops & Retail":case "Tattoo & Salons":case "Drivers & Transport":return "Práce";
   case "Player & Protagonists":case "Story Characters":case "Story Missions":case "Celebrities & Cameos":return "Příběhové postavy";
   case "Gangs":case "Criminals & Prisoners":return "Gangy a vězni";
   case "Sports & Fitness":case "Beach & Water":return "Sport a pláž";
   default:return "NPC";
  }
 }
 static string SearchKey(string text){
  return new string(text.Normalize(System.Text.NormalizationForm.FormD).Where(ch=>CharUnicodeInfo.GetUnicodeCategory(ch)!=UnicodeCategory.NonSpacingMark).ToArray()).ToUpperInvariant();
 }
 static string Alphabetical(string title){
  return Regex.Replace(title,@"[0-9]+",m=>m.Value.PadLeft(9,'0'));
 }
 static bool AtLetter(string name,ComboBox letter){
  if(letter.SelectedIndex<=0)return true;
  string s=SearchKey(name.TrimStart());
  return letter.SelectedIndex==1?s.Length==0||s[0]<'A'||s[0]>'Z':s.StartsWith((string)letter.SelectedItem,StringComparison.Ordinal);
 }
 static ComboBox Alphabet(UserControl win,string prefix,out ComboBox order){
  var letter=(ComboBox)win.FindName(prefix+"Letter");
  letter.ItemsSource=new[]{"Všechna písmena","0–9 / jiné"}.Concat("ABCDEFGHIJKLMNOPQRSTUVWXYZ".Select(c=>c.ToString())).ToArray();letter.SelectedIndex=0;
  order=(ComboBox)win.FindName(prefix+"Order");order.ItemsSource=new[]{"A → Z","Z → A"};order.SelectedIndex=0;
  return letter;
 }
 public void Open(string id,string look=null){
  try{
   var all=OptionalCatalog("cast.tsv").Select(Person.Parse).Where(x=>x!=null).ToList();
   if(all.Count==0){ViewResources.OpalNotice(pages.Window,"Chybí místní katalog postav. Doplň soubor Library/cast.tsv a sestavy v Library/LooksHD.","Šatník");return;}
   foreach(var actor in all.Where(x=>ClubRoles.ContainsKey(x.Id)))actor.Title=ClubName(actor);
   var sets=OptionalCatalog("wardrobe.tsv").Select(s=>s.Split('\t')).Where(f=>f.Length==4).ToLookup(f=>f[2].Split('#')[0]);
   string saved=Path.Combine(StudioPaths.Root,"Local","favorites.txt");
   var stars=new HashSet<string>(File.Exists(saved)?File.ReadAllLines(saved):new string[0],StringComparer.OrdinalIgnoreCase);
   var win=CastWindow();
   var group=(ComboBox)win.FindName("Group");var people=(ListBox)win.FindName("People");
   var search=(TextBox)win.FindName("Search");var looks=(ComboBox)win.FindName("Looks");
   Func<string,Button> button=k=>(Button)win.FindName(k);
   Func<string,TextBlock> label=k=>(TextBlock)win.FindName(k);

   var preview=new Preview(win,this);
   group.ItemsSource=new[]{"Všechny postavy","★ Oblíbené","S náhledem","Šatník","Pouze záznam"}.Concat(new[]{StripClub}).Concat(all.Select(x=>x.Group).Distinct().OrderBy(x=>x)).ToList();
   Person selected=null;
   var setList=(ListBox)win.FindName("SetList");
   string[][] entries=new string[0][];
   setList.SelectionChanged+=(sender,args)=>{
    var f=setList.SelectedIndex<0?null:entries[setList.SelectedIndex];
    label("Detail").Text=f==null?"":f[3].Replace(" | ","  ·  ");
    label("Detail").ToolTip=label("Detail").Text;
    button("CopyLook").IsEnabled=f!=null;
    if(f!=null&&looks.IsEnabled)preview.Refresh(selected,0,f[0]);
   };
   button("CopyLook").Click+=(a,b)=>{
    if(setList.SelectedIndex>=0)try{Clipboard.SetText(entries[setList.SelectedIndex][0]);}
    catch(System.Runtime.InteropServices.ExternalException){label("State").Text="Schránka není dostupná.";}
   };
   looks.SelectionChanged+=(sender,args)=>{if(preview.Updating)return;setList.SelectedIndex=-1;if(selected!=null&&looks.SelectedIndex>=0)variants[selected.Id]=looks.SelectedIndex;preview.Refresh(selected,looks.SelectedIndex);};
   ComboBox castOrder,presetOrder;
   var castLetter=Alphabet(win,"Cast",out castOrder);
   var presetLetter=Alphabet(win,"Preset",out presetOrder);
   Action filter=()=>{
    int g=group.SelectedIndex;
    var list=all.Where(x=>(g<=0||g==1&&stars.Contains(x.Id)||g==2&&x.Source=="Local"||g==3&&sets.Contains(x.Id)||g==4&&x.Source!="Local"||g==5&&ClubRoles.ContainsKey(x.Id)||g>5&&x.Group==(string)group.SelectedItem)&&AtLetter(x.Title,castLetter)&&x.Matches(search.Text)).OrderBy(x=>Alphabetical(x.Title),StringComparer.CurrentCultureIgnoreCase).ThenBy(x=>x.Id).ToList();
    if(castOrder.SelectedIndex==1)list.Reverse();
    people.ItemsSource=list;label("Total").Text=list.Count+" / "+all.Count;
    if(list.Count>0)people.SelectedIndex=0;
   };
   castOrder.SelectionChanged+=(s,e)=>filter();castLetter.SelectionChanged+=(s,e)=>filter();
   search.TextChanged+=(a,b)=>filter();group.SelectionChanged+=(a,b)=>filter();
   people.SelectionChanged+=(a,b)=>{
    selected=people.SelectedItem as Person;bool ok=selected!=null;if(ok)lastCast=selected.Id;
    entries=ok?sets[selected.Id].OrderBy(f=>f[1]).ToArray():new string[0][];
    setList.ItemsSource=entries.Select(f=>f[1]).ToList();
    ((Expander)win.FindName("Sets")).Visibility=entries.Length>0?Visibility.Visible:Visibility.Collapsed;
    button("Star").IsEnabled=ok;
    label("Selected").Text=ok?selected.Title:"Žádná shoda";
    label("Parts").Text="";looks.ItemsSource=null;if(!ok){preview.Refresh(null,-1);return;}
    button("Star").Content=stars.Contains(selected.Id)?"★ Odebrat z oblíbených":"☆ Přidat do oblíbených";
    looks.IsEnabled=selected.Source=="Local";
    if(!looks.IsEnabled){preview.Refresh(null,-1);label("Parts").Text="Pouze záznam v katalogu";return;}
    looks.ItemsSource=Enumerable.Range(1,selected.Count).Select(n=>"Varianta   "+n+" z "+selected.Count+(n==1?"   ·   výchozí":"")).ToList();
    int savedIndex;looks.SelectedIndex=variants.TryGetValue(selected.Id,out savedIndex)&&savedIndex<selected.Count?savedIndex:0;

    var detail=label("Parts");
    detail.Text=(selected.Source=="Local"?selected.Group:"Pouze záznam v katalogu")+(entries.Length>0?"   ·   Šatník "+entries.Length:"");
    detail.ToolTip=string.Join("\n",entries.Select(f=>f[1]+"   "+f[0]+"   "+f[3]));
   };
   Action<string,string> pickCast=(name,outfit)=>{
    castLetter.SelectedIndex=0;search.Clear();group.SelectedIndex=0;var p=all.FirstOrDefault(x=>x.Id==name);
    if(p==null){search.Text=name;return;}
    people.SelectedItem=p;people.ScrollIntoView(p);
    var entry=sets[name].FirstOrDefault(f=>f[0]==outfit);
    if(entry!=null&&p.Source=="Local"){
     label("Parts").Text=entry[1]+" • "+entry[3];label("Parts").ToolTip=entry[3];
     setList.SelectedIndex=Array.IndexOf(entries,entry);
    }
   };
   button("ClearSearch").Click+=(a,b)=>{castLetter.SelectedIndex=0;search.Clear();group.SelectedIndex=0;search.Focus();};
   button("Jason").Click+=(a,b)=>pickCast("player_story000_01",null);
   button("Lucia").Click+=(a,b)=>pickCast("player_story000_00",null);
   button("Mandy").Click+=(a,b)=>pickCast("cs_mandy",null);
   button("Viki").Click+=(a,b)=>pickCast("cs_vicki",null);
   button("Fav").Click+=(a,b)=>{castLetter.SelectedIndex=0;search.Clear();group.SelectedIndex=group.SelectedIndex==1?0:1;};
   button("Star").Click+=(a,b)=>{
    if(selected==null)return;
    var copy=new HashSet<string>(stars);
    if(!copy.Add(selected.Id))copy.Remove(selected.Id);
    try{Directory.CreateDirectory(Path.GetDirectoryName(saved));File.WriteAllLines(saved,copy);stars=copy;button("Star").Content=stars.Contains(selected.Id)?"★ Odebrat z oblíbených":"☆ Přidat do oblíbených";if(group.SelectedIndex==1)filter();}
    catch(Exception e){label("State").Text=e.Message;}
   };
   people.MouseDoubleClick+=(a,b)=>button("Whole").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
   button("Game").Click+=(a,b)=>livePage(selected==null?null:selected.Id);
   var categories=(ComboBox)win.FindName("PresetGroup");
   var query=(TextBox)win.FindName("PresetQuery");
   var presets=(ListBox)win.FindName("Presets");
   var clubFilter=(ComboBox)win.FindName("ClubFilter");
   clubFilter.ItemsSource=new[]{"Všechny kluby"}.Concat(ClubRoles.Values.Select(x=>x[0]).Distinct()).ToArray();
   clubFilter.SelectedIndex=0;
   var catalog=new List<ClosetSet>();
   var clubRows=new List<ClosetSet>();
   var clubIndex=OptionalCatalog("StripClub.tsv").Select(l=>l.Split('\t')).Where(f=>f.Length==4)
    .GroupBy(f=>f[0]+"#"+f[1]).ToDictionary(g=>g.Key,g=>g.First());
   foreach(var actor in all.Where(p=>p.Source=="Local"&&!p.Group.StartsWith("Animals/")&&p.Group!="Mannequins"&&p.Group!="Arcade Games")){
    string[] role;
    if(ClubRoles.TryGetValue(actor.Id,out role)){
     for(int i=0;i<actor.Count;i++){
      string key=actor.Target+"#"+(i+1);
      string[] meta;
      bool known=clubIndex.TryGetValue(key,out meta);
      string title=role[1]+"  ·  "+(i+1);
      string detail=known?meta[3]:actor.Summary;
      bool featured=actor.Target=="ped_0xc880f4cb"&&i==5;
      if(featured)title="Síťované minišaty  ·  06";
      clubRows.Add(new ClosetSet{Owner=preview,Hint="…",Actor=actor.Id,Target=actor.Target,Variant=i,Club=role[0],
       Group=StripClub,Title=title,Info=role[0]+"  ·  "+(featured?"Nine1Nine":known?meta[2]:"Varianta "+(i+1)),
       Details=detail+(known?"  ·  "+meta[2]:"")+"  ·  "+actor.Id});
     }
    }
    var kind=DressGroup(actor.Group);
    var info=kind+"  ·  "+actor.Group;
    foreach(var f in sets[actor.Id])
     catalog.Add(new ClosetSet{Owner=preview,Hint="…",Actor=actor.Id,Target=actor.Target,Key=f[0],Title=f[1],Group=kind,Info=info,Details=f[3]});
    if(!sets.Contains(actor.Id)){
     for(int i=0;i<actor.Count;i++)
      catalog.Add(new ClosetSet{Owner=preview,Hint="…",Actor=actor.Id,Target=actor.Target,Variant=i,Title=actor.Title+(actor.Count>1?"  ·  "+(i+1):""),Group=kind,Info=info,Details=actor.Summary});
    }
   }
   catalog=catalog.OrderBy(f=>Alphabetical(f.Title),StringComparer.CurrentCultureIgnoreCase).ThenBy(f=>f.Actor).ToList();
   clubRows=clubRows.OrderBy(f=>f.Target=="ped_0xc880f4cb"&&f.Variant==5?0:1).ThenBy(f=>Alphabetical(f.Title),StringComparer.CurrentCultureIgnoreCase).ThenBy(f=>f.Club).ToList();
   categories.ItemsSource=new[]{"Všechny outfity",StripClub,"NPC","Práce","Příběhové postavy","Uniformy","Gangy a vězni","Sport a pláž"};
   Action listSets=()=>{
    var words=query.Text.Split(new[]{' '},StringSplitOptions.RemoveEmptyEntries);
    bool clubs=(string)categories.SelectedItem==StripClub;
    clubFilter.Visibility=clubs?Visibility.Visible:Visibility.Collapsed;
    var rows=(clubs?clubRows:catalog).Where(f=>(categories.SelectedIndex==0||f.Group==(string)categories.SelectedItem)
     &&(!clubs||clubFilter.SelectedIndex<=0||f.Club==(string)clubFilter.SelectedItem)
     &&AtLetter(f.Title,presetLetter)&&words.All(word=>SearchKey(f.Title+" "+f.Info+" "+f.Actor+" "+f.Key+" "+f.Details).Contains(SearchKey(word)))).ToList();
    if(presetOrder.SelectedIndex==1)rows.Reverse();
    presets.ItemsSource=rows;label("PresetTotal").Text=rows.Count==0?"Bez výsledků":rows.Count.ToString("N0");
    if(rows.Count>0)presets.ScrollIntoView(rows[0]);
   };
   presetOrder.SelectionChanged+=(s,e)=>listSets();presetLetter.SelectionChanged+=(s,e)=>listSets();
   clubFilter.SelectionChanged+=(s,e)=>listSets();
   categories.SelectionChanged+=(s,e)=>listSets();
   query.TextChanged+=(s,e)=>listSets();
   button("ClearPreset").Click+=(s,e)=>{presetLetter.SelectedIndex=0;clubFilter.SelectedIndex=0;query.Clear();};
   presets.SelectionChanged+=(s,e)=>{
    var outfit=presets.SelectedItem as ClosetSet;
    if(outfit==null)return;
    if(outfit.Key==null)variants[outfit.Actor]=outfit.Variant;
    pickCast(outfit.Actor,outfit.Key);
    if(outfit.Key==null&&selected!=null&&selected.Id==outfit.Actor)looks.SelectedIndex=outfit.Variant;
   };
   preview.WatchPresets(presets);categories.SelectedIndex=0;DressWidget(win,preview);
   pages.Show(win,preview.Close,Section.Wardrobe);pickCast(id,look);
  }catch(Exception e){ViewResources.OpalNotice(pages.Window,e.Message,"Postavy");}
 }
}
