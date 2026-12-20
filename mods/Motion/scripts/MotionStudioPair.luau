local H=require("vise_helpers")
local NPC=require("npc_director")
local c=vise.native.call
local cast=NPC.Director.new()
local start,done,edge=false,false,false
local left=2
local elapsed=0
local function nearby(x,y,z,r)
 local set=c("ITEMSETS::CREATE_ITEMSET","b->i32",true)
 local out={}
 if not c("ITEMSETS::IS_ITEMSET_VALID","i32->b",set) then error("itemset") end
 local ok,e=pcall(function()
  c("ENTITY::_GET_ENTITIES_NEAR_POINT","v3,f32,i32,i32->i32",x,y,z,r,set,1)
  for i=0,c("ITEMSETS::GET_ITEMSET_SIZE","i32->i32",set)-1 do
   local item=c("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET","i32,i32->i32",i,set)
   local h=c("MISC::_GET_PED_FROM_INDEXED_ITEM","i32->h",item)
   if H.entity_exists(h) and h~=H.player_ped() then table.insert(out,h) end
  end
 end)
 c("ITEMSETS::DESTROY_ITEMSET","i32->",set)
 if not ok then error(tostring(e)) end
 return out
end
local names={["0X95460BFDB3907738"]=1,["0X63073D1EE4A0783A"]=2} -- vise-validate: model-hash
local ids={}
local bx,by=buffer.create(8),buffer.create(8)
local age,last=3,""
local function point(h,k,zoff)
 local i=c("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",h,k)
 if i<0 then return end
 local x,y,z=c("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",h,i)
 if c("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",x,y,z+zoff,bx,by) then
  return buffer.readf32(bx,0),buffer.readf32(by,0)
 end
end
local function read(i)
 local h=ids[i]
 if not h then return "-" end
 if not H.entity_exists(h) or names[string.upper(c("ENTITY::GET_ENTITY_MODEL","h->u64",h))]~=i then ids[i]=nil;return "-" end
 local x,y=point(h,0x34C53E77,.22)
 local u,v=point(h,0x3EC3BB37,-.12)
 local a,b=point(h,0xAFCE3373,-.12)
 if not x or not u or not a then return "-" end
 return string.format("%.4f,%.4f,%.4f,%.4f",x,y,(u+a)/2,math.max(v,b))
end
local function step()
 local frame=read(1).."|"..read(2)
 if frame~=last or (frame~="-|-" and age>1.5) then
  vise.storage.set("bounds",frame)
  age=0;last=frame
 end
end

local Nav=require("world_nav")
local job=nil
local jumpEdge=false
local function note(msg)
 vise.log("[StudioTrip] "..msg)
end
local function release()
 local j=job
 job=nil
 if not j then return end
 if j.scene then pcall(c,"STREAMING::LOAD_SCENE_STOP","->") end
 if j.focus then pcall(c,"STREAMING::CLEAR_FOCUS","->") end
end
vise.on_unload(release)
local function cancel(why)
 release()
 note(why)
 return false
end
local function allowed(p)
 return p and vise.gameui.mission_flag()==false and c("PED::IS_PED_ON_FOOT","h->b",p)==true
 and not c("PED::IS_PED_DEAD_OR_DYING","h,b->b",p,false) and c("CAMERA::IS_SCREEN_FADED_IN","->b")
 and c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b") and not c("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","->b")
end
local function begin()
 local p=H.player_ped()
 local valid,x,y,z=H.get_waypoint_coords()
 if not valid or not (math.abs(x)<100000 and math.abs(y)<100000 and math.abs(z)<4000) or (x==0 and y==0) then return cancel("no waypoint") end
 if not allowed(p) then return cancel("player not ready") end
 if c("STREAMING::IS_LOAD_SCENE_ACTIVE","->b") then return cancel("streaming busy") end
 local ok,px,py,pz=H.entity_coords(p)
 if not ok then return cancel("player position missing") end
 job={p=p,x=x,y=y,z=z,age=0,clock=0,ready=0,px=px,py=py,pz=pz}
 if not c("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION","v3->b",x,y,z) then
  job.focus=true
  c("STREAMING::SET_FOCUS_POS_AND_VEL","v3,v3->",x,y,z,0,0,0)
  c("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",x,y,z)
  job.scene=c("STREAMING::LOAD_SCENE_START_SPHERE","v3,f32,i32->b",x,y,z,60,0)
  if not job.scene then return cancel("stream refused") end
 end
 note("loading waypoint")
