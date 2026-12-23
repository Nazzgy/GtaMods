-- Offline VISE 0.9.5 / game build 1.0.2.1.
local Helpers = require("vise_helpers")
local call = vise.native.call
local pressed = Helpers.make_key_edge()
local BOOT_BONE = 0xB55E9119 -- joaat("boot")
local BOOT_DOOR = 5
local STOP_RANGE = 10
local custody = {}
local priority = 0

local function selectPassenger(state)
    priority += 1
    state.priority = priority
end
local nextCheck = 0
local targetBuffer = buffer.create(16)
local stopped = nil

-- Single-line conversations, shuffled independently for each protagonist.
local threats = {
    [0x072B3FF4] = { -- Jason
        speaker = 0x257E5BAC, remaining = 0,
        roots = {
            0xBDE26E14, 0x95EB1EF5, 0x45B469C1, 0x7A2CA881,
            0x6B7BCB67, 0xDF72F4CC, 0x63BB1A62, 0xC384C85C,
            0x794B3E5F, 0xD8BD570A, 0xDD61C21E, 0xD66A6955,
        },
    },
    [0xD058819F] = { -- Lucia
        speaker = 0x2FE5AF54, remaining = 0,
        roots = {
            0xD275865D, 0x5B545562, 0xEB549A3E, 0xD20DD975,
            0x548AEA6A, 0x3CFA4FF3, 0x187686EC, 0xF1A5C6B6,
            0x7C4C1E21, 0x32758A81, 0x30F8CB04, 0x097D5406,
        },
    },
}
local pendingSpeech = nil

local function finishThreat()
    local state = pendingSpeech
    pendingSpeech = nil
    if state then
        call("AUDIO::STOP_SCRIPTED_CONVERSATION", "u32,b,b->i32", state.root, false, false)
    end
end

local function updateThreat(dt)
    local state = pendingSpeech
    if not state then return end
    state.timeLeft -= dt
    if state.prisoner then
        local h=state.prisoner.ped
        if custody[h]~=state.prisoner or not Helpers.entity_exists(h) or call("ENTITY::IS_ENTITY_DEAD","h->b",h) then return finishThreat() end
    end
    if Helpers.player_ped() ~= state.player or not Helpers.entity_exists(state.player) then
        return finishThreat()
    end
    if call("AUDIO::IS_SCRIPTED_CONVERSATION_PLAYING", "u32->b", state.root) then
        if not state.heard then
            state.heard = true
            vise.log(string.format("[Handcuffs] Voice line playing (conversation 0x%08X).", state.root))
        end
        return
    end
    if state.heard then return finishThreat() end
    if state.timeLeft <= 0 then
        vise.log(string.format("[Handcuffs] Voice line did not start (conversation 0x%08X, play status %s).",
            state.root, tostring(state.playStatus)))
        return finishThreat()
    end
    if not state.playStatus and call("AUDIO::IS_SCRIPTED_CONVERSATION_LOADED", "u32->b", state.root) then
        state.playStatus = call("AUDIO::_PLAY_SCRIPTED_CONVERSATION", "u32->i32", state.root)
    end
end

local function playLine(player,actor,threat,prisoner)
    if pendingSpeech then return end
    local root = threat.root
    if call("AUDIO::_IS_SCRIPTED_CONVERSATION_CREATED", "u32->b", root) then return end
    if not call("AUDIO::CREATE_NEW_SCRIPTED_CONVERSATION", "u32->b", root) then
        vise.log(string.format("[Handcuffs] Voice line could not load (conversation 0x%08X).", root))
        return
    end

    pendingSpeech = { root = root, player = player, timeLeft = 4, prisoner=prisoner }
    call("AUDIO::_SET_CONVERSATION_SINGLE_LINE", "u32,i32->", root, 0)
    call("AUDIO::_PRELOAD_SCRIPTED_CONVERSATION", "u32->i32", root)
    call("AUDIO::ADD_PED_TO_CONVERSATION", "u32,h,u32->", root, actor, threat.speaker)
    local status = call("AUDIO::_PLAY_SCRIPTED_CONVERSATION", "u32->i32", root)
    if status ~= 5 then pendingSpeech.playStatus = status end
end

local function playThreat(player)
    if pendingSpeech and pendingSpeech.prisoner then finishThreat() end
    if pendingSpeech then return end
    local playerIndex=call("PLAYER::GET_PLAYER_INDEX","->i32")
    local character=call("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",playerIndex)
    local pool = threats[character]
    if not pool then return end
    local roots = pool.roots
    local n = pool.remaining
    -- The final draw of the previous cycle always leaves its line in slot 1.
    local first = 1
    if n == 0 then
        n = #roots
        if pool.started then first = 2 end
    end
    local i = math.random(first, n)
    playLine(player, player, {root = roots[i], speaker = pool.speaker})
    if pendingSpeech then
        roots[i], roots[n] = roots[n], roots[i]
        pool.remaining = n - 1
        pool.started = true
    end
end

-- The visible prop is independent of the custody task. A missing model must
-- never block the keys or change the NPC's behaviour.
local haveProps, BodyProp = pcall(require, "body_prop")
local retired = {}
local function wrist(ped, tag, name)
    local bone = call("PED::GET_PED_BONE_INDEX", "h,u32->i32", ped, tag)
    if bone < 0 then
        bone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", ped, vise.joaat(name))
    end
    if bone < 0 then return nil end
    local x, y, z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, bone)
    local side, forward, height = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", ped, x, y, z)
    if math.abs(side) > 1 or math.abs(forward) > 1 or math.abs(height) > 1.5 then return nil end
    return bone, side, forward, height
end

local NO_ENTITY = string.rep("\0", 16)
local CUFF_MODEL = "prop_am_ped_handcuffs_01a"
local cuffHash
local streamRef
local streamTried = false
local function preloadCuffs()
    if streamTried or not haveProps or not vise.mm3_64 or not Helpers.player_ped() then return end
    streamTried = true
    local hash = vise.mm3_64(CUFF_MODEL)
    if pcall(call,"STREAMING::REQUEST_MODEL","u64->",hash) then streamRef = hash end
end
local function isCuffObject(obj)
    if not obj then return false end
    for _,other in custody do
        if other.prop and other.prop.obj == obj then return true end
    end
    if not vise.mm3_64 then return false end
    cuffHash = cuffHash or string.upper(vise.mm3_64(CUFF_MODEL))
    local model = call("ENTITY::GET_ENTITY_MODEL","h->u64",obj)
    return type(model) == "string" and string.upper(model) == cuffHash
end

local function fitCuffs(ped)
    -- Bind the pair to the lower spine. This bone moves with the torso even
    -- when a seat-entry animation rotates either wrist independently.
    local ok,back=pcall(call,"ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x41E5D6A1)
    if ok and back and back>0 then
        local p=BodyProp.new({
            models={CUFF_MODEL},bone=back,looks=1,place_key="cuff_spine_pair",
            side=0,forward=-0.20,height=-0.035,
            log=function(msg) vise.log("[Handcuffs] Back attachment: "..msg) end,
        })
        p.spine=back
        return p
    end
    -- Skeletons lacking Spine0 retain the wrist attachment.
    local left, lx, ly, lz = wrist(ped, 34606, "SKEL_L_Hand")
    local right, rx, ry, rz = wrist(ped, 22798, "SKEL_R_Hand")
    if not left then return nil end
    -- The restraint animation can still be raising the other hand.
    -- Start on the left wrist now and fit the rigid pair once both settle.
    local span = if right and left~=right then math.sqrt((rx-lx)^2+(ry-ly)^2+(rz-lz)^2) else 0
    if span < 0.035 or span > 0.26 then
        rx,ry,rz,span = lx+0.134,ly,lz,0.134
    end
    -- Place one pair across both wrists, then follow the hand bone in motion.
    return BodyProp.new({
        models = {CUFF_MODEL},
        bone = left, looks = 1, place_key = "cuff_wrist_pair",
        side = (lx+rx)/2, forward = (ly+ry)/2, height = (lz+rz)/2,
        yaw = math.deg(math.atan2(ry-ly, rx-lx)),
        roll = -math.deg(math.asin(math.clamp((rz-lz)/span, -1, 1))),
        log = function(msg) vise.log("[Handcuffs] Wrist model: " .. msg) end,
        on_worn = function(name) vise.log("[Handcuffs] Wrist attachment confirmed: " .. name) end,
    })
end

local function removeVisual(state, reason)
    local prop = state.prop
    state.prop = nil
    if not prop then return end
    pcall(prop.remove, prop, reason)
    if reason ~= "shutdown" and (#prop.asked > 0 or #prop.leftover > 0) then
        table.insert(retired, {prop = prop, ped = state.ped, ttl = 301})
    end
end

local function sweepProps(dt)
    -- A spawn request can finish after the NPC has been released.
    for i = #retired, 1, -1 do
        local old = retired[i]
        old.ttl -= dt
        local ok = pcall(old.prop.update, old.prop, dt, false, old.ped)
        if not ok or old.ttl <= 0 or (#old.prop.asked == 0 and #old.prop.leftover == 0) then
            table.remove(retired, i)
        end
    end
end

-- The origin of a prop can be outside the metal. Read its local bounds
-- once after it has loaded, then align the middle of the two rings.
local function modelBounds(model)
    local low, high = buffer.create(32), buffer.create(32)
    if not pcall(call, "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, low, high) then return end
    local center, size = {}, {}
    for i = 1, 3 do
        local a, b = buffer.readf32(low, (i-1)*4), buffer.readf32(high, (i-1)*4)
        if not (a < b and a > -10 and b < 10) then return end
        center[i], size[i] = (a+b)/2, b-a
    end
    return center, size
end

-- Move the ring contact from the hand pivot toward the sleeve.
local function forearm(ped, hash, x,y,z)
    local idx = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", ped, hash)
    if idx < 0 then return end
    local a,b,c = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, idx)
    a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", ped, a,b,c)
    local dx,dy,dz = a-x,b-y,c-z
    local len = math.sqrt(dx*dx+dy*dy+dz*dz)
    if len >= 0.13 and len <= 0.43 then return dx/len,dy/len,dz/len end
end

-- Estimate the ring spacing from the full width minus one outer diameter.
local function ringSpacing(p)
    local center,size = modelBounds(p.model)
    if center and size[1]>0.10 and size[1]<0.5 and size[2]<0.3 and size[3]<0.3 then
        p.center = center
        return math.clamp(size[1]-math.max(size[2],size[3]),0.12,0.15)
    end
    p.center = {0,0,0}
    return 0.134
end

-- Slide along the forearms only within the wrist area. Use the usual
-- sleeve offset when the two forearms run parallel.
local function contactShift(dx,dy,dz,ux,uy,uz,gap)
    local best,err = 0.017,math.huge
    for _,t in {0.017,0.012,0.022,0.007,0.027,0.002,0.032,-0.003,0.037,-0.008,0.042} do
        local delta = math.abs(math.sqrt((dx+t*ux)^2+(dy+t*uy)^2+(dz+t*uz)^2)-gap)
        if delta < err then best,err = t,delta end
    end
    return best
end

local cargoWrist={depth=0.185,height=0.015}
local footPose={depth=0.220,height=-0.038,drop=0.015,narrow=0.020}
local SEAT_BACK,SEAT_HEIGHT=-0.18,0.07
local ARM_HELPER,ARM_CROSSING = 4,6
-- The vehicle task also blends a reach into both arms. Read each wrist
-- in the rigid pair's local axes, so a turn of the torso moves both goals
-- together. Bound both the accumulated error and the change per frame.
local function gripAxis(trim,err,limit)
    local predicted=math.clamp(err-(trim.error or err)+trim.delta,-0.08,0.08)
    local nextValue=math.clamp(trim.value+math.clamp(err+0.5*predicted,-0.16,0.16),-limit,limit)
    trim.error,trim.delta,trim.value=err,nextValue-trim.value,nextValue
    return nextValue
end

local function gripStart(state,arm)
    local left=arm==3
    local mirror=state.seat==1
    local x,y,z=if state.boot then 0 elseif left then 0.090 else -0.070,0,0
    if state.mode=="exiting" then
        -- The inside and outside arms start in different parts of the clip.
        if left~=mirror then x,y,z=0.15,0.278,-0.010 else x,y,z=-0.037,0.056,0.045 end
        if mirror then x=-x end
    end
    return {bone=call("PED::GET_PED_BONE_INDEX","h,u32->i32",state.ped,if left then 34606 else 22798),
        x={value=x,delta=0},y={value=y,delta=0},z={value=z,delta=0}}
end

local function gripTarget(state,p,arm,x,y,z)
    local hand=state.grip[arm]
    if not hand then
        hand=gripStart(state,arm)
        state.grip[arm]=hand
    elseif hand.bone>=0 then
        local a,b,c=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",state.ped,hand.bone)
        local px,py,pz=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",p.obj,a,b,c)
        if state.boot and state.mode~="climbing" then
            if (x-px)^2+(y-py)^2+(z-pz)^2<0.15^2 then
                hand.x.value=math.clamp(hand.x.value+0.32*(x-px),-0.085,0.085)
                hand.y.value=math.clamp(hand.y.value+0.32*(y-py),-0.085,0.085)
                hand.z.value=math.clamp(hand.z.value+0.32*(z-pz),-0.085,0.085)
            elseif not state.boot.settled or state.mode~="trunk" then
                hand.x.value,hand.y.value,hand.z.value=0,0,0
            end
        elseif (x-px)^2+(y-py)^2+(z-pz)^2<0.7^2 then
            return x+gripAxis(hand.x,x-px,0.26),y+gripAxis(hand.y,y-py,0.32),z+gripAxis(hand.z,z-pz,0.25)
        end
    end
    return x+hand.x.value,y+hand.y.value,z+hand.z.value
end

-- Keep the vehicle pose through the last step out of the doorway.
local function wristPin(state,p)
    if state.boot and state.mode=="hatch" and not state.boot.leaving then
        return state.boot.wristGoal or p.foldedPin
    end
    if state.boot and state.boot.lying then return p.foldedPin end
    if state.mode=="ground" and not state.car and not state.boot and not state.stepOut and p.footPin
        and not call("PED::IS_PED_RAGDOLL","h->b",state.ped) then
        return p.footPin
    end
    return p.backPin
end


-- Each ring holds a point between the hand pivot and the bracelet bone.
local function braceletContact(ped,p,arm,x,y,z)
    local left=arm==3
    p.contacts=p.contacts or {}
    local c=p.contacts[arm]
    if not c then
        local name=if left then "RB_L_Wrist01" else "RB_R_Wrist01"
        local ok,k=pcall(function() return call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,vise.joaat(name)) end)
        c={hand=call("PED::GET_PED_BONE_INDEX","h,u32->i32",ped,if left then 34606 else 22798),band=if ok then k else -1}
        p.contacts[arm]=c
    end
    if not c.band or c.band<0 or c.hand<0 or c.hand==c.band then return x,y,z end
    local function point(id)
        local a,b,d=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,id)
        return call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",p.obj,a,b,d)
    end
    local a,b,d=point(c.hand)
    local u,v,w=point(c.band)
    local dx,dy,dz=u-a,v-b,w-d
    local len=math.sqrt(dx*dx+dy*dy+dz*dz)
    if len<.012 or len>.085 then return x,y,z end
    local scale=math.min(.55,.015/len)
    c.measured=true
    return x-dx*scale,y-dy*scale,z-dz*scale
end

-- Interpolate in spine space. Rebuild an orthonormal frame so the rigid
-- pair keeps its width as the wrist bands turn from prone to standing.
function footPose.blendPin(a,b,u)
    if u<=0 then return a end
    if u>=1 then return b end
    local loc,off={},{}
    local function mix(x,y) return x+(y-x)*u end
    local function axis(i)
        local x,y=a.loc[i],b.loc[i]
        return vector.create(mix(x[1],y[1]),mix(x[2],y[2]),mix(x[3],y[3]))
    end
    local x,y=axis(1),axis(2)
    if vector.magnitude(x)<.001 then return a end
    x=vector.normalize(x)
    local z=vector.cross(x,y)
    if vector.magnitude(z)<.001 then return a end
    z=vector.normalize(z)
    y=vector.cross(z,x)
    for i,v in {x,y,z} do
        loc[i]={v.x,v.y,v.z}
        off[i]=mix(a.off[i],b.off[i])
    end
    return {loc=loc,off=off}
end

-- A separate controller, with no seat-entry offsets or vehicle state.
function footPose.riseGrip(ped,p,arm,x,y,z,weight)
    if not p.riseGrip then p.riseGrip={ped=ped,grip={}} end
    local g=p.riseGrip
    if not g.grip[arm] then
        local hand=gripStart(g,arm)
        hand.x.value=0
        g.grip[arm]=hand
    end
    local a,b,c=gripTarget(g,p,arm,x,y,z)
    return x+weight*math.clamp(a-x,-.09,.09),y+weight*math.clamp(b-y,-.11,.11),z+weight*math.clamp(c-z,-.11,.11)
end

function footPose.settle(state,dt)
    local p=state.prop
    local blend=p and p.settleFrom
    if not blend then return false end
    if state.mode~="ground" or state.car or state.boot or state.stepOut or not p.obj or p.wearerObject~=p.obj
        or not p:attached(p.obj,state.ped) or call("PED::IS_PED_RAGDOLL","h->b",state.ped) then
        p.settleFrom,p.riseGrip=nil,nil
        return false
    end
    if p.footPin then blend.time+=math.min(dt,.05) end
    local u=math.min(1,blend.time/.48)
    local alpha=u*u*(3-2*u)
    local goal=footPose.blendPin(blend.pin,p.footPin,alpha)
    if goal~=p.locked and p:pin_at(goal.off,goal.loc) then p.locked=goal end
    call("PED::SET_PED_CAN_ARM_IK","h,b->",state.ped,true)
    for arm=3,4 do
        local from=blend[arm] or p.center
        local x=p.center[1]+(if arm==3 then -.5 else .5)*(p.gap-footPose.narrow)
        local y,z=p.center[2],p.center[3]-footPose.drop
        x,y,z=footPose.riseGrip(state.ped,p,arm,from[1]+(x-from[1])*alpha,from[2]+(y-from[2])*alpha,from[3]+(z-from[3])*alpha,(1-alpha)*.20)
        call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",state.ped,arm,p.obj,-1,x,y,z,ARM_HELPER,0,100)
    end
    if u>=1 then p.settleFrom,p.riseGrip=nil,nil end
    return true
end

local function pinHandsToPair(state,transition: boolean?)
    local p=state.prop
    if not p or not p.spine or not p.locked or not p.obj or p.stage~="worn"
        or p.wearerObject~=p.obj or not p:attached(p.obj,state.ped) then return false end
    local wanted=wristPin(state,p)
    if not wanted then return false end
    if p.locked~=wanted then
        if not p:pin_at(wanted.off,wanted.loc) then return false end
        p[3],p[4]=nil,nil
        p.locked=wanted
    end
    local center=p.center
    local crossing=(transition and (state.mode=="boarding" or state.mode=="exiting"))
        or (state.boot and state.mode=="climbing" and wanted==p.foldedPin)
    local resting=state.boot and state.boot.lying and wanted==p.foldedPin and p.loc~=nil
    local enteringBoot=state.boot and state.mode=="climbing"
    if crossing or resting then
        local mode=if crossing then state.mode else "trunk"
        if not state.grip or state.grip.mode~=mode or state.grip.pair~=p.obj then
            state.grip={mode=mode,pair=p.obj}
        end
    else
        state.grip=nil
    end
    call("PED::SET_PED_CAN_ARM_IK","h,b->",state.ped,true)
    for arm=3,4 do
        local x,y,z=center[1]+(if arm==3 then -0.5 else 0.5)*p.gap,center[2],center[3]
        -- The hand pivot sits just below the wrist band on foot.
        if wanted==p.footPin then
            x+=if arm==3 then footPose.narrow/2 else -footPose.narrow/2
            z-=footPose.drop
            -- Correct small walking errors in ring space, without moving the anchor.
            if p.loc then
                local hand=p[arm]
                if not hand then
                    hand={bone=call("PED::GET_PED_BONE_INDEX","h,u32->i32",state.ped,if arm==3 then 34606 else 22798),0,0,0}
                    p[arm]=hand
                end
                if hand.bone>=0 then
                    local a,b,c=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",state.ped,hand.bone)
                    a,b,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",p.obj,a,b,c)
                    local dx,dy,dz=x-a,y-b,z-c
                    if dx*dx+dy*dy+dz*dz<0.08^2 then
                        hand[1]=math.clamp(hand[1]*0.85+dx*0.25,-0.012,0.012)
                        hand[2]=math.clamp(hand[2]*0.85+dy*0.25,-0.012,0.012)
                        hand[3]=math.clamp(hand[3]*0.85+dz*0.25,-0.012,0.012)
                        x,y,z=x+hand[1],y+hand[2],z+hand[3]
                    else
                        hand[1],hand[2],hand[3]=0,0,0
                    end
                end
            end
        end
        if crossing or resting then x,y,z=gripTarget(state,p,arm,x,y,z) end
        call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",
            state.ped,arm,p.obj,-1,x,y,z,if crossing and not enteringBoot then ARM_CROSSING else ARM_HELPER,0,if enteringBoot then 100 elseif transition or crossing or resting then 0 else 100)
    end
    return true
end
local function holdWrists(state,dt: number)
    if state.hatchGuard then
        local guard=state.hatchGuard
        if state.mode=="ground" and Helpers.entity_exists(guard.car) and Helpers.entity_exists(state.ped) then
            call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",state.ped,guard.car,true)
            guard.time-=dt
        else
            guard.time=0
        end
        if guard.time<=0 then state.hatchGuard=nil end
    end
    local ped = state.ped
    if state.mode=="boarding" or state.mode=="seat" or state.mode=="exiting" or state.stepOut then return end
    local boot,pair=state.boot,state.prop
    if boot and state.mode=="hatch" and not boot.leaving and pair and pair.locked and pair.foldedPin then
        boot.wristStart=boot.wristStart or pair.locked
        boot.wristTime=math.min(.72,(boot.wristTime or 0)+dt)
        local u=boot.wristTime/.72
        boot.wristGoal=footPose.blendPin(boot.wristStart,pair.foldedPin,u*u*(3-2*u))
    end
    if footPose.settle(state,dt) or pinHandsToPair(state) then return end
    -- Keep native restraints while the prop streams. A folded posture or
    -- fall needs temporary torso targets even before the object is ready.
    local folded=state.boot and state.boot.lying
    local preparing=state.awaitWrists and state.mode=="ground" and not state.car and not state.boot and not call("PED::IS_PED_RAGDOLL","h->b",ped)
    if not preparing and not folded and (state.mode~="ground" or not call("PED::IS_PED_RAGDOLL","h->b",ped)) then return end
    local reach,raise=SEAT_BACK,SEAT_HEIGHT
    if preparing then reach,raise=-footPose.depth,footPose.height-footPose.drop end
    if folded then reach,raise=-cargoWrist.depth,cargoWrist.height end
    if not state.hips then
        local h = {valid=true}
        for i,hash in {0x8133DE19,0xF242374F,0x3314F242,0x364E7F26} do
            local idx = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,hash)
            if idx<0 then h.valid=false; break end
            h[i] = idx
        end
        state.hips = h
        if h.valid then call("PED::SET_PED_CAN_ARM_IK","h,b->",ped,true) end
    end
    local h = state.hips
    local gap = state.prop and state.prop.gap or 0.150
    if preparing then gap-=footPose.narrow end
    if not h.valid then
        for arm=3,4 do
            local side = (if arm==3 then -0.5 else 0.5)*gap
            call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",ped,arm,ped,-1,side,reach,raise,ARM_HELPER,if preparing then 320 else 0,80)
        end
        return
    end
    local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,h[1])
    -- Follow the rotated torso when lying on one side.
    local ux,uy,uz = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,h[2])
    local lx,ly,lz = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,h[3])
    local rx,ry,rz = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,h[4])
    ux,uy,uz = ux-x,uy-y,uz-z
    rx,ry,rz = rx-lx,ry-ly,rz-lz
    local width = math.sqrt(rx*rx+ry*ry+rz*rz)
    local height = math.sqrt(ux*ux+uy*uy+uz*uz)
    if width<0.05 or width>0.48 or height<0.08 or height>0.85 then return end
    rx,ry,rz = rx/width,ry/width,rz/width
    local bx,by,bz = ry*uz-rz*uy,rz*ux-rx*uz,rx*uy-ry*ux
    local depth = math.sqrt(bx*bx+by*by+bz*bz)
    if depth<0.05 then return end
    bx,by,bz = bx/depth,by/depth,bz/depth
    ux,uy,uz = by*rz-bz*ry,bz*rx-bx*rz,bx*ry-by*rx
    for arm=3,4 do
        local side=(if arm==3 then -0.5 else 0.5)*gap
        local tx=x+side*rx-reach*bx+raise*ux
        local ty=y+side*ry-reach*by+raise*uy
        local tz=z+side*rz-reach*bz+raise*uz
        tx,ty,tz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",ped,tx,ty,tz)
        call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",ped,arm,ped,-1,tx,ty,tz,ARM_HELPER,if preparing then 320 else 0,80)
    end
end

-- Store the rear cuff position relative to the spine, not the car.
-- The seat continues to own the pelvis, legs and movement of the torso.
local function torsoFrame(state, basis)
    local ped=state.ped
    if not state.torso then
        local bones={}
        for i,k in {0x8133DE19,0xF242374F,0x3363E579,0x0295D8F8} do
            local bone=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,k)
            if bone<0 then state.torso=false; return end
            bones[i]=bone
        end
        state.torso=bones
    end
    local function point(index)
        local x,y,z=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,state.torso[index])
        return call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",basis,x,y,z)
    end
    local x,y,z=point(1)
    local a,b,c=point(2)
    -- Shoulder joints move when a door clip raises an arm. Use the hip
    -- sockets and spine for both wrists so the reach cannot steer its own target.
    if state.torso[5]==nil then
        state.torso[5]=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x3314F242)
        state.torso[6]=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x364E7F26)
    end
    local l,m,n,r,t,u
    if state.torso[5]>=0 and state.torso[6]>=0 and state.torso[5]~=state.torso[6] then
        l,m,n=point(5)
        r,t,u=point(6)
        local span=(r-l)^2+(t-m)^2+(u-n)^2
        if span<0.05^2 or span>0.48^2 then l=nil end
    end
    local hips=l~=nil
    if not hips then
        l,m,n=point(3)
        r,t,u=point(4)
    end
    a,b,c=a-x,b-y,c-z
    r,t,u=r-l,t-m,u-n
    local w=math.sqrt(r*r+t*t+u*u)
    local h=math.sqrt(a*a+b*b+c*c)
    if w<(if hips then 0.05 else 0.16) or w>0.75 or h<0.08 or h>0.8 or (not state.pronePair and c<0.04) then return end
    -- Remove roll between the lateral axis and spine.
    local tilt=(r*a+t*b+u*c)/(h*h)
    r,t,u=r-tilt*a,t-tilt*b,u-tilt*c
    w=math.sqrt(r*r+t*t+u*u)
    if w<0.04 then return end
    r,t,u=r/w,t/w,u/w
    local bx,by,bz=t*c-u*b,u*a-r*c,r*b-t*a
    local d=math.sqrt(bx*bx+by*by+bz*bz)
    if d<0.04 or (not state.pronePair and state.mode=="ground" and not state.stepOut and by>=0) then return end
    bx,by,bz=bx/d,by/d,bz/d
    return x,y,z,r,t,u,bx,by,bz,by*u-bz*t,bz*r-bx*u,bx*t-by*r
end

local function captureRear(state,lx,ly,lz,rx,ry,rz)
    if state.mode~="ground" or state.rearFit or state.torso==false then return end
    local x,y,z,_r,_t,_u,bx,by,bz,ux,uy,uz=torsoFrame(state,state.ped)
    if not x then return end
    local dx,dy,dz=(lx+rx)*0.5-x,(ly+ry)*0.5-y,(lz+rz)*0.5-z
    local depth=dx*bx+dy*by+dz*bz
    local raise=dx*ux+dy*uy+dz*uz
    if depth<0.09 or depth>0.38 or math.abs(raise)>0.26 then return end
    local a=state.rearSamples or {n=0,d=0,h=0}
    state.rearSamples=a
    a.n+=1; a.d+=depth; a.h+=raise
    if a.n==5 then
        state.rearFit={depth=math.clamp(a.d/a.n,0.14,0.255),height=math.clamp(a.h/a.n,-0.05,0.16)}
        vise.log(string.format("[Handcuffs] Rear fit %.3f height %.3f",state.rearFit.depth,state.rearFit.height))
    end
end

-- Prone arms are measured directly. The upright torso basis rejects a horizontal spine.
local function proneWrists(ped)
    local l,x,y,z=wrist(ped,34606,"SKEL_L_Hand")
    local r,a,b,c=wrist(ped,22798,"SKEL_R_Hand")
    if not l or not r or l==r then return end
    local dx,dy,dz=a-x,b-y,c-z
    local span=math.sqrt(dx*dx+dy*dy+dz*dz)
    if span<.035 or span>.22 then return end
    return (x+a)/2,(y+b)/2,(z+c)/2,math.atan2(dy,dx),-math.asin(math.clamp(dz/span,-1,1))
end

