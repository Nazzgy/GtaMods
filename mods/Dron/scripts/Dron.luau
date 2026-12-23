-- Dron | standalone FPV flight for VISE 1.0.2.1
-- Num / start/stop, WASD, Shift/Ctrl altitude, Q/E yaw, Space boost, IJKL or arrows, Num +/- zoom, R return, H HUD.
-- Left/right stick, triggers for altitude, RB/LB for zoom.
local RANGE=500
local SPEED,BOOST,CLIMB=11,24,7
local H=require("vise_helpers")
local c=vise.native.call
local input=vise.input
local key=input.is_down
local clamp=math.clamp
local sin,cos,sqrt=math.sin,math.cos,math.sqrt
local flight=nil
local notice,ttl="",0
local pressed={}
local exitRequested=false
local groundZ,normal=buffer.create(4),buffer.create(16)
local actions={
 0x4D8FB4C1,0xFDA83190, -- walk
 0xA987235F,0xD2047988, -- look
 0xD9D0E1C0,0x8FFC75D6,0xCEFD9220,0xDB096B85,0x06052D11, -- jump, sprint, enter, duck, dive
 0x07CE1E61,0xF84FA74F,0xB2F377E8,0xE30CD707,0xDE794E3E,0xF8982F00, -- weapon and cover
 0xAC4BD4F1,0x9469BE68,0xD0842EDF,0xF78D7337,0xCEE12B50,
 0x4CF871D0,0x0F39B3D4,0x972F8D1E,0x7F8D09B8,0x9959A6F0, -- phone, radar, switching
 0x7DCA9C75,0xB73BCA77,0xF19BE385,0xF6BB7378,0x424BD2D2
}
-- These are per-frame controls. Read the FPV inputs first, then consume
-- game actions, including the direct switch and script-pad shortcuts.
for _,name in ipairs({
 "SWITCH_CHARACTER","SHOW_SWITCH_CHARACTER","SWITCH_CHARACTER_ALT",
 "PHONE_NOTIFICATION_ACCEPT","PHONE_CAMERA_TAP","SCRIPT_PAD_UP","SCRIPT_PAD_DOWN",
 "SCRIPT_PAD_LEFT","SCRIPT_PAD_RIGHT","MULTIPLAYER_INFO","HUD_SPECIAL",
 "MAINTAIN_RADAR_MODE","EXPAND_RADAR","REVEAL_HUD","PLAYER_MENU","MAP",
 "OPEN_EMOTE_WHEEL","OPEN_PHOTO_MODE","SWITCH_CAMERA","PREV_CAMERA","NEXT_CAMERA_ALT",
 "QUICK_SWAP_WEAPON","TOGGLE_HOLSTER","SELECT_ITEM_WHEEL","PICKUP","QUICK_THROW",
 "QUICK_THROW_AIM","SWITCH_SHOULDER","FOCUS_CAM","FOCUS_CAM_HOLD","SPECIAL_ABILITY_ACTION",
 "SPECIAL_ABILITY_PC","SHOVE","CONTEXT_A","CONTEXT_B","DETONATE","PING","PING_SP",
 "SELECT_WEAPON_UNARMED","SELECT_WEAPON_MELEE","SELECT_WEAPON_HANDGUN",
 "SELECT_WEAPON_SHOTGUN","SELECT_WEAPON_SMG","SELECT_WEAPON_AUTO_RIFLE",
 "SELECT_WEAPON_SNIPER","SELECT_WEAPON_HEAVY","SELECT_WEAPON_SPECIAL"
}) do
 actions[#actions+1]=vise.joaat("INPUT_"..name)
end
local function blockPlayer()
 for _,hash in ipairs(actions) do c("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,hash,false) end
end
local function edge(k)
 local down=key(k)
 local hit=down and not pressed[k]
 pressed[k]=down
 return hit
end
local function axis(a,b)
 return (key(a) and 1 or 0)-(key(b) and 1 or 0)
end
local function tell(text)
 notice,ttl=text,3
end
local function length(x,y,z)
 return sqrt(x*x+y*y+z*z)
end
-- Use the script's own listener and two independent XAudio voices. The sources
-- stay in front of it. Vary their distance to crossfade without restarting them.
local tracks={"assets/Dron/hover.wav","assets/Dron/power.wav"}
local audio=vise.audio
local warned=false
local function silence(f)
 if not f.voices then return end
 for _,id in pairs(f.voices) do pcall(audio.stop,id) end
 f.voices=nil
end
local function mix(f)
 audio.listener(0,0,0,0)
 for i,path in ipairs(tracks) do
  local distance=i==1 and 1+3*f.thrust or 9-8*f.thrust
  local id=f.voices[i]
  if not id or not audio.move(id,0,distance,0) then
   f.voices[i]=audio.play_at(path,0,distance,0,{near=1,far=9,volume=i==1 and .39 or .53})
   if not f.voices[i] then error("Nelze přehrát "..path) end
  end
 end
end
local function power(f,dt)
 local level=clamp(f.speed/BOOST+.66*math.max(0,f.vz)/CLIMB,0,1)
 f.thrust=level+(f.thrust-level)*math.exp(-dt*5)
 f.phase=(f.phase+dt*(23+12*f.thrust))%(2*math.pi)
 if f.voices then
  local ok,err=pcall(mix,f)
  if not ok then
   silence(f)
   if not warned then warned=true vise.log("[Dron] Audio "..tostring(err)) end
  end
 end
end
local releaseTime=0
local function stop(msg)
 local f=flight
 flight=nil
 exitRequested=false
 if f then
  releaseTime=.15
  silence(f)
  if f.rendering then pcall(H.render_script_cams,false,false,0) end
  if f.cam then pcall(H.destroy_cam,f.cam,false) end
  if f.focus then pcall(c,"STREAMING::CLEAR_FOCUS","->") end
  if f.frozen then
   pcall(function()
    if H.entity_exists(f.ped) then c("ENTITY::FREEZE_ENTITY_POSITION","h,b->",f.ped,false) end
   end)
  end
 end
 if msg then tell(msg) end
end
local function allowed(p)
 return p and not H.is_player_switch_in_progress()
  and vise.gameui.mission_flag()==false
  and c("CAMERA::IS_SCREEN_FADED_IN","->b")
  and c("PED::IS_PED_ON_FOOT","h->b",p)
  and not c("PED::IS_PED_DEAD_OR_DYING","h,b->b",p,false)
  and not c("PED::IS_PED_RAGDOLL","h->b",p)
end
local function present(f)
 if not H.set_cam_coord(f.cam,f.x,f.y,f.z)
  or not H.set_cam_rot(f.cam,f.pitch,f.roll,f.yaw,2,true)
  or not H.set_cam_fov(f.cam,f.fov) then error("Camera update failed") end
 f.focus=true
 c("STREAMING::SET_FOCUS_POS_AND_VEL","v3,v3->",f.x,f.y,f.z,f.vx,f.vy,f.vz)
end
local function start()
 local p=H.player_ped()
 if not allowed(p) or c("ENTITY::_IS_ENTITY_FROZEN","h->b",p)
    or not c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b") then
  tell("Dron  /  Postav se na zem mimo misi a ukonči ostatní kamery.")
  return
 end
 local ok,x,y,z=H.entity_coords(p)
 if not ok then tell("Dron  /  Poloha není dostupná.") return end
 if c("ENTITY::GET_ENTITY_SPEED","h->f32",p)>2 then tell("Dron  /  Před startem zastav.") return end
 local _,_,yaw=c("CAMERA::GET_GAMEPLAY_CAM_ROT","i32->v3",2)
 local f={ped=p,x=x,y=y,z=z+1.55,hx=x,hy=y,hz=z+1.55,vx=0,vy=0,vz=0,
  yaw=yaw,pitch=-.12,roll=0,fov=66,dist=0,speed=0,age=0,probe=0,guard=0,
  thrust=0,phase=0,voices={},hud=true,path={{x,y,z+1.55}},back=false,ground=nil}
 flight=f
 f.cam=H.create_camera(vise.joaat("DEFAULT_SCRIPTED_CAMERA"),true)
 if not f.cam then stop("Dron  /  Kameru nelze spustit.") return end
 present(f)
 f.rendering=true
 if not H.render_script_cams(true,false,0) then stop("Dron  /  Přenos se nespustil.") return end
 f.frozen=true
 c("ENTITY::FREEZE_ENTITY_POSITION","h,b->",p,true)
 pressed[0x52],pressed[0x48]=key(0x52),key(0x48)
 ttl=0
end
local function pad(name)
 if not input.pad_axis then return 0 end
 local v=input.pad_axis(name)
 if math.abs(v)<.09 then return 0 end
 return v
end
local function look(f,dt)
 local yaw=axis(0x51,0x45)+axis(0x25,0x27)+axis(0x4A,0x4C)
 local pitch=axis(0x26,0x28)+axis(0x49,0x4B)
 -- Use only one look source per axis. Some runners feed keyboard into PAD as well.
 local rx,ry=pad("RX"),pad("RY")
 if yaw==0 then
  yaw=rx~=0 and -rx or -c("PAD::GET_CONTROL_NORMAL","i32,u32->f32",0,0xA987235F)
 end
 if pitch==0 then
  pitch=ry~=0 and ry or -c("PAD::GET_CONTROL_NORMAL","i32,u32->f32",0,0xD2047988)
 end
 local zoom=axis(0x6B,0x6D)
 if input.pad_is_down then
  if input.pad_is_down("RB") then zoom=1 elseif input.pad_is_down("LB") then zoom=-1 end
 end
 f.fov=clamp(f.fov-zoom*dt*44,18,75)
 local gain=dt*f.fov/66
 f.yaw=f.yaw+clamp(yaw,-1,1)*gain*2.35
 f.pitch=clamp(f.pitch+clamp(pitch,-1,1)*gain*1.65,-1.54,1.3)
end
local function manual(f,dt)
 local forward=clamp(axis(0x57,0x53)+pad("LY"),-1,1)
 local right=clamp(axis(0x44,0x41)+pad("LX"),-1,1)
 local up=clamp(axis(0x10,0x11)+pad("RT")-pad("LT"),-1,1)
 local speed=(key(0x20) and BOOST or SPEED)/math.max(1,length(forward,right,0))
 local gain=1-math.exp(-dt*6.5)
 f.vx=f.vx+((cos(f.yaw)*right-sin(f.yaw)*forward)*speed-f.vx)*gain
 f.vy=f.vy+((sin(f.yaw)*right+cos(f.yaw)*forward)*speed-f.vy)*gain
 f.vz=f.vz+(up*CLIMB-f.vz)*(1-math.exp(-dt*12))
 f.roll=f.roll+(-.052*right-f.roll)*gain
 local x,y,z=f.x+dt*f.vx,f.y+dt*f.vy,f.z+dt*f.vz
 f.probe=f.probe-dt
 if f.probe<=0 then
  f.probe=.07
  f.ground=nil
  if c("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,z+.45,groundZ,normal) then
   local floor=buffer.readf32(groundZ,0)
   if floor==floor and floor<=z+.5 and floor> -1000 then f.ground=floor end
  end
 end
 if f.ground and z<f.ground+.48 then z=f.ground+.48 f.vz=math.max(f.vz,0) end
 local dx,dy,dz=x-f.hx,y-f.hy,z-f.hz
 local d=length(dx,dy,dz)
 if d>RANGE then
  -- Cancel outward velocity only, leaving steering along the edge and flight home.
  dx,dy,dz=dx/d,dy/d,dz/d
  x,y,z=f.hx+dx*RANGE,f.hy+dy*RANGE,f.hz+dz*RANGE
  local outward=math.max(0,dx*f.vx+dy*f.vy+dz*f.vz)
  f.vx,f.vy,f.vz=f.vx-outward*dx,f.vy-outward*dy,f.vz-outward*dz
 end
 f.x,f.y,f.z=x,y,z
 local path=f.path
 local last=path[#path]
 if length(x-last[1],y-last[2],z-last[3])>=1.25 then
  if #path>=4096 then
   local sparse={path[1]}
   for i=3,#path,2 do sparse[#sparse+1]=path[i] end
   path=sparse
   f.path=path
  end
  path[#path+1]={x,y,z}
 end
end
local function home(f,dt)
 -- Trace the route in reverse instead of taking a shortcut through the scenery.
 local remaining=dt*18
 local x,y,z=f.x,f.y,f.z
 while remaining>0 and #f.path>0 do
  local nextPoint=f.path[#f.path]
  local dx,dy,dz=nextPoint[1]-f.x,nextPoint[2]-f.y,nextPoint[3]-f.z
  local dist=length(dx,dy,dz)
  local scale=dist>0 and math.min(1,remaining/dist) or 1
  f.x,f.y,f.z=f.x+dx*scale,f.y+dy*scale,f.z+dz*scale
  remaining=remaining-dist
  if scale==1 then table.remove(f.path) end
 end
 if #f.path==0 then stop("Dron  /  Návrat dokončen.") return end
 f.vx,f.vy,f.vz=(f.x-x)/dt,(f.y-y)/dt,(f.z-z)/dt
 f.roll=f.roll*math.exp(-dt*6)
end
local function tick(dt)
 dt=clamp(dt,0,.066)
 ttl=math.max(0,ttl-dt)
 local toggle=edge(0x6F) -- VK_DIVIDE
 if not flight then
  if releaseTime>0 then
   releaseTime=releaseTime-dt
   if vise.native.available() and not toggle then blockPlayer() end
  end
  if toggle and vise.native.available() then
   start()
   if flight then blockPlayer() power(flight,dt) end
  end
  return
 end
 local f=flight
 if toggle or exitRequested or key(0x1B) then
  if vise.native.available() then blockPlayer() end
  stop("Dron  /  Let ukončen.") return end
 if not vise.native.available() then stop() return end
 f.age=f.age+dt
 f.guard=f.guard-dt
 if f.guard<=0 then
  f.guard=.12
  if H.player_ped()~=f.ped or not allowed(f.ped) then stop("Dron  /  Let přerušen.") return end
  if f.age>.6 and not c("CAMERA::IS_CAM_RENDERING","i32->b",f.cam) then
   f.rendering=false
   stop("Dron  /  Přenos přerušen.") return
  end
 end
 if edge(0x48) then f.hud=not f.hud end
 if edge(0x52) then
  f.back=not f.back
  f.vx,f.vy,f.vz=0,0,0
  f.probe=0
  tell(f.back and "Návrat po trase  /  R pro převzetí řízení" or "Ruční řízení")
 end
 look(f,dt)
 blockPlayer()
 if dt<=0 then return end
 if f.back then home(f,dt) else manual(f,dt) end
 if not flight then return end
 f.dist=length(f.x-f.hx,f.y-f.hy,f.z-f.hz)
 f.speed=length(f.vx,f.vy,f.vz)
 present(f)
 power(f,dt)
end

-- Match the window controls next to the minimap. The kit font lacks Czech accents.
local hints={
 {"POHYB","W A S D"},
 {"NAHORU","SHIFT"},
 {"DOLU","CTRL","DOLŮ"},
 {"VLEVO / VPRAVO","Q / E"},
 {"NAKLON","I / K","NÁKLON"},
 {"ZRYCHLIT","SPACE"},
 {"ZOOM","NUM + / -"},
 {"NAVRAT","R","NÁVRAT"},
 {"SKRYT HUD","H","SKRÝT HUD"},
 {"KONEC LETU","NUM /"},
}
local function action(row,back,accent)
 if back and row[2]=="R" then return accent and "RUČNÍ LET" or "RUCNI LET" end
 return (accent and row[3]) or row[1]
end
local loaded,draw=pcall(require,"ui_kit_draw")
local width,height
local mint,white={103,236,202,1},{250,250,251,1}
local shade,keycap={13,15,20,.62},{9,12,16,.76}
local function droneMark(x,y)
 draw.line(x-9,y-7,x+9,y+7,2,mint)
 draw.line(x-9,y+7,x+9,y-7,2,mint)
 for dx=-9,9,18 do
  for dy=-7,7,14 do draw.shape("ring",x+dx-5,y+dy-5,10,10,mint) end
 end
 draw.round_rect(x-3.5,y-6,7,12,2,white)
end
-- Camera-relative front assembly. Keep it independent of the instrument HUD.
local carbon={19,23,29,1}
local graphite={49,57,65,1}
local rim={91,100,109,1}
local metal={156,166,172,1}
local shadeBlade={14,18,24,.21}
local tip={215,230,233,.28}
local led={255,79,51,1}
local function fpv(f)
 local w=draw.width()
 local gap=math.min(w*.18,math.max(w*.09,w*.5-535))
 local lift=clamp(f.vz,-7,7)
 for side=-1,1,2 do
  local x=w*.5+side*gap
  local y=1012+side*f.roll*260-lift*1.3+sin(f.age*29+side)*.65
  local root=x-side*126
  draw.line(root,1108,x,y+25,39,carbon)
  draw.line(root,1098,x,y+18,26,graphite)
  draw.line(root,1086,x,y+9,3,rim)
  draw.line(root,1098,x,y+18,5,carbon)
  draw.line(x-side*42,y+45,x-side*22,y+32,4,side<0 and led or mint)
  draw.rect(x-23,y,46,26,carbon)
  draw.shape("circle",x-23,y+20,46,12,carbon)
  draw.rect(x-19,y+1,12,23,graphite)
  draw.rect(x-15,y+1,3,23,rim)
  draw.shape("circle",x-23,y+9,46,13,rim)
  draw.shape("circle",x-23,y+7,46,13,carbon)
  draw.shape("circle",x-24,y-6,48,16,graphite)
  draw.shape("ring",x-24,y-6,48,16,metal)
  draw.shape("circle",x-117,y-18,234,36,shadeBlade)
  for blade=0,2 do
   local angle=side*f.phase+blade*2.0943951+side*.8
   for sample=-1,1 do
    local a=angle+sample*.16
    local dx,dy=cos(a)*114,sin(a)*16
    draw.line(x,y,x+dx,y+dy,5,shadeBlade)
    if sample==0 then draw.line(x+dx*.92,y+dy*.92,x+dx,y+dy,4,tip) end
   end
  end
  draw.shape("circle",x-12,y-6,24,12,carbon)
  draw.shape("circle",x-8,y-7,16,7,metal)
  draw.shape("circle",x-4,y-6,8,4,graphite)
 end
end
local function panel(f)
 fpv(f)
 if not f.hud then return end
 local x,bottom=260,1052
 local step=25
 local size=48+#hints*step
 local y=bottom-size
 draw.round_rect(x,y,212,size,10,shade)
 draw.round_rect(x+3,y+10,2.6,size-20,1.3,mint)
 droneMark(x+31,y+21)
 draw.text("DRON",x+54,y+15,{face="heavy",size=draw.cap_size(12,"heavy"),capline=true,tracking=1,color=mint})
 local label={face="condensed",capline=true,tracking=.32,color=white}
 local binding={face="heavy",capline=true,color=white,align="center"}
 local labelSize=draw.cap_size(11.4,"condensed")
 local keySize=draw.cap_size(9.5,"heavy")
 for i,row in ipairs(hints) do
  local cy=y+52+(i-1)*step
  local name=action(row,f.back,false)
  label.size=labelSize*math.min(1,104/math.max(1,draw.measure(name,labelSize,"condensed",.32)))
  draw.text(name,x+17,cy-5.7,label)
  local returning=f.back and row[2]=="R"
  draw.round_rect(x+128,cy-10,73,20,3.8,returning and mint or keycap)
  binding.color=returning and keycap or white
  binding.size=keySize*math.min(1,64/math.max(1,draw.measure(row[2],keySize,"heavy")))
  draw.text(row[2],x+164.5,cy-4.75,binding)
 end
end
local nativePanel=false
local function panelTick(dt)
 if not flight then nativePanel=false return end
 if width then draw.set_screen(width,height) end
 draw.begin_frame(dt)
 nativePanel=draw.backend()=="game"
 local ok,err=true,nil
 if nativePanel then ok,err=pcall(panel,flight) end
 draw.end_frame()
 if not ok then error(err) end
end

-- Keep the same controls available with only the VISE overlay installed.
local function overlayPanel(ui,f,w,h)
 local tw,th=ui.measure_text("VLEVO / VPRAVO")
 local kw=ui.measure_text("NUM + / -")
 local step=math.min(th+9,(h-12)/(#hints+2))
 local pw=tw+kw+50
 local x=math.max(4,math.min(260*h/1080,w/2-pw-15))
 local y=h-28*h/1080-step*(#hints+1)-8
 ui.draw_rect(x,y,pw,step*(#hints+1)+8,.05,.06,.08,.72,9)
 ui.draw_rect(x+3,y+7,3,step*(#hints+1)-6,.4,.93,.79,1,1.5)
 local cx,cy=x+28,y+4+step/2
 ui.draw_line(cx-8,cy-6,cx+8,cy+6,.4,.93,.79,1,2)
 ui.draw_line(cx-8,cy+6,cx+8,cy-6,.4,.93,.79,1,2)
 for dx=-8,8,16 do
  for dy=-6,6,12 do ui.draw_rect(cx+dx-4,cy+dy-4,8,8,.4,.93,.79,1,4) end
 end
 ui.draw_text(x+49,cy-th/2,"DRON",.4,.93,.79,1)
 for i,row in ipairs(hints) do
  local line=cy+i*step
  ui.draw_text(x+15,line-th/2,action(row,f.back,true),.97,.98,1,1)
  ui.draw_rect(x+tw+26,line-step/2+2,kw+14,step-4,.03,.04,.06,.82,4)
  ui.draw_text(x+tw+33+(kw-ui.measure_text(row[2]))/2,line-th/2,row[2],.97,.98,1,1)
 end
end

local function hud()
 local f=flight
 if not f and ttl<=0 then return end
 local ui=vise.ui
 local w,h=ui.viewport_size()
 if w>0 and h>0 then width,height=w,h end
 if f and f.hud and not nativePanel and w>=300 and h>=250 then overlayPanel(ui,f,w,h) end
 if w<440 or h<250 then return end
 local cx,cy=math.floor(w/2),math.floor(h/2)
 if ttl>0 then
  ui.draw_rect(cx-210,80,420,34,.065,.074,.11,.88,10)
  ui.draw_text(cx-195,88,notice,.86,.98,1,1)
 end
 if not f or not f.hud then return end
 local ratio=f.dist/RANGE
 local red,green,blue=.35,.95,.89
 if ratio>=.90 then red,green,blue=1,.62,.31 end
 local x,y=cx-196,22
 ui.draw_rect(x,y,392,50,.045,.054,.084,.84,11)
 ui.draw_text(x+14,y+7,f.back and "DRON   /   NÁVRAT" or (ratio>.998 and "DRON   /   LIMIT" or "DRON   /   FPV"),red,green,blue,1)
 local bearing=math.floor((-math.deg(f.yaw)+.5)%360)
 ui.draw_text(x+158,y+7,string.format("%03d°    %.1fx    %.1f m/s",bearing,66/f.fov,f.speed),.92,.94,1,1)
 ui.draw_rect(x+14,y+33,108,5,.3,.34,.39,.86,2)
 if ratio<.995 then ui.draw_rect(x+14,y+33,108*(1-ratio),5,red,green,blue,1,2) end
 ui.draw_text(x+137,y+26,string.format("%.0f / %d m     Výška  %+.1f m",f.dist,RANGE,f.z-f.hz),.87,.91,.98,1)
 -- Reticle and direction to the launch point relative to current heading.
 for _,k in ipairs({-1,1}) do
  ui.draw_line(cx+5*k,cy,cx+14*k,cy,.95,.98,1,.85,1.5)
  ui.draw_line(cx,cy+5*k,cx,cy+14*k,.95,.98,1,.85,1.5)
 end
 local dx,dy=f.hx-f.x,f.hy-f.y
 local d=length(dx,dy,0)
 if d>2 then
  local a=(dx*cos(f.yaw)+dy*sin(f.yaw))/d
  local b=(dx*sin(f.yaw)-dy*cos(f.yaw))/d
  local ex,ey=cx+a*46,cy+b*46
  ui.draw_line(ex,ey,ex-8*a-5*b,ey-8*b+5*a,red,green,blue,.96,2)
  ui.draw_line(ex,ey,ex-8*a+5*b,ey-8*b-5*a,red,green,blue,.96,2)
 end
end

vise.events.on("vise.mods.restore_all",function() exitRequested=flight~=nil end)
vise.on_unload(function(reason)
 if reason~="shutdown" then stop() end
end)
vise.on_tick(function(dt)
 local ok,err=pcall(tick,dt)
 if not ok then
  stop("Dron  /  Let nelze spustit. Zkontroluj vise.log.")
  vise.log("[Dron] "..tostring(err))
 end
 if loaded then
  local good,why=pcall(panelTick,dt)
  if not good then
   loaded,nativePanel=false,false
   vise.log("[Dron] HUD error "..tostring(why))
  end
 end
end)
if vise.ui and vise.ui.on_hud then vise.ui.on_hud(hud) end
vise.log("[Dron] Ready | FPV audio v3 | Num / | "..tostring(RANGE).." m")
