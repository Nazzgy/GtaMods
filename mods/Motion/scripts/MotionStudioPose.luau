-- Motion Studio: local pose stream, Ctrl+Shift+F8 toggles it. No entity changes.
local H=require("vise_helpers")
local c=vise.native.call
local bones={0x8133DE19,0xF242374F,0x34C53E77,0x3363E579,0x0295D8F8,0x3314F242,0x364E7F26,0xAF6F89C0,0xD1BD2D01,0x3EC3BB37,0xAFCE3373}
local active,edge,elapsed,count=false,false,0,0
local function sample()
 local ped=H.player_ped()
 if not ped then return end
 local pose={}
 local px,py,pz
 for i,hash in ipairs(bones) do
  local index=c("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,hash)
  if index<0 then return end
  local x,y,z=c("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,index)
  if i==1 then px,py,pz=x,y,z end
  local dx,dy,dz=x-px,y-py,z-pz
  if not (dx*dx+dy*dy+dz*dz<16) then return end
  pose[i]=string.format("%.4f,%.4f,%.4f",dx,dy,dz)
 end
 count+=1
 local payload=tostring(count).."|"..tostring(c("ENTITY::GET_ENTITY_MODEL","h->u64",ped)).."|"..table.concat(pose,"|")
 if vise.storage.set("pose",payload)==false then error("pose storage failed") end
 if count==1 then vise.log("[MotionStudio] 11 joints connected") end
end
vise.on_tick(function(dt)
 local key=vise.input.is_key_down(0x77) and vise.input.is_key_down(0x11) and vise.input.is_key_down(0x10)
 if key and not edge then active=not active end
 edge=key
 if not active or not vise.native.available() then return end
 elapsed+=dt
 if elapsed<0.25 then return end
 elapsed=0
 local ok,e=pcall(sample)
 if not ok then active=false;vise.log("[MotionStudio] pose paused "..tostring(e)) end
end)
vise.log("[MotionStudio] VISE pose reader ready Ctrl+Shift+F8")
