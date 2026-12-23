using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Controls;

sealed partial class GarageController {
 sealed class Slot {
  public string Id,Item,Text;
  public override string ToString(){return Text;}
 }
 const string Police="216993EA:7F85275C,08C08BC7:A20F4FC3,41842DC9:9CCD770E,6E24E5B7:4FD248B1,6BB95519:E98F6CA0,2964C66A:ECEABCD5,1B69FD33:F9678BE7,89FF4ACF:5497BF7D,635872AA:5A5C160C,7057084C:56E03AD1";
 static readonly string[] PoliceLabels={"Interiér","Vybavení kabiny I","Vybavení kabiny II","Radiostanice","Zvuk sirény","Výstražná světla","Sirény","Vnitřní majáky","Přední rám","Světla rámu"};
 static readonly HashSet<string> Removable=new HashSet<string>(("8CB81681 EE6777A4 661831AD 6A3DB192 3F7F3587 A49E0F7D 232D2B5F 253270AB "+
  "4149E54F A3F3538A AC89920D FC3062EC 7057084C 635872AA 08C08BC7 41842DC9 89FF4ACF 290F4879 3DF45510 1B69FD33 6BB95519 2964C66A").Split(' '));
 static readonly Dictionary<string,string> Responses=new Dictionary<string,string>{
  {"read","Vůz načten."},{"donor","Zdroj načten. Přesedni do svého vozu."},{"applied","Hra potvrdila změnu."},{"undone","Původní díl obnoven."},
  {"already","Tento stav už je nastavený."},{"noCar","Sedni za volant auta."},{"moving","Úplně zastav."},{"mission","Během mise nelze vůz měnit."},
  {"unsafe","Hra nebo stav auta teď změnu nedovoluje."},{"stale","Příkaz vypršel. Načti vůz znovu."},{"model","Přenos vyžaduje stejný model."},
  {"unsupported","Tento díl nelze bezpečně přenést."},{"occupied","Pozice je obsazená."},{"dependency","Nejdřív namontuj základ kabiny nebo rám. Při sundávání začni doplňky."},
  {"changed","Vůz nebo jeho díly se změnily. Načti ho znovu."},{"failed","Hra změnu nepotvrdila."},{"conflict","Změnil se i jiný díl. Zkontroluj auto ve hře."},
  {"restored","Díl se nepodařilo nasadit. Původní byl obnoven."},{"noUndo","Není co vrátit."},{"sameCar","Přesedni do jiného vozu stejného modelu."},
  {"noDonor","Načti zdrojové auto."},{"noTarget","Načti svůj vůz."},{"empty","Na této pozici není díl."},{"error","Čtení nebo změna vozu selhala."}
 };
 string[] state;
 bool policeMode{get{return Box("SourceMode").SelectedIndex==1;}}
 Slot Chosen(string list){return Get<ListBox>(list).SelectedItem as Slot;}
 void InitLive(){
  state=new[]{"-","0","idle","-","-","-","-","-"};
  Btn("ReadDonor").Click+=(s,e)=>{Box("SourceMode").SelectedIndex=0;Send("donor",null);};
  Btn("ReadTarget").Click+=(s,e)=>Send("read",null);
  Btn("Copy").Click+=(s,e)=>Send(policeMode?"police":"copy",Chosen("DonorParts"));
  Btn("Remove").Click+=(s,e)=>Send("remove",Chosen("TargetParts"));
  Btn("Undo").Click+=(s,e)=>Send("undo",null);
  Box("SourceMode").SelectionChanged+=(s,e)=>RefreshLive();
  Get<ListBox>("DonorParts").SelectionChanged+=(s,e)=>EnableLive();
  Get<ListBox>("TargetParts").SelectionChanged+=(s,e)=>EnableLive();
  RefreshLive();
  Txt("Status").Text="Pro načtení vozu musí běžet hra s KamoviceGarage ve VISE.";
 }
 static string NameOf(Dictionary<string,string> names,string key){
  string label;return names.TryGetValue(key,out label)?label:key;
 }
 IEnumerable<Slot> Slots(string pairs,bool police){
  if(pairs=="-")yield break;
  int i=0;
  foreach(string pair in pairs.Split(',')){
   string id=pair.Substring(0,8),item=pair.Substring(9);
   string label=police?PoliceLabels[i]:NameOf(catalog.Slots,id);
   if(id=="172FEB5A")label="Audio · reproduktory";
   yield return new Slot{Id=id,Item=item,Text=label+"\n"+(catalog.Names.ContainsKey(item)?catalog.Names[item]+"   ·   ":"")+item};
   i++;
  }
 }
 void RefreshLive(){
  Txt("TargetName").Text=state[3]=="-"?"Čekám na vůz":NameOf(catalog.Vehicles,state[3]);
  Txt("DonorName").Text=policeMode?"Policejní Hellfire":state[4]=="-"?"Vyber zdroj":NameOf(catalog.Vehicles,state[4]);
  Get<ListBox>("TargetParts").ItemsSource=Slots(state[5],false).ToList();
  Get<ListBox>("DonorParts").ItemsSource=Slots(policeMode?Police:state[6],policeMode).ToList();
  EnableLive();
 }
 void EnableLive(){
  var add=Chosen("DonorParts");var remove=Chosen("TargetParts");
  bool same=state[3]!="-"&&state[3]==(policeMode?"1E4C5B339626C217":state[4]);
  Btn("Copy").IsEnabled=add!=null&&same;
  Btn("Remove").IsEnabled=remove!=null&&Removable.Contains(remove.Id)&&state[3]!="-";
  Btn("Undo").IsEnabled=state[7]!="-"&&state[3]!="-";
  Txt("Selection").Text=add==null?"Vyber díl vlevo.":add.Text+(same?"":state[3]=="-"?"\nNačti svůj vůz.":"\nJiný model · přenos zamčen.");
 }
 internal static string[] ParseReply(string json,string ack){
  var m=Regex.Match(json,@"""garage""\s*:\s*""([0-9]+-[0-9]+\|[0-9a-f]{32}\|[a-zA-Z]+(?:\|(?:-|[0-9A-F]{16})){2}(?:\|(?:-|[0-9A-F]{8}:[0-9A-F]{8}(?:,[0-9A-F]{8}:[0-9A-F]{8})*)){2}\|(?:-|[0-9A-F]{8}))""");
  if(!m.Success)return null;
  var fields=m.Groups[1].Value.Split('|');
  return fields[1]==ack?fields:null;
 }
 internal static void WriteGarageCommand(string dir,string data){
  const string marker="-- Kamovice Garage command v1";
  if(!ValidBuildCommand(data)&&!Regex.IsMatch(data,@"\A(?:-|[0-9]+-[0-9]+)\|[0-9a-f]{32}\|[0-9]+\|(?:read|donor|undo|(?:copy|remove|police)\|[0-9A-F]{8})\z"))
   throw new InvalidDataException("Neplatný příkaz garáže.");
  string file=Path.Combine(dir,"KamoviceGarageCommand.luau");
  string tmp=Path.Combine(dir,Guid.NewGuid().ToString("N")+".tmp");
  try{
   string code=marker+"\nlocal sent=false\nvise.on_tick(function()\n if sent then return end\n sent=true\n vise.events.emit(\"kamovice.garage.v1\",\""+data+"\")\nend)\n";
   File.WriteAllText(tmp,code,new UTF8Encoding(false));
   if(File.Exists(file)){
    if(File.ReadLines(file).FirstOrDefault()!=marker)throw new IOException("Soubor příkazů patří jinému skriptu.");
    File.Replace(tmp,file,null);
   }else File.Move(tmp,file);
  }finally{if(File.Exists(tmp))File.Delete(tmp);}
 }
 async void Send(string action,Slot slot){
  var token=lifetime.Token;
  Btn("Build").IsEnabled=Btn("Workshop").IsEnabled=Get<Grid>("GameView").IsEnabled=false;
  try{
   if(String.IsNullOrEmpty(paths.Runner))throw new IOException("Vyber složku VISE v nastavení.");
   string dir=Path.Combine(paths.Runner,"scripts");
   if(!File.Exists(Path.Combine(dir,"KamoviceGarage.luau")))throw new IOException("Ve VISE chybí KamoviceGarage.luau.");
   string json=Path.Combine(dir,".data","KamoviceGarage.json"),id=Guid.NewGuid().ToString("N");
   var stamp=action=="read"||action=="donor"?"-":state[0];
   WriteGarageCommand(dir,stamp+"|"+id+"|"+DateTimeOffset.UtcNow.ToUnixTimeSeconds()+"|"+action+(slot==null?"":"|"+slot.Id));
   Txt("Status").Text="Čekám na odpověď hry…";
   for(int i=0;i<40;i++){
    await Task.Delay(200,token);
    string[] reply;
    try{reply=ParseReply(File.ReadAllText(json),id);}catch(IOException){continue;}
    if(reply==null)continue;
    state=reply;RefreshLive();
    Txt("Status").Text=NameOf(Responses,state[2]);return;
   }
   state[3]=state[5]=state[7]="-";RefreshLive();
   Txt("Status").Text="Hra neodpověděla. Zkontroluj VISE a načti svůj vůz znovu.";
  }catch(Exception ex){if(!token.IsCancellationRequested)Txt("Status").Text=ex.Message;}
  finally{if(!token.IsCancellationRequested)Btn("Build").IsEnabled=Btn("Workshop").IsEnabled=Get<Grid>("GameView").IsEnabled=true;}
 }
}
