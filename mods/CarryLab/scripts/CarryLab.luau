-- CarryLab. The authoring runner sends a distinct diagonal pulse before the trial.
local call = vise.native.call
local lr, ud = vise.joaat("INPUT_MOVE_LR"), vise.joaat("INPUT_MOVE_UD")
local step, started, pulse, last = "armed", nil, 0, -1
local actor, subject, model, claimed
local function log(s) vise.log("[CarryLab] "..s) end
local function exists(h)
    return h and vise.native.handle_valid(h) and call("ENTITY::DOES_ENTITY_EXIST","h->b",h)
end
local function coords(h)
    return call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
end
local function distance(a,b)
    local x,y,z = coords(a)
    local u,v,w = coords(b)
    return math.sqrt((x-u)^2+(y-v)^2+(z-w)^2)
end
local function safe(h,p)
    return exists(h) and h ~= p and call("PED::IS_PED_HUMAN","h->b",h)
        and not call("PED::IS_PED_A_PLAYER","h->b",h)
        and not call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",h)
        and not call("PED::_IS_PED_A_COP","h->b",h)
        and not call("ENTITY::IS_ENTITY_DEAD","h->b",h)
        and call("ENTITY::GET_ENTITY_HEALTH","h->i32",h)>0
        and not call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",h,false,false,false)
end
local requested
local function spawn(p)
    local x,y,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",p,0.8,1.4,0)
    for _,hash in ipairs({"0xFD8BE3600D59CC8B","0x58F87C69C353258B","0x4BEC7AD8E68C98D3"}) do -- vise-validate: model-hash
        if call("STREAMING::IS_MODEL_A_PED","u64->b",hash) then
            local rc=call("VISE::_CREATE_PED","u64,v3,f32->i32",hash,x,y,z,call("ENTITY::GET_ENTITY_HEADING","h->f32",p)+math.pi)
            log("spawn "..hash.." rc="..tostring(rc))
            if rc==1 then requested=hash return end
        end
    end
    log("spawn unavailable")
end
local function find(p)
    local best, range, n = nil, 36, 0
    local x,y,z = coords(p)
    for i=0,17 do
        local a = i*math.pi/6
        local r = if i<6 then 2 elseif i<12 then 9 else 18
        local buf = buffer.create(16)
        if call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                x+r*math.cos(a),y+r*math.sin(a),z,if i<6 then 4 else 19,true,true,buf,false,i%2==0,i%3~=0,false) then
            local h=buffer.readstring(buf,0,16)
            n+=1
            if safe(h,p) and (not requested or call("ENTITY::GET_ENTITY_MODEL","h->u64",h)==requested) and call("PED::IS_PED_ON_FOOT","h->b",h)
                and not call("PED::WAS_PED_KNOCKED_OUT","h->b",h)
                and not call("PED::IS_PED_RAGDOLL","h->b",h) then
                local d=distance(h,p)
                if d < range and (not requested or d<5) then best,range=h,d end
            end
        end
    end
    log(string.format("scan hits=%d nearest=%.2f",n,range))
    return best
end
local function same()
    return exists(subject) and call("ENTITY::GET_ENTITY_MODEL","h->u64",subject)==model
end
local function wake()
    call("PED::_REMOVE_KNOCKED_OUT_STATE","h->",subject)
end
-- The first, short idle-release pulse selects an optional vehicle probe.
local carMode, vehicle, spawnAt, carRequested, carPoint
local sedan="0xBF0A70C52349C98F" -- vise-validate: model-hash (Stanier G2)
local function locate(point)
    for _,flags in ipairs({71,0,70,127}) do
        local v=call("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",
            point[1],point[2],point[3],2.7,sedan,flags)
        if exists(v) and call("ENTITY::GET_ENTITY_MODEL","h->u64",v)==sedan then return v end
    end
    return nil
end
local facedNPC, facedCar, resetSubject
local function face(x,y)
    local ax,ay=coords(actor)
    if (ax-x)^2+(ay-y)^2>0.04 then
        call("ENTITY::SET_ENTITY_HEADING","h,f32->",actor,math.atan2(ax-x,y-ay))
    end