local function fitSpinePair(state,p)
    if state.waitForContact or (state.rising and p.locked) or (not state.pronePair and ((p.locked and not (p.settleFrom and not p.footPin)) or state.torso==false)) then return end
    local ped=state.ped
    local obj,body=p:frame(p.obj),p:frame(ped)
    if not obj or not body then return end
    local j,k,l=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,p.spine)
    local bone={o={j,k,l},m={}}
    -- The existing attachment provides the spine axes without assuming
    -- the skeleton's local rotation convention or the actor's heading.
    for i=1,3 do
        local row=obj.m[i]
        bone.m[i]={}
        for col=1,3 do
            local axis=p.loc[col]
            bone.m[i][col]=row[1]*axis[1]+row[2]*axis[2]+row[3]*axis[3]
        end
    end
    if state.pronePair then
        local x,y,z,yaw,roll=proneWrists(ped)
        if not x and not p.locked then return end
        local pitch=0
        -- Bound both ring centres in a torso frame independent of arm IK.
        local hx,hy,hz,r,t,u,bx,by,bz,ux,uy,uz=torsoFrame(state,ped)
        if hx then
            -- Keep the initial grip fixed as the hands and torso turn.
            if not p.gripHeight then
                p.gripHeight=math.clamp((x-hx)*ux+(y-hy)*uy+(z-hz)*uz,-.025,.075)
            end
            local side,back,up=0,.235,p.gripHeight
            x=hx+side*r+back*bx+up*ux
            y=hy+side*t+back*by+up*uy
            z=hz+side*u+back*bz+up*uz
            yaw,roll=math.atan2(t,r),-math.asin(math.clamp(u,-1,1))
            -- The thin axis is the bore. Point it along the torso toward the elbows.
            local f=uy*math.cos(yaw)-ux*math.sin(yaw)
            local v=uz*math.cos(roll)+math.sin(roll)*(ux*math.cos(yaw)+uy*math.sin(yaw))
            pitch=math.atan2(f,v)
        elseif p.locked then return end
        p.side,p.forward,p.height,p.yaw,p.roll,p.pitch=x,y,z,yaw,roll,pitch
        local off,loc=p:look_from(bone,body)
        for i=1,3 do
            for col=1,3 do off[i]-=loc[i][col]*p.center[col] end
        end
        -- One rigid model. Test displacement at both ring centres in bone space.
        if p.locked then
            local worst=0
            for _,sign in {-1,1} do
                local d=0
                for i=1,3 do
                    local delta=off[i]-p.locked.off[i]
                    for col=1,3 do
                        delta+=(loc[i][col]-p.locked.loc[i][col])*(p.center[col]+(if col==1 then sign*p.gap*.5 else 0))
                    end
                    d+=delta*delta
                end
                worst=math.max(worst,d)
            end
            if worst<.012^2 then return end
        end
        if p:pin_at(off,loc) then
            if not p.locked then vise.log("[Handcuffs] Prone wrist attachment ready") end
            p.locked,p.kept,p.wearerObject={off=off,loc=loc},true,p.obj
        end
        return
    end
    local x,y,z,r,t,u,bx,by,bz,ux,uy,uz=torsoFrame(state,ped)
    if not x or type(r)~="number" or type(t)~="number" or type(u)~="number" then return end
    local function fit(d,h)
        p.side,p.forward,p.height=x+d*bx+h*ux,y+d*by+h*uy,z+d*bz+h*uz
        p.yaw,p.roll,p.pitch=math.atan2(t,r),-math.asin(math.clamp(u,-1,1)),0.32
        local off,loc=p:look_from(bone,body)
        for i=1,3 do
            for col=1,3 do off[i]-=loc[i][col]*p.center[col] end
        end
        return {off=off,loc=loc}
    end
    p.foldedPin=fit(cargoWrist.depth,cargoWrist.height)
    -- Keep one reachable point on the lower spine throughout the ride.
    local depth,height=0.175,0.052
    local footDepth,footHeight=footPose.depth,footPose.height
    p.footPin=fit(footDepth,footHeight)
    p.backPin=fit(depth,height)
    local goal=wristPin(state,p)
    if p.settleFrom and goal==p.footPin then
        state.rearFit={depth=depth,height=height}
        return
    end
    p.settleFrom=nil
    if not p:pin_at(goal.off,goal.loc) then return end
    p.locked,p.kept,p.wearerObject=goal,true,p.obj
    state.rearFit={depth=depth,height=height}
    vise.log(string.format("[Handcuffs] Spine pair bone %d gap %.3f rear %.3f height %.3f",p.spine,p.gap,if goal==p.footPin then footDepth else depth,if goal==p.footPin then footHeight else height))
end

local function trackWrists(state, dt)
    local p = state.prop
    if p.stage ~= "worn" or not p.loc or not p.fit or not p.obj then return end
    state.adjustIn = (state.adjustIn or 0) - dt
    if not state.pronePair and state.adjustIn > 0 then return end
    state.adjustIn = if state.pronePair then dt else if p.locked then 0.045 else 0.06
    local ped = state.ped
    if not p:attached(p.obj,ped) then
        -- Never derive a bone frame from an object lying on the ground.
        if p:exists(p.obj) and isCuffObject(p.obj)
            and not call("ENTITY::IS_ENTITY_ATTACHED","h->b",p.obj) then
            p:pin_at(p.off_b,p.loc)
        end
        return
    end
    if p.locked and p.wearerObject~=p.obj then
        if p:pin_at(p.locked.off,p.locked.loc) then p.wearerObject,p.kept=p.obj,true end
        return
    end
    if not p.gap then
        p.gap = ringSpacing(p)
        p.settle = 0.12
    end
    p.settle -= state.adjustIn
    if p.settle > 0 then return end
    if p.spine then return fitSpinePair(state,p) end
    local left, lx, ly, lz = wrist(ped, 34606, "SKEL_L_Hand")
    local right, rx, ry, rz = wrist(ped, 22798, "SKEL_R_Hand")
    if left ~= p.bone or not right or left == right then return end
    local ax,ay,az = forearm(ped,0x052EA8FA,lx,ly,lz)
    local bx,by,bz = forearm(ped,0xB409B89D,rx,ry,rz)
    local shift = 0
    if ax and bx then
        shift = math.clamp(contactShift(rx-lx,ry-ly,rz-lz,bx-ax,by-ay,bz-az,p.gap),0.002,0.022)
        lx,ly,lz = lx+shift*ax,ly+shift*ay,lz+shift*az
        rx,ry,rz = rx+shift*bx,ry+shift*by,rz+shift*bz
    end
    local dx, dy, dz = rx-lx, ry-ly, rz-lz
    local span = math.sqrt(dx*dx+dy*dy+dz*dz)
    if span < 0.035 then return end
    -- Refit from both wrists only while the arm pose is established.
    -- Keep the previous pin through transitions and physics frames.
    if state.fitMode~=state.mode then
        state.fitMode,state.fitTime=state.mode,0
    end
    state.fitTime=(state.fitTime or 0)+state.adjustIn
    if state.fitTime>=1 then
        if not state.fitLogged or state.fitLogged~=state.mode then
            vise.log(string.format("[Handcuffs] %s helper gap %.3f, model %.3f",state.mode,span,p.gap))
            state.fitLogged=state.mode
        end
    end
    if span>0.26 or (p.locked and call("PED::IS_PED_RAGDOLL","h->b",ped)) then return end
    -- Do not move the ring to chase the hand which is targeting it.
    if p.locked and not state.boot and (state.mode=="boarding" or state.mode=="seat"
        or state.mode=="exiting" or state.stepOut) then return end
    local waiting = math.abs(span-p.gap)>0.035
    if not waiting then captureRear(state,lx,ly,lz,rx,ry,rz) end
    local now, body = p:frame(p.obj), p:frame(state.ped)
    if not now or not body then return end
    -- Reconstruct the current hand axes from the worn object and its
    -- calibrated local rotation. Read the origin from the live wrist bone.
    local m, loc = {}, p.loc
    for i=1,3 do
        local row = now.m[i]
        m[i] = {}
        for j=1,3 do
            m[i][j] = row[1]*loc[j][1] + row[2]*loc[j][2] + row[3]*loc[j][3]
        end
    end
    local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", state.ped, left)
    p.side, p.forward, p.height = (lx+rx)/2, (ly+ry)/2, (lz+rz)/2
    p.yaw, p.roll = math.atan2(dy,dx), -math.asin(math.clamp(dz/span,-1,1))
    p.pitch = 0
    if ax and bx then
        local forward = (ay+by)*math.cos(p.yaw)-(ax+bx)*math.sin(p.yaw)
        local up = (az+bz)*math.cos(p.roll)+math.sin(p.roll)*((ax+bx)*math.cos(p.yaw)+(ay+by)*math.sin(p.yaw))
        if forward^2+up^2 > 0.04 then
            p.pitch = math.atan2(forward,up)
        end
    end
    local offset, axes = p:look_from({o={x,y,z}, m=m}, body)
    local distance, angle = 0, 0
    for i=1,3 do
        for j=1,3 do
            offset[i] -= axes[i][j]*p.center[j]
            angle += (axes[i][j]-loc[i][j])^2
        end
        distance += (offset[i]-p.off_b[i])^2
    end
    -- The right ring moves when the left hand turns, even if the
    -- object's origin barely changes. Track both ends in bone space.
    local worst = 0
    for _,sign in {-1,1} do
        local err=0
        for i=1,3 do
            local delta=offset[i]-p.off_b[i]
            for j=1,3 do
                delta += (axes[i][j]-loc[i][j])*(p.center[j]+(if j==1 then sign*p.gap*0.5 else 0))
            end
            err+=delta*delta
        end
        worst=math.max(worst,err)
    end
    local tolerance=if p.locked then 0.011 else 0.004
    if worst>tolerance^2 or angle>0.16 or distance>0.018^2 then
        if not p:pin_at(offset,axes) then return end
        p.kept=true
    end
    if not p.locked and not waiting then
        vise.log(string.format("[Handcuffs] Pair aligned %.3f m, model %.3f m",span,p.gap))
    end
    if p.locked or not waiting then
        p.locked,p.kept,p.wearerObject = {off=p.off_b,loc=p.loc},true,p.obj
    end
end

local function updateVisual(state, dt)
    if state.boot and state.boot.concealed then return end
    if not haveProps then return end
    local ped = state.ped
    -- Wait for two consecutive poses before requesting a physical pair.
    if state.awaitWrists and not state.preparingPair then
        if state.mode~="ground" or state.car or state.boot or state.stepOut then
            state.awaitWrists=nil
        elseif not state.prop or state.prop.stage=="none" then
            local prior=state.wristsTogether
            state.wristsTogether=nil
            if not Helpers.entity_exists(ped) or call("PED::IS_PED_RAGDOLL","h->b",ped) then return end
            local l,a,b,c=wrist(ped,34606,"SKEL_L_Hand")
            local r,d,e,f=wrist(ped,22798,"SKEL_R_Hand")
            if not l or not r or l==r then return end
            local x,y,z,_,_,_,bx,by,bz=torsoFrame(state,ped)
            local left,right=-b,-e
            if x then
                left=(a-x)*bx+(b-y)*by+(c-z)*bz
                right=(d-x)*bx+(e-y)*by+(f-z)*bz
            end
            local span=(a-d)^2+(b-e)^2+(c-f)^2
            if math.min(left,right)<0.10 or span<0.035^2 or span>0.22^2 then return end
            state.wristsTogether=true
            if prior then state.cuffCenter={(a+d)/2,(b+e)/2,(c+f)/2} end
            if not prior then return end
        end
    end
    if not state.prop then
        if not Helpers.entity_exists(ped) then return end
        -- A native pair can already be on the hands before our first request.
        for _,name in {"ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND","ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND"} do
            local obj = call(name,"h->h",ped)
            if Helpers.entity_exists(obj) and isCuffObject(obj)
                and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",obj,ped) then return end
        end
        state.prop = fitCuffs(ped)
        if not state.prop then return end
        if state.pronePair and state.prop.spine then
            -- Keep the queued object above the floor until the hidden fit.
            local x,y,z=proneWrists(ped)
            if not x then x,y,z=0,0,.32 end
            state.prop.side,state.prop.forward,state.prop.height=x,y,z+.24
        end
        if state.awaitWrists and state.cuffCenter and state.prop.spine then
            state.prop.side,state.prop.forward,state.prop.height=table.unpack(state.cuffCenter)
            state.cuffCenter=nil
        end
        if state.outside and state.prop.spine and state.mode=="seat" then
            -- The vehicle can push a newly created pair out of the
            -- search radius. Request it in free space beside the seat.
            local spot=state.outside
            state.outside=nil
            local target=state.prop.target
            state.prop.target=function(self,body)
                if self.obj or self.stage~="none" or state.mode~="seat" then
                    self.target=nil
                    return target(self,body)
                end
                local x,y,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",state.car,spot.x,spot.y,0.65)
                return {x,y,z},body.m
            end
        end
    end
    local p = state.prop
    -- A streamed object can slide or drop beyond the library's 10 cm
    -- radius. Only widen the search for an initially empty patch and a
    -- single request, never taking a pair attached to someone else.
    if p.stage=="none" and not p.obj then
        if #p.asked>0 then
            p:give_up()
        elseif p.clock>=p.next_spawn then
            local frame = p:frame(ped)
            if frame then
                local at = p:target(frame)
                local model = vise.mm3_64(CUFF_MODEL)
                p.clearPatch = p:find(at,1.65,model)==nil
            end
        end
    end
    local submitting = p.stage=="none"
    p:update(dt,true,ped)
    if submitting and p.stage=="spawning" then
        -- Some VISE builds service the queue immediately. Consume the same
        -- request once here, or let BodyProp poll it on the next tick.
        local h,model = p:find_asked()
        if h then p:take(h,model) end
    end
    if not p.obj and #p.asked==1 and p.clearPatch then
        local request = p.asked[1]
        local age = p.clock-request.t
        if age<12 and age>0.04 and age>=(p.scanAt or 0) then
            p.scanAt = age+0.12
            local h = p:find(request.at,1.55,request.model)
            if h and not call("ENTITY::IS_ENTITY_ATTACHED","h->b",h) then
                local ok,x,y,z = Helpers.entity_coords(h,false)
                local dx,dy,dz = x-request.at[1],y-request.at[2],z-request.at[3]
                if ok and dx*dx+dy*dy<0.42^2 and dz<=0.20 and dz>=-1.5 then
                    table.remove(p.asked,1)
                    p:take(h,request.model)
                    vise.log("[Handcuffs] Recovered displaced pair.")
                end
            end
        end
    end
    if state.awaitWrists and p.obj and not p.locked and p.fittingHidden~=p.obj then
        call("ENTITY::SET_ENTITY_VISIBLE","h,b->",p.obj,false)
        p.fittingHidden=p.obj
    end
    if p.stage~=p.reported then
        p.reported=p.stage
        vise.log("[Handcuffs] Wrist object "..tostring(p.stage))
    end
    trackWrists(state, dt)
    if state.pronePair and p.spine and p.locked and p.obj and p.stage=="worn" and p.wearerObject==p.obj then
        local aligned=true
        call("PED::SET_PED_CAN_ARM_IK","h,b->",ped,true)
        for arm=3,4 do
            local x=p.center[1]+(if arm==3 then -.5 else .5)*p.gap
            -- Target the wrist under the band, a short distance from the hand joint.
            local jointX,jointY,jointZ=braceletContact(ped,p,arm,if arm==3 then -.077 else .0782,if arm==3 then 0 else -.0003,0)
            if state.rising then
                jointX,jointY,jointZ=footPose.riseGrip(ped,p,arm,jointX,jointY,jointZ,state.riseWeight or 1)
            end
            call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",ped,arm,p.obj,-1,jointX,jointY,jointZ,if state.rising then ARM_CROSSING else ARM_HELPER,0,if state.rising then 0 else 80)
            if state.awaitWrists then
                local id=call("PED::GET_PED_BONE_INDEX","h,u32->i32",ped,if arm==3 then 34606 else 22798)
                if id<0 then return end
                local a,b,c=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,id)
                a,b,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",p.obj,a,b,c)
                if (a-jointX)^2+(b-jointY)^2+(c-jointZ)^2>.018^2 then aligned=false end
            end
        end
        if not aligned then return end
    end
    if not state.awaitWrists or (p.stage=="worn" and (p.locked or not p.spine)) then
        if p.obj and p.fittingHidden==p.obj then
            call("ENTITY::SET_ENTITY_VISIBLE","h,b->",p.obj,true)
            p.fittingHidden=nil
        end
        state.awaitWrists=nil
    end
end

local function ensureCuffs(state,dt)
    if state.visualRetry and state.visualRetry>0 then
        state.visualRetry -= dt
        return
    end
    local ok,err = pcall(updateVisual,state,dt)
    if not ok then
        -- A transient bone read must not destroy an already pinned pair.
        state.visualRetry = 0.15
        if not state.visualWarned then
            state.visualWarned = true
            vise.log("[Handcuffs] Wrist update deferred: "..tostring(err))
        end
    end
end

local function closeTo(entity, x, y, z, radius, alive: boolean?)
    local ok, a, b, c = Helpers.entity_coords(entity,alive)
    return ok and (a - x)^2 + (b - y)^2 + (c - z)^2 <= radius^2
end

local function riding(ped)
    return call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, true, false, false)
end

local function aimedAt()
    local player = call("PLAYER::GET_PLAYER_INDEX", "->i32")
    buffer.fill(targetBuffer, 0, 0)
    if call("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "i32,buf->b", player, targetBuffer)
        or (call("PLAYER::IS_PLAYER_TARGETTING_ANYTHING", "i32->b", player)
            and call("PLAYER::GET_PLAYER_TARGET_ENTITY", "i32,buf->b", player, targetBuffer)) then
        local entity = buffer.tostring(targetBuffer)
        if Helpers.entity_exists(entity) then return entity end
    end
    return nil
end

local function parked(car)
    return Helpers.entity_exists(car) and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", car)
        and not call("ENTITY::IS_ENTITY_DEAD", "h->b", car)
        and call("ENTITY::GET_ENTITY_SPEED", "h->f32", car) < 0.3
end

local function eligible(ped, player, x, y, z, radius, allowVehicle: boolean?, prepared: any?)
    return ped ~= nil and ped ~= player
        and call("ENTITY::IS_ENTITY_A_PED", "h->b", ped)
        and call("PED::IS_PED_HUMAN", "h->b", ped)
        and not call("PED::IS_PED_A_PLAYER", "h->b", ped)
        and not call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", ped)
        and not call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
        and call("ENTITY::IS_ENTITY_VISIBLE", "h->b", ped)
        and (not call("TASK::IS_PED_CUFFED", "h->b", ped)
            or (prepared and prepared.ped==ped and prepared.owner==player and prepared.rising and prepared.boundArms))
        and (allowVehicle or not riding(ped)) and closeTo(ped, x, y, z, radius)
end

-- Keep watching for a short time after loss of aim as the target falls.
local watched = {}
local aimDelay = 0
local function watchStun(dt)
    aimDelay -= dt
    if aimDelay > 0 then return end
    local elapsed = 0.05-aimDelay
    aimDelay = 0.05
    local player = Helpers.player_ped()
    if not player then table.clear(watched); return end
    if vise.input.is_key_down(0x02) or vise.input.is_key_down(0x01)
        or (vise.input.pad_is_down and vise.input.pad_is_down("LT")) then
        local target = aimedAt()
        if target and target ~= player and not custody[target] and call("ENTITY::IS_ENTITY_A_PED", "h->b",target)
            and not call("PED::IS_PED_A_PLAYER", "h->b",target)
            and call("PED::IS_PED_HUMAN","h->b",target)
            and not call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",target) then
            local w = watched[target] or {}
            w.life = math.max(w.life or 0,1.6)
            watched[target] = w
        end
    end
    for ped,w in watched do
        w.life -= elapsed
        if custody[ped] or w.life <= 0 or player == ped or not Helpers.entity_exists(ped)
            or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)
            or call("PED::IS_PED_A_PLAYER","h->b",ped)
            or call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",ped) then
            watched[ped] = nil
            continue
        end
        local stunned = call("PED::IS_PED_BEING_STUNNED","h,i32->b",ped,0)
        if stunned and not w.stunned then
            w.window, w.life, w.attempts = 6, 6, 0
        end
        w.stunned = stunned
        w.window = (w.window or 0) - elapsed
        if w.window <= 0 then continue end
        w.retry = (w.retry or 0) - elapsed
        if w.retry > 0 or w.attempts >= 3 then continue end
        w.retry = 0.18
        if not call("WEAPON::IS_PED_ARMED","h,i32->b",ped,7) then continue end
        local weapon = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX","h,i32->h",ped,0)
        if not Helpers.entity_exists(weapon) or isCuffObject(weapon) then continue end
        w.attempts += 1
        local item = call("WEAPON::MAKE_PED_DROP_WEAPON","h,b,i32,b,b->h",ped,true,0,false,false)
        if Helpers.entity_exists(item) then
            w.window = 0
            vise.log("[Handcuffs] Stun weapon dropped.")
        end
    end
end

local function canOrderStop(target, player, x, y, z)
    local state = target and custody[target]
    if state then
        return state.owner == player and state.mode == "ground"
            and closeTo(target, x, y, z, STOP_RANGE)
    end
    return eligible(target, player, x, y, z, STOP_RANGE)
end

local DISABLE_MELEE = 25

local function preventResistance(state)
    if not call("PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h->b", state.ped) then
        state.blockedEvents = true
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", state.ped, true)
    end
    if not call("PED::GET_PED_CONFIG_FLAG", "h,i32->b", state.ped, DISABLE_MELEE) then
        state.disabledMelee = true
        call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", state.ped, DISABLE_MELEE, true)
    end
    return call("PED::GET_PED_CONFIG_FLAG", "h,i32->b", state.ped, DISABLE_MELEE)
        and call("PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h->b", state.ped)
end

local function allowAmbient(ped,allow)
    call("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS","h,b->",ped,allow)
    call("PED::SET_PED_CAN_PLAY_AMBIENT_BASE_ANIMS","h,b->",ped,allow)
    call("PED::SET_PED_CAN_PLAY_GESTURE_ANIMS","h,b,i32->",ped,allow,0)
end

-- 1.0.2.1 ePedScriptConfigFlags. Only the cuffed actor loses the
-- door reach. The driver's controls and the player's exterior IK stay live.
local function restrainDoorArms(state)
    local ped=state.ped
    local reach=call("PED::GET_PED_CONFIG_FLAG","h,i32->b",ped,13) -- PCF_OpenDoorArmIK
    local leave=call("PED::GET_PED_CONFIG_FLAG","h,i32->b",ped,546) -- PCF_DontCloseVehicleDoor
    if not state.doorFlags then state.doorFlags={reach=reach,leave=leave} end
    if reach then call("PED::SET_PED_CONFIG_FLAG","h,i32,b->",ped,13,false) end
    if not leave then call("PED::SET_PED_CONFIG_FLAG","h,i32,b->",ped,546,true) end
end

-- Leave the arm solver available to both explicit wrist targets.
local function prepareVehiclePose(state)
    local ped = state.ped
    restrainDoorArms(state)
    allowAmbient(ped,false)
    call("TASK::CLEAR_PED_SECONDARY_TASK","h->",ped)
    call("PED::SET_PED_CAN_ARM_IK","h,b->",ped,true)
    state.armPhase = nil
end

-- These limits belong only to the on-foot escort. The trunk has its own
-- movement restriction, and a released pedestrian must be free to run.
local function clearEscortWalk(state)
    if not state.walkLimited then return end
    if state.walkFloor and Helpers.entity_exists(state.ped) then
        call("PED::_CLEAR_PED_MIN_MOVE_BLEND_RATIO","h->",state.ped)
    end
    state.walkLimited,state.walkRate,state.walkFloor,state.appliedCap=nil,nil,nil,nil
    if not Helpers.entity_exists(state.ped) then return end
    call("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO","h->",state.ped)
    call("PED::_CLEAR_PED_MOVE_RATE_OVERRIDE","h->",state.ped)
end


local function restoreSuspect(state)
    clearEscortWalk(state)
    local flags=state.doorFlags
    if flags and Helpers.entity_exists(state.ped) then
        call("PED::SET_PED_CONFIG_FLAG","h,i32,b->",state.ped,13,flags.reach)
        call("PED::SET_PED_CONFIG_FLAG","h,i32,b->",state.ped,546,flags.leave)
        state.doorFlags=nil
    end
    if state.noAmbient and Helpers.entity_exists(state.ped) then
        allowAmbient(state.ped,true)
        state.noAmbient = nil
    end
    if state.disabledMelee and Helpers.entity_exists(state.ped) then
        call("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", state.ped, DISABLE_MELEE, false)
        state.disabledMelee = nil
    end
    if state.blockedEvents and Helpers.entity_exists(state.ped) then
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", state.ped, false)
        state.blockedEvents = nil
    end
end

local function resisting(state)
    return call("PED::IS_PED_FLEEING", "h->b", state.ped)
        or (Helpers.entity_exists(state.owner)
            and call("PED::IS_PED_IN_COMBAT", "h,h->b", state.ped, state.owner))
end

local Arrest = {rises={}}

function Arrest.stopClip(ped,dict,clip,blend: number?)
    if clip and Helpers.entity_exists(ped) then pcall(vise.anim.stop,ped,dict,clip,blend or 0.12) end
end

function Arrest.releaseHands(s)
    if call("PED::IS_PED_RAGDOLL","h->b",s.ped) or call("PED::GET_PED_IS_BEING_GRAPPLED","h->b",s.ped) then return end
    if not s.handDict then return end
    Arrest.stopClip(s.ped,s.handDict,s.handClip)
    pcall(vise.anim.release_dict,s.handDict)
    s.handDict,s.handClip=nil,nil
end

function Arrest.play(ped,dict,clip,loop,rate: number?,hold: boolean?,entryBlend: number?)
    local result=vise.anim.play(ped,dict,clip,{loop=loop,rate=rate or 1,blend_in=entryBlend or .13,blend_out=if clip=="front_to_default" then .42 else .13,hold_last_frame=hold==true or clip=="front_to_default",timeout=1})
    return result and (result.status=="playing" or result.status=="queued")
end

-- TASK_HANDS_UP remains the fallback if this build cannot stream the pose.
function Arrest.hands(s,dt)
    if not vise.anim or s.noPose or not s.ordered then return end
    if not s.handDict then
        local sex=if call("PED::IS_PED_MALE","h->b",s.ped) then "male" else "female"
        local dict="gameplay@locomotion@"..sex.."_type@arrest@handsup@unarmed@normal"
        if not vise.anim.dict_exists(dict) then s.noPose=true;return end
        vise.anim.request_dict(dict)
        s.handDict,s.poseTime=dict,0
    end
    s.poseTime+=dt
    if not vise.anim.has_dict_loaded(s.handDict) then
        if s.poseTime>2 then s.noPose=true;Arrest.releaseHands(s) end
        return
    end
    if not s.handClip or (s.handClip=="intro" and s.poseTime>=2.60) then
        local clip=if s.handClip then "loop" else "intro"
        if not Arrest.play(s.ped,s.handDict,clip,clip=="loop") then
            s.noPose=true;Arrest.releaseHands(s);return
        end
        s.handClip,s.poseTime=clip,0
    end
end


local function endStop()
    local state = stopped
    stopped = nil
    if state then Arrest.releaseBrake(state);Arrest.releaseHands(state);restoreSuspect(state) end
end

-- IS_PED_IN_ANY_VEHICLE with includeEntering also reports a queued
-- return to the driver's seat. Interrupt only that original car's task,
-- before the driver is inside and before either arrest clip is playing.
function Arrest.onFoot(ped,owner,x,y,z,range)
    if not eligible(ped,owner,x,y,z,range,true) then return false end
    local entering=riding(ped)
    local s=stopped
    if not s or not s.returnCar or s.ped~=ped or s.owner~=owner then return not entering end
    local car=call("PED::GET_VEHICLE_PED_IS_ENTERING","h,b->h",ped,false)
    if entering and not Helpers.entity_exists(car) then
        car=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
    end
    if car~=s.returnCar or not Helpers.entity_exists(car) then
        s.interrupting=nil
        return not entering
    end
    if call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)
        or call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",ped)
        or call("AITRANSPORT::IS_PED_EXITING_TRANSPORT","h,h->b",ped,car)
        or call("PED::IS_PED_RAGDOLL","h->b",ped)
        or call("PED::GET_PED_IS_BEING_GRAPPLED","h->b",ped) then return false end
    if not s.interrupting then
        s.interrupting,s.ordered=true,false
        Arrest.releaseHands(s)
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",ped,false,false)
        call("PED::RESET_PED_LAST_VEHICLE","h->",ped)
        call("TASK::TASK_STAND_STILL","h,i32->",ped,4200)
        vise.log("[Handcuffs] Stopped return to original vehicle.")
    end
    return true
end

local function refreshStop(state)
    if not Helpers.entity_exists(state.ped) or Helpers.player_ped() ~= state.owner
        or not Helpers.entity_exists(state.owner) then return endStop() end
    local ok, x, y, z = Helpers.entity_coords(state.owner)
    if not ok or call("ENTITY::IS_ENTITY_DEAD", "h->b", state.owner)
        or not Arrest.onFoot(state.ped,state.owner,x,y,z,state.range or STOP_RANGE) then return endStop() end
    if call("PED::IS_PED_RAGDOLL", "h->b", state.ped)
        or call("PED::GET_PED_IS_BEING_GRAPPLED", "h->b", state.ped) then return end
    if not preventResistance(state) then return endStop() end
    if resisting(state) then
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", state.ped, false, false)
    elseif state.ordered then
        return
    end
    state.ordered = true
    call("TASK::TASK_HANDS_UP", "h,i32,h,i32,i32->", state.ped,
        math.max(1, math.floor(state.remaining * 1000)), state.owner, -1, 0)
end

function Arrest.releaseBrake(s)
    if s.braking and Helpers.entity_exists(s.car) then
        pcall(call,"VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT","h->",s.car)
    end
    s.braking=nil
end

function Arrest.traffic(target,player,x,y,z,preview)
    if not target or not Helpers.entity_exists(target) then return false end
    local car=target
    if call("ENTITY::IS_ENTITY_A_PED","h->b",target) then
        if not riding(target) then return false end
        car=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",target,false)
    end
    if not Helpers.entity_exists(car) or not call("ENTITY::IS_ENTITY_A_VEHICLE","h->b",car)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",car) or call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",car)
        or not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",call("ENTITY::GET_ENTITY_MODEL","h->u64",car)) then return false end
    local driver=call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",car,-1)
    local ped=if target==car then driver else target
    if not Helpers.entity_exists(driver) or not eligible(driver,player,x,y,z,STOP_RANGE,true)
        or not eligible(ped,player,x,y,z,STOP_RANGE,true) or custody[ped] or custody[driver] then return false end
    if preview then return true end
    if stopped and stopped.car==car and stopped.ped==ped and stopped.owner==player then return true end
    endStop()
    local s={owner=player,ped=ped,driver=driver,car=car,remaining=12,check=0}
    stopped=s
    if not preventResistance(s) then endStop();return false end
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",car)
    if speed>.25 then
        call("VEHICLE::BRING_VEHICLE_TO_HALT","h,f32,i32,b,b->",car,math.clamp(speed*.65,1,18),5000,false,false)
        s.braking=true
    end
    return true
end

function Arrest.trafficTick(s)
    local p,h,car=s.owner,s.ped,s.car
    if Helpers.player_ped()~=p or not Helpers.entity_exists(p) or not Helpers.entity_exists(h)
        or not Helpers.entity_exists(car) or riding(p) or call("ENTITY::IS_ENTITY_DEAD","h->b",p)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",car) then return endStop() end
    local ok,x,y,z=Helpers.entity_coords(p)
    if not ok or not eligible(h,p,x,y,z,35,true) then return endStop() end
    if not riding(h) then
        if not call("PED::IS_PED_ON_FOOT","h->b",h)
            or call("AITRANSPORT::IS_PED_EXITING_TRANSPORT","h,h->b",h,car) then return end
        Arrest.releaseBrake(s)
        if h==s.driver then
            s.returnCar=car
            call("PED::RESET_PED_LAST_VEHICLE","h->",h)
            vise.log("[Handcuffs] Driver on foot, traffic stop active.")
        end
        s.car,s.remaining,s.range,s.check=nil,15,35,0
        refreshStop(s)
        return
    end
    if call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",h,false)~=car then return endStop() end
    if s.leaving then return end
    if call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",car,-1)~=s.driver then return endStop() end
    if parked(car) then
        call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",h,0,0)
        s.leaving=true
    end
end


local function updateStopped(dt)
    local target = stopped
    if not target then return end
    target.remaining -= dt
    if target.remaining <= 0 then return endStop() end
    target.check -= dt
    if target.check > 0 then return end
    target.check = 0.15
    if target.car then return Arrest.trafficTick(target) end
    refreshStop(target)
end

local HandcuffsDoor={}

-- A follow task can stop short even when the call succeeded. For short,
-- unobstructed corrections the relative task takes a plain offset vector
-- on 1.0.2.1, unlike the packed world-coordinate task.
function HandcuffsDoor.stepRelative(ped,anchor,x,y,z,seconds)
    return pcall(call,"TASK::TASK_GO_STRAIGHT_TO_COORD_RELATIVE_TO_ENTITY","h,h,v3,f32,i32,i32->",
        ped,anchor,x,y,z,1.15,math.floor(seconds*1000),0)
