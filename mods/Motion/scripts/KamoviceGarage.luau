-- Kamovice Garage, offline story mode. The desktop cannot choose a vehicle handle.
local Spawn=require("kamovice_spawn")
local building
local H=require("vise_helpers")
local call=vise.native.call
local hellfire=H.model_hash64("gauntlet4")

-- Audited slot IDs for cars in build 1.0.2.1. A slot identifies a position,
-- not a guarantee that a different kit supports the same part.
local slots,editable,removable={},{},{}
local function positions(list,copy,detach)
    for hex in list:gmatch("%x+") do
        local slot=tonumber(hex,16)
        table.insert(slots,slot)
        editable[slot]=copy
        removable[slot]=detach
    end
end
-- Accessories and emergency equipment can be independently detached.
positions([[
8CB81681 EE6777A4 661831AD 6A3DB192 3F7F3587 A49E0F7D 232D2B5F 253270AB
4149E54F A3F3538A AC89920D FC3062EC 7057084C 635872AA 08C08BC7 41842DC9
89FF4ACF 290F4879 3DF45510 1B69FD33 6BB95519 2964C66A
]],true,true)
-- Body, trim, interior and wheels. Replacement only.
positions([[
659DA09B B55E9119 E7A4B1F5 8D48FD33 A0E3AB7F EF9F3DC2 BC96A7E5 87C4912B
F6A0EA1C 8D608FF1 1C9DD6FE 80116E55 2A1B3FE0 11AF89BA 1E614435 439FDDAC
1EAD7C99 95786AEB 216993EA F977AF0D 74D5E091 6EFC5677 172FEB5A 6E24E5B7
3C382D35 FB653F49 7E462AEC 3957BE3F 975AC445 17937B6A 1E262ED5 07BE9004
9A861297 607F6345 E3BFB1AC 69916BD7 814A6407 E2F7859B DDB76582 7280F71F
]],true,false)
-- Read-only guard for drivetrain, armour, paint, glass, plates and chassis.
positions([[
1324C9DA 3A25339A 03BC4FB4 E6DE018F CF237743 FB1F80FF 76694229 C496B855
9C0E774C 473253EA DA2AA669 BA5DEDEE 8A4A3454 46E7A30F 235E97C9 3BE36A74
21637767 895FE9CB 3850B474 8A9ADBB6 53964537 6D5207FA 845694EE 2B3E2378
EFF9F698 FDB508CB 96853611 5A3D8325 E2A9482F CA4430C4 6111A819 0EE0D415
AF7C31EC 6B7CD98D FCC27E2B 45080836 1B060A0C 805D8F10 46268FEE D2D6ADDC
BF7DCC43 75139CD6 1466F110 312AAB15 40C38113 8148C386 A008B82C 8ECA95B0
A6C3459D 8FA5BFC6 A622A940 5F2AC772 A657751C 63E56DDF 8C570222 EEBEF1A2
90C4FF07 113E14BB 9377C44B
]],false,false)

-- Same ten measured pairs as the Handcuffs Gauntlet, never a full preset.
local police={
    [0x216993EA]=0x7F85275C,[0x08C08BC7]=0xA20F4FC3,[0x41842DC9]=0x9CCD770E,
    [0x6E24E5B7]=0x4FD248B1,[0x6BB95519]=0xE98F6CA0,[0x2964C66A]=0xECEABCD5,
    [0x1B69FD33]=0xF9678BE7,[0x89FF4ACF]=0x5497BF7D,
    [0x635872AA]=0x5A5C160C,[0x7057084C]=0x56E03AD1,
}
local parent={[0x7057084C]=0x635872AA,[0x08C08BC7]=0x216993EA,[0x41842DC9]=0x216993EA}
local target,donor,undo,queued,pending
local token,ack="0","0"
local function hex(v)
    return string.format("%08X",v)
end
local function model(s)
    return if s then string.upper(string.sub(s.model,3)) else "-"
end
local function parts(snapshot)
    local result={}
    if snapshot then
        for _,slot in ipairs(slots) do
            local item=snapshot.parts[slot]
            if editable[slot] and item~=0 then table.insert(result,hex(slot)..":"..hex(item)) end
        end
    end
    return if #result==0 then "-" else table.concat(result,",")
