-- Build 1.0.2.1, VISE 0.9.5. The desktop validates model membership against
-- local Kerosene catalogs. Entity handles never cross the event boundary.
local Spawn={}
local paints={[0xFDB508CB]=true,[0x96853611]=true,[0x5A3D8325]=true,[0x32A87BF6]=true}
local blocked={
    [0x63E56DDF]=true,[0xA657751C]=true,[0xBF7DCC43]=true, -- shell, chassis, glass
    [0xA622A940]=true,[0x5F2AC772]=true,[0x8C570222]=true,[0xEEBEF1A2]=true, -- identity, tracker, damage
}
-- Additional cross-checks for named service and special variants. Kerosene
-- identifies three presets whose bodies require a separate native rebuild.
local bodyless={[0x526BC3A0]=true,[0x6459677B]=true,[0x691E2C3B]=true}
local variants={}
local names=[[
coquette4 5D4BA9DE 2ADF61F5
tempesta 015C91B5 62E1CF09
apc C1445B20
bison1800 272B583F 916E4C03
blast 825481B7
brigade 86A3B6ED
buffalo6 845C4327 84F29776 6FCFC207
buffalo 1FD2CC6C
coquette4 5E3E0034
gauntlet4 087D0BC4 829DF565
granger F6263CCA
landstalker2 82D4A58C
lowline 25A217E7 FEB8CA15 F8C7DE61 A8CE1EF9 8FAD92A8 AA183385
montagne B6213FB3
riot 0948AC66 178648E1 07EC61DC
stanierg2 8BDE041C 2CA274DE 7F8AE636 D75192A7
tempesta AA5C6802
granger3600lx 09BB8533
patriot3 17F1455E 72D8A125 97AB04DB 177A4C8A
minivan 1E3584FF
stanierg2 56C55834 9B0D3072 6A501E37
ambulance2 FA358EC9
bus2 36F0ACD4
packer DC734F41
]]
for name,ids in names:gmatch("(%w+) ([^\n]+)") do
    for hash in ids:gmatch("%x+") do variants[tonumber(hash,16)]=name end
end

local function rgb(call,item)
    local r,g,b=buffer.create(16),buffer.create(16),buffer.create(16)
    if call("VEHICLE::_GET_PURCHASABLE_PAINT_RGB","u32,buf,buf,buf->b",item,r,g,b)~=true then return "-" end
    local function byte(buf) return math.clamp(buffer.readi32(buf,0),0,255) end
    return string.format("%02X%02X%02X",byte(r),byte(g),byte(b))
end
local function slotOf(call,item)
    local slot=call("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32->u32",item)
    return if slot and slot~=item then slot else 0
end
local function number(id,n)
    return if id and #id==n and id:match("^%x+$") then tonumber(id,16) else nil
end
local function entries(list,limit)
    local ids=string.split(list,",")
    if #ids>limit then return end
    local result={}
    for _,id in ipairs(ids) do
        local item=number(id,8)
        if not item or item==0 then return end
        table.insert(result,item)
    end
    return result
end

function Spawn.inspect(api,list)
    local ids=entries(list,128)
    if not ids then return "badPart" end
    local call,output=api.native.call,{}
    for _,item in ipairs(ids) do
        local slot=slotOf(call,item)
        table.insert(output,string.format("%08X:%08X:%s",item,slot,if paints[slot] then rgb(call,item) else "-"))
    end
    return "inspected",table.concat(output,",")
end

local function player(q)
    local h,call=q.helpers,q.api.native.call
    if not q.api.native.available() or h.is_player_switch_in_progress()
        or not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or not call("CAMERA::IS_SCREEN_FADED_IN","->b") then return nil,"unsafe" end
    local ped=h.player_ped()
    if not ped or call("PED::IS_PED_DEAD_OR_DYING","h,b->b",ped,false)~=false then return nil,"unsafe" end
    if not call("PED::IS_PED_ON_FOOT","h->b",ped) then return nil,"onFoot" end
    if q.api.gameui.mission_flag()~=false then return nil,"mission" end
    return ped
end

function Spawn.prepare(api,helpers,allowed,model,variant,list)
    local call=api.native.call
    if #model~=16 or not model:match("^%x+$") then return nil,"badModel" end
    local q={api=api,helpers=helpers,model="0x"..model:upper(),items={},elapsed=0,probe=0}
    if not api.native.available() then return nil,"unsafe" end
    if call("STREAMING::IS_MODEL_A_VEHICLE","u64->b",q.model)~=true
        or call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",q.model)~=true then return nil,"badModel" end
    if variant~="-" then
        local hash=number(variant,8)
        if not hash or hash==0 or bodyless[hash] then return nil,"badPreset" end
        local name=variants[hash]
        if name and helpers.model_hash64(name)~=q.model then return nil,"badPreset" end
        q.preset=hash
    end
    local ids=if list=="-" then {} else entries(list,16)
    if not ids then return nil,"badPart" end
    local used={}
    for _,item in ipairs(ids) do
        local slot=slotOf(call,item)
        if paints[slot] then
            if rgb(call,item)=="-" then return nil,"badPart" end
        elseif allowed[slot]==nil or blocked[slot] then return nil,"badPart" end
        if used[slot] then return nil,"duplicateSlot" end
        used[slot]=true
        table.insert(q.items,{slot=slot,id=item})
    end
    local ped,reason=player(q)
    if not ped then return nil,reason end
    q.ped=ped
    q.last=call("PLAYER::GET_PLAYERS_LAST_VEHICLE","->h")
    if type(q.last)~="string" then return nil,"unsafe" end
    call("STREAMING::REQUEST_MODEL","u64->",q.model)
    return q
