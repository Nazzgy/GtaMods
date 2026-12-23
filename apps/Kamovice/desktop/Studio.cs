using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

[assembly:System.Reflection.AssemblyTitle("Kamovice")]
[assembly:System.Reflection.AssemblyProduct("Kamovice")]

sealed class Studio {
 readonly StudioPaths paths;
 readonly LibrarySession library;
 readonly PageHost pages;
 readonly AnimationController animation;
 readonly LiveMonitor live;
 readonly WardrobeController wardrobe;
 readonly WorldWorkspace world;
 readonly GarageController garage;
 public Window Window {get{return pages.Window;}}

 public Studio(StudioPaths paths,LibrarySession library){
  this.paths=paths;
  this.library=library;
  var window=ViewResources.LoadView<Window>("Viewer.xaml");
  window.Width=Math.Min(window.Width,SystemParameters.WorkArea.Width);
  window.Height=Math.Min(window.Height,SystemParameters.WorkArea.Height);
  pages=new PageHost(window,Navigate);
  live=new LiveMonitor(pages,paths);
  animation=new AnimationController(pages,paths,library);
  wardrobe=new WardrobeController(pages,library,ShowLivePage);
  world=new WorldWorkspace(pages,paths,library);
  world.EffectActor=token=>wardrobe.ActorForEffects(wardrobe.LastCast??"cs_"+animation.ActorId,token);
  world.ChangeActor=()=>Navigate(Section.Wardrobe);
  garage=new GarageController(pages,paths,library);

  animation.ActorChanged+=()=>{if(pages.Selected==Section.Animation)wardrobe.ResetSelection();};
  animation.CharacterRequested+=id=>wardrobe.Open(id);
  Bind("Blender",live.OpenMonitor);
  Bind("Atlas",()=>world.OpenWorkspace(false));
  Bind("ViewGame",()=>Navigate(Section.Live));
  Bind("Characters",()=>Navigate(Section.Characters));
  Bind("Wardrobe",()=>Navigate(Section.Wardrobe));
  Bind("Paths",()=>Navigate(Section.Settings));
  window.PreviewKeyDown+=OnShortcut;
 }

 void Bind(string name,Action action){
  ((Button)Window.FindName(name)).Click+=(sender,e)=>action();
 }

 public void Start(bool openAtlas){
  animation.Start();
  if(openAtlas)world.OpenWorkspace(false);
  else world.OpenLanding();
 }

 void ShowLivePage(string returnTo){
  if(returnTo==null)live.OpenPage();
  else live.OpenPage(()=>wardrobe.Open(returnTo));
 }

 void Navigate(Section section){
  switch(section){
   case Section.Animation: animation.OpenClips();break;
   case Section.Garage: garage.Open();break;
   case Section.World: world.OpenWorkspace(true);break;
   case Section.Projects: world.OpenLanding();break;
   case Section.Effects: world.OpenEffects();break;
   case Section.Blender: animation.OpenBlender();break;
   case Section.Characters:
   case Section.Wardrobe: wardrobe.Open(wardrobe.LastCast??"cs_"+animation.ActorId);break;
   case Section.Live: live.OpenPage();break;
   case Section.Settings: SettingsPage.Show(pages,paths,Navigate);break;
  }
 }

 void OnShortcut(object sender,KeyEventArgs e){
  if(e.Key==Key.V&&Keyboard.Modifiers==ModifierKeys.None&&!(Keyboard.FocusedElement is TextBox)){
   if(world.TogglePrint())e.Handled=true;
   return;
  }
  if(e.Key!=Key.K||Keyboard.Modifiers!=ModifierKeys.Control)return;
  TextBox field;
  switch(pages.Selected){
   case Section.Animation: field=animation.SearchBox;break;
   case Section.Effects: field=world.EffectSearch;break;
   case Section.Garage: field=garage.SearchBox;break;
   case Section.Wardrobe: field=wardrobe.SearchBox();break;
   case Section.World:
   case Section.Projects: field=world.SearchBox();break;
   default:return;
  }
  if(field!=null){field.Focus();field.SelectAll();e.Handled=true;}
 }

 public void RunCheck(string[] args){
  DesktopChecks.Run(args,pages,library,animation,wardrobe,live);
 }
}