end
local function prepareVehicle(t)
    if not carMode then return end
    if t>=24 and t<25 and step=="return" and not resetSubject then
        -- An ambient civilian may walk away after waking. Reset only the test setup.
        if distance(actor,subject)>6 or call("PED::WAS_PED_KNOCKED_OUT","h->b",subject) then
            error("civilian unavailable for second trial")
        end
        local x,y,z=coords(actor)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",subject,false,false)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",subject,x,y-1.65,z,false,false,false,0)
        call("ENTITY::SET_ENTITY_HEADING","h,f32->",subject,0)
        call("TASK::TASK_STAND_STILL","h,i32->",subject,1500)
        resetSubject=true
        log("second fixture ready")
    end
    if t>=30.25 and t<31.6 and not facedNPC then
        face(coords(subject))
        facedNPC=true
    end
    if vehicle and t>=52 and t<53.5 and not facedCar and exists(vehicle)
        and call("PED::_GET_CHARACTER_CARRYING_PED","h->h",subject)==actor then
        local side=carMode~="trunk"
        face(call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",vehicle,
            if side then 0.9 else 0,if carMode=="front-seat" then 0.5 elseif side then -0.5 else -2.0,0))
        facedCar=true
    end
    if t<35 or vehicle then return end
    if not carRequested then
        call("STREAMING::REQUEST_MODEL","u64->",sedan)
        carRequested=true
    end
    if t<43 or t>51 then return end
    if spawnAt then
        if t-spawnAt>=0.25 then
            vehicle=locate(carPoint)
            if vehicle then log("matched Stanier G2") end
        end
        return
    end
    if not call("STREAMING::HAS_MODEL_LOADED","u64->b",sedan)
        or call("PED::_GET_CHARACTER_CARRYING_PED","h->h",subject)~=actor then return end
    local x,y,z=coords(actor)
    -- The reference walk ends alongside an east-west curb. Only stage the car.
    local offsetX=if carMode=="front-seat" then -0.95 elseif carMode=="passenger" then 0.8 else 3.48
    local offsetY=if carMode=="front-seat" then 1.95 elseif carMode=="passenger" then 2.15 else 1.62
    carPoint={x+offsetX,y+offsetY,z+0.25}
    if locate(carPoint) then error("existing sedan at test point") end
    local rc=call("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",
        sedan,carPoint[1],carPoint[2],carPoint[3],-math.pi/2)
    if rc<0 then error("sedan refused") end
    if rc==1 then spawnAt=t log("sedan queued "..carMode) end
end
-- The trunk routes share the same stow sequence. Only a separate, timed
-- controller pulse after closing the lid requests a driving trial.
local driveMode, enterAt, driveAt, seatFallback, requestedWake
local cruising=0
local function driveSample(t,lid,linked,px,py,pz)
    if carMode~="trunk" or t<66 then return end
    local loaded=linked and math.abs(px)<1.3 and py < -0.8 and py > -3.2 and lid<0.08
    if not driveMode and t<69 and loaded then
        local signal=call("PAD::GET_CONTROL_NORMAL","i32,u32->f32",0,lr)
        if math.abs(signal)>0.45 then
            driveMode=if signal<0 then "natural" else "request"
            log("drive mode "..driveMode)
        end
    end
    if not driveMode then return end
    local driver=call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",vehicle,-1)
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",vehicle)
    if loaded and t>=68.5 and not driveAt and speed<0.5 and not exists(driver) then
        if not enterAt then
            enterAt=t
            log("enter requested")
            call("TASK::TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",actor,vehicle,5500,-1,1.0,0)
        elseif t-enterAt>=6 and not seatFallback and not call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",actor,false,false,false) then
            seatFallback=true
            log("driver seat fallback")
            call("PED::SET_PED_INTO_VEHICLE","h,h,i32->",actor,vehicle,-1)
        end
    end
    if not driveAt and loaded and driver==actor then
        driveAt=t
        log("wander requested")
        call("TASK::TASK_VEHICLE_DRIVE_WANDER","h,h,f32,u32,b->",actor,vehicle,9.0,0x40083,false)
    end
    local x,y,z=coords(vehicle)
    local ko=call("PED::WAS_PED_KNOCKED_OUT","h->b",subject)
    log(string.format("ride t=%.1f driver=%s speed=%.2f carxy=%.2f,%.2f stored=%s flee=%s running=%s npcSpeed=%.2f carHP=%d",
        t,tostring(driver==actor),speed,x,y,tostring(loaded),
        tostring(call("PED::IS_PED_FLEEING","h->b",subject)),
        tostring(call("TASK::IS_PED_RUNNING","h->b",subject)),
        call("ENTITY::GET_ENTITY_SPEED","h->f32",subject),
        call("ENTITY::GET_ENTITY_HEALTH","h->i32",vehicle)))
    -- Ignore low-speed manoeuvres at the curb. Sample at 0.5 s intervals.
    if driver==actor and loaded and speed>6 and ko then
        cruising+=1
    else
        cruising=0
    end
    if driveMode=="request" and not requestedWake and driveAt and cruising>=3 then
        requestedWake=true
        log(string.format("wake requested t=%.1f",t))
        wake()
    end
