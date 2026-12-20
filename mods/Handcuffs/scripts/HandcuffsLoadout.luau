-- Handcuffs / story mode. Snapshot of carried equipment. Never swap out another item.
local H=require("vise_helpers")
local c=vise.native.call
local items={
    {0x362C337E,0x743D4F54,100}, -- Girardi ES9
    {0xF591E1D5,0x7EE6CAA1,12}, -- Coil Shocker
    {0x304358ED}, -- Baton
    {0xC24E18BF,0x2144350E,5}, -- Frag Grenade
    {0x517AB3F0,0x5633F9D5,5}, -- Molotov
    {0x25EAE03C,0xF84B15C2,4}, -- Sticky Bomb
    {0xA120AF7B}, -- Binoculars
    {0xCCCA787D}, -- Fishing Rod
    {0xEBA4BBDE}, -- Flashlight
}
-- 0x5595784F was also reported without a weapon group or catalog match.
-- Leave it to the game.
local KEY="Handcuffs Loadout"
local L,J=0xd058819f,0x072b3ff4
local names={[L]="Lucia",[J]="Jason"}
local generation,last,records,catalog
local actor,lead,job,unresolved
local timer,warned,partnerWarned=0,false,false
local function readCatalog()
    local cat=vise.weapon.catalog()
    if not cat.available or cat.count<1 or #cat.weapons~=cat.count then return end
    local map={}
    for _,v in cat.weapons do
        if v.hash~=0 and v.group~="GROUP_UNARMED" then map[v.hash]=v.default_ammo end
    end
    for _,v in items do map[v[1]]=v[2] or 0 end
    return map
end

-- Each list is sorted so an unchanged loadout needs no new save_set.
local function encode(r)
    if not r then return "-" end
    local rows={}
    for hash,count in r do
        table.insert(rows,string.format("%08X=%d",hash,count))
    end
    table.sort(rows)
    return table.concat(rows,",")
end
local function decode(s)
    if s=="-" then return nil end
    local r={}
    for row in s:gmatch("[^,]+") do
        local h,n=row:match("^(%x+)%=(%d+)$")
        assert(h and #h==8 and #n<=10 and tonumber(n)<=2147483647,"invalid loadout row")
        r[tonumber(h,16)]=tonumber(n)
    end
    assert(encode(r)==s,"invalid loadout list")
    return r
end
local function parse(data)
    if not data or data=="" then return {} end
    local a,b=data:match("^v1|([^|]*)|([^|]*)$")
    assert(a and b,"unsupported loadout version")
    return {[L]=decode(a),[J]=decode(b)}
end
local function carried(p,h)
    return c("WEAPON::IS_PED_CARRYING_WEAPON","h,u32->b",p,h)
end
local function owned(p,h)
    return c("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",p,h,0,true)
end
local function snapshot(p,previous,keep)
    local result={}
    for h,am in catalog do
        if carried(p,h) then
            if keep then keep[h]=nil end
            local n=if am==0 then 0 else c("WEAPON::GET_PED_AMMO_BY_TYPE","h,u32->i32",p,am)
            result[h]=if n>=0 then n else (previous and previous[h] or 0)
        end
    end
    -- Keep previously saved items if the carry slots are full or the
    -- current catalog lacks them. A dropped item is no longer owned.
    for h,n in previous or {} do
        if not result[h] and (not catalog[h] or (keep and keep[h]) or owned(p,h)) then result[h]=n end
    end
    return result
end
local function partnerSnapshot()
    local other=if lead==L then J else L
    if records[other] then return end
    local ped=c("PLAYER::_GET_PARTNER_PED","->h")
    if not ped or ped==actor or not H.entity_exists(ped) or c("ENTITY::IS_ENTITY_DEAD","h->b",ped) then return end
    local pc=c("PERSCHAR::_GET_PERSCHAR_INDEX_FROM_PED_INDEX","h->h",ped)
    if not vise.native.handle_valid(pc) or c("PERSCHAR::_GET_PERSCHAR_INFO_HASH","h->u32",pc)~=other then return end
    local r=snapshot(ped)
    if next(r) then records[other]=r end
end
local function start(p,id)
    actor,lead,unresolved=p,id,{}
    local wanted=table.clone(records[id] or {})
    for _,v in items do wanted[v[1]]=math.max(wanted[v[1]] or 0,v[3] or 0) end
    job={wanted=wanted,sent={},attempt=0}
end
local function restore()
    job.attempt+=1
    local missing=0
    local ammo={}
    for h,n in job.wanted do
        local am=catalog[h]
        if am==nil then continue end
        if carried(actor,h) or owned(actor,h) then
            unresolved[h]=nil
            if am~=0 then ammo[am]=math.max(ammo[am] or 0,n) end
        else
            unresolved[h]=true
            missing+=1
            if not job.sent[h] and (job.attempt==1 or job.attempt==4) then
                -- Only use free slots. Never drop or replace an existing item.
                job.sent[h]=c("VISE::_GIVE_ITEM_TO_PED","h,u32,i32,i32->i32",actor,h,1,0)==1
            end
        end
    end
    if missing>0 and job.attempt<10 then return false end
    for am,n in ammo do
        local have=c("WEAPON::GET_PED_AMMO_BY_TYPE","h,u32->i32",actor,am)
        if have>=0 and have<n then c("WEAPON::SET_PED_AMMO_BY_TYPE","h,u32,i32,u32->",actor,am,n,0) end
    end
    vise.log("[HCLoadout] "..names[lead].." restore finished, missing "..missing)
    job=nil
    vise.events.emit("Handcuffs.LoadoutReady",generation)
    return true
end
local function tick()
    if not vise.native.available() then return end
    local g,data,why=vise.gameui.save_get(KEY)
    if type(g)~="number" or why then return end
    if g~=generation then
        local saved=parse(data)
        generation,last,records=g,data,saved
        actor,lead,job,catalog=nil,nil,nil,nil
    end
    if vise.gameui.mission_flag()~=false or not c("CAMERA::IS_SCREEN_FADED_IN","->b")
        or not c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        or c("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","->b") then return end
    local p=H.player_ped()
    if not p or not H.entity_exists(p) or c("ENTITY::IS_ENTITY_DEAD","h->b",p) then actor=nil;return end
    local player=c("PLAYER::GET_PLAYER_INDEX","->i32")
    if not c("PLAYER::IS_PLAYER_PLAYING","i32->b",player) then return end
    local id=c("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",player)
    if not names[id] then return end
    catalog=catalog or readCatalog()
    if not catalog then return end
    if p~=actor or lead~=id then start(p,id) end
    if job and not restore() then return end
    records[id]=snapshot(p,records[id],unresolved)
    local seen,reason=pcall(partnerSnapshot)
    if not seen and not partnerWarned then partnerWarned=true;vise.log("[HCLoadout] Partner unavailable "..tostring(reason)) end
    local payload="v1|"..encode(records[L]).."|"..encode(records[J])
    if payload==last then return end
    local ok,reason=vise.gameui.save_set(KEY,g,payload)
    if not ok then error("loadout not staged "..tostring(reason)) end
    if not last then vise.log("[HCLoadout] Story equipment staged for next save.") end
    last=payload
end
vise.on_tick(function(dt)
    timer-=dt
    if timer>0 then return end
    timer=.25
    local ok,err=pcall(tick)
    if not ok then
        timer=2
        if not warned then vise.log("[HCLoadout] "..tostring(err)) end
    end
    warned=not ok
end)
