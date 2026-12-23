-- Handcuffs | the Kerosene Police Siren action and this HUD share Ctrl+9.
-- Ctrl+8 installs the measured undercover package on the current civilian Gauntlet.
local H = require("vise_helpers")
local key, call = vise.input.is_key_down, vise.native.call
local pending, equipped, notice, ttl = nil, nil, "", 0
local wasNine, wasHorn = true, true

local cabin=nil
vise.events.on("handcuffs.cabin.v1",function(cam)
    cabin=if type(cam)=="number" and cam>0 then cam else nil
end)
local function drivingView()
    return call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or (cabin and call("CAMERA::IS_CAM_RENDERING","i32->b",cabin))
end
local function driverCar()
    if not vise.native.available() or H.is_player_switch_in_progress()
        or not drivingView()
        or not call("CAMERA::IS_SCREEN_FADED_IN","->b") then return end
    local ped = H.player_ped()
    if not ped or not call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",ped) then return end
    local v = H.current_vehicle(ped)
    if not v or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1) ~= ped then return end
    local model = call("ENTITY::GET_ENTITY_MODEL","h->u64",v)
    if call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",model) then return v,model,ped end
end

local function tell(text)
    notice, ttl = text, 2.8
    vise.log("[HCSirens] "..text)
end

-- Check the actual fitted items, never infer a successful fit from the hotkey.
local function checkParts(v)
    local found = 0
    for _,id in ipairs({0x4FD248B1,0xE98F6CA0,0xECEABCD5,0x8B99F1D5}) do
        local slot = call("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32->u32",id)
        if slot and slot ~= 0 and call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",v,slot) == id then
            found += 1
        end
    end
    return found
end

-- Only the two non-roof emergency slots. The game decides whether a part
-- fits this kit. Never remove an existing part or force an unsupported one.
local cabin, exterior = 0x89FF4ACF, 0x290F4879
local current = "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE"
local function lights(v)
    return call(current,"h,u32->u32",v,cabin), call(current,"h,u32->u32",v,exterior)
end

local function fitHidden(v,m)
    local inside, outside = lights(v)
    if inside~=0 and outside~=0 then return end
    local interior = 0xA20F4FC3
    if m==H.model_hash64("granger") or m==H.model_hash64("montagne") then
        interior = 0xA2F413D8
    end
    -- Police presets use different item names across models. A display
    -- name alone is insufficient. Verify the destination slot before fitting.
    local candidates={interior,0xA20F4FC3,0xA2F413D8,0x9CCD770E,0xCC3B7D09,
        0xE98F6CA0,0xBAE6A806,0x454727A6,0x105DBED7,0x342A056C,0xF9678BE7}
    local seen={}
    for _,id in ipairs(candidates) do
        if seen[id] then continue end
        seen[id]=true
        local slot=call("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32->u32",id)
        if (slot==cabin and inside==0) or (slot==exterior and outside==0) then
            if call(current,"h,u32->u32",v,slot)==0 then
                call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE","h,u32,b->",v,id,false)
                vise.log(string.format("[HCSirens] request slot=%08X part=%08X",slot,id))
            end
            if slot==cabin then inside=id else outside=id end
            if inside~=0 and outside~=0 then break end
        end
    end
end

-- The service car and civilian car have the same model. Copy only the
-- measured equipment, never the preset, glass, plate, wrap or roof bar.
local gauntlet = H.model_hash64("gauntlet4")
local packageG = {
    {0x216993EA,0x7F85275C}, -- main cabin
    {0x08C08BC7,0xA20F4FC3}, -- interior 1
    {0x41842DC9,0x9CCD770E}, -- interior 2
    {0x6E24E5B7,0x4FD248B1}, -- radio
    {0x6BB95519,0xE98F6CA0}, -- sound
    {0x2964C66A,0xECEABCD5}, -- emergency lighting
    {0x1B69FD33,0xF9678BE7}, -- Sirens 4 (separate from the roof bar)
    {0x89FF4ACF,0x5497BF7D}, -- interior sirens
    {0x635872AA,0x5A5C160C}, -- front frame
    {0x7057084C,0x56E03AD1}, -- frame lights
}
local protected = {0xBF7DCC43,0x75139CD6,0x1466F110,0x312AAB15,0x40C38113,
    0xA239AC32,0x805D8F10,0xFDB508CB,0x96853611,0x5A3D8325,0x32A87BF6,
    0x3B15E7E2,0x253270AB,0x3DF45510,
    -- Exhaust, rear bumper, engine, tune, manifold, performance exhaust,
    -- transmission, spoiler and original front bumper. Read-only.
    0x80116E55,0x8D48FD33,0x1324C9DA,0xFB1F80FF,0x8A9ADBB6,0x3850B474,
    0x03BC4FB4,0x8CB81681,0xE7A4B1F5}