end
local function carSample(t)
    if not vehicle then return end
    if not exists(vehicle) or call("ENTITY::GET_ENTITY_MODEL","h->u64",vehicle)~=sedan then
        error("vehicle lost")
    end
    local x,y,z=coords(actor)
    local ax,ay=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",vehicle,x,y,z)
    local sx,sy,sz=coords(subject)
    local px,py,pz=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",vehicle,sx,sy,sz)
    local seat,driver="none",false
    for i=-1,2 do
        local h=call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",vehicle,i)
        if h==subject then seat=tostring(i) end
        if h==actor then driver=true end
    end
    local attached=call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",subject,vehicle)
    local parent=call("ENTITY::GET_ENTITY_ATTACHED_TO","h->h",subject)
    local function angle(index)
        return call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",vehicle,index)
    end
    log(string.format("car t=%.1f actor=%.2f,%.2f npc=%.2f,%.2f,%.2f seat=%s playerIn=%s attached=%s parent=%s lid=%.2f front=%.2f rear=%.2f",
        t,ax,ay,px,py,pz,seat,tostring(driver),tostring(attached),tostring(parent==vehicle),angle(5),angle(1),angle(3)))
    driveSample(t,angle(5),attached or parent==vehicle,px,py,pz)
end
local function finish(reason)
    if step=="done" then return end
    log("end "..reason)
    step="done"
    if carRequested then pcall(call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",sedan) end
    if claimed and same() and safe(subject,actor) and not call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",subject,actor) then
        pcall(wake)
        pcall(call,"TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",subject,false,false)
        pcall(call,"TASK::TASK_WANDER_STANDARD","h,f32,i32->",subject,1,0)
    end
end
local function snap(t)
    local x,y,z=coords(actor)
    local u,v,w=coords(subject)
    local carried=call("PED::_GET_CHARACTER_CARRYING_PED","h->h",subject)
    local held=call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING","h->h",actor)
    local state=call("ENTITY::GET_CARRIABLE_ENTITY_STATE","h->u32",subject)
    local linked=call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",subject,actor)
    log(string.format("t=%.1f %s hp=%d ko=%s inc=%s rag=%s up=%.2f d=%.2f dz=%.2f link=%s xy=%.2f,%.2f yaw=%.2f carrier=%s held=%s state=%d",
        t,step,call("ENTITY::GET_ENTITY_HEALTH","h->i32",subject),
        tostring(call("PED::WAS_PED_KNOCKED_OUT","h->b",subject)),
        tostring(call("PED::IS_PED_INCAPACITATED","h->b",subject)),
        tostring(call("PED::IS_PED_RAGDOLL","h->b",subject)),
        call("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",subject),distance(actor,subject),w-z,
        tostring(linked),
        x,y,call("ENTITY::GET_ENTITY_HEADING","h->f32",actor),tostring(carried==actor),tostring(held==subject),state))
end
local function approach()
    -- Place the test subject once beside the player, outside the measured sequence.
    if step=="approach" then
        local x,y,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",actor,0.8,1.4,0)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",subject,false,false)
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",subject,x,y,z,false,false,false,0)
        call("ENTITY::SET_ENTITY_HEADING","h,f32->",subject,call("ENTITY::GET_ENTITY_HEADING","h->f32",actor)+math.pi)
        log("fixture placed")
    end
    call("TASK::TASK_STAND_STILL","h,i32->",subject,if step=="approach" then 10500 else 4500)
