"""Live VISE reference rig, for a separate, unsaved Blender session."""
from pathlib import Path
import bpy, json, math, sys, time
from mathutils import Vector
import os
source=Path(os.environ['MOTION_RUNNER'])/'scripts'/'.data'/'MotionStudioPose.json'
names=['Pelvis','Spine','Head','Shoulder.L','Shoulder.R','Thigh.L','Thigh.R','Knee.L','Knee.R','Foot.L','Foot.R']
edges=[(0,1),(1,2),(1,3),(1,4),(0,5),(0,6),(5,7),(6,8),(7,9),(8,10)]
import mmap,struct
link=mmap.mmap(-1,256,tagname='VISE.MotionStudio.Pose.1')
prev=0
last=0
def read():
 global prev,last
 seq,actor=struct.unpack_from('<ii',link)
 if seq>0:
  values=struct.unpack_from('<33f',link,8)
  if seq==struct.unpack_from('<i',link,140)[0]==struct.unpack_from('<i',link,0)[0]:
   if seq!=prev:prev=seq;last=time.monotonic()
   if time.monotonic()-last<2:
    pts=[Vector(values[i:i+3]) for i in range(0,33,3)]
    if all(math.isfinite(pt.length) and pt.length<5 for pt in pts):return -seq,('Mandy' if actor==1 else 'Viki'),pts
 data=json.loads(source.read_text(encoding="utf-8-sig"))['pose'].split('|')
 if len(data)!=13 or time.time()-source.stat().st_mtime>6:raise ValueError("VISE offline")
 pts=[Vector(tuple(map(float,x.split(',')))) for x in data[2:]]
 if not all(len(p)==3 and math.isfinite(p.length) and p.length<4 for p in pts):raise ValueError("Invalid pose")
 return int(data[0]),data[1],pts
def create():
 scene=bpy.data.scenes.new("Motion Studio • VISE")
 bpy.context.window.scene=scene
 sk=bpy.data.armatures.new('VISE')
 obj=bpy.data.objects.new('VISE • hráč',sk)
 scene.collection.objects.link(obj)
 bpy.context.view_layer.objects.active=obj
 obj.select_set(True)
 bpy.ops.object.mode_set(mode='EDIT')
 for a,b in edges:
  bone=sk.edit_bones.new(names[b])
  bone.head=(0,0,0);bone.tail=(0,1,0)
 bpy.ops.object.mode_set(mode='OBJECT')
 obj.show_in_front=True
 obj.color=(.07,.75,.66,1)
 for area in bpy.context.screen.areas:
  if area.type=='VIEW_3D':
   view=area.spaces.active.region_3d
   view.view_distance=3.4
   view.view_location=(0,0,.92)
   view.view_rotation=Vector((.35,1,-.15)).to_track_quat('-Z','Y')
 return obj
def update():
 if obj.name not in bpy.data.objects:return None
 try:
  seq,model,p=read()
  if obj.get('sample')!=seq:
   for a,b in edges:
    v=p[b]-p[a]
    bone=obj.pose.bones[names[b]]
    bone.location=p[a]+Vector((0,0,1))
    bone.rotation_quaternion=v.to_track_quat('Y','Z')
    bone.scale=(.20,max(.001,v.length),.20)
   obj['sample']=seq
   obj['model']=model
  obj['status']='Motion Studio' if seq<0 else 'VISE • živě'
  obj.name=('Studio • '+model if seq<0 else 'VISE • hráč')
 except (OSError,ValueError,KeyError):
  obj['status']='Čekám na VISE'
 return .06
obj=create()
if bpy.app.background:
 seen=set()
 for _ in range(10):
  update();bpy.context.view_layer.update()
  if 'sample' in obj:seen.add(obj['sample'])
  time.sleep(.17)
 assert len(seen)>=2 and len(obj.pose.bones)==10,(seen,obj.get('status'))
 print("PASS Blender VISE",len(seen),len(obj.pose.bones))
else:
 bpy.app.timers.register(update,first_interval=.1)