local function part(v,slot)
    return call(current,"h,u32->u32",v,slot)
end

local function logTrim(v,step,snapshot)
    local function read(s)
        if snapshot then return snapshot[s] end
        return part(v,s)
    end
    vise.log(string.format("[HCSirens] %s exhaust=%08X rear=%08X engine=%08X tune=%08X manifold=%08X performanceExhaust=%08X",
        step,read(0x80116E55),read(0x8D48FD33),read(0x1324C9DA),read(0xFB1F80FF),read(0x8A9ADBB6),read(0x3850B474)))
end
local function prepare(v,m,p)
    if not call("VEHICLE::IS_VEHICLE_MODEL","h,u64->b",v,gauntlet) or call("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","h->b",v) then
        tell("Vyber svůj civilní Gauntlet Hellfire")
        return
    end
    for _,pair in ipairs(packageG) do
        if call("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32->u32",pair[2])~=pair[1] then
            tell("Nesouhlasí pozice dílu  ·  Beze změn")
            return
        end
    end
    local kept={}
    for _,s in ipairs(protected) do kept[s]=part(v,s) end
    logTrim(v,"before fit",kept)
    local before={}
    for _,pair in ipairs(packageG) do
        local slot,id=pair[1],pair[2]
        before[slot]=part(v,slot)
        vise.log(string.format("[HCSirens] before %08X=%08X",slot,before[slot]))
        if before[slot]~=0 and before[slot]~=id then
            vise.log(string.format("[HCSirens] preserved occupied slot %08X=%08X",slot,before[slot]))
            tell("Pozice je obsazená   ·   Původní výbava zachována")
            return
        end
    end
    pending={car=v,model=m,ped=p,delay=0,kit=true,index=1,before=before,kept=kept}
end

