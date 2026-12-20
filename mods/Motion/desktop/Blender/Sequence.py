"""Motion Studio reference sequence. Runs in a new Blender session only."""
import bpy
import json
import math
import re
import sys
import tempfile
from pathlib import Path
from mathutils import Vector, Matrix

edges = [
    ("Spine", 0, 1, None), ("Head", 1, 2, "Spine"),
    ("Clavicle.L", 1, 3, "Spine"), ("Clavicle.R", 1, 4, "Spine"),
    ("Hip.L", 0, 5, "Spine"), ("Hip.R", 0, 6, "Spine"),
    ("UpperArm.L", 3, 11, "Clavicle.L"), ("UpperArm.R", 4, 12, "Clavicle.R"),
    ("Forearm.L", 11, 13, "UpperArm.L"), ("Forearm.R", 12, 14, "UpperArm.R"),
    ("Thigh.L", 5, 7, "Hip.L"), ("Thigh.R", 6, 8, "Hip.R"),
    ("Shin.L", 7, 9, "Thigh.L"), ("Shin.R", 8, 10, "Thigh.R")
]
targets = [("Hand.L", 13, "Forearm.L"), ("Hand.R", 14, "Forearm.R"),
           ("Foot.L", 9, "Shin.L"), ("Foot.R", 10, "Shin.R")]

def load(path):
    data = json.loads(path.read_text(encoding="utf-8-sig"))
    frames = data["poses"]
    if data["fps"] != 24 or not 1 <= len(frames) <= 3600 or not all(
        len(f) == 45 and all(math.isfinite(x) and abs(x)<10000 for x in f) for f in frames
    ):
        raise ValueError("Chybná data sestavy")
    starts = data["starts"]
    if not starts or len(starts) != len(data["names"]) or starts[0] != 0 or starts != sorted(set(starts)) or starts[-1] >= len(frames):
        raise ValueError("Neplatné pořadí klipů")
    return data

def build(data,scene=None):
    first=scene is None
    if first:
        scene = bpy.data.scenes.new("Motion Studio • Sestava")
    else:
        bpy.ops.object.mode_set(mode="OBJECT")
        bpy.ops.object.select_all(action="DESELECT")
    bpy.context.window.scene = scene
    scene.render.fps = 24
    scene.render.fps_base = 1
    scene.frame_start = 1
    scene.frame_end = len(data["poses"])
    for idx, (start, name) in enumerate(zip(data["starts"], data["names"]), 1):
        if first: scene.timeline_markers.new(f"{idx:02d}  {name}", frame=start+1)
    lift = data["lift"]
    frames = [[Vector((p[i],p[i+1],p[i+2]+lift)) for i in range(0,45,3)] for p in data["poses"]]
    arm = bpy.data.armatures.new("Motion • Reference")
    obj = bpy.data.objects.new("Motion • "+(data.get("actor") or "Sestava"), arm)
    scene.collection.objects.link(obj)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    obj.show_in_front = True
    arm.display_type = "OCTAHEDRAL"
    bpy.ops.object.mode_set(mode='EDIT')
    for name, a, b, parent in edges:
        bone = arm.edit_bones.new(name)
        bone.head, bone.tail = frames[0][a], frames[0][b]
        if (bone.tail-bone.head).length < 0.0001:
            raise ValueError(f"Nulová délka {name}")
        if parent:
            bone.parent = arm.edit_bones[parent]
            bone.use_connect = a != 0
            bone.inherit_scale = 'NONE'
    if data["ik"]:
        for name, idx, _ in targets:
            ctrl = arm.edit_bones.new("IK."+name)
            ctrl.head = frames[0][idx]
            ctrl.tail = ctrl.head+Vector((0,0,.115))
            ctrl.use_deform = False
    bpy.ops.object.mode_set(mode='POSE')
    bones = obj.pose.bones
    if data["ik"]:
        for name, idx, segment in targets:
            ctrl = bones["IK."+name]
            ctrl.color.palette = 'THEME04'
            link = bones[segment].constraints.new('IK')
            link.name = "Motion IK"
            link.target, link.subtarget = obj, ctrl.name
            link.chain_count = 2
            link.use_stretch = False
            link.iterations = 80
    # Transport each local frame by its shortest swing, preserving continuity
    # across a change of heading. The reference has no finger or twist tracks.
    rest = {b.name:b.matrix_local.copy() for b in arm.bones}
    orientations = {n:m.to_quaternion() for n,m in rest.items()}
    last = {}
    bases = {n:m.inverted() for n,m in rest.items()}
    for frame, pts in enumerate(frames,1):
        world = {}
        for name,a,b,parent in edges:
            pb = bones[name]
            vec = pts[b] - pts[a]
            if vec.length < .00001:
                raise ValueError(f"Neplatná póza {name}, snímek {frame}")
            old = orientations[name]
            rot = (old @ Vector((0,1,0))).rotation_difference(vec) @ old
            rot.normalize()
            orientations[name] = rot
            world[name] = Matrix.LocRotScale(pts[a],rot,Vector((1,1,1)))
            matrix = bases[name]
            if parent:
                matrix = matrix @ rest[parent] @ world[parent].inverted()
            local = matrix @ world[name]
            q = local.to_quaternion()
            if name in last and last[name].dot(q)<0:
                q.negate()
            last[name] = q.copy()
            pb.rotation_quaternion = q
            pb.scale = (1, vec.length/arm.bones[name].length, 1)
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame, group=name)
            pb.keyframe_insert(data_path="scale", index=1, frame=frame, group=name)
            if a==0:
                pb.location = local.to_translation()
                pb.keyframe_insert(data_path="location",frame=frame,group=name)
        if data["ik"]:
            for name, idx, _ in targets:
                ctrl = bones["IK."+name]
                ctrl.location = bases[ctrl.name] @ pts[idx]
                ctrl.keyframe_insert(data_path="location",frame=frame,group=ctrl.name)
    obj.animation_data.action.name = obj.name+" • Spojené klipy"
    scene.frame_set(1)
    for area in bpy.context.screen.areas:
        if area.type == 'VIEW_3D':
            space=area.spaces.active
            space.region_3d.view_distance=3.5
            space.region_3d.view_location=frames[0][1]
            space.region_3d.view_rotation=Vector((.35,1,-.15)).to_track_quat('-Z','Y')
    return scene,obj,frames

