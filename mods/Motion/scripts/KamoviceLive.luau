-- Kamovice Live. Opt in from gameplay, no spawned actors or AI tasks.
local H=require("vise_helpers")
local c=vise.native.call
local key=vise.input.is_key_down
local target,model,cam,mode=nil,nil,nil,0
local x,y,z,yaw,pitch=0,0,0,0,0
local elapsed,check=0,0
local last={}
local function pressed(k)
 local down=key(0x11) and key(0x10) and key(k)
 local edge=down and not last[k]
 last[k]=down
 return edge
end
local function release()
 if cam then
  H.render_script_cams(false,false,0)
  H.destroy_cam(cam,false)
  cam=nil
 end
 mode=0
end
local function stop()
 release()
 target=nil
 model=nil
 vise.storage.set("live","-")
end
vise.on_unload(function() if target or cam then stop() end end)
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
local bx,by=buffer.create(8),buffer.create(8)
local function point(h,k,zoff)
 local i=c("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",h,k)
 if i<0 then return end
 local x,y,z=c("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",h,i)
 if c("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",x,y,z+zoff,bx,by) then
  return buffer.readf32(bx,0),buffer.readf32(by,0)
 end
end
local function bones(h)
 local a,b=point(h,0x34C53E77,.22)
 local u,v=point(h,0x3EC3BB37,-.12)
 local i,j=point(h,0xAFCE3373,-.12)
 if a and u and i then return a,b,(u+i)/2,math.max(v,j) end
end
local function pick(p)
 local ok,px,py,pz=H.entity_coords(p)
 if not ok then return end
 local best=1
 for _,h in ipairs(nearby(px,py,pz,55)) do
  local a,b,u,v=bones(h)
  if a and v>b then
   local score=((a+u)/2-.5)^2+((b+v)/2-.5)^2
   if score<best then best=score;target=h end
  end
 end
 if target then model=c("ENTITY::GET_ENTITY_MODEL","h->u64",target) end
end
local function axis(a,b)
 return (key(a) and 1 or 0)-(key(b) and 1 or 0)
end
local function position(dt)
 local ok,tx,ty,tz=H.entity_coords(target)
 if not ok then stop();return end
 if mode==4 then
  yaw=yaw+axis(0x64,0x66)*dt*1.6
  pitch=math.clamp(pitch+axis(0x67,0x61)*dt*1.4,-1.45,1.45)
  local move=dt*(key(0x10) and 9 or 3)
  local f=axis(0x68,0x62)*move
  local side=axis(0x63,0x69)*move
  x=x-math.sin(yaw)*f+math.cos(yaw)*side
  y=y+math.cos(yaw)*f+math.sin(yaw)*side
  z=z+axis(0x6B,0x6D)*move
 else
  local front=mode==1
  x,y,z=c("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",target,mode==3 and 3.2 or 0,mode==3 and 0 or (front and 3.1 or -3.1),.6)
  yaw=math.atan2(x-tx,ty-y)
  pitch=math.atan2(tz+.25-z,math.sqrt((x-tx)^2+(y-ty)^2))
 end
 if cam and not (H.set_cam_coord(cam,x,y,z) and H.set_cam_rot(cam,pitch,0,yaw,2,true)) then stop() end
end
local function tick(dt)
 local reset=pressed(0x79)
 local select=pressed(0x76)
 local change=pressed(0x75) -- Ctrl+Shift+F6. F8 belongs to MotionStudioPose.
 if reset then stop();return end
 if not target and not select then
  if change then vise.log("[Kamovice Live] Select an NPC with Ctrl+Shift+F7 first") end
  return
 end
 if not vise.native.available() then stop();return end
 local p=H.player_ped()
 if not p or vise.gameui.mission_flag()~=false then stop();return end
 if select then
  stop()
  if c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b") then pick(p) end
 end
 if not target then return end
 elapsed=elapsed+dt
 check=check+dt
 if not cam and not change and elapsed<.12 then return end
 if not H.entity_exists(target) or c("ENTITY::GET_ENTITY_MODEL","h->u64",target)~=model then stop();return end
 if check>.5 then
  check=0
  local a,px,py,pz=H.entity_coords(p)
  local b,tx,ty,tz=H.entity_coords(target)
  if not a or not b or (tx-px)^2+(ty-py)^2+(tz-pz)^2>8100 then stop();return end
 end
 if change then
  if mode==4 then release()
  elseif mode>0 then mode=mode+1
  elseif c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b") then
   cam=H.create_camera(nil,true)
   if cam then
    mode=1
    position(0)
    if cam and not (H.set_cam_fov(cam,55) and H.render_script_cams(true,false,0)) then stop();return end
   end
  end
 end
 if cam then position(math.min(dt,.1)) end
 if elapsed<.12 or not target then return end
 elapsed=0
 local a,b,u,v=bones(target)
 local bounds=a and string.format("%.4f,%.4f,%.4f,%.4f",a,b,u,v) or "-"
 vise.storage.set("live",tostring(mode).."|"..bounds)
end
local disabled=false
vise.on_tick(function(dt)
 if disabled then return end
 local ok,why=pcall(tick,dt)
 if not ok then disabled=true;pcall(stop);vise.log("[Kamovice Live] "..tostring(why)) end
end)