end

local FOLLOW_DISTANCE = 2.5
local FOLLOW_LIMIT = FOLLOW_DISTANCE+1.4
local ORDER_RANGE = 10

local function isAiming()
    return vise.input.is_key_down(0x02) or (vise.input.pad_is_down and vise.input.pad_is_down("LT"))
        or call("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", call("PLAYER::GET_PLAYER_INDEX", "->i32"))
end

-- Use the player as a moving destination from every direction. A rear
-- offset rotates around the player in a corner and makes the path longer.
local function pauseEscort(state)
    if not state.aimHold then
        call("TASK::TASK_STAND_STILL", "h,i32->", state.ped, -1)
        state.aimHold=true
    end
    clearEscortWalk(state)
    state.track=nil
end

local function followPartner(state,dt)
    local owner,ped=state.owner,state.ped
    local ok,x,y,z=Helpers.entity_coords(owner)
    local found,a,b,c=Helpers.entity_coords(ped)
    if not ok or not found then return end
    local gap=math.sqrt((x-a)^2+(y-b)^2+(z-c)^2)
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",owner)
    local track=state.track
    if not track then
        track={age=0,px=a,py=b,ox=x,oy=y,gap=gap,delay=0}
        state.track=track
    end
    local actual=call("ENTITY::GET_ENTITY_SPEED","h->f32",ped)
    local moving=speed>0.35
    local aim=isAiming()
    -- A short, navigated step away lets a newly cuffed follower make room.
    -- Stop on reaching the minimum. Do not retry every tick against a wall.
    state.spaceDelay=math.max(0,(state.spaceDelay or 0)-dt)
    if state.spacing then
        state.spacing-=dt
        if gap<FOLLOW_DISTANCE and not moving and state.spacing>0 then return end
        state.spacing=nil
        pauseEscort(state)
    end
    if not moving and gap<FOLLOW_DISTANCE and state.spaceDelay<=0 and math.abs(c-z)<.7 then
        local u,v=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",owner,a,b,c)
        local len=math.sqrt(u*u+v*v)
        if len<.01 then u,v,len=0,-1,1 end
        local scale=(FOLLOW_DISTANCE+.18)/len
        clearEscortWalk(state)
        state.track,state.aimHold=nil,nil
        state.spacing,state.spaceDelay=2.2,4.0
        call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY","h,h,v3,f32,i32,f32,b,b,b,b,b->",
            ped,owner,u*scale,v*scale,0,1.0,2200,.10,true,true,true,false,false)
        return
    end
    local brake=FOLLOW_DISTANCE+(if state.aimHold then .40 else math.clamp(actual*.13,.09,.32))
    if ((aim or not moving) and gap<=brake) or gap<=FOLLOW_DISTANCE then
        return pauseEscort(state)
    end

    -- Anticipate one stride. The walking limit must allow a little more
    -- speed than the player can sustain, otherwise lost ground accumulates.
    local predicted=gap+math.max(0,speed-actual)*0.32
    local catch=math.clamp((predicted-FOLLOW_DISTANCE)/(FOLLOW_LIMIT-FOLLOW_DISTANCE),0,1)
    local target=math.clamp(math.min(speed,2.50)+0.85*(gap-FOLLOW_DISTANCE),1.35,2.78)
    local stride=math.clamp(1.02+0.26*(target-1.35)+0.14*(target-actual),0.94,1.46)
    local rate=state.walkRate or 1.24
    state.walkRate=rate+math.clamp(stride-rate,-1.2*dt,1.6*dt)

    -- Some pedestrians start jogging earlier. Remember a lower ceiling
    -- for that actor for the rest of the escort.
    local cap=state.walkCap or 1.90
    if state.walkLimited and cap>1.46 and call("TASK::IS_PED_RUNNING","h->b",ped) then
        cap=math.max(1.46,cap-0.12)
        state.walkCap=cap
    end
    if state.appliedCap~=cap then
        if state.walkFloor then
            call("PED::_CLEAR_PED_MIN_MOVE_BLEND_RATIO","h->",ped)
            state.walkFloor=nil
        end
        call("PED::SET_PED_MAX_MOVE_BLEND_RATIO","h,f32->",ped,cap)
        state.walkLimited,state.appliedCap=true,cap
    end
    -- Speed alone cannot detect an NPC walking away at full pace.
    -- Compare each displacement with the current line to the player.
    local dx,dy=x-a,y-b
    local vx,vy=a-track.px,b-track.py
    local ox,oy=x-track.ox,y-track.oy
    local step=math.sqrt(vx*vx+vy*vy)
    local away=step>0.004 and vx*dx+vy*dy<0.45*step*gap
    local growing=gap>track.gap+0.01
    track.px,track.py,track.ox,track.oy,track.gap=a,b,x,y,gap
    track.age+=dt
    track.delay=math.max(0,track.delay-dt)
    local drifting=gap>FOLLOW_DISTANCE+.25 and (away or (growing and predicted>=FOLLOW_DISTANCE+1))
    track.lost=if drifting then (track.lost or 0)+dt else 0
    local lower=0
    if away then
        lower=0
    elseif moving and not aim and gap>FOLLOW_DISTANCE+.2 then
        lower=math.clamp(speed*0.75+0.38*catch,0,cap)
    elseif gap>FOLLOW_LIMIT then
        lower=math.min(1.58,cap)
    end
    if lower>0.15 then
        call("PED::SET_PED_MIN_MOVE_BLEND_RATIO","h,f32->",ped,lower)
        state.walkFloor=true
    elseif state.walkFloor then
        call("PED::_CLEAR_PED_MIN_MOVE_BLEND_RATIO","h->",ped)
        state.walkFloor=nil
    end
    if track.sent then
        local turn=track.lost>=0.10 and track.age>=0.24
        local stuck=gap>FOLLOW_DISTANCE+.4 and actual<0.35 and track.age>=0.55
        local resume=track.direct and (track.age>=0.48 or gap<FOLLOW_DISTANCE+.3 or not moving)
        if not (turn or stuck or resume) then return end
        -- Take a short step toward the current position when a corner
        -- sends the follower the wrong way. Return to pathfinding if
        -- blocked. Never reset a route that is making progress.
        if turn and not track.direct and track.delay==0 and moving and not aim
            and math.abs(c-z)<0.6 and gap>FOLLOW_LIMIT and gap<8 and actual>0.35 then
            local lead=math.min(0.20/math.max(dt,0.01),0.50/math.max(0.001,math.sqrt(ox*ox+oy*oy)))
            local tx,ty=x+lead*ox,y+lead*oy
            local okStep=HandcuffsDoor.walkTo(ped,owner,tx,ty,z,1.10,cap)
            if okStep then
                track.age,track.lost,track.delay,track.direct=0,0,0.90,true
                return
            end
        end
    end

    -- Let the native navigator choose a path around obstructions. Stop
    -- independently of the player's heading, even when aiming back.
    call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY","h,h,v3,f32,i32,f32,b,b,b,b,b->",
        ped,owner,0,0,0,cap,-1,FOLLOW_DISTANCE,true,true,true,false,false)
    state.aimHold=nil
    track.sent,track.direct,track.age,track.lost=true,false,0,0
end


local function orderCustodyMovement(state, escorting)
    state.escorting = escorting
    state.spacing,state.spaceDelay=nil,nil
    state.aimHold=nil
    state.track=nil
    if escorting then
        followPartner(state,0)
    else
        clearEscortWalk(state)
        state.walkCap=nil
        call("TASK::TASK_STAND_STILL", "h,i32->", state.ped, -1)
    end
end

local function requestFollow(state)
    if state.escorting then return orderCustodyMovement(state,false) end
    state.walkCap=nil
    orderCustodyMovement(state,true)
end

local function checkEscort(state, dt)
    if not state.escorting then return end
    if Helpers.player_ped() ~= state.owner or not Helpers.entity_exists(state.owner)
        or call("ENTITY::IS_ENTITY_DEAD", "h->b", state.owner) or riding(state.owner) then
        return orderCustodyMovement(state, false)
    end
    if call("PED::IS_PED_RAGDOLL","h->b",state.ped) then return end
    followPartner(state,dt)
end


local function backPose(state)
    if state.boot and state.boot.lying then return end
    local ped = state.ped
    local cuffed=call("TASK::IS_PED_CUFFED","h->b",ped)
    -- The setting and the task are separate. Enable it once on foot,
    -- after any stun, and pair it with the inverse before uncuffing.
    if state.mode=="ground" and state.boundArms==nil and not riding(ped)
        and not call("PED::IS_PED_RAGDOLL","h->b",ped) then
        local ok,err=pcall(call,"PED::SET_ENABLE_HANDCUFFS","h,b,b->",ped,true,false)
        state.boundArms=ok
        if not ok then vise.log("[Handcuffs] Arm restraint unavailable: "..tostring(err)) end
    end
    if not cuffed then
        if (state.cuffRetry or 0)>0 then return end
        state.cuffRetry = 0.6
        state.nativeCuffs = true
        call("TASK::_CUFF_PED","h->",ped)
    else
        state.cuffRetry = nil
    end
end

local function clearBackPose(state,keepArms: boolean?)
    if state.boundArms and not keepArms then
        local ok,err=pcall(call,"PED::SET_ENABLE_HANDCUFFS","h,b,b->",state.ped,false,false)
        if not ok then vise.log("[Handcuffs] Arm release failed: "..tostring(err)) end
        state.boundArms=nil
    end
    if not state.nativeCuffs then return end
    state.nativeCuffs,state.cuffRetry=nil,nil
    call("TASK::UNCUFF_PED","h->",state.ped)
end

local function keepInCustody(state)
    local ped = state.ped
    if call("PED::IS_PED_RAGDOLL", "h->b", ped) then
        state.needsCustodyOrder = true
        return
    end
    local fleeing = resisting(state)
    local blend=state.prop and state.prop.settleFrom
    if blend and state.prop.footPin and blend.time<.38 and not state.escorting and not fleeing then return end
    if not fleeing and not state.needsCustodyOrder then return end
    state.needsCustodyOrder = nil
    if fleeing then call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false) end
    backPose(state)
    orderCustodyMovement(state, state.escorting)
end

local function emptyHands(state,initial)
    local ped = state.ped
    local left = call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND","h->h",ped)
    local right = call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND","h->h",ped)
    local gun = call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX","h,i32->h",ped,0)
    local dropped = false
    if Helpers.entity_exists(gun) and gun ~= state.lastGun and not isCuffObject(gun)
        and call("WEAPON::IS_PED_ARMED","h,i32->b",ped,7) then
        local pickup = call("WEAPON::MAKE_PED_DROP_WEAPON","h,b,i32,b,b->h",ped,true,0,false,false)
        if Helpers.entity_exists(pickup) then
            state.lastGun,dropped = gun,true
        end
    end
    for _,obj in {left,right} do
        if not obj or obj == gun or obj == ped or obj == state.owner
            or not Helpers.entity_exists(obj) or isCuffObject(obj) or not call("ENTITY::IS_ENTITY_AN_OBJECT","h->b",obj)
            or not call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",obj,ped) then continue end
        call("ENTITY::DETACH_ENTITY","h,b,b->",obj,true,true)
        if Helpers.entity_exists(obj) and not call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",obj,ped) then
            call("ENTITY::SET_ENTITY_DYNAMIC","h,b->",obj,true)
            call("ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",obj,true,true,true)
            call("PHYSICS::ACTIVATE_PHYSICS","h->",obj)
            dropped = true
        end
    end
    if initial or dropped then call("TASK::CLEAR_PED_SECONDARY_TASK","h->",ped) end
    if dropped then vise.log("[Handcuffs] Released held item.") end
end

-- Keep the original ambient ped for the lifetime of custody. Never take
-- another script's entity or release its claim on a pedestrian.
function Arrest.retain(state)
    local ped=state.ped
    if call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",ped) then return end
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY","h,b,b->",ped,true,false)
    state.retained=call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",ped)
end

function Arrest.releasePed(state)
    if not state.retained or not Helpers.entity_exists(state.ped) then return end
    if not call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","h->b",state.ped) then return end
    local ref=buffer.create(16)
    buffer.writestring(ref,0,state.ped,16)
    call("ENTITY::SET_PED_AS_NO_LONGER_NEEDED","buf->",ref)
    state.retained=nil
end

local function cuff(ped, player, x, y, z, prepared)
    if custody[ped] or not eligible(ped, player, x, y, z, 3,false,prepared)
        or call("PED::GET_PED_IS_BEING_GRAPPLED", "h->b", ped) then return end
    local state = prepared or {ped=ped,owner=player,mode="ground",awaitWrists=true}
    if state.pronePair and state.prop and state.prop.spine then
        -- Reuse the same visible object, fitting its walking anchors once standing.
        local p=state.prop
        if p.locked and p.obj and p.wearerObject==p.obj and p.contacts then
            local blend={time=0,pin=p.locked}
            for arm=3,4 do
                local contact=p.contacts[arm]
                if contact and contact.hand>=0 then
                    local a,b,c=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,contact.hand)
                    a,b,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",p.obj,a,b,c)
                    local x=if arm==3 then -.077 else .0782
                    blend[arm]={x+math.clamp(a-x,-.018,.018),math.clamp(b,-.018,.018),math.clamp(c,-.022,.022)}
                end
            end
            p.settleFrom=blend
        else
            p.locked=nil
        end
        state.adjustIn=0
    end
    state.pronePair,state.preparingPair,state.rising=nil,nil,nil
    state.needsCustodyOrder,state.escorting=true,false
    if stopped and stopped.ped == ped and stopped.owner == player then
        state.disabledMelee, state.blockedEvents = stopped.disabledMelee, stopped.blockedEvents
        stopped = nil
    elseif not (prepared and prepared.detached) then
        endStop()
    end
    selectPassenger(state)
    custody[ped] = state
    state.reply={kind="ground",left=5}
    if not pcall(Arrest.retain,state) or not state.retained then
        vise.log("[Handcuffs] Ped retention not confirmed.")
    end
    watched[ped] = nil
    preventResistance(state)
    state.noAmbient = true
    restrainDoorArms(state)
    allowAmbient(ped,false)
    emptyHands(state,not state.detached)
    if not state.detached and not call("PED::IS_PED_RAGDOLL","h->b",ped) then
        call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, false)
    end
    backPose(state)
    if state.prop and state.prop.settleFrom then
        footPose.settle(state,0)
    else
        keepInCustody(state)
    end
    vise.log("[Handcuffs] Rear restraint started.")
end

-- Only the player's normal interaction moves the lid.
-- On this build the damage flag can be true on a fully swung,
-- attached door. Only a broken hinge makes the door unusable.
local function doorBroken(car,hinge)
    return call("VEHICLE::_IS_VEHICLE_DOOR_BROKEN","h,i32->b",car,hinge)
end

local function bootOpen(car)
    return call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", car, BOOT_DOOR) >= 0.32
        or call("VEHICLE::IS_VEHICLE_DOOR_FULLY_OPEN", "h,i32->b", car, BOOT_DOOR)
end

local function localPoint(car, entity): (number?, number, number)
    local ok, x, y, z = Helpers.entity_coords(entity)
    if not ok then return nil, 0, 0 end
    return call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, x, y, z)
end

-- These two fixed sockets are on the body, independent of the moving lid.
local function bootMarker(car, hash)
    local index = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", car, hash)
    if index < 0 then return end
    local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, index)
    local a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, x,y,z)
    if math.abs(a) < 0.65 and b < -0.65 and b > -6 and math.abs(c) < 1.8 then
        return {x=a, y=b, z=c}
    end
end

-- Measured from the game's occupied trunk, in metres relative to
-- body_storage. The animation root sits on that marker but the pelvis
-- sits much farther forward. Scale the depth for shorter compartments.
local function bootReference(slot,cargo,half)
    if not slot then return nil end
    local depth=if cargo then math.clamp((cargo.y-slot.y)/0.541,0.63,1.12) else 0.82
    local width=math.min(1,half/0.65)
    local function point(x,y,z)
        return {x=slot.x+x*width,y=slot.y+y*depth,z=slot.z+z}
    end
    return {
        hip=point(0.008,0.493,0.132), head=point(0.404,0.186,0.104),
        knees={point(-0.361,0.127,0.035),point(-0.324,0.141,0.138)},
        feet={point(-0.276,0.518,0.065),point(-0.340,0.542,0.147)}
    }
end

local function bootSpace(car, owner)
    local lid = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", car, BOOT_BONE)
    if lid < 0 or doorBroken(car,BOOT_DOOR) then return end
    local slot = bootMarker(car, 0x113A9055) -- body_storage
    local cargo = bootMarker(car, 0x1B5FBC3C) -- cargo_volume
    local center,size = modelBounds(call("ENTITY::GET_ENTITY_MODEL", "h->u64", car))
    local rear, half = nil, 0.69
    if center and size[2] > 2.5 and size[2] < 11 then
        local back = center[2] - size[2]/2
        if back < -0.8 and back > -6 then rear = back + 0.12 end
        half = math.clamp(size[1]*0.5-0.31, 0.57, 0.80)
    end
    -- Use the bumper only to plan the approach. Its pivot may be on
    -- a fender, well above the actual floor or in front of the cargo bay.
    if not rear then
        if slot or cargo then
            rear = if slot then slot.y-0.32 else cargo.y-0.65
        else
            local bumper = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", car, 0x8D48FD33)
            local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, if bumper >= 0 then bumper else lid)
            local _, by = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, x,y,z)
            rear = by
        end
    end
    if not rear or rear > -0.8 or rear < -6 then return end
    local px = localPoint(car, owner)
    if not px then return end
    local anchor = slot or cargo
    local cx = if anchor then anchor.x else 0
    local floor = if anchor then anchor.z else 0.04
    local cy = if slot then slot.y + math.clamp(if cargo then (cargo.y-slot.y)*0.55 else 0.18, 0.10, 0.26)
        elseif cargo then cargo.y-0.08 else rear+0.58
    local ref = bootReference(slot,cargo,half)
    local level = floor-0.025
    vise.log(string.format("[Handcuffs] Cargo %s at %.2f %.2f %.2f, half width %.2f",
        if slot then "body_storage" elseif cargo then "cargo_volume" else "estimated", cx,cy,level,half))
    return {rear=rear, level=level, side=if px > 0 then -0.65 else 0.65,
        cx=cx, cy=cy, floor=floor, half=half, x=cx-0.025, y=if ref then ref.hip.y+0.025 else cy+0.18, yaw=math.pi-0.18,
        settle=0, checks=0, ref=ref, slot=slot, cargo=cargo}
end

local function nearbyOwner(state)
    local owner = state.owner
    if Helpers.player_ped() ~= owner or not Helpers.entity_exists(owner) or riding(owner)
        or call("ENTITY::IS_ENTITY_DEAD", "h->b", owner) then return false end
    local ok,x,y,z = Helpers.entity_coords(state.car)
    return ok and closeTo(owner,x,y,z,9)
end

local function attached(state)
    return Helpers.entity_exists(state.car)
        and call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", state.ped, state.car)
end