local function installStep(q,v)
    for slot,old in pairs(q.kept) do
        local actual=part(v,slot)
        if actual~=old then
            vise.log(string.format("[HCSirens] protected slot %08X changed %08X to %08X after step %d",slot,old,actual,q.index-1))
            tell("Změna mimo výbavu  ·  Montáž zastavena")
            return
        end
    end
    local pair=packageG[q.index]
    if pair then
        local slot,id=pair[1],pair[2]
        local found=part(v,slot)
        if found~=id then
            if found~=q.before[slot] and found~=0 then
                tell("Jiný díl v pozici  ·  Montáž zastavena")
                return
            end
            call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE","h,u32,b->",v,id,false)
        end
        q.index+=1
        q.delay=if q.index>#packageG then .65 else .08
        pending=q
        return
    end
    logTrim(v,"verified fit")
    local n=0
    for _,item in ipairs(packageG) do
        local actual=part(v,item[1])
        if actual==item[2] then n+=1 end
        vise.log(string.format("[HCSirens] kit slot=%08X wanted=%08X actual=%08X",item[1],item[2],actual))
    end
    local service=call("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","h->b",v)
    vise.log("[HCSirens] Gauntlet "..n.."/"..#packageG.." police="..tostring(service))
    if n==#packageG then
        equipped={car=v,model=q.model,ped=q.ped,undercover=true}
        tell("Gauntlet   ·   "..n.."/"..#packageG.."   ·   T majáky   ·   N siréna   ·   Shift tón   ·   B zastavit")
    else
        tell("Gauntlet   ·   potvrzeno "..n.."/"..#packageG.." dílů")
    end
end

-- Build 1.0.2.1: the SDK name for 0x313396396BBC68B5 is inferred.
-- We can verify dispatch, but the game decides whether other drivers yield.
local sirenEvent="VEHICLE::_SET_VEHICLE_AI_CAN_USE_SIREN"
local function resumeKit()
    -- A reload forgets the handle. Reconnect on entry or a siren key, and
    -- never install equipment or affect a stock emergency vehicle here.
    if not vise.native.available() then return end
    local candidate=H.current_vehicle()
    if not candidate or not call("VEHICLE::IS_VEHICLE_MODEL","h,u64->b",candidate,gauntlet) then return end
    local v,m,p=driverCar()
    if not v or v~=candidate or call("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","h->b",v) then return end
    for _,pair in ipairs(packageG) do
        if part(v,pair[1])~=pair[2] then return end
    end
    equipped={car=v,model=m,ped=p,undercover=true}
    logTrim(v,"reconnected")
    vise.log("[HCSirens] Gauntlet resumed 10/10")
end
-- The kit's police tag and the generic entity tag can be different sets.
-- Trust only the game's law-enforcement check. Never switch the mod kit
-- or apply the factory preset to an existing player vehicle.
local policeTag=0x79FBB0C5
local isPolice="VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE"
local hasTag="ENTITY::_HAS_ENTITY_TAG"
local priority=nil
local function removeOwnTag(state)
    if state.ownTag then
        call("ENTITY::_REMOVE_ENTITY_TAG","h,u32->",state.car,policeTag)
        state.ownTag=false
    end
end
local function releaseTraffic()
    local state=priority
    if not state then return end
    if vise.native.available() and H.entity_exists(state.car) and
        call("VEHICLE::IS_VEHICLE_MODEL","h,u64->b",state.car,gauntlet) then
        removeOwnTag(state)
        if state.event then call(sirenEvent,"h,b->",state.car,false) end
        vise.log("[HCSirens] Gauntlet OFF police="..tostring(call(isPolice,"h->b",state.car)))
    end
    priority=nil
end
local function enableTraffic(v,kit)
    if priority and priority.car==v then return end
    releaseTraffic()
    if call(isPolice,"h->b",v)~=false then return end
    local state={car=v,ped=kit.ped,ownTag=false,event=false}
    priority=state
    if not kit.tagRejected and call(hasTag,"h,u32->b",v,policeTag)==false then
        call("ENTITY::_ADD_ENTITY_TAG","h,u32->",v,policeTag)
        state.ownTag=true
        local service=call(isPolice,"h->b",v)
        vise.log("[HCSirens] Gauntlet police tag 79FBB0C5 before=false after="..tostring(service))
        if service==true then return end
        removeOwnTag(state)
        kit.tagRejected=true
    end
    -- The fallback is a siren signal, not proof of law-enforcement status.
    state.event=true
    call(sirenEvent,"h,b->",v,true)
    vise.log("[HCSirens] Gauntlet siren event ON police=false")
end
-- Only the measured Gauntlet owns these controls. N is always handled by the game.
local mute="VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS"
local flash="VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS"
local setTone="VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE"
local isLit="VEHICLE::IS_VEHICLE_SIREN_ON"
local sounding="VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON"
local tones={1,2,3,5}
local function readMode(v)
    if call(sounding,"h->b",v) then return "sound" end
    return if call(isLit,"h->b",v) then "silent" else "off"
end
local function writeMode(k,mode)
    local v=k.car
    if mode=="silent" then
        call(mute,"h,b->",v,true)
        call(flash,"h,b->",v,true)
    elseif mode=="off" then
        call(flash,"h,b->",v,false)
        call(mute,"h,b->",v,false)
    else
        call(mute,"h,b->",v,false)
        call(setTone,"h,i32,i32,i32->",v,tones[k.tone or 1],0,0)
    end
end
local function setMode(k,mode)
    if mode~="sound" then releaseTraffic() end
    k.controlled=true
    k.muted=mode=="silent"
    k.cleanup=4
    writeMode(k,mode)
    pending={car=k.car,model=k.model,ped=k.ped,sound=true,delay=.2,requested=mode}
end
-- Only B enumerates vehicles. A short renewable brake prevents a stranded
-- car if the script stops while the siren is active.
local stop=nil
-- Older installed helper libraries lack the SDK drive constants.
local driveFlags,driveMode=H.AUTO_DRIVE_FLAGS or 0x104083,H.AUTO_DRIVE_MODE or 0
local seat="VEHICLE::GET_PED_IN_VEHICLE_SEAT"
local offset="ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS"
local relative="ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"
local function speed(v)
    return call("ENTITY::GET_ENTITY_SPEED","h->f32",v)
end
local function ahead(v,car)
    local ok,x,y,z=H.entity_coords(car)
    if not ok then return end
    return call(relative,"h,v3->v3",v,x,y,z)
end
local function nearest(v)
    local x,y,z=call(offset,"h,v3->v3",v,0,16,0)
    local set=call("ITEMSETS::CREATE_ITEMSET","b->i32",true)
    if not call("ITEMSETS::IS_ITEMSET_VALID","i32->b",set) then return end
    local best,distance=nil,32
    local ok,err=pcall(function()
        call("ENTITY::_GET_ENTITIES_NEAR_POINT","v3,f32,i32,i32->i32",x,y,z,16.5,set,2)
        for i=0,math.min(31,call("ITEMSETS::GET_ITEMSET_SIZE","i32->i32",set)-1) do
            local item=call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET","i32,i32->i32",i,set)
            local found,car=pcall(call,"MISC::_GET_VEHICLE_FROM_INDEXED_ITEM","i32->h",item)
            if found and car~=v and H.entity_exists(car) and call("ENTITY::IS_ENTITY_A_VEHICLE","h->b",car) then
                local side,fwd,height=ahead(v,car)
                if side and math.abs(side)<1.95 and math.abs(height)<2.4 and fwd>2 and fwd<distance then
                    best,distance=car,fwd
                end
            end
        end
    end)
    call("ITEMSETS::DESTROY_ITEMSET","i32->",set)
    if not ok then error(err) end
    return best
end
local function ambient(h)
    return H.entity_exists(h) and not call("ENTITY::IS_ENTITY_DEAD","h->b",h)
        and not call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",h)
end
local function sameDriver(s)
    return ambient(s.car) and ambient(s.driver) and not call("PED::IS_PED_A_PLAYER","h->b",s.driver)
        and call(seat,"h,i32->h",s.car,-1)==s.driver
end
local function releaseStop()
    local s=stop
    stop=nil
    if not s or not H.entity_exists(s.car) then return end
    if s.brake then call("VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT","h->",s.car) end
    if s.route and sameDriver(s) then
        call("TASK::TASK_VEHICLE_DRIVE_WANDER","h,h,f32,u32,b->",s.driver,s.car,
            math.clamp(s.speed,6,14),driveFlags,false)
    end
    vise.log("[HCSirens] B released")
end
local function shoulder(s,heading)
    local v=s.car
    local x,y,z=call(offset,"h,v3->v3",v,0,math.clamp(6+s.speed,8,24),0)
    local point=buffer.create(32)
    if not call("PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING","v3,f32,buf,buf->b",
        x,y,z,heading,point,buffer.create(8)) then return end
    local px,py,pz=buffer.readf32(point,0),buffer.readf32(point,4),buffer.readf32(point,8)
    if not (math.abs(px-x)<12 and math.abs(py-y)<12 and math.abs(pz-z)<2.5) then return end
    local side,forward,height=call(relative,"h,v3->v3",v,px,py,pz)
    if side>.5 and side<7 and forward>3 and forward<32 and math.abs(height)<3 then
        call("TASK::_TASK_VEHICLE_DRIVE_TO_COORD_2","h,v3,f32,i32,i32,f32,f32->",
            v,px,py,pz,math.clamp(s.speed,5,13),driveMode,driveFlags,1.3,8.0)
        s.route={x=px,y=py,z=pz}
    end
end
local function brake(s)
    call("VEHICLE::_BRING_VEHICLE_TO_HALT_MS","h,f32,i32,b,b->",s.car,math.clamp(speed(s.car)*.65,.5,16),3000,false,false)
    s.brake=1.8
end
local function requestStop(k)
    if stop then return end
    local car=nearest(k.car)
    if not car or not ambient(car) or not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",call("ENTITY::GET_ENTITY_MODEL","h->u64",car))
        or call("VEHICLE::IS_VEHICLE_BEING_BROUGHT_TO_HALT","h->b",car) then return end
    local ok,heading=H.entity_heading(car)
    local valid,ours=H.entity_heading(k.car)
    if not ok or not valid or math.cos(heading-ours)<.65 then return end
    local driver=call(seat,"h,i32->h",car,-1)
    if not ambient(driver) or driver==k.ped or call("PED::IS_PED_A_PLAYER","h->b",driver) then return end
    local s={car=car,driver=driver,owner=k.car,speed=speed(car),lit=readMode(k.car)~="off",age=0,delay=0}
    stop=s
    local routed,err=pcall(shoulder,s,heading)
    if not routed then vise.log("[HCSirens] roadside unavailable "..tostring(err)) end
    if not s.route then brake(s) end
    tell(if s.route then "Pokyn k zajetí ke kraji" else "Pokyn k zastavení v pruhu")
end
local function tickStop()
    local s=stop
    if not s or s.delay<.12 then return end
    local step=s.delay
    s.age+=step
    s.delay=0
    if equipped.car~=s.owner or not sameDriver(s) then
        releaseStop()
        return
    end
    local lit=readMode(s.owner)~="off"
    local side,fwd,height=ahead(s.owner,s.car)
    if (s.lit and not lit) or not side or fwd<1 or fwd>52 or math.abs(side)>9 or math.abs(height)>5
        or (s.still and s.still>3 and (not lit or fwd>26 or math.abs(side)>7))
        or (not lit and s.age>10) then
        releaseStop()
        return
    end
    s.lit=lit
    if s.brake then
        if speed(s.car)<.6 then s.still=(s.still or 0)+step end
        s.brake-=step
        if s.brake<=0 then brake(s) end
    else
        local p=s.route
        local dx,dy=call(relative,"h,v3->v3",s.car,p.x,p.y,p.z)
        if s.age>6 or dy<=0 or dx*dx+dy*dy<math.max(2.6,speed(s.car)*.45)^2 then brake(s) end
    end
end
local function clearControls()
    releaseStop()
    local k=equipped
    if k and k.controlled and H.entity_exists(k.car) and
        call("VEHICLE::IS_VEHICLE_MODEL","h,u64->b",k.car,gauntlet) then
        if k.muted then writeMode(k,"off") end
        k.muted=false
        k.controlled=false
    end
end
-- Build 1.0.2.1 passes the reciprocal to the deformation component.
-- Health is normalized separately. Retain one fifth of each new loss,
-- starting with the current values, including existing garage damage.
local deform="VEHICLE::_SET_VEHICLE_DEFORMATION_SCALE"
local factor=5
local guard,probe,seen=nil,1.5,nil
local function endGuard()
    local g=guard
    guard=nil
    if g and H.entity_exists(g.car) and call("VEHICLE::IS_VEHICLE_MODEL","h,u64->b",g.car,gauntlet) then
        call(deform,"h,f32->",g.car,1.0)
    end
end
local function retain(v,get,set,previous)
    local value=call(get,"h->f32",v)
    if not (value>=0 and value<=1) then return nil end
    if previous and previous-value>.000001 then
        local adjusted=previous-(previous-value)/factor
        call(set,"h,f32->",v,adjusted)
        -- Sample what the game accepted so a clamped setter cannot heal repeatedly.
        local actual=call(get,"h->f32",v)
        if actual>=0 and actual<=1 then return actual end
        return nil
    end
    return value
end
local function durability(dt)
    probe-=dt
    if stop then stop.delay+=dt end
    local k=equipped
    if not (k and k.undercover) then
        if guard then endGuard();probe=1.5 end
        if probe>0 or k or pending or not vise.native.available() then return end
        probe=1.5
        local candidate=H.current_vehicle()
        if not candidate then seen=nil;return end
        if candidate==seen then return end
        if not call("VEHICLE::IS_VEHICLE_MODEL","h,u64->b",candidate,gauntlet) then
            seen=candidate
            return
        end
        if driverCar()~=candidate then return end
        seen=candidate
        resumeKit()
        k=equipped
        if not k then return end
    end
    if guard and guard.car==k.car and probe>0 then return end
    probe=.16
    local v=k.car
    if H.current_vehicle()~=v or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1)~=k.ped
        or call("ENTITY::IS_ENTITY_DEAD","h->b",v) then
        clearControls()
        releaseTraffic()
        endGuard()
        pending,equipped,seen=nil,nil,nil
        return
    end
    if not guard or guard.car~=v then
        endGuard()
        guard={car=v}
        call(deform,"h,f32->",v,factor)
        vise.log("[HCSirens] Gauntlet resistance x5 requested")
    end
    tickStop()
    guard.body=retain(v,"VEHICLE::GET_VEHICLE_BODY_HEALTH","VEHICLE::SET_VEHICLE_BODY_HEALTH",guard.body)
    guard.engine=retain(v,"VEHICLE::GET_VEHICLE_ENGINE_HEALTH","VEHICLE::SET_VEHICLE_ENGINE_HEALTH",guard.engine)
end
vise.on_unload(function()
    pcall(endGuard)
    pcall(clearControls)
    releaseTraffic()
end)

local function verifyMode(k,expected)
    local actual=readMode(k.car)
    vise.log("[HCSirens] Gauntlet requested="..expected.." read="..actual.." tone="..(k.tone or 1))
    if expected=="native" then
        k.controlled=actual~="off"
        k.cleanup=4
        if actual~="sound" then releaseTraffic() end
    elseif actual~=expected then
        releaseTraffic()
        if k.muted then writeMode(k,"off") end
        k.muted=false
        tell("Změnu sirény hra nepotvrdila")
        return
    end
    if actual=="sound" then
        enableTraffic(k.car,k)
        local police=call(isPolice,"h->b",k.car)
        local role=if police==true then "Policejní vůz" elseif police==false then "Civilní vůz" else "Stav neověřen"
        local label=if expected=="native" then "Siréna" else "Siréna "..k.tone.." / "..#tones
        tell(label.."   ·   "..role.."   ·   Shift tón   ·   B zastavit")
    elseif actual=="silent" then
        tell("Majáky bez zvuku   ·   T vypnout")
    else
        k.controlled=false
        tell("Majáky vypnuté")
    end
end

local function driveControls(k,down,tapT,cycle,blip)
    if down then
        -- Observe the game after the original horn input. Undo only our
        -- own T mute so it cannot silence subsequent native operation.
        if k.muted then
            call(mute,"h,b->",k.car,false)
            k.muted=false
        end
        k.tone=nil
        pending={car=k.car,model=k.model,ped=k.ped,sound=true,delay=.2,requested="native"}
    elseif tapT then
        local mode=if pending and pending.requested=="silent" then "silent" else readMode(k.car)
        setMode(k,if mode=="silent" then "off" else "silent")
    elseif blip then
        call("AUDIO::BLIP_SIREN","h->",k.car)
        requestStop(k)
    elseif cycle and not k.muted and call(sounding,"h->b",k.car) then
        k.tone=(k.tone or 1)%#tones+1
        setMode(k,"sound")
    end
end
local wasT,wasB=true,true

local wasEight,wasShift,wasExit=true,true,true
-- Some VODKA profiles report both a raw stick click and a horn action.
-- Silence only that press. Leave N and the standalone police blip alone.
local hornCar=nil
local function releaseHorn()
    local car=hornCar
    hornCar=nil
    if car and H.entity_exists(car) then
        call("AUDIO::SET_HORN_ENABLED","h,b->",car,true)
    end
end
vise.on_unload(releaseHorn)
local function windowKey()
    local left=key(0xA2) and not key(0x4E)
    if not left and not hornCar then return end
    local v=if left then driverCar() else nil
    if hornCar and hornCar~=v then releaseHorn() end
    if not v then return end
    call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,0x63A0D258,false)
    if hornCar~=v then
        hornCar=v
        call("AUDIO::SET_HORN_ENABLED","h,b->",v,false)
        call("VEHICLE::_STOP_VEHICLE_HORN","h->",v)
    end
end
local function update(dt)
    windowKey()
    local eight,shift,exit=key(0x38), key(0x10),key(0x46)
    local fit=eight and not wasEight and key(0x11) and not shift and not key(0x12)
    local cycle=shift and not wasShift and not key(0x11) and not key(0x12)
    local leaving=exit and not wasExit
    wasEight,wasShift,wasExit=eight,shift,exit
    local nine, horn = key(0x39), key(0x4E)
    local inspect = nine and not wasNine and key(0x11) and not key(0x10) and not key(0x12)
    local t=key(0x54)
    local tapT=t and not wasT and not shift and not key(0x11) and not key(0x12) and not horn
    local down=horn and not wasHorn and not key(0x11) and not key(0x12)
    local b=key(0x42)
    local blip=b and not wasB and not key(0x11) and not key(0x12) and not horn
    wasT,wasNine,wasHorn,wasB=t,nine,horn,b
    if fit or inspect or (leaving and ((equipped and equipped.undercover) or (pending and pending.kit))) then
        clearControls()
        releaseTraffic()
        equipped,pending=nil,nil
        if leaving then return end
        local v,m,p=driverCar()
        if not v then return end
        if fit then prepare(v,m,p)
        else pending={car=v,model=m,ped=p,delay=3,fitting=true} end
        return
    end
    if not pending or pending.sound then
        if down or tapT or blip or cycle then
            if equipped and equipped.undercover and H.current_vehicle()~=equipped.car then
                clearControls()
                releaseTraffic()
                equipped,pending=nil,nil
            end
            if not equipped then resumeKit() end
        end
        local k=equipped
        if k and k.undercover then
            -- Check the driver before accepting any kit input.
            if k.controlled then k.cleanup-=dt end
            local check=k.controlled and k.cleanup<=0
            if check or down or tapT or cycle or blip then
                local v,m,p=driverCar()
                if v~=k.car or p~=k.ped or m~=k.model then
                    clearControls()
                    releaseTraffic()
                    equipped,pending=nil,nil
                    return
                end
                if check then
                    k.cleanup=4
                    if not pending and readMode(v)=="off" then
                        clearControls()
                        releaseTraffic()
                    end
                end
            end
            driveControls(k,down,tapT,cycle,blip)
        elseif k and down then
            pending={car=k.car,model=k.model,ped=k.ped,sound=true,delay=.35}
        end
    end
    if not pending then return end
    pending.delay -= dt
    if pending.delay > 0 then return end
    local expected = pending
    pending = nil
    local v, m, p = driverCar()
    if not v or v~=expected.car or m~=expected.model or p~=expected.ped then
        clearControls()
        releaseTraffic()
        equipped, ttl = nil, 0
        return
    end
    if expected.requested then
        verifyMode(equipped,expected.requested)
    elseif expected.kit then
        installStep(expected,v)
    elseif expected.verify then
        local inside, outside = lights(v)
        vise.log(string.format("[HCSirens] cabin=%08X exterior=%08X",inside,outside))
        local label = if inside~=0 and outside~=0 then "Kabina a vnější světla"
            elseif inside~=0 then "Světla v kabině"
            elseif outside~=0 then "Vnější světla"
            else "Skryté majáky nepotvrzeny"
        tell(label.."    ·    N   Siréna")
    elseif expected.fitting then
        local count = checkParts(v)
        local police = call("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","h->b",v)
        vise.log("[HCSirens] parts="..count.."/4 police="..tostring(police).." model="..tostring(m))
        equipped = expected
        if count == 4 then
            fitHidden(v,m)
            pending={car=v,model=m,ped=p,delay=.5,verify=true}
        else
            tell("Potvrzené díly   "..count.."/4    ·    Zkontroluj Police Siren v Kerosene")
        end
    else
        local on = call("VEHICLE::IS_VEHICLE_SIREN_ON","h->b",v)
        local audio = call("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON","h->b",v)
        if on or audio then
            local inside, outside = lights(v)
            local state = if audio then "Siréna zapnutá" else "Siréna ztlumená"
            local lightStatus = if inside~=0 or outside~=0 then "Díly světel osazeny" else "Majáky nepotvrzeny"
            tell(state.."    ·    "..lightStatus)
        elseif checkParts(v)==4 then tell("Siréna vypnutá")
        else equipped=nil; ttl=0 end
    end
end

vise.on_tick(function(dt)
    if ttl>0 then ttl-=dt end
    local ok, err=pcall(update,dt)
    if ok then ok,err=pcall(durability,dt) end
    if not ok then
        pcall(releaseHorn)
        pcall(endGuard)
        pcall(clearControls)
        pcall(releaseTraffic)
        pending, equipped, ttl=nil,nil,0
        vise.log("[HCSirens] "..tostring(err))
    end
end)
if vise.ui and vise.ui.on_hud then
    vise.ui.on_hud(function()
        if ttl <= 0 then return end
        local ui = vise.ui
        local width, height = ui.viewport_size()
        local size = ui.measure_text(notice)
        if width < size+40 or height < 220 then return end
        local left = math.floor((width - size) / 2)
        ui.draw_rect(left-15,126,size+30,34,.065,.074,.11,.88,10)
        ui.draw_text(left,134,notice,.86,.98,1,1)
    end)
end
vise.log("[HCSirens] Ctrl+8 Gauntlet 10 | T silent | N stock | Shift tones | B blip + stop | x5 | Ctrl quiet | Ctrl+9 | non-roof | Kerosene Police Siren | N")