end
local function publish(status)
    local seq=(tonumber(vise.storage.get("sequence")) or 0)+1
    vise.storage.set("sequence",seq)
    token=tostring(vise.time.now()).."-"..tostring(seq)
    vise.storage.set("garage",table.concat({
        token,ack,status,model(target),model(donor),parts(target),parts(donor),undo and hex(undo.slot) or "-"
    },"|"))
end

local function driver()
    if not vise.native.available() or H.is_player_switch_in_progress()
        or not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or not call("CAMERA::IS_SCREEN_FADED_IN","->b") then return nil,"unsafe" end
    local ped=H.player_ped()
    if not ped or not call("PED::IS_PED_SITTING_IN_ANY_VEHICLE","h->b",ped) then return nil,"noCar" end
    local v=H.current_vehicle(ped)
    if not v or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1)~=ped then return nil,"noCar" end
    local id=call("ENTITY::GET_ENTITY_MODEL","h->u64",v)
    if type(id)~="string" or #id~=18 or not call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",id) then return nil,"noCar" end
    if not (call("ENTITY::GET_ENTITY_SPEED","h->f32",v)<.15) then return nil,"moving" end
    return {v=v,model=id,ped=ped}
end
local function same(a,b)
    return a and b and a.model==b.model and a.v==b.v and a.ped==b.ped
end
local function scan(car)
    local values={}
    for _,slot in ipairs(slots) do
        local item=call("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","h,u32->u32",car.v,slot)
        if type(item)~="number" then error("Missing vehicle slot") end
        values[slot]=item
    end
    car.parts=values
    return car
end
local function unchanged(a,b,except)
    for _,slot in ipairs(slots) do
        if slot~=except and a.parts[slot]~=b.parts[slot] then return false end
    end
    return true
end
local function allowed(car)
    if vise.gameui.mission_flag()~=false
        or call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",car.v) then return "mission" end
    if call("ENTITY::IS_ENTITY_DEAD","h->b",car.v) or call("ENTITY::_IS_ENTITY_FROZEN","h->b",car.v)
        or call("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","h->b",car.v) then return "unsafe" end
end
local function fits(item,slot)
    return item==0 or call("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32->u32",item)==slot
end
local function writeOne(car,slot,old,wanted,status)
    -- Replace in one operation. Never strip the old part first. Check again
    -- after streaming, even though VISE dispatched the call successfully.
    if wanted==0 then
        call("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE","h,u32->",car.v,old)
    else
        call("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE","h,u32,b->",car.v,wanted,false)
    end
    pending={before=car,slot=slot,old=old,wanted=wanted,status=status,delay=.70}
end
local function verify()
    local q=pending
    pending=nil
    local car=driver()
    if not same(car,q.before) then target=nil;undo=nil;return "changed" end
    scan(car)
    target=car
    if not unchanged(car,q.before,q.slot) then undo=nil;return "conflict" end
    local result=car.parts[q.slot]
    if result==q.wanted then
        if q.status=="applied" then undo={slot=q.slot,prior=q.old} else undo=nil end
        return q.status
    end
    if result==q.old then return "failed" end
    undo=nil
    -- Restore only a lost previous part in an otherwise unchanged empty slot.
    -- Never overwrite an unexpected occupant, change kit or retry recursively.
    if result==0 and q.old~=0 and q.status~="restored" and not allowed(car) then
        writeOne(car,q.slot,0,q.old,"restored")
        return
    end
    return "conflict"
end