-- Only remember objects whose visibility this interaction changed.
-- Equipped props may be created or made visible again while the lid is shut.
local function setCovered(state, cover)
    local b,ped = state.boot,state.ped
    if not cover then
        if not b.concealed then return end
        if b.propsMasked and Helpers.entity_exists(ped) then
            call("PED::_RESET_ALL_PED_PROPS_VISIBILITY","h->",ped)
            b.propsMasked = nil
        end
        if b.hiddenPed and Helpers.entity_exists(ped) then
            call("ENTITY::SET_ENTITY_VISIBLE","h,b->",ped,true)
        end
        for obj in b.hiddenItems do
            if Helpers.entity_exists(obj) then call("ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,true) end
        end
        b.hiddenItems,b.hiddenPed,b.concealed = nil,nil,nil
        vise.log("[Handcuffs] Trunk visible.")
        return
    end
    if not b.concealed then
        b.hiddenItems,b.concealed,b.scanIn = {},true,0
        vise.log("[Handcuffs] Trunk covered.")
    end
    local ring = state.prop and state.prop.obj
    local function hideItem(obj)
        if not obj or obj == ped or obj == state.owner or obj == state.car
            or not Helpers.entity_exists(obj) then return end
        if obj ~= ring and (not call("ENTITY::IS_ENTITY_AN_OBJECT","h->b",obj)
            or not call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",obj,ped)) then return end
        if call("ENTITY::IS_ENTITY_VISIBLE","h->b",obj) then
            b.hiddenItems[obj] = true
            call("ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,false)
        end
    end
    for obj in b.hiddenItems do
        if not Helpers.entity_exists(obj) then
            b.hiddenItems[obj] = nil
        elseif obj ~= ring and not call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",obj,ped) then
            call("ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,true)
            b.hiddenItems[obj] = nil
        else
            hideItem(obj)
        end
    end
    if ring and not b.hiddenItems[ring] then hideItem(ring) end
    if not b.scanIn or b.scanIn <= 0 then
        b.scanIn = 0.12
        hideItem(call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND","h->h",ped))
        hideItem(call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND","h->h",ped))
        hideItem(call("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX","h,i32->h",ped,0))
    end
    if not b.propsMasked then
        call("PED::_REQUEST_PED_ALL_PROPS_VISIBILITY","h,b->",ped,false)
        b.propsMasked = true
    end
    if call("ENTITY::IS_ENTITY_VISIBLE","h->b",ped) then
        b.hiddenPed = true
        call("ENTITY::SET_ENTITY_VISIBLE","h,b->",ped,false)
    end
end

-- Only hide visible objects attached directly to the car, inside the
-- cargo floor footprint. Keep inventory and loose pickups untouched.
local function onCargoFloor(state,obj)
    local b,car=state.boot,state.car
    if obj==state.ped or obj==state.owner or obj==car or not Helpers.entity_exists(obj)
        or not call("ENTITY::IS_ENTITY_AN_OBJECT","h->b",obj)
        or not call("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","h,h->b",obj,car) then return false end
    local ok,x,y,z=Helpers.entity_coords(obj,false)
    if not ok then return false end
    local a,d,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",car,x,y,z)
    return math.abs(a-b.cx)<b.half and math.abs(d-b.cy)<0.48 and c>=b.floor-0.09 and c<=b.floor+0.38
end

local function restoreCargo(b)
    if not b or not b.hiddenCargo then return end
    for obj,model in b.hiddenCargo do
        if Helpers.entity_exists(obj) and call("ENTITY::GET_ENTITY_MODEL","h->u64",obj)==model then
            pcall(call,"ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,true)
        end
    end
    b.hiddenCargo=nil
end

local function scanCargo(state)
    local b,car=state.boot,state.car
    local x,y,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",car,b.cx,b.cy,b.floor+0.15)
    local set=call("ITEMSETS::CREATE_ITEMSET","b->i32",true)
    if not call("ITEMSETS::IS_ITEMSET_VALID","i32->b",set) then return end
    local ok,err=pcall(function()
        call("ENTITY::_GET_ENTITIES_NEAR_POINT","v3,f32,i32,i32->i32",x,y,z,1.05,set,3)
        local size=call("ITEMSETS::GET_ITEMSET_SIZE","i32->i32",set)
        for i=0,math.min(31,size-1) do
            local item=call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET","i32,i32->i32",i,set)
            local obj=call("MISC::_GET_OBJECT_FROM_INDEXED_ITEM","i32->h",item)
            if onCargoFloor(state,obj) and call("ENTITY::IS_ENTITY_VISIBLE","h->b",obj) then
                local model=call("ENTITY::GET_ENTITY_MODEL","h->u64",obj)
                if model and not b.hiddenCargo[obj] then
                    b.hiddenCargo[obj]=model
                    call("ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,false)
                    vise.log("[Handcuffs] Covered trunk item "..tostring(model))
                end
            end
        end
    end)
    call("ITEMSETS::DESTROY_ITEMSET","i32->",set)
    if not ok then error(err) end
end

local function clearCargoSpace(state,dt)
    local b=state.boot
    if not b or not Helpers.entity_exists(state.car) then return end
    b.hiddenCargo=b.hiddenCargo or {}
    b.recheck=(b.recheck or 0)-dt
    if b.recheck<=0 then
        b.recheck=0.15
        for obj,model in b.hiddenCargo do
            if not Helpers.entity_exists(obj) or call("ENTITY::GET_ENTITY_MODEL","h->u64",obj)~=model then
                b.hiddenCargo[obj]=nil
            elseif not onCargoFloor(state,obj) then
                call("ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,true)
                b.hiddenCargo[obj]=nil
            elseif call("ENTITY::IS_ENTITY_VISIBLE","h->b",obj) then
                call("ENTITY::SET_ENTITY_VISIBLE","h,b->",obj,false)
            end
        end
    end
    b.checkCargo=(b.checkCargo or 0)-dt
    if b.checkCargo<=0 and not b.scanDisabled and not b.concealed then
        b.checkCargo=0.85
        local ok,err=pcall(scanCargo,state)
        if not ok then
            b.scanDisabled=true
            vise.log("[Handcuffs] Cargo scan unavailable "..tostring(err))
        end
    end
end

local function releaseEntry(b)
    if b.base then vise.anim.release_dict(b.base);b.base=nil end
    if b.entry then
        vise.anim.release_dict(b.entry)
        b.entry=nil
    end
end

local function restoreTrunk(state,unloadBody: boolean?)
    local b, ped, car = state.boot, state.ped, state.car
    if not b then return end
    releaseEntry(b)
    restoreCargo(b)
    setCovered(state,false)
    if not Helpers.entity_exists(ped) then return end
    if b.locked then
        call("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO","h->",ped)
        b.locked = nil
    end
    if attached(state) then call("ENTITY::DETACH_ENTITY", "h,b,b->", ped, false, true) end
    if b.pinned and Helpers.entity_exists(car) then
        state.hatchGuard={car=car,time=0.45}
        call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",ped,car,true)
    end
    if b.pinned and (not state.dead or unloadBody) and not (b.leaving and b.progress==0) and Helpers.entity_exists(car) then
        local x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car, b.side, b.rear-1.0, b.ground)
        Helpers.teleport_entity(ped, x, y, z, (call("ENTITY::GET_ENTITY_HEADING", "h->f32", car)+b.yaw)%(2*math.pi))
    end
    if b.lying and not state.dead then call("TASK::CLEAR_PED_TASKS", "h,b,b->", ped, true, false) end
    state.lastRide=state.car
    state.car, state.mode, state.boot, state.wait = nil, if state.dead then "body" else "ground", nil, nil
end

local function backOnFoot(state)
    local resume=state.mode=="hatch" and state.boot and not state.boot.leaving and state.boot.wasFollowing
    restoreTrunk(state)
    if not Helpers.entity_exists(state.ped) then return end
    backPose(state)
    orderCustodyMovement(state, resume and Helpers.player_ped()==state.owner or false)
end

local function walkToHatch(state,z)
    local b=state.boot
    call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY","h,h,v3,f32,i32,f32,b,b,b,b,b->",
        state.ped,state.car,b.cx,b.walkY,z,1.0,10500,0.14,true,true,true,false,false)
end

local function requestBoot(state, leaving)
    local b = state.boot
    state.mode, state.wait = "hatch", 9
    if leaving then setCovered(state,false) end
    b.leaving = leaving
    vise.log(if leaving then "[Handcuffs] Leaving open trunk." else "[Handcuffs] Walking to open trunk.")
    if not leaving then
        b.wasFollowing=state.escorting
        clearEscortWalk(state)
        clearBackPose(state,true)
        state.escorting, state.track = false, nil
        state.wait=12
        local sex=if call("PED::IS_PED_MALE","h->b",state.ped) then "male_a" else "female_a"
        b.entry="ambient@scenarios@lying@sofa@onleft@lside@"..sex.."@average@stand_enter"
        b.seconds=if sex=="male_a" then 11.1 else 11.9
        b.base="ambient@scenarios@lying@sofa@onleft@lside@"..sex.."@average@base"
        vise.anim.request_dict(b.base)
        vise.anim.request_dict(b.entry)
        b.walkY=b.rear-0.34
        walkToHatch(state,0)
        b.nextStep=state.wait-1
    end
end

-- VISE-MOTION:BEGIN
local vmPath={id="bea6d604bd610532",duration=0,rows={

}}
-- VISE-MOTION:END

-- Coordinates are relative to the luggage opening. The seated point
-- corresponds to the middle of the track in both directions.
local function motionAt(phase)
    local frames=vmPath.rows
    local f=math.clamp(phase,0,1)*(#frames-1)
    local i=math.min(#frames-1,math.floor(f)+1)
    local a,b=frames[i],frames[i+1]
    local t=f-i+1
    local function mix(k) return a[k]+(b[k]-a[k])*t end
    return mix(1),mix(2),mix(3),mix(4),mix(5),mix(6)
end

local SILL=0.38
local SILL_RIGHT=0
local function pinInBoot(state, progress)
    local b=state.boot
    local x,y,z,tilt=b.x,b.y,b.level,0
    local pitch,yaw=0,b.yaw
    if state.mode=="climbing" and progress<1 then
        local function ease(v)
            v=math.clamp(v,0,1)
            return v*v*(3-2*v)
        end
        if not b.leaving and b.entryTurn then
            yaw+=b.entryTurn*(1-ease((b.time or 0)/.4))
        end
        local sit=ease(progress/SILL)
        local across=ease(progress/(if b.leaving then .20 else SILL))
        local slide=ease((progress-SILL)/(1-SILL))
        local edge=(if b.slot then b.slot.y else b.rear+0.22)+0.055
        if not b.leaving then
            -- Take the seat deeper before the feet leave the ground.
            edge+=.36*(b.y-edge)
            slide=ease((b.rollTime or 0)/2.25)
        end
        local function travel(start,seat,finish)
            return start+(seat-start)*sit+(finish-seat)*slide
        end
        x=b.startX+(SILL_RIGHT-b.startX)*across+(b.x-SILL_RIGHT)*slide
        y=travel(b.startY,edge,b.y)
        z=travel(b.ground,b.floor+0.035,b.level)
        if not b.leaving and b.px and #vmPath.rows<2 then
            -- Use the last stance as the support. Once seated, retain the
            -- actual contact point instead of recentering on the bumper.
            if not b.plant and b.time>1.5 and b.ankleGap<.025 and b.drop<.825 then
                b.plant={x=x+b.ax,y=y+b.ay,z=z+b.az}
            end
            if b.plant then
                local support=b.plant
                local fx,fy=support.x-b.ax,support.y-b.ay
                if not b.seat and progress>=.30 then
                    b.seat={x=fx+b.px,y=fy+b.py}
                end
                x,y=fx,fy
                if b.seat then
                    local roll=ease((b.rollTime or 0)/2.25)
                    x=(b.seat.x-b.px)*(1-roll)+b.x*roll
                    y=(b.seat.y-b.py)*(1-roll)+b.y*roll
                end
                local lift=ease((progress-.06)/.32)
                z+=(support.z-b.az-z)*(1-lift)
            end
        end
        if #vmPath.rows>=2 then
            local phase=if progress<=SILL then 0.5*progress/SILL else 0.5+0.5*(progress-SILL)/(1-SILL)
            local dx,dy,dz,rx,ry,rz=motionAt(phase)
            -- Ease into the edited path from the actual approach and back
            -- out to the fitted pose so neither endpoint causes a jump.
            local w=ease(phase/0.18)*ease((1-phase)/0.18)
            x+=w*(dx-x)
            y+=w*(edge+dy-y)
            z+=w*(b.floor+dz-z)
            pitch,tilt,yaw=w*rx,w*ry,b.yaw+w*rz
        end
        local function localBone(index)
            local a,c,d=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",state.ped,index)
            return call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",state.ped,a,c,d)
        end
        if b.leaving and b.hip then
            -- Project the animated hip onto the new heading, independent of
            -- the world position restored by the scenario between frames.
            local px,py=localBone(b.hip)
            if px*px+py*py<0.6^2 then
                x-=across*(1-slide)*(px*math.cos(yaw)-py*math.sin(yaw))
            end
        end
    end
    if state.mode=="climbing" and not b.leaving then
        b.path=b.path or {{0,b.startX,b.startY,b.ground,0,0,b.yaw+b.entryTurn,0}}
        table.insert(b.path,{b.time,x,y,z,pitch,tilt,yaw,progress})
    end
    local breath=if b.breath then 0.005*math.sin(2*math.pi*b.breath)*progress else 0
    z+=0.5*breath
    b.pinned=true
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h,i32,v3,v3,b,b,b,b,i32->",
        state.ped,state.car,-1,x,y,z,pitch,tilt+breath,yaw,false,false,false,true,2)
end


local function limbPoint(state, hash)
    local idx = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", state.ped, hash)
    if idx < 0 then return end
    local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", state.ped,idx)
    local a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", state.car,x,y,z)
    if math.abs(a-state.boot.x) < 1.45 and math.abs(b-state.boot.y) < 1.45 and math.abs(c-state.boot.level) < 1.25 then
        return {x=a,y=b,z=c}
    end
end

local function boneGap(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end

-- Fit one rigid transform to the live skeleton. The dead-body pose has
-- its own root offset, so copying the marker alone would bury the hips.
local function fitStoragePose(b,hip,head,kneeL,kneeR,left,right)
    local ref=b.ref
    local aim=math.atan2(ref.head.y-ref.hip.y,ref.head.x-ref.hip.x)
    local actual=math.atan2(head.y-hip.y,head.x-hip.x)
    local turn=math.clamp(math.atan2(math.sin(aim-actual),math.cos(aim-actual)),-0.045,0.10)
    local co,si=math.cos(turn),math.sin(turn)
    local sx,sy,sz,total=0,0,0,0
    local low,high=-math.huge,math.huge
    local rear,front=-math.huge,math.huge
    local bottom,top=-math.huge,math.huge
    local function sample(p,goal,weight,radius,vertical)
        if not p then return end
        local x,y=p.x-b.x,p.y-b.y
        local a,d,c=co*x-si*y,si*x+co*y,p.z-b.level
        sx+=weight*(goal.x-a)
        sy+=weight*(goal.y-d)
        sz+=weight*(goal.z-c)
        total+=weight
        low=math.max(low,b.cx-b.half+radius-a)
        high=math.min(high,b.cx+b.half-radius-a)
        rear=math.max(rear,b.slot.y-0.09+radius-d)
        front=math.min(front,ref.hip.y+0.28-radius-d)
        bottom=math.max(bottom,b.floor-0.05+vertical-c)
        top=math.min(top,b.floor+0.48-vertical-c)
    end
    sample(hip,ref.hip,4,0.11,0.09)
    sample(head,ref.head,4,0.18,0.13)
    sample(kneeL,ref.knees[1],1,0.09,0.07)
    sample(kneeR,ref.knees[2],1,0.09,0.07)
    sample(left,ref.feet[1],1,0.12,0.065)
    sample(right,ref.feet[2],1,0.12,0.065)
    local function fit(v,lo,hi)
        if lo>hi then return (lo+hi)/2 end
        return math.clamp(v,lo,hi)
    end
    return math.clamp(fit(sx/total,low,high),b.cx-0.55,b.cx+0.55),
        math.clamp(fit(sy/total,rear,front),b.slot.y-0.04,ref.hip.y+0.1),
        math.clamp(fit(sz/total,bottom,top),b.floor-0.08,b.floor+0.10),turn
end

-- Lock the fitted transform once. Reopening the lid only changes visibility.
local function settleBoot(state, dt)
    local b = state.boot
    if b.settled then
        if b.finish then
            local goal=b.finish
            goal.time=math.min(1,goal.time+dt/0.75)
            local t=goal.time^2*(3-2*goal.time)
            b.x,b.y,b.level,b.yaw=goal.x+t*goal.dx,goal.y+t*goal.dy,goal.z+t*goal.dz,goal.yaw+t*goal.turn
            if goal.time>=1 then b.finish=nil end
            return
        end
        if b.verify then
            b.verify-=dt
            if b.verify<=0 then
                b.verify=nil
                local hip,head=limbPoint(state,0x8133DE19),limbPoint(state,0x34C53E77)
                local l,r=limbPoint(state,0xAF6F89C0),limbPoint(state,0xD1BD2D01)
                local a,c=limbPoint(state,0x3EC3BB37),limbPoint(state,0xAFCE3373)
                if hip and head and l and r and a and c then
                    vise.log(string.format("[Handcuffs] Storage fit hip error %.3f head error %.3f knees %.3f ankles %.3f",
                        boneGap(hip,b.ref.hip),boneGap(head,b.ref.head),boneGap(l,r),boneGap(a,c)))
                end
            end
        end
        return
    end
    b.settle += dt
    if b.settle < 0.22 then return end
    b.settle = 0
    if not parked(state.car) or not attached(state) then return end
    b.checks += 1
    if b.checks > 12 then b.settled = true; return end
    local head = limbPoint(state,0x34C53E77)
    local left = limbPoint(state,0x3EC3BB37)
    local right = limbPoint(state,0xAFCE3373)
    if not head or not left or not right then return end
    local hip = limbPoint(state,0x8133DE19)
    local kneeL = limbPoint(state,0xAF6F89C0)
    local kneeR = limbPoint(state,0xD1BD2D01)
    local gap = boneGap(left,right)
    local knees = if kneeL and kneeR then boneGap(kneeL,kneeR) else -1
    if b.checks < 7 then return end
    local lo,hi = math.min(left.x,right.x)-0.13,head.x+0.20
    local back = math.min(head.y-0.20,left.y-0.18,right.y-0.18)
    local front = math.max(head.y+0.12,left.y+0.10,right.y+0.10)
    local bottom = math.min(head.z-0.125,left.z-0.075,right.z-0.075)
    local top = math.max(head.z+0.16,left.z+0.075,right.z+0.075)
    for _,p in {hip,kneeL,kneeR} do
        lo,hi = math.min(lo,p.x-0.10),math.max(hi,p.x+0.10)
        back,front = math.min(back,p.y-0.10),math.max(front,p.y+0.10)
        bottom,top = math.min(bottom,p.z-0.08),math.max(top,p.z+0.08)
    end
    local nx = math.clamp(b.x+b.cx-(lo+hi)/2, b.cx-0.30,b.cx+0.35)
    local ny = math.clamp(b.y+b.cy+0.055-(back+front)/2,b.cy-0.08,b.cy+0.24)
    local nz = math.clamp(b.level+b.floor+0.195-(bottom+top)/2,b.floor-0.08,b.floor+0.10)
    local turn=0
    if b.ref and hip and boneGap(hip,head)>0.20 then
        nx,ny,nz,turn=fitStoragePose(b,hip,head,kneeL,kneeR,left,right)
        b.verify=0.55
    end
    b.settled = true
    if math.abs(nx-b.x)+math.abs(ny-b.y)+math.abs(nz-b.level)+math.abs(turn) > 0.015 then
        b.finish={time=0,x=b.x,y=b.y,z=b.level,yaw=b.yaw,dx=nx-b.x,dy=ny-b.y,dz=nz-b.level,turn=turn}
    end
    vise.log(string.format("[Handcuffs] Fixed cargo side, knees %.2f ankles %.2f, depth %.2f",knees,gap,b.y-b.cy))
end

-- Keep the native stand, sit and lie sequence on the same scenario.
local function startCargoIdle(ped,enter: boolean?)
    call("TASK::TASK_START_SCENARIO_IN_PLACE_HASH","h,u32,i32,b,u32,f32,b->",ped,0x5D1CA272,-1,enter==true,0,-1,false)
end

local function holdCargoIdle(state,dt)
    local b=state.boot
    if not b.idleStarted then
        startCargoIdle(state.ped)
        b.idleStarted=true
    end
    b.idleCheck=(b.idleCheck or 1.5)-dt
    if b.idleCheck<=0 then
        b.idleCheck=1
        local hip,head=limbPoint(state,0x8133DE19),limbPoint(state,0x34C53E77)
        if hip and head and head.z-hip.z>0.38 then
            startCargoIdle(state.ped)
        end
    end
    -- A scenario can detach the actor to restore its original world position.
    b.breath=((b.breath or 0)+dt/4.4)%1
    pinInBoot(state,1)
end

local function bootFrame(state, dt)
    local b = state.boot
    if state.mode=="trunk" or state.mode=="climbing" then
        clearCargoSpace(state,dt)
    end
    if state.mode == "trunk" then
        if Helpers.entity_exists(state.car) and Helpers.entity_exists(state.ped) then
            if state.dead then
                -- A collision can break the attachment. Do not restart the
                -- living idle clip, breathing or the climb on a dead ped.
                if not attached(state) then pinInBoot(state,1) end
            else
                holdCargoIdle(state,dt)
            end
            local angle = call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",state.car,BOOT_DOOR)
            -- Hide before the lid reaches the occupant. A partly open
            -- hatch stays covered until it clears the body on the way up.
            local shut = angle < (if b.concealed then 0.52 else 0.42) and not doorBroken(state.car,BOOT_DOOR)
            b.scanIn = (b.scanIn or 0) - dt
            if b.concealed and not shut then b.checkCargo,b.recheck=0,0 end
            setCovered(state,shut)
            if not shut and not state.dead then
                settleBoot(state, dt)
            end
        end
        return
    end
    if state.mode ~= "climbing" then return end
    call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",state.ped,state.car,true)
    local old=b.progress
    if b.leaving then
        b.riseTime+=dt
        b.rev=math.max(0,b.rev-dt)
        while b.idx>2 and b.path[b.idx-1][1]>b.rev do b.idx-=1 end
        local a,c=b.path[b.idx-1],b.path[b.idx]
        local t=math.clamp((b.rev-a[1])/(c[1]-a[1]),0,1)
        local function mix(k) return a[k]+t*(c[k]-a[k]) end
        b.progress=mix(8)
        -- The play request advances before the next visible pose. Seek back
        -- on the recorded timeline and minimize forward travel between seeks.
        local phase=math.clamp((b.rev-.105)/b.seconds,0,1)
        local r=vise.anim.play(state.ped,b.entry,"enter_back_lf",{loop=false,rate=.25,start_phase=phase,blend_in=.01,blend_out=.01,timeout=1})
        if not r or (r.status~="playing" and r.status~="queued") then return backOnFoot(state) end
        call("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h,i32,v3,v3,b,b,b,b,i32->",
            state.ped,state.car,-1,mix(2),mix(3),mix(4),mix(5),mix(6),mix(7),false,false,false,true,2)
        return
    end
    -- Follow the pose in the actor's own frame. Scenario origins can change
    -- at contact, but the distance from the pelvis to the ankles does not.
    local function point(index)
        local x,y,z=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",state.ped,index)
        return call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",state.ped,x,y,z)
    end
    b.time=(b.time or 0)+dt
    local px,py,hip=point(b.hip)
    local lx,ly,lz=point(b.leftFoot)
    local rx,ry,rz=point(b.rightFoot)
    local co,si=math.cos(b.yaw),math.sin(b.yaw)
    b.px,b.py=px*co-py*si,px*si+py*co
    b.ax,b.ay=(lx+rx)*.5*co-(ly+ry)*.5*si,(lx+rx)*.5*si+(ly+ry)*.5*co
    b.az=(lz+rz)*.5
    local _,_,head=point(b.head)
    local drop=hip-(lz+rz)*.5
    b.drop,b.ankleGap=drop,math.abs(lz-rz)
    local torso=head-hip
    -- The feet hang about 0.5 m below the seat. A forward bend alone
    -- must not pull the actor into the car while both feet are down.
    local sit=math.clamp((.79-drop)/.28,0,1)
    local feet=math.clamp((.46-drop)/.30,0,1)
    local side=math.clamp((.47-torso)/.30,0,1)
    local target=SILL*sit+(1-SILL)*math.min(feet,side)
    local step=math.min(dt,.06)
    if b.rollTime or (old>.36 and hip-math.min(lz,rz)<.30) then
        b.rollTime=(b.rollTime or 0)+step
    end
    -- Ease the load onto the sill and roll without reversing on a small ankle twitch.
    local gain=1-math.exp(-10*step)
    b.follow=(b.follow or 0)+gain*(target-(b.follow or 0))
    local advance=math.clamp((b.follow-old)*gain,0,.60*step)
    b.progress=if b.time>=8.95 and old+advance>.97 then 1 else math.min(.999,old+advance)
    pinInBoot(state,b.progress)

end

local function stayInside(state)
    state.mode, state.wait = "trunk", nil
end

local function updateBoot(state)
    local b, car, ped, mode = state.boot, state.car, state.ped, state.mode
    if not Helpers.entity_exists(car) then return backOnFoot(state) end
    if mode == "trunk" then return end
    local reason=if not parked(car) then "vehicle moved" elseif state.wait<=0 then "timeout"
        elseif not nearbyOwner(state) then "player left"
        elseif doorBroken(car,BOOT_DOOR) then "damaged lid" else nil
    if reason then
        vise.log("[Handcuffs] Hatch interaction stopped during "..mode.." ("..reason..")")
        if b.pinned and attached(state) and (b.leaving or not parked(car)) then
            if mode == "climbing" then pinInBoot(state, 1) end
            return stayInside(state)
        end
        return backOnFoot(state)
    end
    if not bootOpen(car) then
        if b.leaving and attached(state) then
            pinInBoot(state, 1)
            return stayInside(state)
        end
        return backOnFoot(state)
    end
    if mode == "hatch" then
        if b.leaving then
            if b.lying then pinInBoot(state,1) end
            if not attached(state) then return backOnFoot(state) end
            b.progress,b.riseTime,b.baseHeight=1,0,nil
            b.rev,b.idx=b.path[#b.path][1],#b.path
            b.idleStarted=nil
            state.mode, state.wait = "climbing", 17
        else
            local x, y, z = localPoint(car, ped)
            if not x or call("PED::IS_PED_RAGDOLL","h->b",ped) then return end
            -- Only the actual step at the bumper can start the seat animation.
            -- A timeout must not make a blocked approach count as arrival.
            local dx,dy=x-b.cx,y-b.walkY
            local distance=math.sqrt(dx*dx+dy*dy)
            -- A projecting bumper can stop the ped a little short. Accept
            -- only a settled, centred stance on the outside of the mark.
            -- pinInBoot starts at the actual feet, without a position snap.
            local centred=math.abs(dx)<=.20 and dy<=0 and distance<=.44 and math.abs(z)<=1.25
            if not centred then
                b.settledAt=nil
            elseif not b.turnAt then
                if call("ENTITY::GET_ENTITY_SPEED","h->f32",ped)<.20 then
                    b.settledAt=b.settledAt or state.wait
                else
                    b.settledAt=nil
                end
            end
            local settled=b.settledAt and b.settledAt-state.wait>=.55
            local tolerance=if settled then .44 elseif b.turnAt then .39 else .32
            if distance>tolerance or y>b.rear-.10 or math.abs(z)>1.25 then
                if b.turnAt then b.nextStep,b.bestDistance,b.corrected=nil,nil,nil end
                b.turnAt=nil
                if b.viaX and ((x-b.viaX)^2+(y-b.viaY)^2<.35^2 or state.wait<=b.nextStep) then
                    -- Measure progress on the final leg independently of the detour.
                    b.viaX,b.bestDistance=nil,nil
                    b.nextStep=state.wait-1.6
                    if not HandcuffsDoor.stepRelative(ped,car,b.cx,b.walkY,z,2.4) then walkToHatch(state,z) end
                    return
                end
                if not b.bestDistance or distance<b.bestDistance-0.10 then
                    b.bestDistance,b.progressAt=distance,state.wait
                end
                local clearLine=y<=b.rear-0.12
                local idle=b.progressAt-state.wait
                if idle>4 then
                    vise.log(string.format("[Handcuffs] Hatch walk stalled at %.2f %.2f %.2f, target %.2f %.2f, gap %.2f m",x,y,z,b.cx,b.walkY,distance))
                    return backOnFoot(state)
                end
                if not b.nextStep or state.wait<=b.nextStep then
                    if idle<.8 then return end
                    -- Keep a blocked pedestrian outside the body. Round the rear
                    -- corner first, then take the short step across the bumper.
                    local sent=false
                    if clearLine and distance<3.6 then
                        -- If the centre line is blocked, try one way around
                        -- it on the side away from the player, behind the car.
                        if not b.triedSide and dy<-.95 and math.abs(dx)<.75 then
                            b.triedSide=true
                            local viaX=b.cx+math.sign(b.side)*(b.half+.20)
                            local viaY=b.walkY-.50
                            if HandcuffsDoor.stepRelative(ped,car,viaX,viaY,z,2) then
                                b.viaX,b.viaY,b.nextStep=viaX,viaY,state.wait-2
                                vise.log(string.format("[Handcuffs] Hatch detour via %.2f %.2f",viaX,viaY))
                                return
                            end
                        end
                        sent=HandcuffsDoor.stepRelative(ped,car,b.cx,b.walkY,z,2.4)
                    elseif not clearLine and math.abs(x)>b.half+.25 and math.abs(dy)<4 then
                        local outside=math.sign(x)*math.max(math.abs(x),b.half+.85)
                        sent=HandcuffsDoor.stepRelative(ped,car,outside,b.walkY-.35,z,2.8)
                    end
                    if sent then
                        b.nextStep=state.wait-1.6
                        return
                    end
                    if (clearLine or distance<1.1) and distance<3.6 then
                        local tx,ty,tz=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",car,b.cx,b.walkY,z)
                        if not HandcuffsDoor.walkTo(ped,car,tx,ty,tz,3.5,1.1) then
                            walkToHatch(state,z)
                        end
                        b.nextStep=state.wait-math.clamp(distance+0.65,1.0,3.4)
                    elseif idle>1.3 then
                        walkToHatch(state,z)
                        b.nextStep=state.wait-2
                    end
                end
                return
            end

            b.viaX=nil
            -- Turn on foot before tilting, never spin the horizontal body.
            if not b.turnAt then
                b.turnAt=state.wait
                vise.log(string.format("[Handcuffs] Turning at hatch, gap %.2f m, settled=%s",distance,tostring(settled==true)))
                local fx,fy,fz=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",car,x-3*math.sin(b.yaw),y+3*math.cos(b.yaw),z)
                call("TASK::TASK_TURN_PED_TO_FACE_COORD","h,v3,i32->",ped,fx,fy,fz,1600)
                return
            end

            local heading=call("ENTITY::GET_ENTITY_HEADING","h->f32",car)+b.yaw
            local delta=call("ENTITY::GET_ENTITY_HEADING","h->f32",ped)-heading
            if math.cos(delta)<0.987 then
                -- A restrained ped may finish the turn task facing the lid.
                -- Correct yaw once at the sill and verify it on the next tick.
                if b.turnAt-state.wait>1.75 and not b.corrected and call("ENTITY::GET_ENTITY_SPEED","h->f32",ped)<.25 then
                    b.corrected=true
                    call("ENTITY::SET_ENTITY_HEADING","h,f32->",ped,heading%(2*math.pi))
                end
                return
            end
            if not vise.anim.has_dict_loaded(b.entry) or not vise.anim.has_dict_loaded(b.base) then return end
            vise.log(string.format("[Handcuffs] At sill, distance %.3f m, rear %.3f m",distance,y-b.rear))
            prepareVehiclePose(state)
            local head=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x34C53E77)
            local hip=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x8133DE19)
            local left=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x3EC3BB37)
            local right=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0xAFCE3373)
            if math.min(head,hip,left,right)<0 then return backOnFoot(state) end
            b.head,b.hip,b.leftFoot,b.rightFoot=head,hip,left,right
            b.lying,b.ground,b.locked=true,z,true
            call("PED::SET_PED_MAX_MOVE_BLEND_RATIO","h,f32->",ped,0.0)
            if not Arrest.play(ped,b.entry,"enter_back_lf",false,1,true,.48) then return backOnFoot(state) end
            b.entryTurn=math.atan2(math.sin(delta),math.cos(delta))
            b.startX,b.startY,b.progress=x,y,0
            state.mode,state.wait="climbing",18
            state.reply={kind="trunk",left=5}
            vise.log("[Handcuffs] Hatch open, NPC at rear.")
        end
    elseif mode == "climbing" then
        if b.leaving then
            if b.rev and b.rev<=0 then
                local x,y=localPoint(car,ped)
                if x and y<b.rear-0.24 and math.abs(x)<0.55 and math.abs(y-b.startY)<0.35 then
                    pinInBoot(state,0)
                    return backOnFoot(state)
                end
                -- Keep the final attachment while the scenario releases its root.
                if b.riseTime>11 then
                    pinInBoot(state,0) -- Release at the safe standing point even if the clip still owns the root.
                    return backOnFoot(state)
                end
            end
        elseif b.progress == 1 and b.lying then
            -- Check the applied pose, since the scenario restores its own
            -- seated origin before each tick even after the roll is complete.
            pinInBoot(state,1)
            if not attached(state) then return end
            local x, y, z = localPoint(car, ped)
            if not x or math.abs(x-b.x) > 0.6 or math.abs(y-b.y) > 0.45 or math.abs(z - b.level) > 0.55 then
                -- Some builds keep the first offset until explicitly detached.
                if not b.reseated then
                    b.reseated = true
                    call("ENTITY::DETACH_ENTITY", "h,b,b->", ped, false, true)
                    pinInBoot(state, 1)
                end
                return
            end
            if not Arrest.play(ped,b.base,"base",true,1,false,.48) then return backOnFoot(state) end
            b.idleStarted=true
            stayInside(state)
            vise.log("[Handcuffs] NPC attached inside cargo area.")
        end
    end
    return
end

local function releaseDoor(state)
    if not state.holdingDoor then return end
    state.holdingDoor, state.hingeWatch = nil,nil
    state.guardTime,state.holdCheck,state.guardPulse,state.inMotion = nil,nil,nil,nil
    vise.log("[Handcuffs] Released hinge " .. state.door .. " in " .. state.mode)
    if Helpers.entity_exists(state.car) then
        call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN", "h,i32,b->", state.car, state.door, false)
    end
end

local selectedDoor, closingDoor
-- A late door swing outlives the exiting passenger's seat assignment.
-- Keep it per hinge, so boarding another passenger cannot inherit it.
local exitHinges={}
local LEAVE_OPEN=0x100

local function releaseExitHinge(car,door)
    for d in exitHinges do
        if d.car==car and d.door==door then
            exitHinges[d]=nil
            releaseDoor(d)
        end
    end
end

local function keepExitHinge(state)
    local car,door=state.car,state.door
    if not car or not door or door<1 or door>3 or not parked(car)
        or doorBroken(car,door) then return end
    releaseExitHinge(car,door)
    local d={car=car,door=door,owner=state.owner,mode="exit",guardTime=6.6,
        holdingDoor=state.holdingDoor,hingeWatch=state.hingeWatch}
    state.holdingDoor,state.hingeWatch=nil,nil
    if not d.holdingDoor then
        -- A closed door belongs to the exit task until it starts opening.
        d.waitOpen=4
    end
    exitHinges[d]=true
end

local function endApproach(state, reason)
    releaseDoor(state)
    if state.entryDoor and not selectedDoor and Helpers.entity_exists(state.car) then
        selectedDoor = state.entryDoor
        selectedDoor.passenger, selectedDoor.retry = nil,nil
    end
    state.entryDoor = nil
    vise.log("[Handcuffs] Boarding stopped: " .. (reason or "task failed"))
    state.mode, state.wait, state.car, state.seat, state.door = "ground", nil, nil, nil, nil
    if Helpers.entity_exists(state.ped) and not riding(state.ped) then
        backPose(state)
        orderCustodyMovement(state, state.wasFollowing and Helpers.player_ped()==state.owner or false)
    end
    state.wasFollowing,state.walkIn=nil,nil
end

local function reserved(car, seat)
    for _, other in custody do
        if other.car == car and other.seat == seat and other.mode ~= "ground" and other.mode ~= "trunk" then return true end
    end
    return false
end

-- Handle, seat, and fallback longitudinal center, in door index order.
-- Include the driver's door in the distance comparison, then reject it.
local doors = {
    [0]={0x02114B65,0xD4D2E46A,0.35}, [1]={0x31C12F1E,0xA5E7C55C,0.35},
    [2]={0x97F4F736,0x0DB45630,-1.0}, [3]={0x9988FEB8,0x8C981385,-1.0},
}

-- Panel order follows the seats. This build numbers the hinges by side.
-- The front passenger seat and rear left seat have different hinge IDs.
local hinges = {[0]=0, [1]=2, [2]=1, [3]=3}
local function readHandles(car)
    local result = {}
    for panel=1,3 do
        local bone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",car,doors[panel][1])
        if bone < 0 then continue end
        local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",car,bone)
        local a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",car,x,y,z)
        if math.abs(a)>0.3 then result[panel]={a,b,c} end
    end
    return result
end

local function checkHandle(d)
    if not d.before then return true end
    local now = readHandles(d.car)
    local moved,delta = nil,0.08^2
    for panel,a in d.before do
        local b = now[panel]
        if not b then continue end
        local distance = (a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2
        if distance > delta then moved,delta = panel,distance end
    end
    if not moved then
        d.probes = (d.probes or 0)+1
        if d.probes < 4 then return false end
    elseif moved ~= d.panel then
        vise.log("[Handcuffs] Wrong handle moved " .. moved .. ", cancelled boarding.")
        call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",d.car,d.door,false)
        selectedDoor = nil
        return false
    else
        d.closedHandle = d.before[moved]
        vise.log("[Handcuffs] Confirmed handle " .. moved .. " on hinge " .. d.door)
    end
    d.before = nil
    return true
end

local function doorPoint(car, door, reach)
    local spec = doors[door]
    local side = if door%2==0 then -1 else 1
    local bone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", car, spec[1])
    if bone >= 0 then
        local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, bone)
        local sx = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, x,y,z)
        if sx*side > 0.3 then return x,y,z end
    end
    local y = spec[3]
    local seat = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", car, spec[2])
    if seat >= 0 then
        local a,b,c = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", car, seat)
        local sx, sy = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", car, a,b,c)
        if sx*side > 0.1 then y = sy end
    end
    local width = if reach then 1.0 + 0.62*call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", car, hinges[door]) else 1.0
    return call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car, side*width, y, 0.30)
end

local function freeDoor(d)
    return parked(d.car) and not reserved(d.car, d.seat)
        and not doorBroken(d.car,d.door)
        and call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", d.car, d.seat)
end

local function doorOpen(d)
    return call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", d.car, d.door) >= 0.32
end

-- A door can need a push even though it isn't open far enough to board.
local function doorAjar(d)
    return call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",d.car,d.door)>0.005
end

-- Use panel order, not hinge numbers: rear left is panel 2, hinge 1.
local function doorArm(panel:number): number
    return if panel%2==0 then 3 else 4
end

local function handTarget(ped, arm, x,y,z)
    call("PED::SET_IK_TARGET", "h,i32,h,i32,v3,i32,i32,i32->", ped, arm, NO_ENTITY, -1, x,y,z, 17, 180, 160)
end

local function chooseDoor(owner, car, x,y,z)
    if not parked(car) or not closeTo(car,x,y,z,5) then return end
    local count = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", car)
    if count < 1 then return end
    local best, distance = nil, 1.9^2
    for door=0,math.min(3,count) do
        local a,b,c = doorPoint(car, door, false)
        local d = (a-x)^2+(b-y)^2+(c-z)^2
        if d < distance then best, distance = door,d end
    end
    if not best or best == 0 then return end
    local d = {car=car, seat=best-1, panel=best, door=hinges[best], owner=owner, opening=3.5}
    if selectedDoor and (selectedDoor.car ~= car or selectedDoor.door ~= d.door or not doorAjar(d)) then return end
    -- Closing is independent of the seat being occupied.
    if doorAjar(d) then
        if doorBroken(car,d.door) then return end
        for _, passenger in custody do
            if passenger.car == car and passenger.door == d.door and passenger.mode == "exiting" then return end
        end
        selectedDoor = nil
        d.push = 0.96
        closingDoor = d
        return
    end
    if not freeDoor(d) then return end
    selectedDoor = d
    -- Address the chosen hinge directly. A seat-based open task can pick
    -- the front passenger door while walking up to the rear left seat.
    d.pull = 0.32
    vise.log("[Handcuffs] Selected panel " .. best .. ", hinge " .. d.door .. ", seat " .. d.seat)
end

-- The game can drop lock-on after restraint or death. Only the release
-- command and its prompt may select a body on the ground.
local function passengerInView(owner, x, y, z, radius,quiet,includeBody)
    local limit = (radius or 9)^2
    local bx, by = buffer.create(8), buffer.create(8)
    local best, score, dist = nil, 1, math.huge
    for ped, state in custody do
        local body=includeBody and state.mode=="body"
        if state.owner ~= owner or (state.mode ~= "ground" and not body) or not Helpers.entity_exists(ped)
            or not call("ENTITY::IS_ENTITY_VISIBLE", "h->b", ped)
            or (not body and (call("ENTITY::IS_ENTITY_DEAD", "h->b", ped) or riding(ped))) then continue end
        local ok, a, b, c = Helpers.entity_coords(ped,not body)
        if not ok then continue end
        local range = (a-x)^2 + (b-y)^2 + (c-z)^2
        if range > limit or (body and range>4^2) then continue end
        -- Sample the torso through the head so close targets work on ultrawide.
        for _, h in {0.0, 0.22, 0.44, 0.66, 0.84} do
            if call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", a,b,c+h,bx,by) then
                local dx, dy = buffer.readf32(bx,0)-0.5, buffer.readf32(by,0)-0.5
                local offset = (dx/0.09)^2 + (dy/0.18)^2
                if offset < score or (best and offset == score and range < dist) then
                    best, score, dist = state, offset, range
                end
            end
        end
    end
    if best and not quiet then vise.log("[Handcuffs] Passenger selected by camera.") end
    return best
end

local function aimedPassenger(d, x,y,z)
    local target = aimedAt()
    if target and custody[target] and custody[target].mode == "ground" then return custody[target] end
    local player = call("PLAYER::GET_PLAYER_INDEX", "->i32")
    for _, candidate in custody do
        if candidate.owner == d.owner and candidate.mode == "ground" and Helpers.entity_exists(candidate.ped)
            and call("PLAYER::IS_PLAYER_FREE_AIMING_AT_ENTITY", "i32,h->b", player, candidate.ped) then
            return candidate
        end
    end
    return passengerInView(d.owner, x,y,z,ORDER_RANGE)
end

local function boardSelected(state, d)
    if state.owner ~= d.owner or state.mode ~= "ground" or custody[state.ped] ~= state
        or not Helpers.entity_exists(state.ped) or riding(state.ped)
        or call("ENTITY::IS_ENTITY_DEAD", "h->b", state.ped) or not freeDoor(d) then return end
    local ok,x,y,z = Helpers.entity_coords(d.owner)
    if not ok or not closeTo(state.ped,x,y,z,ORDER_RANGE) or not closeTo(d.car,x,y,z,ORDER_RANGE)
        or not doorOpen(d) then return end
    selectedDoor = nil
    state.car, state.seat, state.door = d.car, d.seat, d.door
    state.wasFollowing=state.escorting
    clearEscortWalk(state)
    state.escorting, state.track, state.aimHold = false, nil, nil
    state.mode, state.wait = "boarding", 14
    state.entryDoor,state.attempts=d,0
    clearBackPose(state,true)
    state.armPhase,state.pelvisBone,state.armWarned = nil,nil,nil
    state.stepOut,state.outsideTime,state.walkIn,state.grip=nil,nil,nil,nil
    state.armStage,state.wristMisses = 0,0
    releaseExitHinge(d.car,d.door)
    state.holdingDoor = true
    if d.closedHandle then
        local bone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",d.car,doors[d.panel][1])
        if bone >= 0 then state.hingeWatch = {bone=bone, origin=d.closedHandle, peak=0, cooldown=0} end
    end
    call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN", "h,i32,b->", d.car, d.door, true)
    -- Stage the ped at the chosen side before requesting the entry animation.
    local spec = doors[d.panel]
    local side = if d.panel==2 then -1 else 1
    local seatBone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",d.car,spec[2])
    local along = spec[3]
    if seatBone >= 0 then
        local ax,ay,az = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",d.car,seatBone)
        local sx,sy = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",d.car,ax,ay,az)
        if sx*side>0.1 and math.abs(sy)<2.7 then along=sy end
    end
    state.approachX,state.approachY = side*1.48,along-0.18
    vise.log("[Handcuffs] Boarding through door " .. d.door .. " into seat " .. d.seat)
end

local function updateDoor(dt)
    local d = selectedDoor
    if not d then return end
    local ok,x,y,z = Helpers.entity_coords(d.owner)
    -- The player's door-only task can mark them as entering before the
    -- latch moves. Keep the selected seat unless they actually get in.
    local includeEntering=not d.byF
    if not ok or Helpers.player_ped() ~= d.owner or not parked(d.car)
        or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",d.owner,includeEntering,false,false)
        or not closeTo(d.car,x,y,z,ORDER_RANGE) or doorBroken(d.car,d.door) then
        selectedDoor = nil
        return
    end
    if d.pull then
        local a,b,c = doorPoint(d.car,d.panel,false)
        if not closeTo(d.owner,a,b,c,2.1) then selectedDoor = nil; return end
        handTarget(d.owner,doorArm(d.panel),a,b,c)
        d.pull -= dt
        if d.pull > 0 then return end
        d.pull = nil
        if not freeDoor(d) then selectedDoor = nil; return end
        if not doorOpen(d) then
            local handles = readHandles(d.car)
            if handles[d.panel] then d.before = handles end
            call("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",d.car,d.door,false,false)
        end
    end
    if d.retry then
        d.retry -= dt
        d.passenger = aimedPassenger(d, x,y,z)
        if d.passenger or d.retry <= 0 then d.retry = nil end
    end
    if not doorOpen(d) then
        if not d.opening then
            selectedDoor = nil
        else
            d.opening -= dt
            if d.opening <= 0 then
                selectedDoor = nil
            end
        end
        return
    end
    if not checkHandle(d) then return end
    d.opening = nil
    if d.passenger then
        local passenger = d.passenger
        d.passenger = nil
        boardSelected(passenger, d)
    end
end

-- Some vehicles start a delayed door swing after the entry task ends.
-- In some entry animations the door control target stays at 1 while
-- the handle moves back to its closed position. Read in chassis space.
local function closingHandle(state,dt)
    local watch = state.hingeWatch
    if not watch then return false end
    watch.cooldown -= dt
    if watch.cooldown > 0 then return false end
    watch.cooldown = if state.mode == "boarding" or (state.guardTime or 0)>0 then 0.035 else 0.16
    local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",state.car,watch.bone)
    local a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",state.car,x,y,z)
    if math.abs(a)<0.3 then return false end
    local o = watch.origin
    local travel = math.sqrt((a-o[1])^2+(b-o[2])^2+(c-o[3])^2)
    if travel>2.2 then return false end
    watch.last = travel
    watch.peak = math.max(watch.peak,travel)
    if watch.peak>0.15 and travel < watch.peak-0.045 then
        watch.cooldown = 0.10
        return true
    end
    return false
end

local function maintainDoor(state,dt)
    if not state.holdingDoor then return end
    local car, door = state.car, state.door
    if not Helpers.entity_exists(car) or call("ENTITY::IS_ENTITY_DEAD","h->b",car) then
        releaseDoor(state)
        return
    end
    local speed = call("ENTITY::GET_ENTITY_SPEED","h->f32",car)
    if speed > 1.5 then
        state.inMotion = (state.inMotion or 0)+dt
        if state.inMotion >= 0.25 then releaseDoor(state) end
        return
    end
    state.inMotion = 0
    local angle = call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",car,door)
    local falling = closingHandle(state,dt)
    local guarding = state.mode=="boarding" or (state.guardTime or 0)>0
    state.guardTime = math.max(0,(state.guardTime or 0)-dt)
    state.guardPulse = (state.guardPulse or 0)-dt
    local pulse = guarding and state.guardPulse<=0
    if guarding and (state.mode~="boarding" or state.attempts>0) then
        -- Sample first. The control target is not a measurement of the handle.
        call("VEHICLE::SET_VEHICLE_DOOR_CONTROL","h,i32,i32,f32->",car,door,1,1.0)
    end
    local catchExit=state.mode=="exit" and angle<0.995
    if pulse or falling or angle<0.975 or catchExit then
        if pulse then state.guardPulse=0.10 end
        call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN","h,i32,b->",car,door,true)
        if catchExit or pulse or falling or not guarding or angle<0.86 then
            call("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",car,door,false,true)
        end
    end
    if state.holdCheck then
        state.holdCheck -= dt
        if state.holdCheck <= 0 then
            local watch = state.hingeWatch
            vise.log(string.format("[Handcuffs] Seated hinge %d ratio %.2f travel %.2f peak %.2f",
                door,angle,if watch then watch.last or -1 else -1,if watch then watch.peak else -1))
            state.holdCheck = if state.guardTime>1.0 then 1.45 else nil
        end
    end
end

local function updateExitHinges(dt,check)
    for d in exitHinges do
        if check then
            if not Helpers.entity_exists(d.owner) then releaseExitHinge(d.car,d.door); continue end
            local ok,x,y,z=Helpers.entity_coords(d.owner)
            if not ok or Helpers.player_ped()~=d.owner or not Helpers.entity_exists(d.car)
                or not closeTo(d.car,x,y,z,ORDER_RANGE)
                or doorBroken(d.car,d.door) then
                releaseExitHinge(d.car,d.door)
                continue
            end
        end
        if d.waitOpen then
            d.waitOpen-=dt
            if not Helpers.entity_exists(d.car) or d.waitOpen<=0 then exitHinges[d]=nil; continue end
            if not doorOpen(d) then continue end
            d.waitOpen,d.holdingDoor=nil,true
            call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN","h,i32,b->",d.car,d.door,true)
        end
        if check or (d.guardTime or 0)>0 then
            maintainDoor(d,dt)
            if not d.holdingDoor then exitHinges[d]=nil end
        end
    end
end

-- Resolve the right ring from the actual worn pair. A loose pair or a
-- ring rotated into the body must not pull the wrist out of its pose.
local function rightRing(state,basis,tx,ty,tz)
    local p=state.prop
    if not p or p.spine or not p.locked or not p.center or not p.gap or not p.obj
        or p.wearerObject~=p.obj or not p:attached(p.obj,state.ped) then return end
    local x,y,z=p.center[1]+p.gap*0.5,p.center[2],p.center[3]
    local a,b,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",p.obj,x,y,z)
    a,b,c=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",basis,a,b,c)
    local error2=(a-tx)^2+(b-ty)^2+(c-tz)^2
    -- Do not let a moving left arm drag the right wrist away with it.
    if (state.mode=="boarding" or state.mode=="seat") and error2>0.015^2 then return end
    if error2>0.075^2 then
        if not (state.mode=="exiting" or state.stepOut) or error2>0.65^2 then return end
        -- A rotating left wrist can swing the right ring away from the back.
        -- Keep the same IK reference, but convert the intended wrist target
        -- into that prop's moving frame rather than switching references.
        local wx,wy,wz=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",basis,tx,ty,tz)
        x,y,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",p.obj,wx,wy,wz)
    end
    return p.obj,x,y,z
end

local function vehicleArms(state,dt)
    local ped, car = state.ped, state.car
    local stepping = state.mode=="ground" and state.stepOut~=nil
    if not Helpers.entity_exists(ped) or (not stepping and not Helpers.entity_exists(car)) then return end
    if stepping then
        state.stepOut-=dt
        if state.stepOut<=0 or state.boot or call("PED::IS_PED_RAGDOLL","h->b",ped) then
            state.stepOut,state.ringTarget=nil,nil
            holdWrists(state,dt)
            return
        end
    end
    local seated = state.mode=="seat" and call("PED::IS_PED_SITTING_IN_VEHICLE","h,h->b",ped,car)
    if state.armPhase~=state.mode then
        state.armPhase=state.mode
        state.wristSample,state.wristCheck,state.wristMisses=nil,0,0
        state.offPoseTime,state.reachCorrected = 0,false
        state.minRear,state.maxGap=nil,nil
    end
    local transition = (state.mode=="boarding" and state.attempts>0)
        or state.mode=="exiting" or stepping or (seated and (state.guardTime or 0)>0)
    if transition then
        if state.mode=="exiting" and Helpers.entity_exists(car) then
            call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",ped,car,true)
        end
        restrainDoorArms(state)
        call("PED::SET_PED_CAN_ARM_IK","h,b->",ped,true)
    end
    if not state.pelvisBone then
        state.pelvisBone = call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",ped,0x8133DE19)
    end
    local basis,px,py,pz = ped,0,0,0
    if state.pelvisBone>=0 then
        local x,y,z = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,state.pelvisBone)
        local anchor=if seated then car else ped
        local a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",anchor,x,y,z)
        if math.abs(a)<1.8 and math.abs(b)<3.5 and math.abs(c)<2 then
            basis,px,py,pz = anchor,a,b,c
        end
    end
    local width = (state.prop and state.prop.gap or 0.15)*0.5
    local x,y,z,r,t,u,backx,backy,backz,ux,uy,uz
    if state.torso~=false then
        x,y,z,r,t,u,backx,backy,backz,ux,uy,uz=torsoFrame(state,basis)
    end
    local torso=x~=nil and math.abs(x-px)<0.05 and math.abs(y-py)<0.05 and math.abs(z-pz)<0.05
    local depth = if state.rearFit then state.rearFit.depth else -SEAT_BACK
    local raise = if state.rearFit then state.rearFit.height else SEAT_HEIGHT
    local seatedPair=seated and state.prop and state.prop.spine and state.prop.locked~=nil
    if seatedPair then
        state.armRetry=math.max(0,(state.armRetry or 0)-dt)
        if state.wristSample==false and state.wristMisses>=4 and state.armRetry<=0 then
            state.armRetry=1.2
            allowAmbient(ped,false)
            call("TASK::CLEAR_PED_SECONDARY_TASK","h->",ped)
        end
    end
    state.ringTarget=pinHandsToPair(state,transition or seatedPair)
    if not state.ringTarget then
        for arm=3,4 do
            local side=if arm==3 then -width else width
            local tx,ty,tz=px+side,py-depth,pz+raise
            if torso then
                tx,ty,tz=x+side*r+depth*backx+raise*ux,y+side*t+depth*backy+raise*uy,z+side*u+depth*backz+raise*uz
            end
            local target=basis
            if arm==4 and transition then
                local ring,a,b,c=rightRing(state,basis,tx,ty,tz)
                if ring then
                    target,tx,ty,tz=ring,a,b,c
                    state.ringTarget=true
                end
            end
            call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",
                ped,arm,target,-1,tx,ty,tz,ARM_HELPER,0,if transition then 0 else 80)
        end
    end
    -- Sample every frame in the doorway, also after the seat becomes occupied.
    if state.wristSample==false then state.offPoseTime+=dt end
    state.wristCheck = (state.wristCheck or 0)-dt
    if not transition and not seatedPair and state.wristCheck>0 then return end
    state.wristCheck = if seated and state.wristSample then 0.15 else 0.045
    local left = call("PED::GET_PED_BONE_INDEX","h,u32->i32",ped,34606)
    local right = call("PED::GET_PED_BONE_INDEX","h,u32->i32",ped,22798)
    if left<0 or right<0 or left==right then return end
    local function hand(bone)
        local wx,wy,wz = call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,bone)
        local a,b,c = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",basis,wx,wy,wz)
        local d=if torso then (a-x)*backx+(b-y)*backy+(c-z)*backz else py-b
        return a,b,c,d
    end
    local ax,ay,az,ad = hand(left)
    local bx,by,bz,bd = hand(right)
    local gap = math.sqrt((ax-bx)^2+(ay-by)^2+(az-bz)^2)
    local behind = math.min(ad,bd)>0.06 and gap<0.24
    if not behind then
        state.minRear=math.min(state.minRear or ad,ad,bd)
        state.maxGap=math.max(state.maxGap or gap,gap)
    end
    if state.wristSample ~= behind then
        state.wristSample = behind
        vise.log(string.format("[Handcuffs] %s behind=%s gap=%.2f rear=%.2f/%.2f ring=%s off=%.3fs min=%.2f peak=%.2f",
            state.mode,tostring(behind),gap,ad,bd,tostring(state.ringTarget),state.offPoseTime,
            state.minRear or math.min(ad,bd),state.maxGap or gap))
        state.offPoseTime=0
        if behind then state.minRear,state.maxGap=nil,nil end
    end
    if behind then state.wristMisses=0; return end
    state.wristMisses += 1
    if seatedPair then return end
    if transition and not stepping and not state.reachCorrected then
        state.reachCorrected=true
        allowAmbient(ped,false)
        call("TASK::CLEAR_PED_SECONDARY_TASK","h->",ped)
        -- Do not accumulate the same measurement twice after a reach.
        if not state.ringTarget then pinHandsToPair(state,true) end
    end
    if not seated or state.wristMisses<4 or state.armStage>=2 then return end
    state.wristMisses = 0
    allowAmbient(ped,false)
    call("TASK::CLEAR_PED_SECONDARY_TASK","h->",ped)
    state.armStage += 1
end

-- Compare both the swung handle and the point where it was before opening.
-- A swung rear door can lie closer to the driver's handle than its own.
local OPEN_REACH=2.45
local function doorReach(d,owner)
    local x,y,z=localPoint(d.car,owner)
    if not x then return math.huge end
    local side=if d.panel%2==0 then -1 else 1
    if x*side<0.25 or math.abs(z)>1.65 then return math.huge end
    local hx,hy,hz=doorPoint(d.car,d.panel,true)
    local a,b=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",d.car,hx,hy,hz)
    local o=d.origin
    local sx,sy=if o then o[1] else side,if o then o[2] else doors[d.panel][3]
    return math.min((x-a)^2+(y-b)^2,(x-sx)^2+(y-sy)^2)
end

local function closeHeldDoor(owner,preferred)
    local best,dist=nil,1.9^2
    local function consider(p)
        if p.owner~=owner or not p.holdingDoor or not p.door or not parked(p.car)
            or (preferred and p.car~=preferred) or not doorAjar(p) then return end
        local panel=if p.door==1 then 2 elseif p.door==2 then 1 else 3
        local d={car=p.car,door=p.door,panel=panel,owner=owner,push=0.96,
            origin=p.hingeWatch and p.hingeWatch.origin,manual=true}
        local score=doorReach(d,owner)
        if score<dist then best,dist=d,score end
    end
    for _,p in custody do if p.mode=="seat" then consider(p) end end
    for d in exitHinges do
        local crossing=false
        for _,p in custody do
            if p.mode=="exiting" and p.car==d.car and p.door==d.door then crossing=true;break end
        end
        if not crossing then consider(d) end
    end
    if not best then return false end
    closingDoor=best
    vise.log("[Handcuffs] Hand close selected "..best.door)
    return true
end

local function letDoorSwing(d)
    releaseExitHinge(d.car,d.door)
    for _, passenger in custody do
        if passenger.car==d.car and passenger.door==d.door then releaseDoor(passenger) end
    end
    call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN","h,i32,b->",d.car,d.door,false)
end

-- The exterior push is arm-only. Vehicle exit clips also drive
-- the hips and feet, even when marked upper-body.


-- At a normal driver's exit the open handle is about 47 cm outboard
-- and 57 cm forward. Rotate the facing vector, not the camera.
function HandcuffsDoor.facing(vx,vy,side,pullCar)
    if pullCar then
        -- Mirror the exterior stance about the car, independent of the camera.
        local a=call("ENTITY::GET_ENTITY_HEADING","h->f32",pullCar)+side*0.675
        return -math.sin(a),math.cos(a)
    end
    local scale=1/math.max(math.sqrt(vx*vx+vy*vy)*0.739,0.01)
    return (0.57*vx-side*0.47*vy)*scale,(0.57*vy+side*0.47*vx)*scale
end

-- Use the same entity-relative pathfinding as the hatch approach. The
-- straight-line task takes an unsafe by-value structure on this build.
function HandcuffsDoor.walkTo(ped,anchor,tx,ty,tz,seconds,pace)
    local x,y,z=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",anchor,tx,ty,tz)
    return pcall(call,"TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY","h,h,v3,f32,i32,f32,b,b,b,b,b->",
        ped,anchor,x,y,z,pace or 1.0,math.floor(seconds*1000),0.10,true,true,true,false,false)
end

function HandcuffsDoor.stepTo(d,x,y,z,length)
    local ok,px,py,pz=Helpers.entity_coords(d.owner)
    if not ok then return end
    local side=if doorArm(d.panel)==3 then -1 else 1
    local hx,hy=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",d.car,x,y,z)
    local ax,ay,az=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",d.car,px,py,pz)
    local sx,sy=ax,ay
    local o=d.origin or {side,doors[d.panel][3]}
    local ux,uy=hx-o[1],hy-o[2]
    local swing=math.sqrt(ux*ux+uy*uy)
    if d.pulling then
        -- Stand aft of the latch before it swings out. Leave collisions on.
        sx,sy=hx+side*0.49,hy-0.445
        local travel=math.sqrt((ax-sx)^2+(ay-sy)^2)
        local lead=math.clamp((travel-0.23)*0.4,0,0.12)/math.max(0.01,travel)
        sx,sy=sx+(ax-sx)*lead,sy+(ay-sy)*lead
    elseif length<=0.01 then return
    elseif swing>0.38 and ux*side>0.15 then
        ux,uy=ux/swing,uy/swing
        -- The outward normal of the handle's travel points behind
        -- the open panel. Leave room for both the door and the actor.
        local nx,ny=side*uy,-side*ux
        local outside=(ax-hx)*nx+(ay-hy)*ny
        if outside< -0.10 then return end
        -- Stay outside the handle and step along the car toward the
        -- front on the driver's side. Mirror the stance on the right.
        d.reposition=true
        sx=hx+nx*0.56+ux*0.16
        sy=hy+ny*0.56+uy*0.16
        if d.walks>0 and outside>0.35 then
            -- Correct a short stop from where the actor actually ended up.
            -- Only approach from the outside and never aim for the handle itself.
            sx=hx+(ax-hx)*0.62/length
            sy=hy+(ay-hy)*0.62/length
        end
    else
        sx=hx+(ax-hx)*0.72/length
        sy=hy+(ay-hy)*0.72/length
    end
    if not d.pulling then sx=side*math.max(math.abs(o[1])+0.44,side*sx) end
    -- Never walk through the handle to reach the other side. Reject
    -- an unsafe segment even if both of its endpoints look reachable.
    local mx,my=sx-ax,sy-ay
    local travel2=mx*mx+my*my
    if travel2<0.09^2 then return end
    local along=math.clamp(((hx-ax)*mx+(hy-ay)*my)/travel2,0,1)
    if not d.pulling then
        local closest=(ax+along*mx-hx)^2+(ay+along*my-hy)^2
        if closest+0.0001<math.min(0.50,length)^2 then return end
    end
    local tx,ty=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",d.car,sx,sy,az)
    d.step=math.clamp(0.35+math.sqrt(travel2)/1.35,0.52,1.52)
    d.walkUntil=d.elapsed+d.step
    d.tx,d.ty=tx,ty
    d.bestWalk,d.walkProgress=math.sqrt(travel2),d.elapsed
    local sent,err=HandcuffsDoor.walkTo(d.owner,d.car,tx,ty,pz,d.step)
    if not sent then
        vise.log("[Handcuffs] Step unavailable "..tostring(err))
        d.walkUntil=nil
    end
end

-- Keep the original car and hinge through every correction. A failed
-- turn is not a request for a new walk when the handle is in reach.
function HandcuffsDoor.align(d,x,y,z)
    local owner=d.owner
    local dx,dy=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",owner,x,y,z)
    local length=math.sqrt(dx*dx+dy*dy)
    local side=if doorArm(d.panel)==3 then -1 else 1
    d.range,d.dx,d.dy=length,dx,dy
    d.start=d.start or length
    local ok,px,py=Helpers.entity_coords(owner)
    if not ok then
        if not d.pulling then closingDoor=nil end
        return false
    end
    if d.elapsed>4.8 then
        vise.log(string.format("[Handcuffs] No reach %d dist=%.2f to %.2f xy=%.2f/%.2f steps=%d turns=%d",
            d.panel,d.start,length,dx,dy,d.walks,d.turns))
        closingDoor=nil
        return false
    end
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",owner)
    if d.pulling and not d.placed then
        local ax,ay=localPoint(d.car,owner)
        d.placed=true
        if ax and (length>0.76 or ay>d.origin[2]-0.395 or side*(ax-d.origin[1])<0.35) then
            HandcuffsDoor.stepTo(d,x,y,z,length)
            if d.walkUntil then d.walks+=1;return false end
        end
    end
    if d.walkUntil then
        local remaining=math.sqrt((d.tx-px)^2+(d.ty-py)^2)
        if remaining<d.bestWalk-0.025 then
            d.bestWalk,d.walkProgress=remaining,d.elapsed
        end
        -- Start the shoulder turn on arrival. Retry a stalled approach
        -- without waiting out the entire walking task.
        local stalled=d.elapsed-d.walkProgress>=(if d.pulling then 0.49 else 0.39) and speed<0.16
        if d.elapsed<d.walkUntil+0.18 and not stalled and remaining>math.max(0.105,(if d.pulling then 0.25 elseif d.reposition then 0.245 else 0.39)*speed) and (d.pulling or d.reposition or length>0.68) then
            return false
        end
        d.walkUntil=nil
        d.adjustAt=d.elapsed
        if speed>0.15 then
            call("TASK::TASK_STAND_STILL","h,i32->",owner,200)
            d.adjustAt=d.elapsed+0.24
        end
    end
    -- Walking tasks can stop short or coast into the sweep. Check the
    -- actual position, in car space, before committing either hand.
    if not d.checked and speed<0.14 and d.elapsed>=d.adjustAt and (d.pulling or length<=0.80) then
        local ax,ay=localPoint(d.car,owner)
        local hx,hy=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",d.car,x,y,z)
        if ax and hx then
            local adjust
            if d.pulling then
                local behind=hy-ay
                adjust=behind<0.24 and d.elapsed<1.6
            else
                local edge=if d.origin then side*(hx-d.origin[1]) else 0
                adjust=d.walks==0 and (length<0.44 or (edge>0.32 and (side*(ax-hx)<0.20 or ay<hy-0.57)))
            end
            d.checked=true
            if adjust then
                d.reposition=true
                HandcuffsDoor.stepTo(d,x,y,z,length)
                if d.walkUntil then
                    d.walks+=1
                    d.stable,d.rotating,d.settling=nil,nil,nil
                    return false
                end
            end
        end
    end
    if length>0.80 and (d.walks==0 or length>0.92) then
        d.stable=nil
        if d.walks<3 and d.elapsed>=d.adjustAt then
            HandcuffsDoor.stepTo(d,x,y,z,length)
            d.adjustAt=d.elapsed+0.24
            if d.walkUntil then
                d.walks+=1
            elseif d.walks==0 then
                -- There is no clear line to the outer side of this door.
                closingDoor=nil
            end
        end
        return false
    end
    if d.pulling and speed>0.14 and not d.rotating and d.elapsed<d.adjustAt+0.10 then return false end
    local fx,fy=HandcuffsDoor.facing(x-px,y-py,side,d.pulling and d.car)
    local goal=call("MISC::GET_HEADING_FROM_VECTOR_2D","f32,f32->f32",fx,fy)
    if d.pulling then
        local handleHeading=math.atan2(px-x,y-py)
        local approach=side*math.atan2(math.sin(goal-handleHeading),math.cos(goal-handleHeading))
        goal=handleHeading+side*math.clamp(approach,0.235,0.61)
    end
    local now=call("ENTITY::GET_ENTITY_HEADING","h->f32",owner)
    local diff=math.atan2(math.sin(goal-now),math.cos(goal-now))
    local tolerance=if d.pulling then 0.085 else 0.13
    if math.abs(diff)>tolerance then
        local dt=math.min(0.05,d.elapsed-(d.rotateAt or d.elapsed-0.03))
        d.rotateAt=d.elapsed
        if not d.rotating then
            d.rotating=d.elapsed
            d.turns+=1
            if speed<0.15 then call("TASK::TASK_ACHIEVE_HEADING","h,f32,i32->",owner,goal%(2*math.pi),550) end
        end
        -- Limit the angular speed on the shortest arc, easing at both ends.
        local ramp=math.clamp((d.elapsed-d.rotating+dt)/0.185,0,1)
        ramp=ramp*ramp*(3-2*ramp)
        local rate=4.60*ramp*math.abs(diff)/math.sqrt(diff*diff+0.38^2)
        call("ENTITY::SET_ENTITY_HEADING","h,f32->",owner,(now+math.clamp(diff,-rate*dt,rate*dt))%(2*math.pi))
        d.stable=nil
        return false
    end
    if dy<0.03 or (not d.pulling and dx*side< -0.13) then return false end
    if d.pulling and not d.settling then
        call("TASK::TASK_STAND_STILL","h,i32->",owner,1100)
        d.settling=d.elapsed
    end
    if speed>0.085 then d.stable=nil;return false end
    d.stable=d.stable or d.elapsed
    return d.elapsed-d.stable>=0.045
end

-- Keep the wrist on its own side throughout the push. In particular,
-- don't issue another movement, turn or playback task once it starts.
function HandcuffsDoor.reach(d,t,x,y,z)
    local owner=d.owner
    local arm=doorArm(d.panel)
    local side=if arm==3 then -1 else 1
    local dx,dy,dz=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",owner,x,y,z)
    if not d.armReady then
        if dy<0.03 or (not d.pulling and dx*side< -0.13) or dx*dx+dy*dy>0.95^2 then return end
        d.armReady=true
        call("PED::SET_PED_CAN_ARM_IK","h,b->",owner,true)
    end
    local follow=d.shut or d.pullAt
    local prev=d.lastIK or d.elapsed
    d.lastIK=d.elapsed
    -- Filter small changes in the grip point before contact. After that
    -- let the wrist follow through without chasing the accelerating door.
    if not d.gripX then
        d.gripX,d.gripY,d.gripZ=dx,dy,dz
    elseif not follow then
        local a=1-math.exp(-(d.elapsed-prev)/0.07)
        d.gripX+=a*(dx-d.gripX)
        d.gripY+=a*(dy-d.gripY)
        d.gripZ+=a*(dz-d.gripZ)
    end
    -- Let the arm solver handle the lift and return. Only the short
    -- motion through the latch needs a changing target.
    local g=math.clamp((t-(if d.pulling then 0.396 else 0.34))/0.225,0,1)
    g=g*g*g*(10+g*(6*g-15))
    local gx=d.gripX+side*(if d.pulling then 0.025+0.165*g else -0.060-0.045*g)
    local gy=d.gripY+(if d.pulling then -0.025-0.30*g else 0.010+0.006*g)
    local gz=d.gripZ-(if d.pulling then 0.112 else 0.076)-0.055*g
    local tx=side*math.clamp(side*gx,if d.pulling then 0.045 else 0.11,0.51)
    local ty=math.clamp(gy,0.065,0.61)
    call("PED::SET_IK_TARGET","h,i32,h,i32,v3,i32,i32,i32->",owner,arm,owner,-1,tx,ty,gz,ARM_HELPER,410,395)
end

local function outsideCloseFrame(d:any,dt:number,x:number,y:number,z:number)
    local owner,car=d.owner,d.car
    if call("PED::IS_PED_RAGDOLL","h->b",owner) or doorBroken(car,d.door) then
        closingDoor=nil
        return
    end
    local angle=call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",car,d.door)
    if not d.elapsed then
        d.elapsed,d.gap,d.range=0,-1,-1
        d.walks,d.turns,d.adjustAt=0,0,0
        d.wrist=call("PED::GET_PED_BONE_INDEX","h,u32->i32",owner,if doorArm(d.panel)==3 then 34606 else 22798)
    end
    d.elapsed+=dt
    if angle<=0.005 then
        vise.log(string.format("[Handcuffs] Closed %d %.2fs %.2f to %.2f xy=%.2f/%.2f hand=%.2f push=%.2f drift=%.3f",
            d.panel,d.elapsed,d.start or -1,d.range,d.dx or 0,d.dy or 0,d.gap,d.pushGap or -1,d.drift or 0))
        closingDoor=nil
        return
    end
    if not d.issued then
        if not HandcuffsDoor.align(d,x,y,z) then return end
        d.issued=d.elapsed
        local ok,px,py=Helpers.entity_coords(owner)
        if ok then d.px,d.py,d.drift=px,py,0 end
        vise.log(string.format("[Handcuffs] Ready %d xy=%.2f/%.2f after=%.2fs steps=%d turns=%d",d.panel,d.dx,d.dy,d.elapsed,d.walks,d.turns))
    end
    local t=d.elapsed-d.issued
    -- Ignore only this pair for the current frame of the exterior push.
    -- The approach, ordinary entry and the opening swing keep collisions.
    call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",owner,car,true)
    if d.px then
        local ok,px,py=Helpers.entity_coords(owner)
        if ok then d.drift=math.max(d.drift,math.sqrt((px-d.px)^2+(py-d.py)^2)) end
    end
    if d.wrist>=0 and (not d.shut or d.elapsed-d.shut<0.41) then
        local u,v,w=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",owner,d.wrist)
        HandcuffsDoor.reach(d,t,x,y,z)
        local gap=math.sqrt((x-u)^2+(y-v)^2+(z-w)^2)
        if d.gap<0 or d.gap>gap then d.gap=gap end
    end
    if not d.shut then
        if t<0.36 or (t<0.42 and (d.gap<0 or d.gap>0.23)) then return end
        d.pushGap=d.gap
        letDoorSwing(d)
        d.shut,d.progress,d.lastAngle=d.elapsed,d.elapsed,angle
        call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",car,d.door,false)
    else
        if angle<d.lastAngle-0.01 then
            d.lastAngle,d.progress=angle,d.elapsed
        end
        -- Allow the first push to finish, including on slow hinges. If
        -- it sticks, assist this hinge without replaying the actor's motion.
        if d.elapsed-d.shut<0.56 or (d.elapsed-d.progress<0.25 and d.elapsed-d.shut<1.6) then return end
        if angle<=0.08 and not d.latch then
            call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",car,d.door,true)
            d.latch=true
            return
        elseif not d.repushed and angle>0.08 then
            d.repushed=true
            d.progress,d.lastAngle=d.elapsed,angle
            call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",car,d.door,false)
            return
        elseif d.repushed and d.elapsed-d.progress<0.54 then
            return
        end
        vise.log(string.format("[Handcuffs] Obstructed %d angle %.2f hand=%.2f xy=%.2f/%.2f",d.panel,angle,d.gap,d.dx,d.dy))
        closingDoor=nil
    end
end

local function closeDoorFrame(dt)
    local d = closingDoor
    if not d then return end
    local owner, car = d.owner, d.car
    if not parked(car) or Helpers.player_ped() ~= owner or not Helpers.entity_exists(owner)
        or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",owner,not d.byF,false,false)
        or call("ENTITY::IS_ENTITY_DEAD", "h->b", owner) then
        closingDoor = nil
        return
    end
    local x,y,z = doorPoint(car, d.panel, true)
    local reach=if d.byF then OPEN_REACH else 2.1
    if not closeTo(owner,x,y,z,reach) and (not d.manual or doorReach(d,owner)>reach^2) then
        closingDoor=nil
        return
    end
    if d.byF then
        outsideCloseFrame(d,math.min(dt,0.1),x,y,z)
        return
    end
    d.push -= math.min(dt, 0.15)
    if d.push <= 0 then closingDoor = nil; return end
    if not d.turned then
        call("TASK::TASK_TURN_PED_TO_FACE_COORD","h,v3,i32->",owner,x,y,z,550)
        d.turned=true
    end
    handTarget(owner,doorArm(d.panel),x,y,z)
    if d.push <= 0.48 and not d.shut then
        letDoorSwing(d)
        if doorAjar(d) or d.open then
            call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",car,d.door,false)
        end
        d.shut = true
        vise.log("[Handcuffs] Manual close, door " .. d.door)
    elseif d.shut and not d.checked and d.push<=0.10 then
        d.checked=true
        if doorAjar(d) then
            call("VEHICLE::SET_VEHICLE_DOOR_SHUT","h,i32,b->",car,d.door,true)
        end
    end
end

local function holdSeat(state)
    preventResistance(state)
    allowAmbient(state.ped,false)
    call("TASK::TASK_PAUSE", "h,i32->", state.ped, 60000)
    state.seatHold = 58
end

local function updateSeat(state, dt)
    local car, ped, seat = state.car, state.ped, state.seat
    local aboard = riding(ped)
    if state.mode == "exiting" then
        if Helpers.entity_exists(car) then
            local leaving=call("AITRANSPORT::IS_PED_EXITING_TRANSPORT","h,h->b",ped,car)
            if leaving or aboard then state.outsideTime=0 end
            if leaving and state.wait>0 then return end
            if aboard then
                if state.wait<=0 and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",car,seat)==ped
                    and call("PED::IS_PED_SITTING_IN_VEHICLE","h,h->b",ped,car) then
                    state.mode,state.seatHold,state.wait="seat",0,nil
                    releaseExitHinge(car,state.door)
                end
                return
            end
            state.outsideTime=(state.outsideTime or 0)+dt
            if state.outsideTime<0.24 and state.wait>0 then return end
        end
    elseif Helpers.entity_exists(car) and not call("ENTITY::IS_ENTITY_DEAD", "h->b", car) then
        local occupant = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, seat)
        if occupant == ped and aboard then
            if (state.guardTime or 0)<=0 then restrainDoorArms(state) end
            state.recoverIn=nil
            state.seatHold -= dt
            local driver = Helpers.entity_exists(state.owner) and riding(state.owner)
            if state.seatHold <= 0 or driver ~= state.driver then
                state.driver = driver
                holdSeat(state)
            end
            return
        end
        -- Brief gaps in the seat query do not mean the actor has disembarked.
        -- Never warp a pedestrian back after they have left the vehicle.
        state.recoverIn=(state.recoverIn or 1.8)-dt
        if state.recoverIn>0 then return end
    end
    if aboard then return end
    releaseDoor(state)
    state.lastRide,state.ringTarget=car,nil
    if state.mode=="exiting" then state.stepOut=1.6 end
    state.car, state.mode, state.seat, state.wait = nil, "ground", nil, nil
    state.recoverIn,state.outsideTime,state.driver,state.needsCustodyOrder=nil,nil,nil,nil
    state.armPhase=nil
    backPose(state)
    orderCustodyMovement(state, false)
