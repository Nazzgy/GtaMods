-- Handcuffs | driver's side windows. Tap left Ctrl for the driver, hold for all.
local H = require("vise_helpers")
local key = vise.input.is_key_down
local call = vise.native.call
local HOLD = 0.50
local cabin=nil
vise.events.on("handcuffs.cabin.v1",function(cam)
    cabin=if type(cam)=="number" and cam>0 then cam else nil
end)
local function drivingView()
    return call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or (cabin and call("CAMERA::IS_CAM_RENDERING","i32->b",cabin))
end
-- A stopped car is still drivable. Do not use GPS visibility as an input gate.
local function blocked(v)
    if not call("CAMERA::IS_SCREEN_FADED_IN","->b") or not drivingView() then return true end
    if call("ENTITY::GET_ENTITY_SPEED","h->f32",v)<.15 then
        if call("ENTITY::_IS_ENTITY_FROZEN","h->b",v) then return true end
        local ok,x,y,z=H.entity_coords(v)
        if ok and (x+1155)^2+(y+127)^2<=9 and math.abs(z-1)<=2 then return true end
    end
    return false
end
local function driverCar()
    if not vise.native.available() then return nil end
    local p = H.player_ped()
    if not p or not call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",p) then return nil end
    local v = H.current_vehicle(p)
    if not v or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1) ~= p then return nil end
    local model = call("ENTITY::GET_ENTITY_MODEL","h->u64",v)
    if not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",model) then return nil end
    if blocked(v) then return nil end
    return v,model,p
end

-- A fully lowered pane and a broken pane can both report false.
-- Never repair glass. Let manual commands finish before checking again.
local vehicle,model,driver
local driverDown,groupDown = false,false
local wet,weatherTimer,settle=false,0,0
local requested,attempts,delay={},{},{}
local function resetRain()
    table.clear(requested)
    table.clear(attempts)
    table.clear(delay)
end
local function readRain()
    local level=call("MISC::GET_RAIN_LEVEL","->f32")
    local raining=level>(if wet then .001 else .005)
    if wet~=raining then
        wet=raining
        resetRain()
    end
end
local function up(v,i)
    call("VEHICLE::ROLL_UP_WINDOW","h,i32->",v,i)
end
local function lowered(v,i)
    return call("VEHICLE::IS_VEHICLE_WINDOW_INTACT","h,i32->b",v,i)==false
end
local function selectCar(v,m,p)
    if v~=vehicle or m~=model or p~=driver then
        vehicle,model,driver=v,m,p
        resetRain()
        settle=0
        driverDown,groupDown=false,false
    end
end
local function toggle(v,all)
    readRain()

    local lower=if all then not groupDown else not driverDown
    for i=0,(if all then 3 else 0) do
        if lower then
            call("VEHICLE::ROLL_DOWN_WINDOW","h,i32->",v,i)
        else
            up(v,i)
        end
        requested[i]=wet and lower
        attempts[i],delay[i]=0,0
    end
    if all then groupDown=lower end
    driverDown=lower
    settle=1.6
    vise.log("[HCWindows] "..(if all then "all" else "driver")..(if lower then " down" else " up"))
end
local function monitor(dt)
    local pending=settle>0
    settle=math.max(0,settle-dt)
    weatherTimer-=dt
    if weatherTimer>0 and not (pending and settle==0) then return end
    weatherTimer=.4
    if not vise.native.available() then return end
    readRain()
    if not wet then return end
    local v,m,p=driverCar()
    if not v then resetRain();return end
    selectCar(v,m,p)
    if settle>0 then return end
    for i=0,3 do
        if not requested[i] then
            if (delay[i] or 0)>0 then
                delay[i]-=1
            elseif not lowered(v,i) then
                attempts[i]=0
            elseif (attempts[i] or 0)<2 then
                up(v,i)
                attempts[i]=(attempts[i] or 0)+1
                delay[i]=4
                if i==0 then driverDown=false end
                if i==1 then groupDown=false end
            end
        end
    end