end
local function advance(dt)
 local j=job
 j.age+=dt;j.clock+=dt
 if j.clock<.16 then return false end
 j.clock=0
 local p=H.player_ped()
 if p~=j.p or not allowed(p) then return cancel("player changed") end
 if j.moved then
  local ok,x,y,z=H.entity_coords(p)
  if ok and (x-j.x)^2+(y-j.y)^2<2.25 and math.abs(z-j.ground)<2.5 then
   note(string.format("arrived %.2f %.2f %.2f ground %.2f",x,y,z,j.ground))
   release()
   if start then cast:cleanup("delete");ids={};start=false;left=2;last="";age=3 end
   return true
  end
  if j.age-j.moved>3 then return cancel("arrival not verified") end
  return false
 end
 if j.age>22 then return cancel("ground timeout") end
 local valid,wx,wy=H.get_waypoint_coords()
 if not valid or (wx-j.x)^2+(wy-j.y)^2>1 then return cancel("waypoint changed") end
 c("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",j.x,j.y,j.z)
 if j.scene and not c("STREAMING::IS_LOAD_SCENE_LOADED","->b") then return false end
 local ground,hit=Nav.resolve_ground_z(j.x,j.y,j.z,j.z,{use_approx_fallback=false,request_collision=false})
 if not hit or not c("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION","v3->b",j.x,j.y,ground) then j.ready=0;return false end
 if j.ground and math.abs(ground-j.ground)>.25 then j.ready=0 end
 j.ground=ground;j.ready+=1
 if j.ready<2 then return false end
 if not H.teleport_entity(p,j.x,j.y,ground+.45,nil) then return cancel("move refused") end
 j.moved=j.age
 return false
end
local function tick(dt)
 if done or not vise.native.available() then return end
 local key=vise.input.is_key_down(0x78) and vise.input.is_key_down(0x11) and vise.input.is_key_down(0x10)
 local toggle=key and not edge
 edge=key
 local jump=vise.input.is_key_down(0x4A) and vise.input.is_key_down(0x11) and vise.input.is_key_down(0x10)
 local request=jump and not jumpEdge
 jumpEdge=jump
 if request and not job and (not start or left==0) then begin() end
 if job then
  if not advance(dt) then return end
  toggle=true
 end
 if toggle and start then
  if left>0 then return end
  vise.log("[StudioPair] cleanup "..tostring(cast:cleanup("delete")))
  start=false;ids={};left=2;last="";age=3;step()
  return
 end
 if not start and not toggle then return end
 if not start then
  local p=H.player_ped()
  if not p or H.current_vehicle(p) then return end
  local ok,angle=H.entity_heading(p)
  if not ok then return end

  start=true
  for i,name in ipairs({"cs_mandy","cs_vicki"}) do
   local x,y,z=c("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",p,if i==1 then -0.75 else 0.75,2.4,0)
   local facing=(angle+math.pi)%(2*math.pi)
   local slot=i
   cast:spawn_async({model=name,x=x,y=y,z=z,heading=facing,visible=true,block_non_temp_events=true,behavior="none",timeout_ms=16000,search_radius=3,async_candidates=nearby},function(h,err)
    left-=1
    if not h then vise.log("[StudioPair] "..name.." "..tostring(err));return end
    ids[slot]=h
    local okIdle,reason=pcall(function()
     c("ENTITY::SET_ENTITY_HEADING","h,f32->",h,facing)
     c("TASK::TASK_STAND_STILL","h,i32->",h,-1)
    end)
    vise.log("[StudioPair] "..name.." model="..tostring(c("ENTITY::GET_ENTITY_MODEL","h->u64",h)).." idle="..tostring(okIdle).." "..tostring(reason))
   end)
  end
 end
 if left>0 then cast:tick(dt);return end

 elapsed+=dt;age+=dt
 if elapsed<.2 then return end
 elapsed=0
 step()
end
vise.on_tick(function(dt)
 if done then return end
 local ok,e=pcall(tick,dt)
 if not ok then release();done=true;vise.log("[StudioPair] "..tostring(e)) end
end)
vise.log("[StudioPair] ready")