end

-- Poll the final seat transition each frame. Replace the entry task with
-- seated idle once, without clearing the main task or warping the passenger.
local function confirmPassenger(state,occupant)
    local car,ped=state.car,state.ped
    if occupant~=ped or not call("PED::IS_PED_SITTING_IN_VEHICLE","h,h->b",ped,car) then return false end
    state.mode,state.wait,state.entryDoor="seat",nil,nil
    state.wasFollowing,state.walkIn=nil,nil
    state.driver=Helpers.entity_exists(state.owner) and riding(state.owner)
    if state.holdingDoor and parked(car) then
        state.guardTime,state.holdCheck,state.guardPulse=3,0.65,0.1
        call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN","h,i32,b->",car,state.door,true)
    end
    restrainDoorArms(state)
    holdSeat(state)
    call("TASK::CLEAR_PED_SECONDARY_TASK","h->",ped)
    selectPassenger(state)
    local reach=call("PED::GET_PED_CONFIG_FLAG","h,i32->b",ped,13)
    local leave=call("PED::GET_PED_CONFIG_FLAG","h,i32->b",ped,546)
    vise.log(string.format("[Handcuffs] Passenger seated. Door reach=%s leave open=%s",tostring(reach),tostring(leave)))
    return true
end

local SeatMotion = {}

