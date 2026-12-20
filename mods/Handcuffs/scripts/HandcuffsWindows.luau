-- Handcuffs | driver's side windows. Tap left Alt for the driver, hold for all.
local H = require("vise_helpers")
local key = vise.input.is_key_down
local call = vise.native.call
local HOLD = 0.50
local DRIVER_WINDOW = 0
local function driverCar()
    if not vise.native.available() then return nil end
    local p = H.player_ped()
    if not p or not call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",p) then return nil end
    local v = H.current_vehicle(p)
    if not v or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1) ~= p then return nil end
    local model = call("ENTITY::GET_ENTITY_MODEL","h->u64",v)
    if not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",model) then return nil end
    return v,model,p
end

-- Track our last commands. The native integrity check detects broken glass, not its height.
local vehicle,model,driver
local driverDown,groupDown = false,false
local function intact(v,index)
    return call("VEHICLE::IS_VEHICLE_WINDOW_INTACT","h,i32->b",v,index)
end
local function toggle(v,all)
    if not all then
        if not intact(v,DRIVER_WINDOW) then return end
        if driverDown then
            call("VEHICLE::ROLL_UP_WINDOW","h,i32->",v,DRIVER_WINDOW)
        else
            call("VEHICLE::ROLL_DOWN_WINDOW","h,i32->",v,DRIVER_WINDOW)
        end
        driverDown=not driverDown
        return
    end
    if groupDown then
        for index=0,3 do
            if intact(v,index) then
                call("VEHICLE::ROLL_UP_WINDOW","h,i32->",v,index)
            end
        end
    else
        call("VEHICLE::ROLL_DOWN_WINDOWS","h->",v)
    end
    groupDown=not groupDown
    driverDown=groupDown
end

local wasDown,elapsed = false,nil
local function update(dt)
    local down=key(0xA4)
    local start=down and not wasDown
    wasDown=down
    if not start and elapsed==nil then return end
    -- Cancel Alt+Tab, Alt+F4, AltGr and system shortcuts even if Alt is released first.
    if key(0x09) or key(0x73) or key(0xA5) or key(0x11) or key(0x5B) or key(0x5C) or key(0x1B) then
        elapsed=nil
        return
    end
    local v,m,p=driverCar()
    if not v then elapsed=nil;return end
    if start then
        if vehicle~=v or model~=m then driverDown,groupDown=false,false end
        vehicle,model,driver=v,m,p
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
vise.on_tick(function(dt)
    local ok,err=pcall(update,dt)
    if not ok then
        elapsed=nil
        vise.log("[HCWindows] "..tostring(err))
    end
end)
vise.log("[HCWindows] ready | Left Alt tap driver / hold 0.50 s all")
