-- F7 belongs to VODKA on foot. Only provide a cockpit when already seated.
local H=require("vise_helpers")
local key,call=vise.input.is_key_down,vise.native.call
local view,held=nil,true
local event="handcuffs.cabin.v1"
local function stop(reason)
    local f=view
    view=nil
    if not f then return end
    pcall(vise.events.emit,event,0)
    if f.started and reason~="other camera" then pcall(H.render_script_cams,false,false,0) end
    pcall(H.destroy_cam,f.cam,false)
    vise.log("[HCCabin] off "..reason)
end
vise.on_unload(function() stop("unload") end)
vise.events.on("vise.mods.restore_all",function() stop("reset") end)

local function seated()
    if not vise.native.available() or H.is_player_switch_in_progress()
        or not call("CAMERA::IS_SCREEN_FADED_IN","->b") then return end
    local p=H.player_ped()
    if not p or not call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",p)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",p) then return end
    local v=H.current_vehicle(p)
    if not v or call("ENTITY::_IS_ENTITY_FROZEN","h->b",v) then return end
    return v,p
end

-- Cache a local anchor once. Vehicle attachment follows the chassis without
-- sampling the bobbing head, hiding the whole driver or moving the actual ped.
local function anchor(v,p)
    local head=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",p,vise.joaat("skel_head"))
    if head<0 then return end
    local x,y,z=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",p,head)
    local ok,a,b,c=H.entity_coords(p)
    if not ok or not ((a-x)^2+(b-y)^2+(c-z)^2<2.56) then return end
    local side,front,height=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",v,x,y,z)
    if not (math.abs(side)<2 and math.abs(front)<5 and math.abs(height)<3) then return end
    return side,front+.16,height+.045
end

local function axis(label,control)
    local a=if vise.input.pad_axis then vise.input.pad_axis(label) or 0 else 0
    if math.abs(a)>.10 then return a end
    return call("PAD::GET_CONTROL_NORMAL","i32,u32->f32",0,control)
end
local function orient(f,dt)
    local pitch,roll,yaw=call("ENTITY::GET_ENTITY_ROTATION","h,i32->v3",f.car,2)
    if dt>0 then
        local x=axis("RX",0xA987235F)
        local y=axis("RY",0xD2047988)
        if key(0x4A) then x=-1 elseif key(0x4C) then x=1 end
        if key(0x49) then y=-1 elseif key(0x4B) then y=1 end
        if math.abs(x)+math.abs(y)>.035 then
            f.look=math.clamp(f.look-x*dt*2.7,-1.7,1.7)
            f.tilt=math.clamp(f.tilt-y*dt*1.9,-.85,.56)
            f.center=.7
        else
            f.center-=dt
            if f.center<=0 then
                local damp=math.exp(-dt*5)
                f.look*=damp
                f.tilt*=damp
            end
        end
    end
    if not H.set_cam_rot(f.cam,pitch-.045+f.tilt,roll,yaw+f.look,2,true) then
        error("vehicle camera rotation failed")
    end
end

local function toggle()
    if view then stop("F7");return end
    local v,p=seated()
    if not v or not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",call("ENTITY::GET_ENTITY_MODEL","h->u64",v)) then return end
    local x,y,z=anchor(v,p)
    if not x then vise.log("[HCCabin] seated head unavailable");return end
    local cam=H.create_camera(vise.joaat("DEFAULT_SCRIPTED_CAMERA"),true)
    if not cam then vise.log("[HCCabin] camera unavailable");return end
    view={cam=cam,car=v,ped=p,look=0,tilt=0,center=0,check=.3}
    call("CAMERA::ATTACH_CAM_TO_ENTITY","i32,h,v3,b->",cam,v,x,y,z,true)
    call("CAMERA::SET_CAM_NEAR_CLIP","i32,f32->",cam,.06)
    orient(view,0)
    if not H.set_cam_fov(cam,100) then stop("FOV");return end
    view.started=H.render_script_cams(true,false,0)
    if not view.started then stop("render");return end
    vise.events.emit(event,cam)
    vise.log(string.format("[HCCabin] on F7 anchor %.2f %.2f %.2f",x,y,z))
end
local function tick(dt)
    local down=key(0x76)
    local pressed=down and not held
    held=down
    if pressed and not key(0x11) and not key(0x12) and not key(0x10) then toggle();return end
    local f=view
    if not f then return end
    f.check-=dt
    if f.check<=0 then
        if not call("CAMERA::IS_CAM_RENDERING","i32->b",f.cam) then stop("other camera");return end
        local v,p=seated()
        if v~=f.car or p~=f.ped then stop("seat changed");return end
        f.check=.12
    end
    orient(f,math.min(dt,.06))
end
vise.on_tick(function(dt)
    local ok,err=pcall(tick,dt)
    if not ok then stop("error");vise.log("[HCCabin] "..tostring(err)) end
end)
vise.log("[HCCabin] F7 ready")