-- Build short walking legs in vehicle space. A passenger on the wrong
-- side goes around a bumper. A passenger ahead of the open door goes
-- around its outer edge. The last leg always ends beside the seat.
function SeatMotion.route(state,x,y,alternate)
    local side=math.sign(state.approachX)
    local target=state.approachY-0.15
    local center,size=modelBounds(call("ENTITY::GET_ENTITY_MODEL","h->u64",state.car))
    local half,rear,front=1.04,-3.04,3.04
    if center and size[1]>1.2 and size[1]<3.2 and size[2]>2.5 and size[2]<11 then
        half=size[1]*0.5
        rear=center[2]-size[2]*0.5-0.58
        front=center[2]+size[2]*0.5+0.58
    end
    local lane=math.max(1.48,half+0.43)
    local outer=math.max(lane+0.94,half+1.50)+(if alternate then 0.45 else 0)
    local path={}
    local function via(u,v)
        path[#path+1]={x=side*u,y=v}
    end
    local u=x*side
    if u<half-0.08 then
        local around=if math.abs(front-y)+math.abs(front-target)+1.2<math.abs(rear-y)+math.abs(rear-target) then front else rear
        if y>rear+0.22 and y<front-0.22 then
            if alternate and u<0 then around=if around==rear then front else rear end
            via((if u<0 then -1 else 1)*math.max(lane,math.min(math.abs(u),outer)),around)
        else
            around=if y>=front-0.22 then front else rear
        end
        via(if around==front then outer else lane,around)
        if around==front then via(outer,target-0.15) end
    elseif y>target+0.68 then
        if u<outer-0.25 then via(outer,y) end
        via(outer,target-0.15)
    end
    via(lane,target)
    return {path=path,index=1,retries=0,alternate=alternate}
end

function SeatMotion.approach(state,x,y,z,dt)
    local r=state.walkIn
    if not r then
        r=SeatMotion.route(state,x,y)
        state.walkIn=r
        local ax,ay,length=x,y,0
        for _,pt in r.path do
            length+=math.sqrt((pt.x-ax)^2+(pt.y-ay)^2)
            ax,ay=pt.x,pt.y
        end
        state.wait=math.max(state.wait or 0,math.min(38,length+5+1.5*(#r.path-1)))
    end
    local goal=r.path[r.index]
    local dx,dy=x-goal.x,y-goal.y
    local distance=math.sqrt(dx*dx+dy*dy)
    local last=r.index==#r.path
    local dest=r.path[#r.path]
    if x*math.sign(dest.x)>1.10 and math.abs(x-dest.x)<=0.32 and y-dest.y>=-.36 and y-dest.y<=.12 and math.abs(z)<1.15 then
        -- Let the native entry take over the final step without a second stop.
        return true
    end
    if not last and distance<=0.35 then
        r.index+=1
        r.best,r.deadline,r.retries=nil,nil,0
        return false
    end
    -- Progress toward an intermediate corner can increase the distance
    -- to the seat. Track this leg separately and don't restart a good walk.
    if not r.best or distance<r.best-0.09 then
        r.best,r.idle=distance,0
    else
        r.idle+=dt
    end
    if r.deadline then
        r.deadline-=dt
        -- A clear path to the exact mark is not required for native entry.
        -- Only hand off on the chosen side, near and behind the open hinge.
        if r.idle>=1 and x*math.sign(dest.x)>1.10 and math.abs(z)<1.15
            and y<=dest.y+.45 and (x-dest.x)^2+(y-dest.y)^2<=2.1^2 then
            return true
        end
        if r.deadline>0 and r.idle<1.35 then return false end
        r.retries+=1
        if r.retries>=2 and r.alternate then
            endApproach(state,"no progress around door")
            return false
        end
        if r.retries>=2 then
            local alt=SeatMotion.route(state,x,y,true)
            if #alt.path==1 and last then
                table.insert(alt.path,1,{x=dest.x+math.sign(dest.x)*0.63,y=dest.y-0.64})
            end
            state.walkIn=alt
            return false
        end
    end
    local tx,ty,tz=call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",state.car,goal.x,goal.y,z)
    local seconds=math.clamp(1.0+distance,1.25,23)
    local sent=false
    if r.retries%2==0 then
        sent=HandcuffsDoor.walkTo(state.ped,state.car,tx,ty,tz,seconds)
    end
    if not sent then
        if distance>=3.6 or not HandcuffsDoor.stepRelative(state.ped,state.car,goal.x,goal.y,z,seconds) then
            call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY","h,h,v3,f32,i32,f32,b,b,b,b,b->",
                state.ped,state.car,goal.x,goal.y,z,1.35,math.floor(seconds*1000),0.12,true,true,true,false,false)
        end
    end
    r.idle,r.deadline=0,seconds
    vise.log(string.format("[Handcuffs] Walk seat %d leg %d/%d at %.2f %.2f to %.2f %.2f retry=%d",state.seat,r.index,#r.path,x,y,goal.x,goal.y,r.retries))
    return false
end

local function updateTransport(state,dt)
    local car, ped, owner = state.car, state.ped, state.owner
    if not Helpers.entity_exists(car) then return endApproach(state,"vehicle gone") end
    local occupant = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, state.seat)
    if confirmPassenger(state,occupant) then return end
    if state.wait <= 0 then
        local why = if state.attempts>0 then "seat not confirmed" else "door approach timed out"
        return endApproach(state,why)
    end
    if not parked(car) or not state.holdingDoor then return endApproach(state,"vehicle moved or door unavailable") end
    if occupant ~= ped and Helpers.entity_exists(occupant) then return endApproach(state,"seat occupied") end
    if Helpers.player_ped() ~= owner or not Helpers.entity_exists(owner) or call("ENTITY::IS_ENTITY_DEAD","h->b",owner) then
        return endApproach(state,"player gone")
    end
    if occupant == ped or riding(ped) then return end
    if not doorOpen(state) then
        if state.attempts==0 then return endApproach(state,"door closed") end
        return
    end
    -- Wait out a stun without losing the selection. Never move a ragdoll.
    if call("PED::IS_PED_RAGDOLL","h->b",ped) then return end
    if state.attempts > 0 then return end
    local x,y,z = localPoint(car,ped)
    -- The player may stand between the passenger and the selected car.
    -- Both can be in command range while more than 10 m apart.
    if not x or math.abs(z)>1.6 or x*x+y*y>(2*ORDER_RANGE)^2 then return end
    if not SeatMotion.approach(state,x,y,z,dt) then return end
    local distance = math.sqrt((x-state.approachX)^2+(y-state.approachY)^2)
    local ok,ox,oy,oz = Helpers.entity_coords(owner)
    if not ok or not closeTo(car,ox,oy,oz,ORDER_RANGE) or not closeTo(ped,ox,oy,oz,ORDER_RANGE) then
        return endApproach(state,"too far from car or passenger")
    end
    if not call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",car,state.seat) then
        return endApproach(state,"seat no longer free")
    end
    -- Recheck the selected hinge and seat after the approach. Never
    -- substitute a free seat or directly place an NPC through the car.
    if doorBroken(car,state.door) then
        return endApproach(state,"door damaged")
    end
    local side = if state.approachX<0 then 0x20000 else 0x40000
    local flags = bit32.bor(0x100,0x10000,side,0x100000,0x800000)
    prepareVehiclePose(state)
    state.attempts,state.wait = 1,11
    -- Keep door collision during the last approach. The native entry owns the crossing.
    call("TASK::TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",ped,car,10000,state.seat,1.10,flags)
    vise.log(string.format("[Handcuffs] Animated entry seat %d hinge %d distance %.2f from %.2f %.2f",
        state.seat,state.door,distance,x,y))
end

-- GET_CLOSEST_VEHICLE may omit a parked car after a passenger boards.
-- Keep known handles eligible across the latch, even on the opposite side.
local DoorCars={ttl=0,radius=0,retry=0,nearby={}}
function DoorCars.scan(owner,x,y,z,radius)
    local c=DoorCars
    if c.owner==owner and c.radius>=radius and c.ttl>0 and (x-c.x)^2+(y-c.y)^2+(z-c.z)^2<0.7^2 then
        return c.nearby
    end
    c.owner,c.x,c.y,c.z,c.ttl,c.radius=owner,x,y,z,0.35,radius
    table.clear(c.nearby)
    local created,set=pcall(call,"ITEMSETS::CREATE_ITEMSET","b->i32",true)
    if not created then return c.nearby end
    local checked,valid=pcall(call,"ITEMSETS::IS_ITEMSET_VALID","i32->b",set)
    if not checked or not valid then return c.nearby end
    local ok=pcall(function()
        call("ENTITY::_GET_ENTITIES_NEAR_POINT","v3,f32,i32,i32->i32",x,y,z,radius+0.7,set,2)
        for i=0,math.min(31,call("ITEMSETS::GET_ITEMSET_SIZE","i32->i32",set)-1) do
            local item=call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET","i32,i32->i32",i,set)
            local resolved,car=pcall(call,"MISC::_GET_VEHICLE_FROM_INDEXED_ITEM","i32->h",item)
            if resolved and Helpers.entity_exists(car) then table.insert(c.nearby,car) end
        end
    end)
    pcall(call,"ITEMSETS::DESTROY_ITEMSET","i32->",set)
    if not ok then c.ttl=0.1 end
    return c.nearby
end

local function nearestCar(x, y, z, radius)
    local limit=radius or 5.0
    local closest,best=nil,limit*limit
    for _,car in DoorCars.scan(Helpers.player_ped(),x,y,z,limit) do
        if not parked(car) then continue end
        local ok,a,b,c=Helpers.entity_coords(car)
        if ok then
            local d=(a-x)^2+(b-y)^2+(c-z)^2
            if d<=best and call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",call("ENTITY::GET_ENTITY_MODEL","h->u64",car)) then
                closest,best=car,d
            end
        end
    end
    return closest
end

-- With no lock-on, accept a nearby car only when looking at its cabin.
local function inView(car, x, y, z)
    if not parked(car) or not closeTo(car, x, y, z, 5) then return nil end
    local sx, sy = buffer.create(8), buffer.create(8)
    for _, offset in {0, -1.0, 1.0} do
        local a, b, c = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", car, 0, offset, 0.45)
        if call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD", "v3,buf,buf->b", a, b, c, sx, sy)
            and math.abs(buffer.readf32(sx, 0)-0.5) <= 0.16 and math.abs(buffer.readf32(sy, 0)-0.5) <= 0.24 then
            return car
        end
    end
    return nil
end

local function viewedCar(key, player, x, y, z)
    local mode = if key == 4 then "seat" else "trunk"
    for _, state in custody do
        if state.owner == player and state.mode == mode and inView(state.car, x, y, z) then return state.car end
    end
    if key == 5 then return inView(nearestCar(x, y, z), x, y, z) end
end

local function loadTrunk(state, x, y, z, selectedCar)
    local ped = state.ped
    if state.mode ~= "ground" or riding(ped) or not closeTo(ped, x, y, z, 8) then
        return
    end
    local car = selectedCar or nearestCar(x, y, z, 7)
    if not selectedCar and (not parked(car) or not bootOpen(car)) then
        local ok, a,b,c = Helpers.entity_coords(ped)
        if ok then car = nearestCar(a,b,c,7) end
    end
    if not parked(car) or not closeTo(car, x, y, z, 7) then
        return
    end
    local model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
    if not call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", model) then
        return
    end


    for _, other in custody do
        if other.car == car and other.boot then return end
    end
    if not bootOpen(car) then
        vise.log("[Handcuffs] No open trunk detected near target.")
        return
    end
    local space = bootSpace(car, state.owner)
    if not space then return end
    state.car, state.boot, state.seat = car, space, nil
    requestBoot(state, false)
end

-- Only an explicit release sends a ped away. Reload cleanup must not
-- issue commands to passengers or affect the vehicle's other occupants.
local departing = {}
-- One temporary vehicle restriction for all releasees from the same car.
local function protectRide(d,car)
    if not car or d.car or not parked(car) then return end
    for _,other in departing do
        if other.car==car then d.car=car; return end
    end
    call("VEHICLE::SET_VEHICLE_CAN_BE_USED_BY_FLEEING_PEDS","h,b->",car,false)
    d.car=car
end

local function finishDeparture(ped)
    local d = departing[ped]
    if not d then return end
    departing[ped] = nil
    if d.car and Helpers.entity_exists(d.car) then
        local shared=false
        for _,other in departing do
            if other.car==d.car then shared=true; break end
        end
        if not shared and call("ENTITY::IS_ENTITY_A_VEHICLE","h->b",d.car) then
            call("VEHICLE::SET_VEHICLE_CAN_BE_USED_BY_FLEEING_PEDS","h,b->",d.car,true)
        end
    end
    if d.blocked and Helpers.entity_exists(ped) then
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ped,false)
    end
end

local function updateDepartures(dt)
    for ped,d in departing do
        d.time -= dt
        d.delay -= dt
        if d.time <= 0 or custody[ped] or (stopped and stopped.ped == ped)
            or not Helpers.entity_exists(ped) or not Helpers.entity_exists(d.owner)
            or call("PED::IS_PED_A_PLAYER","h->b",ped)
            or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)
            or call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",ped) then
            finishDeparture(ped)
        elseif d.delay <= 0 then
            d.delay = 0.10
            if riding(ped) then
                local car = call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
                if parked(car) and (d.exits or 0) < 3 and (not d.nextExit or d.time <= d.nextExit) then
                    protectRide(d,car)
                    call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",ped,0,LEAVE_OPEN)
                    d.nextExit,d.exits = d.time-2.5,(d.exits or 0)+1
                end
                d.flee = true
            elseif not call("PED::IS_PED_RAGDOLL","h->b",ped) then
                local entering = call("PED::GET_VEHICLE_PED_IS_ENTERING","h,b->h",ped,false)
                -- A real target can appear before the generic getting-in flag.
                if Helpers.entity_exists(entering) and call("ENTITY::IS_ENTITY_A_VEHICLE","h->b",entering) then
                    protectRide(d,entering)
                    if entering~=d.interrupted or d.time<=(d.retryEntry or 0) then
                        d.interrupted,d.flee,d.retryEntry=entering,true,d.time-0.65
                    end
                else
                    d.interrupted=nil
                end
                if d.checkFlee and d.time<=d.checkFlee then
                    local running = call("PED::IS_PED_FLEEING","h->b",ped)
                    if not running then d.flee=true end
                    d.checkFlee=d.time-1.5
                end
                if d.flee then
                    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",ped,false,true)
                    call("PED::RESET_PED_LAST_VEHICLE","h->",ped)
                    call("TASK::TASK_FLEE_PED","h,h,i32,u64->",ped,d.owner,0,"0x0000000000000000")
                    d.flee,d.checkFlee = false,d.time-1.5
                    if not d.ordered or d.interrupted then
                        vise.log("[Handcuffs] Flee ordered, protected ride="..tostring(d.car~=nil).." interrupted="..tostring(d.interrupted~=nil))
                        d.ordered=true
                    end
                end
            end
        end
    end
end

local function free(state,sendAway)
    local ped = state.ped
    if state.dead then sendAway=false end
    custody[ped] = nil
    if pendingSpeech and pendingSpeech.prisoner==state then pcall(finishThreat) end
    if sendAway and state.mode=="seat" then keepExitHinge(state) end
    releaseDoor(state)
    removeVisual(state, "released")
    clearBackPose(state)
    if sendAway then
        -- Transfer the block already owned by the cuff script until the
        -- pedestrian is away from the vehicle, then return ambient control.
        local d={owner=state.owner, time=30, delay=0, flee=true, blocked=state.blockedEvents}
        departing[ped]=d
        protectRide(d,state.car or state.lastRide)
        state.blockedEvents = nil
    end
    restoreSuspect(state)
    if not state.dead and not sendAway and not riding(ped) then call("TASK::CLEAR_PED_TASKS", "h,b,b->",ped,true,false) end
    Arrest.releasePed(state)
end

local function unload(state, x, y, z)
    if state.mode ~= "seat" and state.mode ~= "trunk" then return end
    if state.missingFor then return end
    if not parked(state.car) or not closeTo(state.car, x, y, z, if state.boot then 7 else 5) then
        return
    end
    if state.mode == "seat" then
        -- A leave task at a closed door contains its own opening animation.
        if not doorOpen(state) or (closingDoor and closingDoor.car==state.car and closingDoor.door==state.door) then
            vise.log("[Handcuffs] Open this passenger door with F before 4.")
            return
        end
        if call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",state.car,state.seat)~=state.ped then return end
        keepExitHinge(state)
        prepareVehiclePose(state)
        call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",state.ped,state.car,true)
        call("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", state.ped, 0, LEAVE_OPEN)
        state.mode,state.wait,state.outsideTime="exiting",5,0
        pinHandsToPair(state,true)
        return
    end
    if state.dead then
        if bootOpen(state.car) or doorBroken(state.car,BOOT_DOOR) then
            restoreTrunk(state,true)
            vise.log("[Handcuffs] Body unloaded behind vehicle.")
        end
    elseif bootOpen(state.car) then
        requestBoot(state, true)
    end
end

local function blockWeaponInput()
    call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0xF84FA74F, true) -- INPUT_AIM
    call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0x07CE1E61, true) -- INPUT_ATTACK
    call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0xF8982F00, true) -- INPUT_INTERACT_LOCKON
end

local function transporting(state)
    return state.mode == "boarding"
end

-- Only one loading order runs at a time. Once the entry animation starts,
-- the game owns the transition and a second order must not interrupt it.
function HandcuffsDoor.walkingPassenger(owner)
    for _,state in custody do
        if state.owner==owner and ((transporting(state) and state.attempts==0)
            or (state.mode=="hatch" and state.boot and not state.boot.leaving)) then
            return state
        end
    end
end

function Arrest.recordDeath(state)
    local b=state.boot
    state.dead=true
    state.escorting,state.walkIn,state.wait=false,nil,nil
    vise.log("[Handcuffs] Death in "..state.mode..", retained="..tostring(state.retained==true))
    releaseDoor(state)
    clearEscortWalk(state)
    if b and b.pinned and (state.mode=="trunk" or (b.progress or 0)>=SILL) then
        b.breath,b.leaving=nil,false
        stayInside(state)
        return
    end
    -- A body on foot or in a normal seat stays where the game's physics
    -- left it. It no longer accepts escort, seat or animation orders.
    if b then restoreTrunk(state) end
    state.car,state.mode=nil,"body"
end

local function update(state, dt)
    local ped, mode = state.ped, state.mode
    if not Helpers.entity_exists(ped) then
        -- Ignore a brief failed lookup without touching the invalid handle.
        state.missingFor=(state.missingFor or 0)+dt
        if state.missingFor<1 then return end
        vise.log("[Handcuffs] Ped handle missing in "..mode..", recorded dead="..tostring(state.dead==true))
        releaseDoor(state)
        if state.boot then restoreTrunk(state) end
        removeVisual(state, "ped missing")
        custody[ped] = nil
        return
    end
    state.missingFor=nil
    if not state.dead and call("ENTITY::IS_ENTITY_DEAD","h->b",ped) then Arrest.recordDeath(state) end
    if state.dead then
        if state.boot and not Helpers.entity_exists(state.car) then
            vise.log("[Handcuffs] Vehicle missing, restoring body visibility.")
            restoreTrunk(state)
        end
        return
    end
    state.cuffRetry = math.max(0,(state.cuffRetry or 0)-dt)
    if (mode=="ground" or mode=="seat")
        and not call("PED::IS_PED_RAGDOLL","h->b",ped) then
        backPose(state)
    end
    if mode == "ground" then
        state.handsIn = (state.handsIn or 0) - dt
        if state.handsIn <= 0 then
            state.handsIn = 0.45
            emptyHands(state,false)
        end
        return keepInCustody(state)
    end

    if state.wait then state.wait -= dt end
    if state.boot then return updateBoot(state) end
    if transporting(state) then
        return updateTransport(state,dt)
    elseif mode == "seat" or mode == "exiting" then
        updateSeat(state, dt)
    end
end

local function nextPassenger(player, x, y, z)
    local best
    for _, state in custody do
        if state.owner == player and state.mode == "ground" and Helpers.entity_exists(state.ped)
            and closeTo(state.ped, x, y, z, 4) and (not best or state.priority > best.priority) then
            best = state
        end
    end
    return best
end

local function inCar(car, mode)
    local best,open
    for _, state in custody do
        if state.car~=car or state.mode~=mode then continue end
        if not best or state.priority>best.priority then best=state end
        if mode=="seat" and state.door and Helpers.entity_exists(car) and doorOpen(state)
            and not (closingDoor and closingDoor.car==car and closingDoor.door==state.door)
            and (not open or state.priority>open.priority) then open=state end
    end
    return open or best
end

-- The driver and trunk keep the game's input. Other handles use F on
-- the rising edge, independently of whether a label can be drawn.
local hasPrompts=vise.ui~=nil and type(vise.ui.on_hud)=="function"
local ENTER_CONTROL=0xCEFD9220
local FRONT_HOLD=0.45
local doorKey: {wasDown:boolean,consumed:boolean?,near:any,opened:any,action:any,front:any,handoff:number}={wasDown=false,handoff=0}
local function clearDoorPrompt()
    doorKey.near=nil
end

local function samePanel(a:any,b:any): boolean
    return a~=nil and b~=nil and a.car==b.car and a.panel==b.panel and a.owner==b.owner
end

local function availablePanel(d)
    if not parked(d.car) or doorBroken(d.car,d.door) then return false end
    for _,other in custody do
        if other.car==d.car and other.door==d.door and (other.mode=="boarding" or other.mode=="exiting") then
            return false
        end
    end
    return true
end

function DoorCars.panel(owner,car,last)
    local a,b,c=localPoint(car,owner)
    if not a or math.abs(a)<0.6 or math.abs(c)>1.35 then return nil,math.huge end
    local count=call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",car)
    if count<1 or not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",call("ENTITY::GET_ENTITY_MODEL","h->u64",car)) then return nil,math.huge end
    local best,score=nil,math.huge
    for panel=if a<0 then 0 else 1,math.min(3,count),2 do
        local bone=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",car,doors[panel][1])
        if bone<0 and panel>1 then continue end
        local wx,wy,wz=doorPoint(car,panel,true)
        local ox,oy,oz=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",car,wx,wy,wz)
        if not ox or ox*a<=0 or math.abs(oz-c)>1.6 then continue end
        local d={owner=owner,car=car,panel=panel,door=hinges[panel],seat=panel-1,manual=true}
        d.open=doorAjar(d)
        local sx,sy=ox,oy
        if samePanel(d,last) and last.origin then
            local o=last.origin
            -- The latch angle may lag behind the visible handle.
            local moved=(ox-o[1])^2+(oy-o[2])^2+(oz-o[3])^2
            if moved>0.03^2 then d.open=true end
            if d.open then d.origin=o; sx,sy=o[1],o[2] end
        elseif d.open then
            sx,sy=if a<0 then -1 else 1,doors[panel][3]
        end
        -- A native pull can finish behind the rear wheel. Keep that
        -- side reachable without extending over the middle of the boot.
        local ajar=d.open and panel~=0
        local reach=if ajar then OPEN_REACH elseif panel~=0 then 1.75 else 1.42
        local behind=if ajar and panel>1 and math.abs(a)>0.98 then 2.15 else 1.05
        if b<math.min(oy,sy)-behind then continue end
        local hit=(a-ox)^2+(b-oy)^2
        local base=(a-sx)^2+(b-sy)^2
        local dist=math.min(hit,base)
        if dist>reach^2 then continue end
        -- Retain the last door through its swing, unless the player
        -- has moved to the next handle (in particular the driver).
        if ajar and samePanel(d,last) and math.abs(b-sy)<0.80 then
            dist*=0.58
        end
        if dist<score and availablePanel(d) then
            d.origin=d.origin or {sx,sy,oz}
            -- A rear door swings forward alongside the driver. Standing
            -- at the driver's handle must still allow ordinary entry.
            if panel==0 and math.abs(b-sy)<0.48 and base<1.10^2 then return d,base end
            score,best=dist,d
        end
    end
    return best,score
end

-- When the last follower sits down, keep F only at that passenger's handle.
function HandcuffsDoor.seated(owner,d)
    if not owner then return false end
    for ped,state in custody do
        if state.owner==owner and state.mode=="seat" and state.car and state.seat and state.seat>=0
            and (not d or (d.owner==owner and d.car==state.car and d.door==state.door and d.seat==state.seat))
            and Helpers.entity_exists(state.car) and Helpers.entity_exists(ped)
            and not call("ENTITY::IS_ENTITY_DEAD","h->b",ped)
            and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",state.car,state.seat)==ped then
            return state
        end
    end
    return false
end

local function findSideDoor(owner:string?): any
    if not owner or not Helpers.entity_exists(owner)
        or call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",owner)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",owner)
        or call("PED::IS_PED_RAGDOLL","h->b",owner) then return end
    local ok,x,y,z=Helpers.entity_coords(owner)
    if not ok then return end
    local last=doorKey.opened
    local escort=HandcuffsDoor.hasFollower()
    local seen={}
    local best,score=nil,math.huge
    local function consider(car)
        if not car or seen[car] then return end
        seen[car]=true
        if not parked(car) or not closeTo(car,x,y,z,5.5) then return end
        local d,dist=DoorCars.panel(owner,car,last)
        if d and dist<score and (escort or HandcuffsDoor.seated(owner,d)) then best,score=d,dist end
    end
    if last and last.owner==owner then consider(last.car) end
    for _,state in custody do
        if state.owner==owner then consider(state.car or state.lastRide) end
    end
    if escort then for _,car in DoorCars.scan(owner,x,y,z,5.5) do consider(car) end end
    if best and best.panel==1 then
        for _,state in custody do
            if state.owner==owner and state.car==best.car and state.seat==0 and state.mode=="seat" then
                best.cuffedPassenger=true
                break
            end
        end
    end
    return best
