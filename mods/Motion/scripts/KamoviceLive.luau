-- Kamovice Live. Opt in from gameplay, temporary edits on the selected NPC only.
local H=require("vise_helpers")
local c=vise.native.call
local key=vise.input.is_key_down
local target,model,cam,mode=nil,nil,nil,0
local x,y,z,yaw,pitch=0,0,0,0,0
local elapsed,check=0,0
local last={}
local function pressed(k)
 local down=key(k) and (k==0x6A or (key(0x11) and key(0x10)))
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
-- Live edits are scoped to one selection. Keep the original collection loaded
-- until the session ends, so reset does not depend on streaming a second outfit.
local NONE=string.rep("\0",16)
local session,ack,received,queued,work,original,backup,dirty,playing
local items,lookId,notice="","00000000","ready"
local function publish(status)
 notice=status or notice
 if session then
  vise.storage.set("npc",table.concat({session,string.upper(model):gsub("^0X",""),lookId,ack or "0",notice,items},"|"))
 else
  vise.storage.set("npc","-")
 end
end
local function valid()
 return target and H.entity_exists(target) and target~=H.player_ped()
  and c("ENTITY::GET_ENTITY_MODEL","h->u64",target)==model
end
local function editable()
 return valid() and c("PED::IS_PED_HUMAN","h->b",target)
  and not c("PED::IS_PED_A_PLAYER","h->b",target)
  and not c("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",target)
  and not c("ENTITY::IS_ENTITY_DEAD","h->b",target)
  and not c("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",target,true,false,false)
end
local function clean()
 local job=work
 work=nil
 if not job then return end
 if job.request and job.request~=NONE then pcall(c,"MISC::_RELEASE_OUTFIT_REQUEST","h->",job.request) end
 if job.copy then pcall(c,"MISC::_RELEASE_OUTFIT_COLLECTION","i32->",job.copy) end
 if job.dict then pcall(vise.anim.release_dict,job.dict) end
end
local function stopClip(same)
 if playing then
  if same then pcall(vise.anim.stop,target,playing.dict,playing.clip,.15) end
  pcall(vise.anim.release_dict,playing.dict)
  playing=nil
 end
end
local function apply(handle)
 return handle and handle~=NONE and c("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED","h,h,b->b",target,handle,false)
end
local function finish()
 queued=nil
 clean()
 local ok,same=pcall(valid)
 stopClip(ok and same)
 if dirty and ok and same then
  local called,restored=pcall(apply,backup)
  if not called or not restored then vise.log("[Kamovice Live] Outfit restore refused") end
 end
 if original then pcall(c,"MISC::_RELEASE_OUTFIT_COLLECTION","i32->",original) end
 original,backup,dirty,session,ack,received=nil,nil,nil,nil,nil,nil
 items,lookId="","00000000"
 publish()
end
local function snapshot(coll)
 return c("MISC::_COPY_PED_OUTFIT_TO_COLLECTION","h,i32->b",target,coll)
end
local function list(coll)
 local ids={}
 for i=0,127 do
  local entry=c("VISE::_GET_OUTFIT_COLLECTION_ITEM","i32,i32->u64",coll,i)
  if not entry or entry=="0x0000000000000000" then break end
  table.insert(ids,string.upper(string.sub(entry,-8)))
 end
 return table.concat(ids,",")
end
local function refresh()
 local temp=c("MISC::_REQUEST_OUTFIT_COLLECTION","->i32")
 local ok,result=pcall(function()
  if snapshot(temp) then return list(temp) end
 end)
 pcall(c,"MISC::_RELEASE_OUTFIT_COLLECTION","i32->",temp)
 items=ok and result or ""
end
local function begin()
 local seq=(tonumber(vise.storage.get("lock")) or 0)+1
 vise.storage.set("lock",seq)
 session=tostring(vise.time.now()).."-"..tostring(seq)
 local ok,id=pcall(c,"PED::_GET_EQUIPPED_OUTFIT_FOR_PED","h->u32",target)
 if ok and id then lookId=string.format("%08X",id) end
 if not editable() then publish("view");return end
 pcall(refresh)
 publish("ready")
