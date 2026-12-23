using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;

sealed partial class WardrobeController {
 sealed partial class Preview {
  ZonePane gearPane;
  internal sealed class Gear {
   internal readonly string Group,Mount,Title;
   internal Gear(string group,string mount,string title){Group=group;Mount="gear:"+mount;Title=title;}
  }
  static readonly Dictionary<string,Gear> Equipment=new Dictionary<string,Gear>{
   {"holsterslegtactical",new Gear("Pouzdra","thigh","Stehenní")},
   {"holsterslegutility",new Gear("Pouzdra","thigh","Užitkové")},
   {"holstersshoulderpolice",new Gear("Pouzdra","shoulder","Podpažní")},
   {"holstersshouldertactical",new Gear("Pouzdra","shoulder","Taktické")},
   {"holsterswaistpolice",new Gear("Pouzdra","waist","Na opasek")},
   {"holsterswaisttactical",new Gear("Pouzdra","waist","Do pasu")},
   {"beltattachmentconstruction",new Gear("Opasky","belt","Pracovní")},
   {"beltattachmentfannypack",new Gear("Opasky","belt","Ledvinka")},
   {"beltattachmentharness",new Gear("Opasky","harness","Postroj")},
   {"beltattachmentmilitary",new Gear("Opasky","belt","Vojenský")},
   {"beltattachmentnovelty",new Gear("Opasky","belt","Ozdobný")},
   {"beltattachmentoutdoors",new Gear("Opasky","belt","Turistický")},
   {"beltattachmentpolice",new Gear("Opasky","belt","Policejní")},
   {"beltbucklesplate",new Gear("Opasky","buckle","Přezka")},
   {"giletbiker",new Gear("Vesty","vest","Motorkářská")},
   {"giletcasual",new Gear("Vesty","vest","Volnočasová")},
   {"gilethivis",new Gear("Vesty","vest","Reflexní")},
   {"giletlifevest",new Gear("Vesty","vest","Záchranná")},
   {"giletpadded",new Gear("Vesty","vest","Prošívaná")},
   {"gilettactical",new Gear("Vesty","vest","Taktická")},
   {"armortorsobase",new Gear("Ochrana","armor","Trup")},
   {"armortorsolaw",new Gear("Ochrana","armor","Policejní")},
   {"armortorsomilitary",new Gear("Ochrana","armor","Vojenská")},
   {"armortorsomotorcross",new Gear("Ochrana","armor","Motokros")},
   {"armortorsoswat",new Gear("Ochrana","armor","SWAT")},
   {"armorloadoutswat",new Gear("Ochrana","loadout","Výstroj SWAT")},
   {"armorarmmotorcross",new Gear("Ochrana","arms","Lokty")},
   {"armorarmswat",new Gear("Ochrana","arms","Paže SWAT")},
   {"armorlegfootball",new Gear("Ochrana","legs","Fotbal")},
   {"armorlegmotorcross",new Gear("Ochrana","legs","Kolena")},
   {"armorlegswat",new Gear("Ochrana","legs","Nohy SWAT")},
   {"backpackcasual",new Gear("Batohy","pack","Městský")},
   {"backpackdrawstring",new Gear("Batohy","pack","Vak")},
   {"backpackhiking",new Gear("Batohy","pack","Turistický")},
   {"backpacksling",new Gear("Batohy","pack","Přes rameno")},
   {"backpacksports",new Gear("Batohy","pack","Sportovní")},
   {"backpacktank",new Gear("Batohy","pack","S nádrží")},
   {"badgehighwaypatrolsheriff",new Gear("Doplňky","badge","Šerif")},
   {"badgepolicegeneric",new Gear("Doplňky","badge","Odznak")},
   {"badgepoliceofficer",new Gear("Doplňky","badge","Policista")},
   {"pinsbadge",new Gear("Doplňky","pin","Připínací")},
   {"bagclipmilitary",new Gear("Doplňky","clip","Karabina")},
   {"bagduffle",new Gear("Doplňky","bag","Taška")},
   {"gunstrapswoven",new Gear("Doplňky","sling","Popruh")},
   {"strapduffle",new Gear("Doplňky","sling","Řemen")},
   {"suspendersclip",new Gear("Doplňky","braces","Šle")},
  };
  internal static Gear GearOf(Piece p){
   Gear g;
   if(p.drawable==null)return null;
   int end=p.drawable.IndexOf('_');
   return end>0&&Equipment.TryGetValue(p.drawable.Substring(0,end),out g)?g:null;
  }
  static readonly Lazy<Piece[]> ExtraGear=new Lazy<Piece[]>(()=>{
   var json=new JavaScriptSerializer();
   var list=new List<Piece>();
   using(var reader=new StreamReader(typeof(WardrobeController).Assembly.GetManifestResourceStream("Attachments.jsonl"))){
    string row;
    while((row=reader.ReadLine())!=null)list.Add(json.Deserialize<Piece>(row));
   }
   return list.ToArray();
  });
  static string GearKey(Piece p){
   return p.drawable+"|"+p.item+"|"+(p.skins==null?p.item:string.Join("|",p.skins.SelectMany(x=>x??new string[0])));
  }
  sealed partial class ZonePane {
   internal void OpenGear(){
    if(zx==null){zw=490;zh=682;}
    products.VerticalAlignment=VerticalAlignment.Top;
    OpenZone(1);
    Txt("ZoneName").Text="Attachmenty";
    clubOnly.Visibility=Visibility.Collapsed;
    Txt("InkCaption").Text="Hledat podle názvu, modelu nebo ID";
    Txt("InkCaption").Visibility=Visibility.Visible;
    Btn("UndoLayer").ToolTip="Vrátit původní výbavu v této kategorii";
    tabs.Children.Clear();
    foreach(string group in new[]{"Pouzdra","Opasky","Vesty","Ochrana","Batohy","Tašky","Doplňky"}){
     var button=new Button{Content=group,FontSize=12,Padding=new Thickness(9,6,9,6),Margin=new Thickness(0,0,4,5)};
     button.Click+=(s,e)=>ChooseLayer(group);
     tabs.Children.Add(button);
    }
    ChooseLayer("Pouzdra");
   }
   void MarkTile(Button tile,Piece p){
    bool on=owner.Equipped(p)!=null;
    tile.Background=on?Paint(46,102,106):Paint(58,62,69);
    tile.ToolTip=GarmentName(p)+"  ·  "+p.item+"\n"+p.drawable+"\n"+(on?"Pravým sundat":(bool)tile.CommandParameter?"Levým přidat":"Pouze náhled");
   }
   internal void MarkEquipped(){
    if(!Visible)return;
    foreach(Button tile in products.Children){
     var p=tile.Tag as Piece;if(p!=null)MarkTile(tile,p);
    }
   }
  }
 }
}