end

-- Project one compact label on the moving handle. A standalone interaction
-- would compete with vehicle entry and force the game's full-size button.
local doorHint={x=0,y=0,visible=false,bx=buffer.create(8),by=buffer.create(8)}
do
    local ok,draw=pcall(require,"ui_kit_draw")
    if ok and type(draw)=="table" and type(draw.cap_size)=="function" then doorHint.draw=draw;hasPrompts=true end
end

function doorHint.paint(draw,h)
    local x,y=h.x*draw.width(),h.y*draw.height()
    -- The HUD uses 1080 reference units, so the 18-unit key is 24 px at 1440p.
    local white,black={255,255,255,1},{5,5,6,1}
    draw.round_rect(x-9,y-9,18,18,2.7,white)
    draw.text("F",x,y-5,{size=draw.cap_size(10,"heavy"),face="heavy",color=black,align="center",capline=true})
    local label={size=draw.cap_size(12,"condensed"),face="condensed",color=black,capline=true,tracking=0.35}
    local tx,ty=x+14,y-6
    draw.text(h.label,tx-1,ty-1,label)
    draw.text(h.label,tx+1,ty-1,label)
    draw.text(h.label,tx-1,ty+1,label)
    draw.text(h.label,tx+1,ty+1,label)
    label.color=white
    draw.text(h.label,tx,ty,label)
end

function doorHint.frame(h,dt)
    local draw=h.draw
    if h.w then draw.set_screen(h.w,h.height) end
    draw.begin_frame(dt)
    local native=draw.backend()=="game"
    local ok,err=true,nil
    if native and h.visible then ok,err=pcall(h.paint,draw,h) end
    if #h.rows>0 then
        local good,why=pcall(h.panel,draw,h)
        if not good then
            table.clear(h.rows)
            if not h.failed then vise.log("[HC HUD] "..tostring(why));h.failed=true end
        end
    end
    draw.end_frame()
    if not ok then error(err) end
    return native
end

local function updateDoorHint(dt)
    local h,d=doorHint,doorKey.near
    h.visible=false
    if not d or not Helpers.entity_exists(d.car) then return end
    h.label=d.label
    local x,y,z=doorPoint(d.car,d.panel,true)
    h.native=false
    local projected=call("GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD","v3,buf,buf->b",x,y,z,h.bx,h.by)
    local sx,sy=buffer.readf32(h.bx,0),buffer.readf32(h.by,0)
    -- The action is still available when a close camera crops the handle.
    if projected and sx>0 and sx<1 and sy>0 and sy<1 then
        h.x,h.y=math.clamp(sx,.025,if #h.label>8 then .76 else .91),math.clamp(sy,.04,.96)
    else
        h.x,h.y=.45,.84
    end
    h.visible=true

end
if vise.ui and type(vise.ui.on_hud)=="function" then
    vise.ui.on_hud(function()
        local h=doorHint
        local ui=vise.ui
        local w,height=ui.viewport_size()
        if w<=0 or height<=0 then return end
        h.w,h.height=w,height
        if not h.visible or (h.native and h.draw) then return end
        local x,y=h.x*w,h.y*height
        local fw,fh,th=8,15,15
        if type(ui.measure_text)=="function" then
            local width,line=ui.measure_text("F")
            if width and line then fw,fh,th=width,line,line end
        end
        local size=math.max(fh+4,height/60)
        ui.draw_rect(x-size/2,y-size/2,size,size,1,1,1,1,size*0.14)
        ui.draw_text(x-fw/2,y-fh/2,"F",0.04,0.04,0.04,1)
        ui.draw_text(x-fw/2+1,y-fh/2,"F",0.04,0.04,0.04,1)
        local tx,ty=x+size/2+6,y-th/2
        ui.draw_text(tx-1,ty-1,h.label,0,0,0,1)
        ui.draw_text(tx+2,ty+1,h.label,0,0,0,1)
        ui.draw_text(tx,ty,h.label,1,1,1,1)
        ui.draw_text(tx+1,ty,h.label,1,1,1,1)
    end)
end

local function renderSideDoor(d:any)
    local old=doorKey.near
    doorKey.near=d
    if not d then return end
    d.label=if d.panel==0 then "ENTER" elseif d.open then "CLOSE"
        elseif d.panel==1 and not d.cuffedPassenger then "ENTER / HOLD TO OPEN" else "OPEN"
    if d.panel~=0 and (not samePanel(old,d) or old.open~=d.open) then
        vise.log("[Handcuffs] F "..d.label.." available on panel "..d.panel)
    end
end

local function openSideDoor(d:any)
    if d.panel==0 or not availablePanel(d) or doorOpen(d) then return end
    d.elapsed=0
    d.byF=true
    -- Only guide the arm. Cancelling an entry task here resets the feet.
    d.pulling=true
    doorKey.opened,doorKey.action=d,d
    if freeDoor(d) then
        d.opening=5.6
        local handles=readHandles(d.car)
        if handles[d.panel] then d.before=handles end
        selectedDoor=d
    end
    d.walks,d.turns,d.adjustAt=0,0,0
    d.wrist=call("PED::GET_PED_BONE_INDEX","h,u32->i32",d.owner,if doorArm(d.panel)==3 then 34606 else 22798)
    HandcuffsDoor.align(d,doorPoint(d.car,d.panel,true))
    vise.log("[Handcuffs] F pull panel "..d.panel.." hinge "..d.door)
end

local function pullDoorFrame(d:any,dt:number)
    local owner,car=d.owner,d.car
    if not availablePanel(d) or owner~=Helpers.player_ped() or not Helpers.entity_exists(owner)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",owner)
        or call("PED::IS_PED_RAGDOLL","h->b",owner) or doorReach(d,owner)>OPEN_REACH^2
        or call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",owner) then
        if selectedDoor==d and (not parked(car) or not doorOpen(d)) then selectedDoor=nil end
        doorKey.action=nil
        return
    end
    d.elapsed+=math.min(dt,0.1)
    local angle=call("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","h,i32->f32",car,d.door)
    local x,y,z=doorPoint(car,d.panel,true)
    if not d.ready then
        if d.elapsed>4.75 then
            if selectedDoor==d then selectedDoor=nil end
            doorKey.action=nil
            vise.log("[Handcuffs] Turn timeout")
            return
        end
        if not HandcuffsDoor.align(d,x,y,z) then return end
        d.ready=d.elapsed
        vise.log(string.format("[Handcuffs] Pull ready %.2fs %.2f/%.2f",d.ready,d.dx,d.dy))
    end
    local t=d.elapsed-d.ready
    if d.wrist>=0 and (not d.pullAt or d.elapsed-d.pullAt<0.26) then
        local u,v,w=call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",owner,d.wrist)
        HandcuffsDoor.reach(d,t,x,y,z)
        local gap=math.sqrt((x-u)^2+(y-v)^2+(z-w)^2)
        d.gap=math.min(d.gap or math.huge,gap)
    end
    if not d.pullAt then
        if t<0.36 or (t<0.42 and (d.gap or math.huge)>0.095) then return end
        d.pullAt=d.elapsed
        call("VEHICLE::SET_VEHICLE_DOOR_OPEN","h,i32,b,b->",car,d.door,false,false)
        return
    end
    if angle>0.005 then d.pulled=true end
    if d.elapsed-d.pullAt<0.30 or (angle<0.93 and d.elapsed-d.pullAt<0.84) then return end
    for _,passenger in custody do
        if passenger.mode=="seat" and passenger.car==car and passenger.door==d.door then
            passenger.holdingDoor,passenger.guardTime=true,0
            call("VEHICLE::_SET_VEHICLE_DOOR_KEEP_OPEN","h,i32,b->",car,d.door,true)
        end
    end
    d.finished=true
    doorKey.action=nil
    vise.log(string.format("[Handcuffs] Outside pull panel %d ratio %.2f wrist %.3f",d.panel,angle,d.gap or -1))
end

local function frontDoorInput(h:any,dt:number,down:boolean)
    local k=doorKey
    local current=findSideDoor(Helpers.player_ped())
    if not samePanel(h,current) or current.open or current.cuffedPassenger or closingDoor then
        k.front=nil
        k.consumed=down
        if down then call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER_CONTROL,true) end
        clearDoorPrompt()
        return
    end
    if not down then
        k.front=nil
        clearDoorPrompt()
        -- Return the short press to the game's enter action on release.
        -- Do not redirect a failed input to another seat or to the driver.
        k.handoff=0.8
        local ok,accepted=pcall(call,"PAD::SET_CONTROL_VALUE_NEXT_FRAME","i32,u32,f32->b",0,ENTER_CONTROL,1.0)
        if (not ok or not accepted) and freeDoor(h) then
            call("TASK::TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",h.owner,h.car,7000,0,1.0,1)
        end
        vise.log("[Handcuffs] Passenger tap, enter input="..tostring(ok and accepted==true))
        return
    end
    call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER_CONTROL,true)
    h.duration+=math.min(0.1,dt)
    if h.duration>=FRONT_HOLD then
        k.front,k.consumed=nil,true
        clearDoorPrompt()
        openSideDoor(h)
    end
end

function HandcuffsDoor.hasFollower()
    if not next(custody) then return false end
    local owner=Helpers.player_ped()
    if not owner then return false end
    for ped,state in custody do
        if state.escorting and state.mode=="ground" and state.owner==owner
            and Helpers.entity_exists(ped) and not call("ENTITY::IS_ENTITY_DEAD","h->b",ped) then
            return true
        end
    end
    return false
end

local function sideDoorTick(dt:number,check:boolean)
    local k=doorKey
    local down=vise.input.is_key_down(0x46)==true
    local tap=down and not k.wasDown
    k.wasDown=down
    -- Keep tracking the physical key so starting an escort cannot replay a held F.
    local escort=HandcuffsDoor.hasFollower()
    local owner=if not escort and next(custody) then Helpers.player_ped() else nil
    if not escort and not HandcuffsDoor.seated(owner,nil) then
        if k.action and selectedDoor==k.action and not k.action.pullAt then selectedDoor=nil end
        if closingDoor and closingDoor.byF then closingDoor=nil end
        k.front,k.action,k.opened,k.consumed,k.handoff=nil,nil,nil,nil,0
        clearDoorPrompt()
        return
    end
    if not escort then
        if k.near and not HandcuffsDoor.seated(owner,k.near) then clearDoorPrompt() end
        if k.front and not HandcuffsDoor.seated(owner,k.front) then k.front=nil end
        if k.action and not HandcuffsDoor.seated(owner,k.action) then k.action=nil end
    end
    if k.handoff>0 then k.handoff=math.max(0,k.handoff-dt);return end
    if k.front then frontDoorInput(k.front,dt,down);return end
    if k.consumed then
        if down then call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER_CONTROL,true)
        else k.consumed=nil end
    end
    local queued=nil
    if k.action then
        local action=k.action
        pullDoorFrame(action,dt)
        if (k.action or action.finished) and action.pulled and doorAjar(action) then
            if check or tap or action.finished then renderSideDoor(findSideDoor(Helpers.player_ped())) end
            if tap and samePanel(action,k.near) and k.near.open then action.closeRequested=k.near end
            if action.finished and action.closeRequested then
                -- The pull can finish beside another handle. Honor the one
                -- which showed CLOSE when F was pressed, not the new nearest.
                queued=action.closeRequested
                action.closeRequested=nil
                tap=true
                k.consumed=nil
            end
        end
    end
    if k.action or closingDoor then
        if tap and (k.action or closingDoor.byF) then
            k.consumed=true
            call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER_CONTROL,true)
        end
        if closingDoor then clearDoorPrompt() end
        return
    end
    if not queued and (check or tap) then renderSideDoor(findSideDoor(Helpers.player_ped())) end
    local d=queued or k.near
    if not d or d.panel==0 then
        if tap and d then vise.log("[Handcuffs] Driver F passed through") end
        return
    end
    -- Do not mask the game's enter action on idle frames. It must still
    -- be available when walking from an open door to the driver's seat.
    if not tap or k.consumed then return end
    if d.panel==1 and not d.open and not d.cuffedPassenger then
        d.duration=0
        k.front=d
        frontDoorInput(d,dt,true)
        return
    end
    call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER_CONTROL,true)
    k.consumed=true
    clearDoorPrompt()
    if d.open then
        if samePanel(selectedDoor,d) then selectedDoor=nil end
        d.byF=true
        closingDoor=d
        vise.log("[Handcuffs] F close panel "..d.panel.." hinge "..d.door)
    else
        openSideDoor(d)
    end
end

local function vehicleCommand(key, target, player, x, y, z)
    local state = target and custody[target]
    local car
    if state then
        if state.owner ~= player then return end
        car = state.car
    elseif target and call("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", target) then
        car = target
    elseif not target and key ~= 3 then
        car = viewedCar(key, player, x, y, z)
    end
    if key == 3 then
        if closingDoor then return end
        for _, other in custody do
            if transporting(other) or (other.boot and other.mode ~= "trunk") then return end
        end
        local aiming = isAiming()
        -- A script reload may find the chosen door already open.
        if not selectedDoor and state and state.mode=="ground" then
            local d=doorKey.near
            if d and d.owner==player and d.panel~=0 and d.open and doorOpen(d) and freeDoor(d)
                and doorReach(d,player)<=OPEN_REACH^2 then
                selectedDoor=d
            end
        end
        if not selectedDoor and (not aiming or car) and (not state or state.mode~="ground" or not aiming)
            and closeHeldDoor(player,if aiming then car else nil) then return end
        if selectedDoor and not state and not aiming then
            state = passengerInView(player, x,y,z,ORDER_RANGE)
        end
        if state and state.mode == "ground" then
            if selectedDoor then
                selectedDoor.passenger, selectedDoor.retry = state, nil
                updateDoor(0)
            end
        elseif aiming then
            if selectedDoor then
                selectedDoor.retry = 0.4
                updateDoor(0)
            end
        elseif not target or car then
            chooseDoor(player, car or nearestCar(x,y,z), x,y,z)
        end
        return
    end
    if not state and not car then return end
    if key == 5 then
        for _, other in custody do
            if transporting(other) or (other.boot and other.mode ~= "trunk") then return end
        end
    end
    if key == 4 or (key == 5 and car and inCar(car, "trunk")) then
        local mode = if key == 4 then "seat" else "trunk"
        local passenger = state or inCar(car, mode)
        if passenger and passenger.owner == player and passenger.mode == mode then
            unload(passenger, x, y, z)
        end
        return
    end
    if key ~= 5 then return end
    local passenger = state or nextPassenger(player, x, y, z)
    if not passenger or passenger.mode ~= "ground" then return end
    for _, other in custody do
        if transporting(other) or (other.boot and other.mode ~= "trunk") or other.mode == "exiting" then return end
    end
    loadTrunk(passenger, x, y, z, car)
end

-- Entry roots in the target's local space (metres and relative yaw in radians).
Arrest.entries={
    front={{.17,1.60,3.02,1.600},{.37,1.73,math.pi,3.933}},
    back={{-.17,-1.55,0,.967},{.27,-2,.12,5.467}},
    left={{-1.42,.12,-1.68,1.600},{-1.79,-.13,-1.57,5.633}},
    right={{1.70,-.20,1.57,1.367},{1.85,0,1.57,5.067}},
}

function Arrest.byCar(ped,x,y,z)
    local car=nearestCar(x,y,z,7)
    if not car then return false end
    local center,size=modelBounds(call("ENTITY::GET_ENTITY_MODEL","h->u64",car))
    local a,b=localPoint(car,ped)
    return a and center and math.abs(a-center[1])<=size[1]/2+2.1
        and math.abs(b-center[2])<=size[2]/2+2.1
end

function Arrest.releasePlayer(s)
    if s.released then return end
    s.released=true
    for i,actor in s.hidden or {} do
        if actor==s.owner and Helpers.entity_exists(actor) then
            pcall(call,"WEAPON::HIDE_PED_WEAPON_FOR_SCRIPTED_CUTSCENE","h,i32->",actor,0)
            s.hidden[i]=nil
        end
    end
    local ok,err=pcall(Arrest.redraw,s)
    if not ok then vise.log("[Handcuffs] Weapon restore failed "..tostring(err)) end
end

function Arrest.clear(job)
    local s=job or Arrest.active
    if not s then return end
    if s==Arrest.active then Arrest.active=nil end
    Arrest.rises[s.ped]=nil
    if s.pair then
        if s.pair.boundArms and Helpers.entity_exists(s.ped) then clearBackPose(s.pair) end
        if s.rising then restoreSuspect(s.pair) end
        removeVisual(s.pair,"arrest interrupted")
        s.pair=nil
    end
    for _,actor in s.hidden or {} do
        if Helpers.entity_exists(actor) then
            pcall(call,"WEAPON::HIDE_PED_WEAPON_FOR_SCRIPTED_CUTSCENE","h,i32->",actor,0)
        end
    end
    if s.rising then
        if not s.ended then Arrest.stopClip(s.ped,s.dict,s.clip,.42) end
    elseif s.clip then
        if not s.released then Arrest.stopClip(s.owner,s.dict,s.clip.."_att",0) end
        Arrest.stopClip(s.ped,s.dict,s.clip.."_vic")
    end
    for dict in s.loaded do pcall(vise.anim.release_dict,dict) end
    s.hidden=nil
    Arrest.releasePlayer(s)
end

function Arrest.cancel(reason)
    local s=Arrest.active
    local retry=s and s.index==0 and stopped and stopped.returnCar and stopped.ped==s.ped
        and stopped.owner==s.owner and not stopped.car
    Arrest.clear()
    vise.log("[Handcuffs] Arrest cancelled: "..tostring(reason))
    if retry and Helpers.player_ped()==s.owner and Helpers.entity_exists(s.owner) and not riding(s.owner) then
        stopped.ordered,stopped.check=false,.15
        refreshStop(stopped)
        if stopped then vise.log("[Handcuffs] Traffic stop resumed.") end
    else
        endStop()
    end
end

-- Stun entries start with the target already prone. Offsets are relative to its root.
Arrest.stun={
    front={3.50,.69,1.29,4.50},back={-.33,-2.05,-.70,4.167},
    left={-2.54,1.06,-2.12,4.667},right={1.45,-1.84,.13,4.167},
}
Arrest.struggle={
    front={.52,1.89,2.84,2.833},back={-.07,-1.87,-.36,2.333},
    left={-1.84,.87,-2.42,2.833},right={1.29,-.47,.77,1.633},
}
Arrest.last={}
function Arrest.pick(kind,n)
    local prior=Arrest.last[kind]
    local value=math.random(if prior then n-1 else n)
    if prior and value>=prior then value+=1 end
    Arrest.last[kind]=value
    return value
end

-- One plan for both roles. The suffix is added only when playing the pair.
function Arrest.plan(side,ground,down,compliant)
    local base="gameplay@grapple@unarmed@arrest"
    local low=base.."_pt2"
    local choice=if down then Arrest.pick("stunned",2) elseif ground then Arrest.pick("ground",3) else 0
    local entry=Arrest.entries[side][1]
    local steps={}
    local function add(dict,name,seconds)
        table.insert(steps,{dict,name,seconds})
    end
    if down then
        entry=Arrest.stun[side]
        add("gameplay@grapple@unarmed@vs_rifle@arrest_pt2@noncombat","stun_enter_"..side.."_v1",entry[4])
    elseif ground and choice<=2 then
        if Arrest.pick("takedown",2)==1 then
            entry=Arrest.entries[side][2]
            add(low.."@noncombat","enter_"..side,entry[4])
        else
            local times={front=2.400,back=2.500,left=2.467,right=2.667}
            add(low.."@noncombat","enter_"..side.."_pt2",times[side])
        end
    else
        local struggle=not compliant and Arrest.pick("hold",2)==2
        if struggle then entry=Arrest.struggle[side] end
        add(base.."@noncombat",(if struggle then "enter_struggle_" else "enter_")..side,entry[4])
    end
    if choice==0 then
        add(base.."@combat","stand_arrest_v1",6.033)
    elseif choice==1 then
        add(low.."@combat","prone_arrest_v1",12.233)
    elseif choice==2 then
        add(low.."@combat","prone_arrest_v2",11.333)
    else
        -- v6 leaves the wrists apart until the get-up clip.
        add(base.."@combat","trans_prone_arrest_v5",14.933)
    end
    if ground then add("gameplay@ai_getup@_legacy@cuffed@base","front_to_default",2.933) end
    return entry,steps
end


-- Measure the direction of the fallen body before resetting the task.
-- Entity heading alone can still point along the last standing pose.
function Arrest.floorAxis(h)
    local function point(hash)
        local k=call("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",h,hash)
        if not k or k<0 then return end
        return call("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",h,k)
    end
    local x,y,z=point(0x3363E579)
    local a,b,c=point(0x0295D8F8)
    local u,v,w=point(0x3314F242)
    local j,k,l=point(0x364E7F26)
    if not x or not a or not u or not j then return end
    local dx,dy,dz=(x+a-u-j)*.5,(y+b-v-k)*.5,(z+c-w-l)*.5
    local length=dx*dx+dy*dy
    if length<.24^2 or length>.76^2 or dz*dz>length then return end
    return math.atan2(dy,dx)
end

function Arrest.floorHeading(axis,clip)
    -- Shoulder midpoint minus hip midpoint in each victim clip at frame zero.
    local angle=if clip=="stun_enter_left_v1" then 1.5148
        elseif clip=="stun_enter_back_v1" then 1.8800
        elseif clip=="stun_enter_right_v1" then 1.6473
        elseif clip=="prone_arrest_v1" then 1.6391 else 1.6399
    return (axis-angle)%(2*math.pi)
end

function Arrest.begin(ped,player,x,y,z)
    if Arrest.rises[ped] or not Arrest.onFoot(ped,player,x,y,z,3) or call("PED::GET_PED_IS_BEING_GRAPPLED","h->b",ped) then return end
    if stopped and stopped.car and stopped.ped==ped then return end
    if not vise.anim then
        if stopped and stopped.ped==ped then Arrest.releaseHands(stopped) end
        return cuff(ped,player,x,y,z)
    end
    local ok,a,b,c=Helpers.entity_coords(ped)
    local down=call("PED::IS_PED_RAGDOLL","h->b",ped)
        or call("PED::IS_PED_BEING_STUNNED","h,i32->b",ped,0)
        or call("TASK::IS_PED_GETTING_UP","h->b",ped)
    if not ok or math.abs(c-z)>(if down then 1.4 else .6) then return end
    if stopped and (stopped.ped~=ped or stopped.owner~=player) then endStop() end
    stopped=stopped or {ped=ped,owner=player,remaining=10,check=0}
    local atCar=Arrest.byCar(ped,a,b,c) or Arrest.byCar(player,x,y,z)
    local ground=down or not atCar and (resisting(stopped) or call("TASK::IS_PED_RUNNING","h->b",ped))
    if not preventResistance(stopped) then return endStop() end
    if not down and (ground or not stopped.ordered) then call("TASK::TASK_STAND_STILL","h,i32->",ped,4200) end
    local u,v=localPoint(ped,player)
    if not u then return endStop() end
    local side=if math.abs(u)>math.abs(v) then (if u<0 then "left" else "right") else (if v<0 then "back" else "front")
    local axis=if down then Arrest.floorAxis(ped) else nil
    if axis then
        local d=axis-math.pi/2
        u,v=(x-a)*math.cos(d)+(y-b)*math.sin(d),(y-b)*math.cos(d)-(x-a)*math.sin(d)
        side=if math.abs(u)>math.abs(v) then (if u<0 then "left" else "right") else (if v<0 then "back" else "front")
    end
    if down and side=="front" then side=if u<0 then "left" else "right" end
    local entry,steps=Arrest.plan(side,ground,down,atCar or (stopped.ordered and not ground))
    -- A short approach cannot start at the full stun-entry offset.
    -- The right stun clip also ends facing away from the prone clip's start.
    local direct=down and (atCar or side=="right" or (x-a)^2+(y-b)^2<(math.sqrt(entry[1]^2+entry[2]^2)-.18)^2)
    if direct then entry={.50,-.07,.73,0} end
    local s={owner=player,ped=ped,entry=entry,steps=steps,index=0,age=0,loaded={},axis=axis,down=down,waitStun=0,direct=direct}
    Arrest.active=s
    for i,step in steps do
        if direct and i==1 then continue end
        if not vise.anim.dict_exists(step[1]) then return Arrest.cancel(step[1]) end
        vise.anim.request_dict(step[1])
        s.loaded[step[1]]=true
    end
    vise.log("[Handcuffs] "..side.." "..(if down then "stun prone" elseif atCar then "stand by car" elseif ground then "prone" else "stand"))
end

function Arrest.currentWeapon(p)
    local out=buffer.create(8)
    if call("WEAPON::GET_CURRENT_PED_WEAPON","h,buf,i32,b->b",p,out,0,false) then
        return buffer.readu32(out,0)
    end
    return 0
end

function Arrest.equip(p,hash)
    call("WEAPON::SET_CURRENT_PED_WEAPON","h,u32,b,i32,b,b,i32->",p,hash,true,0,false,false,4)
end

function Arrest.holster(s)
    local unarmed=call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH","h->u32",s.owner)
    if not unarmed or unarmed==0 then return end
    local ok,held=pcall(Arrest.currentWeapon,s.owner)
    Arrest.equip(s.owner,unarmed)
    if ok and held~=0 and held~=unarmed then
        s.weapon,s.unarmed=held,unarmed
    end
end

function Arrest.redraw(s)
    local p=s.owner
    if not s.weapon or Helpers.player_ped()~=p or not Helpers.entity_exists(p)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",p) or riding(p)
        or call("PED::IS_PED_RAGDOLL","h->b",p) then return end
    local current=Arrest.currentWeapon(p)
    if current~=0 and current~=s.unarmed then return end
    if call("WEAPON::IS_PED_CARRYING_WEAPON","h,u32->b",p,s.weapon) then
        Arrest.equip(p,s.weapon)
    end
end

-- First sustained hip lift in the officer clips, in seconds at normal speed.
Arrest.lift={prone_arrest_v1=5.1,prone_arrest_v2=5.2,trans_prone_arrest_v5=7.8}

function Arrest.detach(s)
    Arrest.stopClip(s.owner,s.dict,s.clip.."_att",.18)
    if stopped and stopped.ped==s.ped then
        s.pair.disabledMelee,s.pair.blockedEvents=stopped.disabledMelee,stopped.blockedEvents
        stopped=nil
    end
    s.pair.detached=true
    Arrest.releasePlayer(s)
    Arrest.rises[s.ped]=s
    Arrest.active=nil
end

-- Mover offsets from the paired attack/victim tracks in anim.rpf.
-- Anchor to the officer and preserve the target's ground height. Never drag
-- either actor every frame or move the player out of the approach.
function Arrest.alignStand(s,dx,dy,yaw,limit,phase)
    local p,h=s.owner,s.ped
    local ok,x,y=Helpers.entity_coords(p)
    local valid,a,b,z=Helpers.entity_coords(h)
    if not ok or not valid then return false end
    local co,si=math.cos(yaw),math.sin(yaw)
    local tx,ty=x-co*dx+si*dy,y-si*dx-co*dy
    local gap=math.sqrt((tx-a)^2+(ty-b)^2)
    vise.log(string.format("[Handcuffs] Stand %s offset %.3f m",phase,gap))
    if not (gap<=limit) then return false end
    call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",h,p,true)
    if gap>.018 then
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,tx,ty,z,false,false,false,0.0)
    end
    call("ENTITY::SET_ENTITY_HEADING","h,f32->",h,yaw%(2*math.pi))
    return true
end

