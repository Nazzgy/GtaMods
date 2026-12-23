-- VODKA keeps AimSensitivity = 0.0010. Request 40% only in a narrow aiming view.
local key,call=vise.input.is_key_down,vise.native.call
local scaled,delay,recorded=false,0,false
local function reset()
    if scaled then
        call("CAMERA::_SET_LOOK_SENSITIVITY_SCALE","f32->",1.0)
        scaled=false
        vise.log("[ScopeAim] normal x1")
    end
end
local function update()
    if not vise.native.available() then return end
    if not key(0x02) or not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
       or not call("CAMERA::IS_FIRST_PERSON_AIM_CAM_ACTIVE","->b") then
        reset()
        return
    end
    local fov=call("CAMERA::GET_FINAL_RENDERED_CAM_FOV","->f32")
    -- First-person aiming also covers iron sights. Use a narrow FOV and
    -- separate thresholds so lens transitions cannot flip the scale rapidly.
    local scoped=fov>0 and fov<(if scaled then 34 else 32)
    if scoped and not scaled then
        call("CAMERA::_SET_LOOK_SENSITIVITY_SCALE","f32->",.4)
        scaled=true
        vise.log(string.format("[ScopeAim] scope x0.4 FOV=%.1f",fov))
    elseif not scoped then
        reset()
        if not recorded then
            recorded=true
            vise.log(string.format("[ScopeAim] first-person aim FOV=%.1f",fov))
        end
    end
end

local disabled=false
vise.on_tick(function(dt)
    if disabled then return end
    local aiming=key(0x02)
    if not aiming then
        delay,recorded=0,false
        if not scaled then return end
    else
        delay-=dt
        if delay>0 then return end
        delay=.05
    end
    local ok,err=pcall(update)
    if not ok then
        disabled=true
        pcall(reset)
        vise.log("[ScopeAim] disabled: "..tostring(err))
    end
end)
vise.on_unload(function(reason)
    if reason~="shutdown" then pcall(reset) end
end)
vise.log("[ScopeAim] ready | RMB | scope 40%")