end
local function trial(dt)
    if not vise.native.available() then return end
    local now=vise.stats().uptime_ms/1000
    if not started then
        if now<88 or now>111 then return end
        local signedX=call("PAD::GET_CONTROL_NORMAL","i32,u32->f32",0,lr)
        local x=math.abs(signedX)
        local y=math.abs(call("PAD::GET_CONTROL_NORMAL","i32,u32->f32",0,ud))
        if signedX>0.64 and y<0.08 and now<95 and not carMode then
            carMode=if x>0.91 then "passenger" elseif x<0.74 then "front-seat" else "trunk"
        end
        if x>0.1 or y>0.1 then
            if now-last>0.2 then last=now log(string.format("input %.2f %.2f %.2f",now,x,y)) end
        end
        pulse=if x>0.17 and x<0.6 and y>0.46 and y<0.98 then pulse+math.min(dt,0.08) else 0
        if pulse<0.2 then return end
        actor=call("PLAYER::PLAYER_PED_ID","->h")
        if not exists(actor) then finish("no player") return end
        started,last,step=now,-1,"seek"
        log("start")
        if carMode then log("route "..carMode) end
    end
    local t=now-started
    if not exists(actor) or actor~=call("PLAYER::PLAYER_PED_ID","->h")
        or (not (carMode and t>43) and not call("PED::IS_PED_ON_FOOT","h->b",actor)) then finish("player changed") return end
    if step=="seek" then
        if t<1 or t-last<0.7 then return end
        last=t
        subject=find(actor)
        if not subject then
            if not requested and t<1.6 then spawn(actor) end
            if t>8 then finish("no civilian") end
            return
        end
        model=call("ENTITY::GET_ENTITY_MODEL","h->u64",subject)
        log("subject "..model.." pop="..call("ENTITY::GET_ENTITY_POPULATION_TYPE","h->u32",subject))
        claimed=true
        step="approach"
        approach()
    end
    if not same() then finish("identity lost") return end
    if t<27 and not safe(subject,actor) then
        log(string.format("excluded hp=%d dead=%s mission=%s car=%s",call("ENTITY::GET_ENTITY_HEALTH","h->i32",subject),
            tostring(call("ENTITY::IS_ENTITY_DEAD","h->b",subject)),
            tostring(call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",subject)),
            tostring(call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",subject,false,false,false))))
        finish("target lost") return
    end
    if t>=27 then
        -- The stock interaction can take mission ownership. No NPC tasks during transport.
        if call("ENTITY::IS_ENTITY_DEAD","h->b",subject) then finish("died") return end
        claimed=false
        if t<(if carMode then 38 else 37) then step="pickup" elseif t<43 then step="carry"
        elseif t<50 then step="release" else step="recovery" end
    end
    prepareVehicle(t)
    if t-last>=0.5 then snap(t) carSample(t) last=t end
    if step=="approach" and t>=10 then
        if distance(actor,subject)>4 then finish("out of reach") return end
        step="ko"
        call("TASK::TASK_KNOCKED_OUT","h,i32,b->",subject,4500,false)
    elseif step=="ko" and t>=17 then
        step="wake"
        wake()
    elseif step=="wake" and t>=21 then
        if call("PED::IS_PED_RAGDOLL","h->b",subject) or call("PED::WAS_PED_KNOCKED_OUT","h->b",subject) then
            log("wake fallback")
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",subject,false,false)
        end
        step="return"
        approach()
    elseif step=="return" and t>=25 then
        if distance(actor,subject)>3 then finish("return failed") return end
        step="second"
        call("TASK::TASK_KNOCKED_OUT","h,i32,b->",subject,3500,false)
    elseif t>=(if driveMode then 142 elseif carMode=="trunk" then 84 elseif carMode then 74 else 55) then finish("sequence complete") end
end
log("armed")
vise.on_tick(function(dt)
    if step=="done" then return end
    local ok,err=pcall(trial,dt)
    if not ok then finish("error "..tostring(err)) end
end)
vise.on_unload(function() if started then finish("unload") end end)