function Arrest.nextStep(s)
    if s.index==1 and s.steps[2][2]=="stand_arrest_v1" then
        local yaw=call("ENTITY::GET_ENTITY_HEADING","h->f32",s.owner)+1.59
        if not Arrest.alignStand(s,-.17,-.16,yaw,.65,"cuff") then return Arrest.cancel("stand separation") end
    end
    s.index+=1
    local step=s.steps[s.index]
    s.dict,s.clip,s.duration=step[1],step[2],step[3]
    s.age,s.confirmed,s.firstRole=0,false,nil
    vise.log("[Handcuffs] Arrest step "..s.clip)
    if s.clip=="front_to_default" then
        s.rising=true
        s.pair.rising=true
        if s.pair.boundArms==nil then
            local ok=pcall(call,"PED::SET_ENABLE_HANDCUFFS","h,b,b->",s.ped,true,false)
            if ok then s.pair.boundArms=true end
        end
        -- Let the actual end of the clip hand off to custody even if playback is slower.
        s.riseRate=1
        if not Arrest.play(s.ped,s.dict,s.clip,false,s.riseRate) then s.finishRise=true end
        return
    end
    -- Only the first prone pose follows a task reset. Do not mix in the
    -- engine's upright default pose, or change the speed of either role.
    local entryBlend=if s.down and s.index==(if s.direct then 2 else 1) then .015 else .13
    if not Arrest.play(s.owner,s.dict,s.clip.."_att",false,1,s.index==1)
        or not Arrest.play(s.ped,s.dict,s.clip.."_vic",false,1,s.index<#s.steps,entryBlend) then return Arrest.cancel(s.clip) end
end

-- The suspect finishes the get-up independently. Never touch player input,
-- weapon selection, or a later arrest from this job.
function Arrest.tickRise(s,dt)
    local h,p=s.ped,s.owner
    if Helpers.player_ped()~=p or not Helpers.entity_exists(p) or not Helpers.entity_exists(h)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",p) then return Arrest.clear(s) end
    local ok,x,y,z=Helpers.entity_coords(h)
    if not ok or not eligible(h,p,x,y,z,3.3,false,s.pair) then return Arrest.clear(s) end
    s.age+=dt
    if not s.rising then
        ensureCuffs(s.pair,dt)
        if s.age>=s.duration-.06 or not vise.anim.is_playing(h,s.dict,s.clip.."_vic",3) then
            Arrest.nextStep(s)
        end
        return
    end
    local playing=not s.finishRise and vise.anim.is_playing(h,s.dict,s.clip,3)
    if playing then s.confirmed=true end
    if not s.finishRise and ((playing and s.age<s.duration/s.riseRate) or (not s.confirmed and s.age<1)) then
        local u=math.clamp((s.duration/s.riseRate-s.age-.22)/.30,0,1)
        s.pair.riseWeight=.20+.80*u*u*(3-2*u)
        ensureCuffs(s.pair,dt)
        return
    end
    local prepared=s.pair
    s.ended=not playing
    s.pair=nil
    Arrest.clear(s)
    local done,err=pcall(cuff,h,p,x,y,z,prepared)
    if custody[h]~=prepared then
        clearBackPose(prepared)
        restoreSuspect(prepared)
        removeVisual(prepared,"arrest lost")
    end
    if not done then error(err) end
end

function Arrest.tick(dt)
    local s=Arrest.active
    local p,h=s.owner,s.ped
    if Helpers.player_ped()~=p or not Helpers.entity_exists(p) or not Helpers.entity_exists(h)
        or call("ENTITY::IS_ENTITY_DEAD","h->b",p) or riding(p)
        or call("PED::IS_PED_RAGDOLL","h->b",p)
        or call("PED::GET_PED_IS_BEING_GRAPPLED","h->b",h) then return Arrest.cancel("interrupted") end
    local ok,x,y,z=Helpers.entity_coords(p)
    if not ok or not (if s.index==0 then Arrest.onFoot(h,p,x,y,z,3.3)
        else eligible(h,p,x,y,z,3.3,false,s.pair)) then return Arrest.cancel("target lost") end
    local falling=call("PED::IS_PED_RAGDOLL","h->b",h)
    if s.index>0 and falling then return Arrest.cancel("fall") end
    s.age+=dt
    if s.index==0 then
        blockWeaponInput()
        if falling and not s.down then return Arrest.cancel("fall") end
        if s.down and falling then
            s.waitStun+=dt
            if s.waitStun>15 then return Arrest.cancel("stun timeout") end
        end
        local valid,a,b,c=Helpers.entity_coords(h)
        if not valid or math.abs(z-c)>(if s.down then 1.4 else .6) then return Arrest.cancel("height") end
        local e=s.entry
        local distance=math.sqrt((x-a)^2+(y-b)^2)
        local radius=math.sqrt(e[1]^2+e[2]^2)
        local yaw=math.atan2(y-b,x-a)-math.atan2(e[2],e[1])
        if s.down and not s.cleared then
            local axis=Arrest.floorAxis(h)
            if axis then s.axis=axis end
        end
        if s.axis then yaw=Arrest.floorHeading(s.axis,s.steps[if s.direct then 2 else 1][2]) end
        local co,si=math.cos(yaw),math.sin(yaw)
        local tx,ty=a+co*e[1]-si*e[2],b+si*e[1]+co*e[2]
        local approach=if s.axis then (x-tx)^2+(y-ty)^2>.18^2
            elseif s.down then distance>radius+.20 else math.abs(distance-radius)>.20
        local standing=not s.down and s.steps[2][2]=="stand_arrest_v1"
        if standing and approach then
            local gap=math.abs(distance-radius)
            if not s.bestGap or gap<s.bestGap-.07 then
                s.bestGap,s.progressAt=gap,s.age
            end
        end
        local close=standing and distance^2+(z-c)^2<=1.85^2
        local stalled=approach and close and s.retried and s.age-s.progressAt>=1.15
        if s.age-s.waitStun>4 or stalled then
            -- Reuse the non-animated restraint only for a nearby, visible
            -- standing pair. Never snap either actor into an obstructed pose.
            if approach and s.walk and close
                and call("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","h,h,b,b->b",p,h,true,false) then
                vise.log("[Handcuffs] Standing approach stalled, using close restraint.")
                Arrest.clear()
                Arrest.releaseHands(stopped)
                cuff(h,p,x,y,z)
                if stopped then endStop() end
                return
            end
            return Arrest.cancel(if approach then "approach timeout" else "animation not ready")
        end
        if approach then
            -- Route the officer around the upper body instead of dragging the
            -- prone actor into the officer's line of approach.
            if s.axis and s.direct then
                local u,v=co*(x-a)+si*(y-b),co*(y-b)-si*(x-a)
                if not s.turn and u<-.16 then s.turn=if v<-.45 then -1.32 else 1.03 end
                if s.turn then
                    if u>.36 then s.turn=nil
                    else
                        local side=if u<-.16 and math.abs(v-s.turn)>.30 then -.55 else .56
                        tx,ty=a+co*side-si*s.turn,b+si*side+co*s.turn
                    end
                end
            end
            if standing and s.walk and s.age<3.8 then
                local retryAfter=if s.retried then 1.25 else .85
                if s.age-s.sentAt>=1.8 or s.age-s.progressAt>=retryAfter then
                    local u,v,w=call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","h,v3->v3",h,tx,ty,z)
                    s.walk=HandcuffsDoor.stepRelative(p,h,u,v,w,math.min(1.1,4-s.age))
                    s.sentAt,s.progressAt,s.retried=s.age,s.age,true
                end
            end
            if not s.walk or (s.axis and (s.age-s.sentAt>.85 or (tx-s.tx)^2+(ty-s.ty)^2>.16^2)) then
                s.walk=HandcuffsDoor.walkTo(p,h,tx,ty,z,if s.direct then 3 else 1.8,if s.axis then 1.45 else 1.2)
                s.tx,s.ty,s.sentAt=tx,ty,s.age
                if not s.walk then return Arrest.cancel("approach") end
            end
            return
        end
        -- A task reset lets the engine stand the suspect up. Keep the fall
        -- until the approach and dictionary loads have both finished.
        for dict in s.loaded do if not vise.anim.has_dict_loaded(dict) then return end end
        if falling then
            if s.waitStun<.25 or call("ENTITY::GET_ENTITY_SPEED","h->f32",h)>=1 then return end
            if not s.cleared then
                call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",h,false,false)
                s.cleared=true
            end
            if call("PED::IS_PED_RAGDOLL","h->b",h) then return end
        end
        Arrest.releaseHands(stopped)
        emptyHands(stopped,true)
        local holstered,reason=pcall(Arrest.holster,s)
        if not holstered then vise.log("[Handcuffs] Holster failed "..tostring(reason)) end
        s.hidden={}
        for _,actor in {p,h} do
            if pcall(call,"WEAPON::HIDE_PED_WEAPON_FOR_SCRIPTED_CUTSCENE","h,i32->",actor,1) then
                table.insert(s.hidden,actor)
            end
        end
        if not s.cleared then
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",h,false,false)
        end
        if s.steps[2][2]=="stand_arrest_v1" then
            if s.walk then call("TASK::CLEAR_PED_TASKS_IMMEDIATELY","h,b,b->",p,false,false) end
            if not Arrest.alignStand(s,e[1],e[2],yaw,.25,"entry") then return Arrest.cancel("entry separation") end
        else
            call("ENTITY::SET_ENTITY_HEADING","h,f32->",h,yaw%(2*math.pi))
        end
        call("ENTITY::SET_ENTITY_HEADING","h,f32->",p,(yaw+e[3])%(2*math.pi))
        vise.log(string.format("[Handcuffs] Approach %.2fs, ragdoll %.2fs",s.age,s.waitStun))
        if s.direct then s.index=1 end
        return Arrest.nextStep(s)
    end
    call("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY","h,h,b->",h,p,true)
    local both
    local officer=vise.anim.is_playing(p,s.dict,s.clip.."_att",3)
    local suspect=vise.anim.is_playing(h,s.dict,s.clip.."_vic",3)
    if not s.confirmed and (officer or suspect) then
        s.firstRole=s.firstRole or s.age
        if s.age-s.firstRole>.10 then return Arrest.cancel("role start mismatch "..s.clip) end
    end
    both=officer and suspect
    local lift=Arrest.lift[s.clip]
    if lift then lift+=2 end
    if not s.confirmed or s.index<2 or (both and s.age<(lift or s.duration-.06)) then blockWeaponInput() end
    if not s.confirmed then
        if both then
            if s.firstRole and s.age-s.firstRole>.10 then return Arrest.cancel("late role "..s.clip) end
            s.confirmed=true;s.age=0
        elseif s.age>1 then return Arrest.cancel("missing role "..s.clip) end
        return
    end
    if not both and s.age<s.duration-.25 then return Arrest.cancel("interrupted "..s.clip) end
    local prone=#s.steps==3
    local ready=s.index==2 and both and (s.age>=s.duration-1.06 or
        (prone and not s.pair and s.age>=1.8))
    if s.pair or ready then
        s.pair=s.pair or {ped=h,owner=p,mode="ground",awaitWrists=true,preparingPair=true,pronePair=prone}
        -- Prepare the hidden prop before contact. Only reveal it after fitting.
        s.pair.waitForContact=prone and s.index==2 and s.age<2.7
        ensureCuffs(s.pair,dt)
    end
    if lift and (s.age>=lift or not both) then
        if not s.pair then return Arrest.cancel("missing pair") end
        return Arrest.detach(s)
    end
    if s.age<s.duration-.06 and both then return end
    if s.index<#s.steps then return Arrest.nextStep(s) end
    local prepared=s.pair
    s.pair=nil
    Arrest.clear()
    if closeTo(h,x,y,z,3) then
        local ok,err=pcall(cuff,h,p,x,y,z,prepared)
        if prepared and custody[h]~=prepared then
            clearBackPose(prepared)
            removeVisual(prepared,"arrest lost")
        end
        if not ok then error(err) end
    elseif prepared then
        clearBackPose(prepared)
        removeVisual(prepared,"arrest out of range")
    end
    if stopped then endStop() end
end


-- Shared 1080-unit reference frame for the handle and the aim panel.
doorHint.rows={}
doorHint.left=22
doorHint.bottom=854
doorHint.cooldown=0
function doorHint.options(h)
    local p=Helpers.player_ped()
    if not p or not Helpers.entity_exists(p) or riding(p) or call("ENTITY::IS_ENTITY_DEAD","h->b",p) then return end
    local ok,x,y,z=Helpers.entity_coords(p)
    if not ok then return end
    local target=aimedAt()
    local direct=target~=nil
    if not target and next(custody) then
        local seen=passengerInView(p,x,y,z,ORDER_RANGE,true,true)
        if seen then target=seen.ped end
    end
    if not target and next(custody) then target=viewedCar(4,p,x,y,z) end
    if not target then return end
    local function add(label,key,tip)
        table.insert(h.rows,{label,key,tip})
    end
    local state=custody[target]
    if state and state.owner~=p then return end
    if state and state.mode=="body" then
        if closeTo(target,x,y,z,4,false) then add("RELEASE","1") end
        return
    end
    if not state and direct then
        if canOrderStop(target,p,x,y,z) then
            add("STOP","T")
            if not Arrest.rises[target] and closeTo(target,x,y,z,3)
                and not (stopped and stopped.car and stopped.ped==target)
                and not call("PED::GET_PED_IS_BEING_GRAPPLED","h->b",target) then
                local valid,_,_,tz=Helpers.entity_coords(target)
                if valid and (math.abs(tz-z)<=.6 or (math.abs(tz-z)<=1.4 and (
                    call("PED::IS_PED_RAGDOLL","h->b",target)
                    or call("PED::IS_PED_BEING_STUNNED","h,i32->b",target,0)
                    or call("TASK::IS_PED_GETTING_UP","h->b",target)))) then add("CUFF","1") end
            end
        elseif Arrest.traffic(target,p,x,y,z,true) then
            add("STOP CAR","T")
        end
    end
    local busy,exiting=false,false
    for _,other in custody do
        if transporting(other) or (other.boot and other.mode~="trunk") then busy=true end
        if other.mode=="exiting" then exiting=true end
    end
    if state then
        if state.mode=="ground" then
            if not closeTo(target,x,y,z,ORDER_RANGE) then return end
            if state.escorting and (direct or closeTo(target,x,y,z,9)) then add("STOP","T") end
            if closeTo(target,x,y,z,4) and (direct or not stopped or stopped.ped==target) then add("RELEASE","1") end
            add(if state.escorting then "WAIT" else "FOLLOW ME","2")
            if not state.escorting or busy then return end
            local d=selectedDoor or doorKey.near
            local ready=d and d.owner==p and d.panel~=0 and not closingDoor and doorOpen(d) and freeDoor(d)
                and (d==selectedDoor or doorReach(d,p)<=OPEN_REACH^2)
            add("ENTER CAR","3",if not ready then "OPEN DOOR FIRST" elseif not direct then "AIM AT NPC" else nil)
            if not exiting then
                local car=nearestCar(x,y,z,7)
                if not parked(car) or not bootOpen(car) then
                    local valid,a,b,c=Helpers.entity_coords(target)
                    if valid then car=nearestCar(a,b,c,7) end
                end
                local tip
                if not parked(car) or not closeTo(car,x,y,z,7) or not bootOpen(car) then tip="OPEN TRUNK FIRST"
                elseif inCar(car,"trunk") then tip="TRUNK OCCUPIED"
                elseif not closeTo(target,x,y,z,8) then tip="MOVE CLOSER"
                elseif not direct then tip="AIM AT NPC" end
                add("PUT IN TRUNK","5",tip)
            end
            return
        elseif state.mode=="seat" and closeTo(target,x,y,z,4) then add("RELEASE","1") end
    end
    local car=if state then state.car elseif call("ENTITY::IS_ENTITY_A_VEHICLE","h->b",target) then target else nil
    if not car or not parked(car) then return end
    local cargo=inCar(car,"trunk")
    if cargo and cargo.dead and cargo.owner==p and closeTo(car,x,y,z,7) then
        local open=bootOpen(car) or doorBroken(car,BOOT_DOOR)
        add("UNLOAD BODY","5",if open then nil else "OPEN TRUNK FIRST")
    end
    local seat=state or inCar(car,"seat")
    if seat and seat.owner==p and seat.mode=="seat" and closeTo(car,x,y,z,5)
        and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",car,seat.seat)==seat.ped then
        local open=doorOpen(seat) and not (closingDoor and closingDoor.car==car and closingDoor.door==seat.door)
        add("LET NPC OUT","4",if open then nil else "OPEN DOOR FIRST")
    end
    if state or busy or not HandcuffsDoor.hasFollower() or not closeTo(car,x,y,z,7) then return end
    local d=selectedDoor or doorKey.near
    local ready=d and d.car==car and d.panel~=0 and doorOpen(d) and freeDoor(d) and not closingDoor
    add("ENTER CAR","3",if ready then "AIM AT NPC" else "OPEN DOOR FIRST")
    if not exiting and not inCar(car,"trunk") then
        local passenger=nextPassenger(p,x,y,z)
        local tip
        if not bootOpen(car) then tip="OPEN TRUNK FIRST"
        elseif not direct or not passenger or not passenger.escorting then tip="AIM AT NPC" end
        add("PUT IN TRUNK","5",tip)
    end
end

function doorHint.panel(draw,h)
    local n=#h.rows
    local w,step=158,27
    local body=n*step
    for _,row in ipairs(h.rows) do if row[3] then body+=14 end end
    local x,y=h.left,h.bottom-(body+49)
    local mint,white,ink={103,236,202,1},{250,250,251,1},{13,16,19,1}
    local function text(label,tx,ty,cap,center)
        local face=if center then "heavy" else "condensed"
        local opt={face=face,size=draw.cap_size(cap,face),capline=true,tracking=.32,
            color=ink,align=if center then "center" else "left"}
        if not center then
            draw.text(label,tx+.8,ty+1,opt)
            opt.color=white
        end
        draw.text(label,tx,ty,opt)
    end
    draw.round_rect(x,y,w,body+49,10,{13,15,20,.76})
    draw.round_rect(x+3,y+10,2.6,body-6,1.3,mint)
    local cy=y+20
    for _,row in ipairs(h.rows) do
        local cap=if #row[1]>=11 then 11.4 else 13
        text(row[1],x+16,cy-cap/2,cap,false)
        draw.round_rect(x+w-33,cy-10,20,20,3.8,white)
        text(row[2],x+w-23,cy-5.5,11,true)
        if row[3] then
            draw.text(row[3],x+16,cy+9,{face="condensed",size=draw.cap_size(9,"condensed"),capline=true,color=mint,tracking=.15})
            cy+=14
        end
        cy+=step
    end
    local line=y+11+body
    draw.rect(x+15,line,w-28,1,{239,244,249,.42})
    local a,b=x+16,line+13
    draw.shape("ring",a,b,13,13,mint)
    draw.shape("ring",a+15,b,13,13,mint)
    draw.line(a+8,b+1,a+12,b-3,1.8,mint)
    draw.line(a+12,b-3,a+16,b-3,1.8,mint)
    draw.line(a+16,b-3,a+20,b+1,1.8,mint)
    text("HANDCUFFS",a+36,b,12,false)
end

function doorHint.refresh(h,dt)
    local aiming=not Arrest.active and isAiming()
    if not aiming and not next(custody) then
        table.clear(h.rows)
        h.cooldown=0
        h.aiming=false
        return
    end
    h.cooldown-=dt
    if h.cooldown>0 and aiming==h.aiming then return end
    h.cooldown,h.aiming=.08,aiming
    table.clear(h.rows)
    -- Keep all custody actions above the driver window panel (88 units plus gap).
    local player=Helpers.player_ped()
    h.bottom=if player and riding(player) then 758 else 854
    if next(custody) and HandcuffsDoor.walkingPassenger(player) then
        table.insert(h.rows,{"CANCEL WALK","2"})
        return
    end
    if aiming then h:options() end
    if not next(custody) then return end
    for _,row in ipairs(h.rows) do if row[2]=="4" then return end end
    local owner=Helpers.player_ped()
    local seat=HandcuffsDoor.seated(owner,nil)
    if not seat then return end
    local car=seat.car
    local ok,x,y,z=Helpers.entity_coords(owner)
    local tip
    if not parked(car) then tip="PARK FIRST"
    elseif riding(owner) then tip="EXIT CAR FIRST"
    elseif not ok or not closeTo(car,x,y,z,5) then tip="MOVE CLOSER"
    elseif not doorOpen(seat) or (closingDoor and closingDoor.car==car and closingDoor.door==seat.door) then tip="OPEN DOOR FIRST"
    elseif not inView(car,x,y,z) or aiming then tip="AIM AT CAR" end
    local pos=#h.rows+1
    for i,row in ipairs(h.rows) do if row[2]=="5" then pos=i;break end end
    table.insert(h.rows,pos,{"LET NPC OUT","4",tip})
end

function doorHint.render(h,dt)
    if not h.draw then return end
    local ok,why=pcall(h.refresh,h,dt)
    if not ok then
        table.clear(h.rows)
        h.cooldown=1
        if not h.failed then vise.log("[HC HUD] "..tostring(why));h.failed=true end
    end
    local active=h.visible or #h.rows>0
    if not active and not h.lastFrame then return end
    h.lastFrame=active
    local good,native=pcall(h.frame,h,dt)
    h.native=good and native==true
    if not good and not h.failed then
        vise.log("[HC HUD] "..tostring(native))
        h.failed=true
    end
end

local function command()
    local one, two, three, four, five = pressed(0x31), pressed(0x32), pressed(0x33), pressed(0x34), pressed(0x35)
    local stop = pressed(0x54)
    if Arrest.active then return end
    if not (one or two or three or four or five or stop) then return end
    local player = Helpers.player_ped()
    if not player or not Helpers.entity_exists(player) or call("ENTITY::IS_ENTITY_DEAD", "h->b", player) or riding(player) then return end
    if two then
        local walking=HandcuffsDoor.walkingPassenger(player)
        if walking then
            if transporting(walking) then return endApproach(walking,"cancelled") end
            vise.log("[Handcuffs] Hatch approach cancelled.")
            return backOnFoot(walking)
        end
    end
    local ok, x, y, z = Helpers.entity_coords(player)
    if not ok then return end
    local target = aimedAt()
    if one and not target and stopped and not stopped.car and stopped.owner==player and closeTo(stopped.ped,x,y,z,3) then target=stopped.ped end
    if not target and (one or two or stop) and next(custody) and isAiming() then
        local visible = passengerInView(player,x,y,z,if two then ORDER_RANGE else 9,false,one)
        if visible then target=visible.ped end
    end
    local state = target and custody[target]
    if state and (state.owner ~= player or state.missingFor) then return end
    if target and departing[target] and (one or stop) then finishDeparture(target) end
    if one then
        if not target then return end
        if not state then return Arrest.begin(target, player, x, y, z) end
        if (state.mode == "ground" or state.mode == "seat" or state.mode=="body") and closeTo(target, x, y, z, 4, not state.dead) then
            free(state,true)
        end
        return
    end
    if stop then
        if not state and Arrest.traffic(target,player,x,y,z) then return playThreat(player) end
        if not canOrderStop(target, player, x, y, z) then return end
        if state then
            orderCustodyMovement(state, false)
        else
            if stopped and (stopped.car or stopped.ped ~= target or stopped.owner ~= player) then endStop() end
            stopped = stopped or {ped = target, owner = player}
            Arrest.releaseHands(stopped)
            stopped.remaining, stopped.check, stopped.ordered = 10, 0.15, false
            refreshStop(stopped)
        end
        return playThreat(player)
    end
    if two then
        if state and state.mode == "ground" and closeTo(target, x, y, z, ORDER_RANGE) then
            selectPassenger(state)
            requestFollow(state)
        end
        return
    end
    vehicleCommand(if three then 3 elseif four then 4 else 5, target, player, x, y, z)
end

-- Record only an ambient cue identifier for the driver of the occupied vehicle.
-- A speech context may cover several lines. Never silence the entire context.
function Arrest.observeSpeech()
    if not next(custody) then Arrest.speaking=nil;return end
    local p=Helpers.player_ped()
    if not p then return end
    for _,state in custody do
        if state.owner==p and (state.mode=="seat" or state.mode=="trunk")
            and Helpers.entity_exists(state.car)
            and call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",state.car,-1)==p then
            local active=call("AUDIO::IS_AMBIENT_SPEECH_PLAYING","h->b",p)
            if active and not Arrest.speaking then
                local id=call("AUDIO::_GET_LAST_PLAYED_SPEECH_FOR_PED","h->u32",p)
                vise.log(string.format("[Handcuffs] Driver speech %08X",id))
            end
            Arrest.speaking=active
            return
        end
    end
    Arrest.speaking=nil
end

-- Each entry is a single-line conversation and its recorded participant.
Arrest.voices={
    male={
        ground={{0x43F24BA5,0xAB1F1C63},{0x32C5B927,0xE39D5458},{0x46B0FA3C,0x024AFD96}},
        seat={{0xDB3600D2,0xB4090FAB},{0x11006C66,0xB4090FAB},{0x8038B325,0xCDB1B74C}},
        trunk={{0x2B6935B7,0xF5947B23},{0x43F24BA5,0xAB1F1C63},{0x710214B8,0xCDB1B74C}},
    },
    female={
        ground={{0x32833A69,0x1D783D70},{0x47D381A1,0xFE76CBA4},{0x1C28D63E,0xFE76CBA4}},
        seat={{0x9150CB76,0x189E4678},{0x47D381A1,0xFE76CBA4},{0x1C28D63E,0xFE76CBA4}},
        trunk={{0x39EFE5D6,0xFE76CBA4},{0x47D381A1,0xFE76CBA4},{0x1C28D63E,0xFE76CBA4}},
    },
}
function Arrest.react(dt)
    if not next(custody) then Arrest.voiceDelay=nil;return end
    -- A new restraint or loading action takes precedence over idle chatter.
    -- Each actor owns its own request so a different prisoner's line cannot consume it.
    local event,kind
    for _,s in custody do
        if s.reply then
            local r=s.reply
            r.left-=dt
            local loading=s.mode=="trunk" or (s.mode=="climbing" and s.boot and not s.boot.leaving)
            if r.left<=0 or s.dead or (r.kind=="ground" and s.mode~="ground")
                or (r.kind=="trunk" and not loading) then
                s.reply=nil
            elseif not event and r.left<=4.85 and (r.retry or 0)<=0 then
                event,kind=s,r.kind
            else
                r.retry=(r.retry or 0)-dt
            end
        end
    end
    Arrest.voiceDelay=(Arrest.voiceDelay or math.random(28,55))-dt
    if pendingSpeech or Arrest.active or (not event and Arrest.voiceDelay>0) then return end
    if event then event.reply.retry=.25 else Arrest.voiceDelay=2 end
    local player=Helpers.player_ped()
    if not player or not Helpers.entity_exists(player) or vise.gameui.mission_flag()~=false
        or not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or call("AUDIO::IS_ANY_SPEECH_PLAYING","h->b",player) then return end
    local ok,x,y,z=Helpers.entity_coords(player)
    if not ok then return end
    local chosen
    for h,state in custody do
        if (not event or state==event) and state.owner==player and Arrest.voices.male[kind or state.mode]
            and not state.stepOut and not state.dead and Helpers.entity_exists(h)
            and closeTo(h,x,y,z,12) and not call("ENTITY::IS_ENTITY_DEAD","h->b",h)
            and not call("PED::IS_PED_RAGDOLL","h->b",h)
            and not call("AUDIO::IS_ANY_SPEECH_PLAYING","h->b",h) then
            if not chosen or chosen.ped==Arrest.lastSpeaker then chosen=state end
        end
    end
    if not chosen then return end
    local sex=if call("PED::IS_PED_MALE","h->b",chosen.ped) then "male" else "female"
    local mode=kind or chosen.mode
    local pool=Arrest.voices[sex][mode]
    local row=pool[Arrest.pick("voice"..sex..mode,#pool)]
    if row[1]==chosen.lastVoice then
        row=pool[Arrest.pick("voice"..sex..mode,#pool)]
    end
    playLine(player,chosen.ped,{root=row[1],speaker=row[2]},chosen)
    if pendingSpeech then
        if event then
            chosen.reply=nil
            vise.log("[Handcuffs] NPC reaction requested "..mode)
        end
        chosen.lastVoice=row[1]
        Arrest.lastSpeaker=chosen.ped
        Arrest.voiceDelay=math.random(28,55)
    end
end

local stunDelay = 0
local function tick(dt)
    preloadCuffs()
    stunDelay -= dt
    if stunDelay <= 0 then
        local ok, err = pcall(watchStun,dt)
        if not ok then
            stunDelay = 5
            table.clear(watched)
            vise.log("[Handcuffs] Stun check failed " .. tostring(err))
        end
    end
    nextCheck -= dt
    local elapsed = math.min(0.25, 0.1 - nextCheck)
    local check = nextCheck <= 0
    if check then nextCheck = 0.1 end
    sweepProps(dt)
    if check then
        updateDoor(elapsed)
        updateDepartures(elapsed)
        if not Arrest.noSpeechProbe then Arrest.noSpeechProbe=not pcall(Arrest.observeSpeech) end
    end
    DoorCars.ttl=math.max(0,DoorCars.ttl-dt)
    DoorCars.retry=math.max(0,DoorCars.retry-dt)
    if hasPrompts and DoorCars.retry<=0 then
        local ok,err=pcall(sideDoorTick,dt,check)
        if ok then ok,err=pcall(updateDoorHint,dt) end
        if not ok then
            DoorCars.retry,DoorCars.ttl=0.25,0
            doorKey.action,doorKey.front,doorKey.opened=nil,nil,nil
            doorHint.visible=false
            clearDoorPrompt()
            vise.log("[Handcuffs] Retrying door detection after "..tostring(err))
        end
    end
    doorHint:render(dt)
    if next(exitHinges) then updateExitHinges(dt,check) end
    if closingDoor then
        if closingDoor.byF then
            call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,ENTER_CONTROL,true)
            if closingDoor.issued then
                call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,0x4D8FB4C1,true)
                call("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,0xFDA83190,true)
            end
        end
        if not closingDoor.byF or closingDoor.issued then blockWeaponInput() end
        closeDoorFrame(dt)
    end
    for ped, state in custody do
        -- A cargo task belongs to the passenger. Leave the owner's controls live.
        local ok, err = true, nil
        if check then
            ok,err=pcall(update,state,elapsed)
        elseif state.mode=="boarding" and state.attempts>0 and Helpers.entity_exists(state.car)
            and Helpers.entity_exists(ped) then
            local occupant=call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",state.car,state.seat)
            if occupant==ped then ok,err=pcall(confirmPassenger,state,occupant) end
        end
        if state.missingFor then continue end
        if state.dead then
            if ok and state.boot and state.mode=="trunk" then ok,err=pcall(bootFrame,state,dt) end
            if not ok and not state.bodyWarning then
                state.bodyWarning=true
                vise.log("[Handcuffs] Body update deferred: "..tostring(err))
            end
            continue
        end
        if ok and custody[ped]==state and state.mode=="ground" and state.escorting and Helpers.entity_exists(ped) then
            ok,err=pcall(checkEscort,state,dt)
        end
        if ok and custody[ped]==state and state.walkLimited and state.mode=="ground" and state.escorting then
            ok,err=pcall(call,"PED::SET_PED_MOVE_RATE_OVERRIDE","h,f32->",ped,state.walkRate)
            if not ok then pcall(clearEscortWalk,state) end
        end
        if ok and custody[ped] == state and state.holdingDoor then
            ok, err = pcall(maintainDoor, state, dt)
        end
        if ok and custody[ped] == state and not state.armError then
            local armOK,reason = pcall(holdWrists,state,dt)
            if not armOK then
                state.armError = true
                vise.log("[Handcuffs] Hand control unavailable: "..tostring(reason))
            end
        end
        if ok and custody[ped] == state and (state.mode=="boarding" or state.mode=="seat" or state.mode=="exiting"
            or (state.mode=="ground" and state.stepOut)) then
            local armOK,reason = pcall(vehicleArms, state, dt)
            if not armOK and not state.armWarned then
                state.armWarned=true
                vise.log("[Handcuffs] Vehicle arm control deferred: "..tostring(reason))
            end
        end
        if ok and custody[ped] == state and state.boot then
            ok, err = pcall(bootFrame, state, dt)
        end
        if not ok then
            if transporting(state) then pcall(endApproach, state)
            elseif state.boot then pcall(backOnFoot, state) end
            vise.log("[Handcuffs] " .. tostring(err))
        end
        if custody[ped] == state then
            ensureCuffs(state,dt)
        end
    end
    for _,job in Arrest.rises do
        local ok,reason=pcall(Arrest.tickRise,job,dt)
        if not ok then
            Arrest.clear(job)
            vise.log("[Handcuffs] Get-up stopped "..tostring(reason))
        end
    end
    if Arrest.active then
        Arrest.tick(dt)
    else
        updateStopped(dt)
        if stopped and not stopped.car then
            local ok,err=pcall(Arrest.hands,stopped,dt)
            if not ok then
                stopped.noPose=true
                Arrest.releaseHands(stopped)
                vise.log("[Handcuffs] Hands up fallback: "..tostring(err))
            end
        end
    end
    updateThreat(dt)
    command()
    if check then
        local ok,err=pcall(Arrest.react,elapsed)
        if not ok then
            Arrest.voiceDelay=60
            vise.log("[Handcuffs] Reaction skipped "..tostring(err))
        end
    end
end

vise.on_tick(function(dt)
    if not vise.native.available() then return end
    local ok, err = pcall(tick, dt)
    if not ok then
        Arrest.clear()
        if stopped then pcall(endStop) end
        vise.log("[Handcuffs] " .. tostring(err))
    end
end)

vise.on_unload(function(reason)
    if reason == "shutdown" then return end
    if hasPrompts then pcall(clearDoorPrompt) end
    pcall(finishThreat)
    Arrest.clear()
    for _,job in Arrest.rises do Arrest.clear(job) end
    pcall(endStop)
    for ped in departing do pcall(finishDeparture,ped) end
    for d in exitHinges do pcall(releaseDoor,d) end
    for _, state in custody do
        pcall(releaseDoor, state)
        if state.boot then pcall(restoreTrunk, state) end
        removeVisual(state, reason)
        if Helpers.entity_exists(state.ped) and not pcall(free,state) then pcall(Arrest.releasePed,state) end
    end
    if streamRef then
        pcall(call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",streamRef)
        streamRef = nil
    end
end)

vise.log("[Handcuffs] VISE Motion v106-F-reactions HUD05 Align01 ready. HUD="..tostring(hasPrompts).." Handcuffs 1.1.3")
if not haveProps then vise.log("[Handcuffs] Body prop library unavailable: " .. tostring(BodyProp)) end
vise.log("[Handcuffs] Motion loaded "..vmPath.id.." frames="..#vmPath.rows)