def verify(scene,obj,frames):
    assert [m.frame for m in scene.timeline_markers] == [x+1 for x in data["starts"]]
    assert len(obj.pose.bones)==(18 if data["ik"] else 14)
    worst = (0,"",0)
    for i,points in enumerate(frames,1):
        scene.frame_set(i)
        evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
        for name,a,b,parent in edges:
            bone=evaluated.pose.bones[name]
            err=max((bone.head-points[a]).length,(bone.tail-points[b]).length)
            assert math.isfinite(err)
            worst=max(worst,(err,name,i))
    print("Maximum reference error",worst)
    assert worst[0]<.005, worst
    if data["ik"]:
        scene.frame_set(1)
        ctrl=obj.pose.bones["IK.Hand.L"]
        before=obj.pose.bones["Forearm.L"].tail.copy()
        toward=obj.pose.bones["UpperArm.L"].head-before
        ctrl.location+=toward.normalized()*.035
        bpy.context.view_layer.update()
        assert (obj.pose.bones["Forearm.L"].tail-before).length>.02
    print("PASS Blender sequence",len(frames),"frames",len(scene.timeline_markers),"markers",len(obj.pose.bones),"bones")

path=Path(sys.argv[sys.argv.index("--")+1])
data=load(path)
data["lift"]=-min(min(p[29],p[32]) for key in ("poses","partner","helper") for p in (data.get(key) or []))
scene,obj,frames=build(data)
if data.get("helper"):
    helper=dict(data,poses=data["helper"],actor=data["helperName"])
    scene,third,third_frames=build(helper,scene)
if data.get("partner"):
    if len(data["poses"])!=len(data["partner"]):
        raise ValueError("Nesouhlasí počet snímků")
    other=dict(data,poses=data["partner"],partner=data["poses"],actor=data["other"])
    scene,partner,second=build(other,scene)
    for area in bpy.context.screen.areas:
        if area.type=="VIEW_3D":
            view=area.spaces.active.region_3d
            view.view_location=(frames[0][1]+second[0][1])*.5
            view.view_distance=4.8
            view.view_rotation=Vector((-1,.3,-.25)).to_track_quat('Z','Y')
if bpy.app.background:
    verify(scene,obj,frames)
    if data.get("helper"):
        verify(scene,third,third_frames)
        print("PASS trio",third.name)
    if data.get("partner"):
        verify(scene,partner,second)
        assert obj.animation_data.action!=partner.animation_data.action
        print("PASS duo",obj.name,partner.name)
elif path.parent.resolve()==Path(tempfile.gettempdir()).resolve() and re.fullmatch(r"MotionStudio-[a-f0-9]{32}\.json",path.name):
    path.unlink(missing_ok=True)