end
local wasDown,elapsed = false,nil
local function update(dt)
    monitor(dt)
    local down=key(0xA2)
    local start=down and not wasDown
    wasDown=down
    if not start and elapsed==nil then return end
    -- Ignore AltGr and shortcuts, including Ctrl+Shift+J and Ctrl+Shift+F8.
    if key(0x09) or key(0x73) or key(0xA5) or key(0xA4) or key(0x12) or key(0xA3) or key(0x10) or key(0x5B) or key(0x5C) or key(0x1B) then
        elapsed=nil
        vise.log("[HCWindows] shortcut skipped")
        return
    end
    local v,m,p=driverCar()
    if not v then elapsed=nil;vise.log("[HCWindows] skipped: not driving a car");return end
    if start then
        vise.log("[HCWindows] Left Ctrl detected in car")
        selectCar(v,m,p)
        elapsed=0
    elseif v~=vehicle or m~=model or p~=driver then
        elapsed=nil
    elseif not down then
        elapsed=nil
        toggle(v,false)
    else
        elapsed+=dt
        if elapsed>=HOLD-0.000001 then
            elapsed=nil
            toggle(v,true)
        end
    end
end
local loaded,draw=pcall(require,"ui_kit_draw")
local width,height
if loaded and vise.ui and vise.ui.on_hud then
    vise.ui.on_hud(function()
        local w,h=vise.ui.viewport_size()
        if w>0 and h>0 then width,height=w,h end
    end)
end
local mint,white,ink={103,236,202,1},{250,250,251,1},{13,16,19,1}
local function label(s,x,y,cap)
    local opt={face="condensed",size=draw.cap_size(cap,"condensed"),capline=true,tracking=.32,color=ink}
    draw.text(s,x+.8,y+1,opt)
    opt.color=white
    draw.text(s,x,y,opt)
end
local function row(x,y,name,gesture)
    local cap=11.4
    local span=draw.measure(name,draw.cap_size(cap,"condensed"),"condensed",.32)
    if span>80 then cap*=78/span end
    label(name,x+16,y,cap)
    draw.text(gesture,x+16,y+16,{face="condensed",size=draw.cap_size(9,"condensed"),capline=true,color=mint,tracking=.15})
    draw.round_rect(x+104,y+2,43,20,3.8,{13,16,19,.68})
    local key={face="heavy",size=draw.cap_size(9,"heavy"),capline=true,color=ink,align="center"}
    for _,dx in {-0.8,0.8} do
        draw.text("L CTRL",x+125.5+dx,y+6.2,key)
        draw.text("L CTRL",x+125.5+dx,y+7.8,key)
    end
    key.color={255,255,255,1}
    draw.text("L CTRL",x+125.5,y+7,key)
end
local function panel(bottom)
    local x,y=260,bottom-88
    draw.round_rect(x,y,158,88,10,{13,15,20,.35})
    draw.round_rect(x+3,y+10,2.6,72,1.3,mint)
    row(x,y+11,"DRIVER WINDOW","TAP")
    row(x,y+50,"ALL WINDOWS","HOLD 0.5 S")
end
local remaining,context,last=0,nil,false
local function hud(dt)
    remaining-=dt
    if remaining<=0 then
        remaining=.10
        local state=if driverCar() then "shown" else nil
        if state and state~=context then vise.log("[HCWindows] HUD "..state) end
        context=state
    end
    local visible=context=="shown"
    if not visible and not last then return end
    last=visible
    if width then draw.set_screen(width,height) end
    draw.begin_frame(dt)
    local ok,err=true,nil
    if visible then ok,err=pcall(panel,1052) end
    draw.end_frame()
    if not ok then error(err) end
end

vise.on_tick(function(dt)
    local ok,err=pcall(update,dt)
    if not ok then
        elapsed=nil
        vise.log("[HCWindows] "..tostring(err))
    end
    if loaded and width then
        local good,why=pcall(hud,dt)
        if not good then
            loaded=false
            vise.log("[HCWindows] HUD error "..tostring(why))
        end
    end
end)
vise.log("[HCWindows] ready v17 HUD | Left Ctrl tap driver / hold 0.50 s all")