end

function Spawn.release(q)
    pcall(q.api.native.call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",q.model)
end

local function closest(q,p,radius,model)
    local native=q.api.native
    for _,flags in {71,0,70,127} do
        local h=native.call("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",p.x,p.y,p.z,radius,model,flags)
        if type(h)~="string" then error("Missing vehicle query") end
        if native.handle_valid(h) then return h end
    end
end

-- As in Nightshift's van, use a road node, ground check and a vacant area.
-- Reject the player's last car and any same-model traffic near the site.
local function site(q)
    local call=q.api.native.call
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",q.ped,true)
    local yaw=call("ENTITY::GET_ENTITY_HEADING","h->f32",q.ped)+q.probe*math.pi/4
    local pos,head=buffer.create(16),buffer.create(4)
    q.probe+=1
    if call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING","v3,buf,buf,i32->b",
        x-12*math.sin(yaw),y+12*math.cos(yaw),z,pos,head,1)~=true then return end
    local p={x=buffer.readf32(pos,0),y=buffer.readf32(pos,4),z=buffer.readf32(pos,8),yaw=buffer.readf32(head,0)}
    local d=(p.x-x)^2+(p.y-y)^2
    if not (d>7^2 and d<30^2 and math.abs(p.z-z)<5 and math.abs(p.yaw)<10) then return end
    local height=buffer.create(4)
    if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",
        p.x,p.y,p.z+2,height,buffer.create(16))~=true then return end
    local ground=buffer.readf32(height,0)
    if not (math.abs(p.z-ground)<2) or call("PATH::IS_POINT_ON_ROAD","v3->b",p.x,p.y,ground)~=true then return end
    p.z=ground+.5
    if closest(q,p,7,0) or closest(q,p,15,q.model) then return end
    if call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
        p.x,p.y,p.z,6,true,true,buffer.create(16),false,false,false,false)~=false then return end
    return p
end

-- VISE queues a creation and returns no handle. Treat a new handle as a
-- candidate only very near the vacant point, with the exact heading and
-- model, empty, unclaimed and stationary. Never reacquire a lost handle.
local function identified(q,v)
    local call,p=q.api.native.call,q.point
    if not v or v==q.last or v==q.source or v==q.destination
        or call("ENTITY::DOES_ENTITY_EXIST","h->b",v)~=true
        or call("ENTITY::GET_ENTITY_MODEL","h->u64",v):upper()~=q.model:upper()
        or call("ENTITY::IS_ENTITY_DEAD","h->b",v)~=false
        or call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",v)~=false
        or call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",v,-1)~=true
        or call("VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS","h->i32",v)~=0
        or not (call("ENTITY::GET_ENTITY_SPEED","h->f32",v)<.3) then return false end
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",v,true)
    local yaw=call("ENTITY::GET_ENTITY_HEADING","h->f32",v)
    return (x-p.x)^2+(y-p.y)^2<.5^2 and math.abs(z-p.z)<1.5 and math.cos(yaw-p.yaw)>.98
end

local function readPart(q,slot)
    return q.api.native.call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",q.v,slot)
end

function Spawn.step(q,dt)
    local call=q.api.native.call
    q.elapsed+=math.clamp(dt,0,.1)
    if q.elapsed>14 then return if q.point then "spawnUnverified" else "failed" end
    local ped,reason=player(q)
    if ped~=q.ped then return if q.point then "spawnUnverified" else reason or "changed" end
    if not q.point then
        if q.elapsed>=8 then return "failed" end
        if not call("STREAMING::HAS_MODEL_LOADED","u64->b",q.model) then return end
        local p=site(q)
        if not p then return if q.probe>=8 then "noSpot" else nil end
        local rc=call("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",q.model,p.x,p.y,p.z,p.yaw)
        if rc~=1 then return if rc==0 then "busy" else "failed" end
        q.point,q.issued=p,q.elapsed
        return
    end
    if not q.v then
        if q.elapsed-q.issued>2 then return "spawnUnverified" end
        local v=closest(q,q.point,1.8,q.model)
        if not v then return end
        if not identified(q,v) then return "spawnUnverified" end
        q.v=v
        return
    end
    if q.waitUntil and q.elapsed<q.waitUntil then return end
    if not identified(q,q.v) then return "spawnUnverified" end
    if q.preset and not q.applied then
        call("VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH","h,u32->",q.v,q.preset)
        q.applied=true
        q.waitUntil=q.elapsed+1
        return
    end
    if #q.items>0 and not q.fitted then
        for _,piece in ipairs(q.items) do
            local old=readPart(q,piece.slot)
            if old~=piece.id then
                if type(old)~="number" or old==piece.slot or (old~=0 and slotOf(call,old)~=piece.slot) then
                    return "spawnPartial"
                end
                -- Only paints require taking the old finish off first.
                if paints[piece.slot] and old~=0 then
                    piece.previous=old
                    call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE","h,u32->",q.v,old)
                end
                call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE","h,u32,b->",q.v,piece.id,false)
            end
        end
        q.fitted=true
        q.waitUntil=q.elapsed+.8
        return
    end
    local partial=false
    for _,piece in ipairs(q.items) do
        local now=readPart(q,piece.slot)
        if now~=piece.id then
            partial=true
            if now==0 and piece.previous then
                call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE","h,u32,b->",q.v,piece.previous,false)
            end
        end
    end
    if partial then return "spawnPartial" end
    -- The preset setter is void and provides no reliable readback in Luau.
    return if q.preset then "presetSent" else "spawned"
end
return Spawn