end

-- The launcher supplies only delimited data. A delayed or reloaded event
-- cannot select a new ped, execute arbitrary Luau or replay an old edit.
vise.events.on("kamovice.live.v1",function(payload)
 if payload=="check-v1" then
  vise.log("[Kamovice Live] Event channel ready "..tostring(vise.time.now()))
  return
 end
 if not session or type(payload)~="string" or #payload>600 then return end
 local fields={}
 for part in string.gmatch(payload,"[^|]+") do table.insert(fields,part) end
 if fields[1]~=session or not fields[2] or not fields[3] or not fields[4] then return end
 if not fields[2]:match("^%x+$") or fields[2]==received then return end
 if fields[4]~="end" and math.abs(vise.time.now()-(tonumber(fields[3]) or 0))>6 then return end
 received=fields[2]
 queued=fields
end)
local function loaded(req)
 return req and req~=NONE and c("MISC::_HAS_OUTFIT_REQUEST_LOADED","h->b",req)
end
local function appearance(coll)
 return c("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION","i32->h",coll)
end
local function fail(status)
 clean()
 if original and not backup then
  pcall(c,"MISC::_RELEASE_OUTFIT_COLLECTION","i32->",original)
  original=nil
 end
 publish(status)
end
local function start(fields)
 local action=fields[4]
 ack=fields[2]
 if action=="end" then return "end" end
 if not editable() then clean();publish("view");return end
 clean()
 if action=="stop" then stopClip(true);publish("stopped");return end
 if action=="reset" then
  stopClip(true)
  if dirty and not apply(backup) then publish("restoreFailed");return end
  dirty=false
  if original then items=list(original) end
  publish("reset")
  return
 end
 if action=="play" then
  local dict,clip=fields[5],fields[6]
  if not dict or not clip or not vise.anim.dict_exists(dict) then publish("missing");return end
  stopClip(true)
  work={dict=dict,clip=clip,loop=fields[7]=="1",age=0}
  vise.anim.request_dict(dict)
 elseif action=="wear" or action=="remove" then
  if not fields[5] or #fields[5]~=8 or not fields[5]:match("^%x+$") then publish("invalid");return end
  work={action=action,id=tonumber(fields[5],16),age=0}
  if not original then
   original=c("MISC::_REQUEST_OUTFIT_COLLECTION","->i32")
   if not snapshot(original) or not c("VISE::_LOAD_OUTFIT_COLLECTION","i32->b",original) then
    pcall(c,"MISC::_RELEASE_OUTFIT_COLLECTION","i32->",original)
    original=nil
    fail("noBackup");return
   end
  end
 else publish("invalid");return end
 publish("loading")
end
local function progress(dt)
 if queued then
  local fields=queued
  queued=nil
  if start(fields)=="end" then return true end
 end
 local job=work
 if not job then
  if playing then
   playing.check=playing.check+dt
   if playing.check>=.55 then
    playing.check=0
    if not vise.anim.is_playing(target,playing.dict,playing.clip) then
     stopClip(false);publish("stopped")
    end
   end
  end
  return
 end
 job.age=job.age+dt
 if job.verify then
  if job.age>=.45 then clean();pcall(refresh);publish("applied") end
  return
 end
 if job.age>7 then fail("timeout");return end
 if not editable() then fail("view");return end
 if job.dict then
  if not vise.anim.has_dict_loaded(job.dict) then return end
  if not job.sent then
   local r=vise.anim.play(target,job.dict,job.clip,{loop=job.loop,rate=1,blend_in=.15,blend_out=.15,timeout=1})
   if not r or (r.status~="playing" and r.status~="queued") then fail("missing");return end
   job.sent=true
   playing={dict=job.dict,clip=job.clip,check=0}
   work=nil
   publish("playing")
  end
  return
 end
 if not backup then
  local req=appearance(original)
  if not loaded(req) then return end
  backup=req
 end
 if job.action=="wear" then
  if not job.request then
   job.request=c("VISE::_REQUEST_MODEL_OUTFIT","u64,u32->h",model,job.id)
   if not job.request or job.request==NONE then fail("invalid");return end
  end
  if not loaded(job.request) then return end
  job.look=job.request
 else
  if not job.copy then
   job.copy=c("MISC::_REQUEST_OUTFIT_COLLECTION","->i32")
   if not snapshot(job.copy)
    or not c("MISC::_REMOVE_OUTFIT_COLLECTION_ITEM","i32,u32->b",job.copy,job.id)
    or not c("VISE::_LOAD_OUTFIT_COLLECTION","i32->b",job.copy) then
    fail("invalid");return
   end
  end
  job.look=appearance(job.copy)
  if not loaded(job.look) then return end
 end
 if not apply(job.look) then fail("invalid");return end
 dirty=true
 clean()
 items=""
 work={verify=true,age=0}
 publish("loading")
