using System;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

// Accessed on the UI thread. Only file processing runs on the worker.
sealed class LibrarySession : IDisposable {
 readonly string root;
 readonly Func<string> getGame;
 readonly CancellationTokenSource lifetime=new CancellationTokenSource();
 Task loading;

 public LibrarySession(string root,Func<string> getGame){
  this.root=root;
  this.getGame=getGame;
  Clips=Models=new Item[0];
  Token=lifetime.Token;
 }

 public CancellationToken Token {get;private set;}
 public IReadOnlyList<Item> Clips {get;private set;}
 public IReadOnlyList<Item> Models {get;private set;}
 public event Action Loaded;

 public Task EnsureLoaded(){
  Token.ThrowIfCancellationRequested();
  if(loading==null||loading.IsFaulted)loading=Load(getGame());
  return loading;
 }

 async Task Load(string game){
  var data=await Task.Run(()=>{
   Catalog.Prepare(root,game,Token);
   var lib=Path.Combine(root,"Library");
   return new {
    Clips=Item.Load(Path.Combine(lib,"cliplist.tsv"),false,Token).AsReadOnly(),
    Models=Item.Load(Path.Combine(lib,"models.tsv"),true,Token).AsReadOnly()
   };
  },Token);
  Token.ThrowIfCancellationRequested();
  Clips=data.Clips;
  Models=data.Models;
  var notify=Loaded;
  if(notify!=null)notify();
 }

 public void Dispose(){
  lifetime.Cancel();
  lifetime.Dispose();
 }
}