local function request(cmd)
    if cmd.token~=token and not (cmd.token=="-" and (cmd.action=="read" or cmd.action=="donor")) then return "stale" end
    local action=cmd.action
    local car,reason=driver()
    if not car then return reason end
    if action=="read" then
        scan(car)
        if not same(car,target) or not unchanged(car,target) then undo=nil end
        target=car
        return "read"
    end
    if action=="donor" then donor=scan(car);return "donor" end
    if not target then return "noTarget" end
    if not same(target,car) then return "changed" end
    local blocked=allowed(car)
    if blocked then return blocked end
    if not unchanged(scan(car),target) then undo=nil;target=nil;return "changed" end
    local slot=cmd.slot
    local wanted
    if action=="undo" then
        if not undo then return "noUndo" end
        slot,wanted=undo.slot,undo.prior
    elseif action=="copy" then
        if not donor then return "noDonor" end
        if donor.v==car.v then return "sameCar" end
        if donor.model~=car.model then return "model" end
        if not editable[slot] then return "unsupported" end
        wanted=donor.parts[slot]
        if wanted==0 then return "empty" end
    elseif action=="police" then
        if car.model~=hellfire then return "model" end
        wanted=police[slot]
        if not wanted then return "unsupported" end
        if car.parts[slot]~=0 and car.parts[slot]~=wanted then return "occupied" end
    elseif action=="remove" then
        if not removable[slot] then return "unsupported" end
        wanted=0
    else return "unsupported" end
    local old=car.parts[slot]
    if old==wanted then return "already" end
    if not fits(wanted,slot) or not fits(old,slot) then return "unsupported" end
    if car.model==hellfire then
        local required=parent[slot]
        if required and wanted==police[slot] and car.parts[required]~=police[required] then return "dependency" end
        for child,base in pairs(parent) do
            if slot==base and car.parts[child]==police[child] then return "dependency" end
        end
    end
    writeOne(car,slot,old,wanted,if action=="undo" then "undone" else "applied")
end

vise.events.on("kamovice.garage.v1",function(data)
    if queued or pending or building or type(data)~="string" or #data>1280 then return end
    local f=string.split(data,"|")
    if #f<4 or #f[2]~=32 or not f[2]:match("^%x+$") or f[2]==ack
        or not f[3]:match("^%d+$") then return end
    if f[4]=="spawn" or f[4]=="inspect" then
        if f[1]~="-" or #f~=(if f[4]=="spawn" then 7 else 5) then return end
        queued={id=f[2],time=tonumber(f[3]),action=f[4],fields=f}
        return
    end
    if #f>5 then return end
    local edit=f[4]=="copy" or f[4]=="police" or f[4]=="remove"
    if edit then
        if not f[5] or #f[5]~=8 or not f[5]:match("^%x+$") then return end
    elseif f[5] or (f[4]~="read" and f[4]~="donor" and f[4]~="undo") then return end
    queued={token=f[1],id=f[2],time=tonumber(f[3]),action=f[4],slot=if edit then tonumber(f[5],16) else nil}
end)
local function handle(dt)
    if building then
        local status=Spawn.step(building,dt)
        if status then
            Spawn.release(building)
            building=nil
        end
        return status
    end
    if pending then
        pending.delay-=math.clamp(dt,0,.1)
        if pending.delay>0 then return end
        return verify()
    end
    local cmd=queued
    queued=nil
    ack=cmd.id
    if math.abs(vise.time.now()-cmd.time)>6 then return "stale" end
    if cmd.action=="inspect" then
        if not vise.native.available() then return "unsafe" end
        local status,rows=Spawn.inspect(vise,cmd.fields[5])
        if rows then vise.storage.set("inspection",ack.."|"..rows) end
        return status
    end
    if cmd.action=="spawn" then
        if vise.storage.get("lastSpawn")==ack then return "stale" end
        vise.storage.set("lastSpawn",ack)
        local f=cmd.fields
        local q,reason=Spawn.prepare(vise,H,editable,f[5],f[6],f[7])
        if not q then return reason end
        q.source=donor and donor.v
        q.destination=target and target.v
        building=q
        return
    end
    return request(cmd)
end
vise.on_tick(function(dt)
    if not queued and not pending and not building then return end
    local ok,result=pcall(handle,dt)
    if not ok then
        if building then
            Spawn.release(building)
            publish(if building.point then "spawnUnverified" else "error")
            building=nil
        else
            pending,queued,target,undo=nil,nil,nil,nil
            publish("error")
        end
    elseif result then publish(result) end
end)
publish("idle")
