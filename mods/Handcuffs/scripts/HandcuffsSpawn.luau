-- Keep the story spawn. Select ES9 after inventory restoration.
local H=require("vise_helpers")
local c=vise.native.call
local LUCIA,ES9=0xd058819f,0x362C337E
local generation,job
local restored
vise.events.on("Handcuffs.LoadoutReady",function(g) restored=g end)
local poll=0
local function finish(message)

    job=nil
    if message then vise.log("[HCSpawn] "..message) end
end
local function tick()
    if not vise.native.available() then return end
    local g,_,why=vise.gameui.save_get("Handcuffs Loadout")
    if type(g)~="number" or why then return end
    if g~=generation then
        finish()
        generation=g
        -- Installing this script during play must not move the player.
        if not vise.storage.get("installed") then
            if vise.storage.set("installed",true) then
                vise.log("[HCSpawn] Ready for the next story load.")
            else
                vise.log("[HCSpawn] Could not store installation marker.")
            end
            return
        end
        job={age=0,stable=0}
    end
    local j=job
    if not j then return end
    j.age+=1
    if j.age>300 then return finish("Load timed out.") end
    local mission=vise.gameui.mission_flag()
    if mission==true then return finish("Mission active, keeping story spawn.") end
    if mission~=false or not c("CAMERA::IS_SCREEN_FADED_IN","->b")
        or not c("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b") or H.is_player_switch_in_progress() then
        if j.ped then return finish() end
        j.stable=0
        return
    end
    local p=H.player_ped()
    if not p or not H.entity_exists(p) then
        if j.ped then return finish() end
        j.stable=0
        return
    end
    if (j.ped and p~=j.ped) or c("ENTITY::IS_ENTITY_DEAD","h->b",p) then return finish() end
    j.stable+=1
    if j.stable<10 then return end
    local player=c("PLAYER::GET_PLAYER_INDEX","->i32")
    if not c("PLAYER::IS_PLAYER_PLAYING","i32->b",player) then return end
    if c("PLAYER::_GET_PLAYER_CHARACTER_HASH","i32->u32",player)~=LUCIA
        or not c("PED::IS_PED_ON_FOOT","h->b",p) then return finish() end
    j.ped=p
    j.waitSince=j.waitSince or j.age
    local expired=j.age-j.waitSince>24
    if restored~=generation and not expired then return end
    if c("WEAPON::IS_PED_CARRYING_WEAPON","h,u32->b",p,ES9) then
        c("WEAPON::SET_CURRENT_PED_WEAPON","h,u32,b,i32,b,b,i32->",p,ES9,true,0,false,false,4)
        return finish("ES9 selected.")
    end
    if expired then finish("ES9 not ready.") end
end
vise.log("[HCSpawn] Story position unchanged. ES9 only.")
vise.on_tick(function(dt)
    poll-=dt
    if poll>0 then return end
    poll=.2
    local ok,err=pcall(tick)
    if not ok then finish("Spawn stopped "..tostring(err)) end
end)
vise.on_unload(function() finish() end)
