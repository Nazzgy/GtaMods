using System;
using System.IO;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Text.RegularExpressions;
using System.Globalization;
partial class Studio {
 string lastCast;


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
  using(var s=typeof(Studio).Assembly.GetManifestResourceStream("Cast.xaml"))return (UserControl)XamlReader.Load(s);
 }
 static string ClipKey(Item i){
  if(i==null||i.Model||i.Id.StartsWith("vise:"))return null;
  var key=i.Path+"/"+i.Name.Split('•').Last().Trim();
  return Regex.IsMatch(key,@"\A[\w@.+-]+/[\w@.+-]+\z")?key:null;
 }
 void TestCast(){
  var p=Person.Parse("cs_mandy\tped_0xd7c0cdff\tStory Characters\tMandy\t9\tLocal");
  Check(p.Matches("mandy story")&&!p.Matches("vicki")&&p.Count==9,"Mandy outfit");
  Check(!ValidPed("cs_x --exit")&&Person.Parse("#comment")==null&&ValidPed("cs_vicki"),"ped validation");
  Check(ClipKey(new Item{Path="ambient@idle",Name="Scéna • base",Id="1:2:3"})=="ambient@idle/base","clip");
  var catalog=File.ReadLines(Path.Combine(Root,"Library","cast.tsv")).Select(Person.Parse).ToList();
  Check(catalog.All(x=>x!=null&&(x.Source=="Index"||x.Source=="Local")),"portable catalog");
  var test=CastWindow();Check(test.FindName("People") is ListBox&&test.FindName("Screen") is Grid,"cast template");new Preview(test,this).Close();
 }
 void Cast(string id,string look){
  try{
   SetPlaying(false);
   var all=File.ReadLines(Path.Combine(Root,"Library","cast.tsv")).Select(Person.Parse).Where(x=>x!=null).ToList();
   var sets=File.ReadLines(Path.Combine(Root,"Library","wardrobe.tsv")).Select(s=>s.Split('\t')).Where(f=>f.Length==4).ToLookup(f=>f[2].Split('#')[0]);
   string saved=Path.Combine(Root,"Local","favorites.txt");
   var stars=new HashSet<string>(File.Exists(saved)?File.ReadAllLines(saved):new string[0],StringComparer.OrdinalIgnoreCase);
   var win=CastWindow();((Image)win.FindName("Brand")).Source=w.Icon;
   var group=(ComboBox)win.FindName("Group");var people=(ListBox)win.FindName("People");
   var search=(TextBox)win.FindName("Search");var looks=(ComboBox)win.FindName("Looks");
   Func<string,Button> button=k=>(Button)win.FindName(k);
   Func<string,TextBlock> label=k=>(TextBlock)win.FindName(k);
   var panel=(Border)win.FindName("Sidebar");
   var preview=new Preview(win,this);
   group.ItemsSource=new[]{"Všechny postavy","★ Oblíbené","S náhledem","Šatník","Pouze záznam"}.Concat(all.Select(x=>x.Group).Distinct().OrderBy(x=>x)).ToList();
   Person selected=null;
   looks.SelectionChanged+=(sender,args)=>preview.Refresh(selected,looks.SelectedIndex);
   Action filter=()=>{
    int g=group.SelectedIndex;
    var list=all.Where(x=>(g<=0||g==1&&stars.Contains(x.Id)||g==2&&x.Source=="Local"||g==3&&sets.Contains(x.Id)||g==4&&x.Source!="Local"||g>4&&x.Group==(string)group.SelectedItem)&&x.Matches(search.Text)).ToList();
    people.ItemsSource=list;label("Total").Text=list.Count+" / "+all.Count;
    if(list.Count>0)people.SelectedIndex=0;
   };
   search.TextChanged+=(a,b)=>filter();group.SelectionChanged+=(a,b)=>filter();
   people.SelectionChanged+=(a,b)=>{
    selected=people.SelectedItem as Person;bool ok=selected!=null;if(ok)lastCast=selected.Id;
    button("Star").IsEnabled=ok;
    label("Selected").Text=ok?selected.Title:"Žádná shoda";
    label("Parts").Text="";looks.ItemsSource=null;if(!ok){preview.Refresh(null,-1);return;}
    button("Star").Content=stars.Contains(selected.Id)?"★ Odebrat z oblíbených":"☆ Přidat do oblíbených";
    looks.IsEnabled=selected.Source=="Local";
    if(!looks.IsEnabled){preview.Refresh(null,-1);label("Parts").Text="Pouze záznam v katalogu";return;}
    looks.ItemsSource=Enumerable.Range(1,selected.Count).Select(n=>"Varianta   "+n+" z "+selected.Count+(n==1?"   ·   výchozí":"")).ToList();
    looks.SelectedIndex=0;
    var entries=sets[selected.Id].ToArray();
    var detail=label("Parts");
    detail.Text=(selected.Source=="Local"?selected.Group:"Pouze záznam v katalogu")+(entries.Length>0?"   ·   Šatník "+entries.Length:"");
    detail.ToolTip=string.Join("\n",entries.Select(f=>f[1]+"   "+f[0]+"   "+f[3]));
   };
   Action<string,string> pickCast=(name,outfit)=>{
    search.Clear();group.SelectedIndex=0;var p=all.FirstOrDefault(x=>x.Id==name);
    if(p==null){search.Text=name;return;}
    people.SelectedItem=p;people.ScrollIntoView(p);
    var entry=sets[name].FirstOrDefault(f=>f[0]==outfit);
    if(entry!=null&&p.Source=="Local"){
     label("Parts").Text=entry[1]+" • "+entry[3];label("Parts").ToolTip=entry[3];
     preview.Refresh(p,0,outfit);
    }
   };
   button("ClearSearch").Click+=(a,b)=>{search.Clear();group.SelectedIndex=0;search.Focus();};
   button("Mandy").Click+=(a,b)=>pickCast("cs_mandy",null);
   button("Viki").Click+=(a,b)=>pickCast("cs_vicki",null);
   button("Fav").Click+=(a,b)=>{search.Clear();group.SelectedIndex=group.SelectedIndex==1?0:1;};
   button("Star").Click+=(a,b)=>{
    if(selected==null)return;
    var copy=new HashSet<string>(stars);
    if(!copy.Add(selected.Id))copy.Remove(selected.Id);
    try{Directory.CreateDirectory(Path.GetDirectoryName(saved));File.WriteAllLines(saved,copy);stars=copy;button("Star").Content=stars.Contains(selected.Id)?"★ Odebrat z oblíbených":"☆ Přidat do oblíbených";if(group.SelectedIndex==1)filter();}
    catch(Exception e){label("State").Text=e.Message;}
   };
   people.MouseDoubleClick+=(a,b)=>button("Whole").RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
   button("Ward").Click+=(a,b)=>Wardrobe(selected==null?null:selected.Id+"#",selected==null?null:selected.Id);
   button("Game").Click+=(a,b)=>LivePage(selected==null?null:selected.Id);
   button("Expand").Click+=(a,b)=>{bool hide=panel.Visibility==Visibility.Visible;panel.Visibility=hide?Visibility.Collapsed:Visibility.Visible;button("Expand").Content=hide?"Zobrazit panel":"Skrýt panel";};
   button("BackStudio").Click+=(a,b)=>Home();
   ShowPage(win,()=>preview.Close());pickCast(id,look);
  }catch(Exception e){MessageBox.Show(w,e.Message,"Postavy");}
 }
}