end
local function stop()
 finish()
 release()
 target=nil
 model=nil
 vise.storage.set("live","-")
end
vise.on_unload(function(reason)
 if reason~="shutdown" and (target or cam) then stop() end
end)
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
 local candidate=buffer.create(16)
 local player=c("PLAYER::GET_PLAYER_INDEX","->i32")
 local ok,found=pcall(c,"PLAYER::GET_PLAYER_INTERACTION_TARGET_ENTITY","i32,buf,b,b->b",player,candidate,false,false)
 if (ok and found) or c("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","i32,buf->b",player,candidate)
  or (c("PLAYER::IS_PLAYER_TARGETTING_ANYTHING","i32->b",player) and c("PLAYER::GET_PLAYER_TARGET_ENTITY","i32,buf->b",player,candidate)) then
  local h=buffer.tostring(candidate)
  if H.entity_exists(h) and h~=p and c("ENTITY::IS_ENTITY_A_PED","h->b",h) then
   target=h
   model=c("ENTITY::GET_ENTITY_MODEL","h->u64",target)
  end
  return
 end
 local best=.12^2
 for _,h in ipairs(nearby(px,py,pz,55)) do
  local a,b,u,v=bones(h)
  if a and v>b and c("ENTITY::IS_ENTITY_VISIBLE","h->b",h) then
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
 local select=pressed(0x6A) -- VK_MULTIPLY
 local change=pressed(0x75) -- Ctrl+Shift+F6. F8 belongs to MotionStudioPose.
 if reset then stop();return end
 if not target and not select then
  if change then vise.log("[Kamovice Live] Select an NPC with Num * first") end
  return
 end
 if not vise.native.available() then stop();return end
 local p=H.player_ped()
 if not p or vise.gameui.mission_flag()~=false then stop();return end
 if select then
  stop()
  if c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b") then pick(p) end
  if target then begin() end
 end
 if not target then return end
 elapsed=elapsed+dt
 check=check+dt
 if not cam and not change and not queued and elapsed<.12 then return end
 if not valid() then stop();return end
 if check>.5 then
  check=0
  local a,px,py,pz=H.entity_coords(p)
  local b,tx,ty,tz=H.entity_coords(target)
  if not a or not b or (tx-px)^2+(ty-py)^2+(tz-pz)^2>8100 then stop();return end
 end
 if queued or work or playing then
  local ok,done=pcall(progress,math.min(cam and dt or elapsed,.25))
  if not ok then
   vise.log("[Kamovice Live] "..tostring(done))
   fail("error")
   stopClip(true)
  elseif done then stop();return end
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
vise.log("[Kamovice Live] NPC editor v1 ready (Num *)")
local disabled=false
vise.on_tick(function(dt)
 if disabled then return end
 local ok,why=pcall(tick,dt)
 if not ok then disabled=true;pcall(stop);vise.log("[Kamovice Live] "..tostring(why)) end
end)
