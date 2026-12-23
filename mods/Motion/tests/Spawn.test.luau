local T=require("vise_test")
local Spawn=require("kamovice_spawn")
local H=require("vise_helpers")
local key="1E4C5B339626C217"
local source,created="old","fresh"
local slots={[0x8CB81681]=true,[0xFDB508CB]=false,[0xA657751C]=false}
local function fixture()
    local s={starts=0,writes=0,paint=11,heading=.5}
    local function call(n,sig,a,b,c,d,e)
        if n=="STREAMING::IS_MODEL_A_VEHICLE" or n=="VEHICLE::IS_THIS_MODEL_A_CAR" then return not s.invalid end
        if n=="VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT" then
            return ({[11]=0xFDB508CB,[12]=0xFDB508CB,[13]=0x8CB81681,[14]=0xA657751C})[a] or 0
        elseif n=="VEHICLE::_GET_PURCHASABLE_PAINT_RGB" then
            assert(sig=="u32,buf,buf,buf->b" and a==12)
            buffer.writei32(b,0,20)
            buffer.writei32(c,0,40)
            buffer.writei32(d,0,200)
            return not s.noColour
        elseif n=="CAMERA::IS_GAMEPLAY_CAM_RENDERING" or n=="CAMERA::IS_SCREEN_FADED_IN" then return true
        elseif n=="PED::IS_PED_DEAD_OR_DYING" then return false
        elseif n=="PED::IS_PED_ON_FOOT" then return not s.seated
        elseif n=="PLAYER::GET_PLAYERS_LAST_VEHICLE" then return source
        elseif n=="STREAMING::REQUEST_MODEL" then s.requested=true
        elseif n=="STREAMING::HAS_MODEL_LOADED" then return not s.unloaded
        elseif n=="STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED" then s.released=true
        elseif n=="ENTITY::GET_ENTITY_COORDS" then return 0,if a=="ped" then 0 else 12,0
        elseif n=="ENTITY::GET_ENTITY_HEADING" then return s.heading
        elseif n=="PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING" then
            buffer.writef32(d,4,12)
            buffer.writef32(e,0,.5)
            return true
        elseif n=="MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD" then return true
        elseif n=="PATH::IS_POINT_ON_ROAD" then return true
        elseif n=="VEHICLE::GET_CLOSEST_VEHICLE" then
            if s.blocked then return source end
            return if s.starts>0 and not s.missing then s.appearing or created else ""
        elseif n=="PED::GET_CLOSEST_PED" then return false
        elseif n=="VISE::_CREATE_VEHICLE" then
            assert(sig=="u64,v3,f32->i32" and a=="0x"..key and b==0 and c==12 and d==.5 and e==.5)
            s.starts+=1
            return s.result or 1
        elseif n=="ENTITY::DOES_ENTITY_EXIST" then return a==created
        elseif n=="ENTITY::GET_ENTITY_MODEL" then return "0x"..key
        elseif n=="ENTITY::IS_ENTITY_DEAD" then return false
        elseif n=="ENTITY::IS_ENTITY_A_MISSION_ENTITY" then return s.claimed==true
        elseif n=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return not s.occupied
        elseif n=="VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS" or n=="ENTITY::GET_ENTITY_SPEED" then return 0
        elseif n=="VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE" then
            return if b==0xFDB508CB then s.paint else s.spoiler or 0
        elseif n=="VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH" then
            assert(a==created and b==0x087D0BC4 and sig=="h,u32->")
            s.preset=b
        elseif n=="VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE" then
            assert(a==created and b==11)
            s.paint=0
            s.writes+=1
        elseif n=="VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE" then
            assert(a==created and (b==11 or b==12 or b==13) and c==false)
            if b==11 or b==12 then s.paint=if b==12 and s.refused then 0 else b elseif not s.refused then s.spoiler=b end
            s.writes+=1
        else error(n) end
    end
    local h={player_ped=function()return "ped" end,is_player_switch_in_progress=function()return false end,model_hash64=H.model_hash64}
    local api={native={call=call,available=function()return true end,handle_valid=function(v)return v~="" end},
        gameui={mission_flag=function()return s.mission==true end}}
    local function run(preset,items)
        local q,why=Spawn.prepare(api,h,slots,key,preset,items)
        if not q then return why end
        for _=1,160 do
            local status=Spawn.step(q,.1)
            if status then Spawn.release(q);return status end
        end
        error("no terminal result")
    end
    return s,run,api
end

T.test("A road spawn is created once and only the new car gets the inspected paint and part",function()
    local s,run,api=fixture()
    local status,rows=Spawn.inspect(api,"0000000C,0000000D,000000FF")
    T.equal(status,"inspected")
    T.equal(rows,"0000000C:FDB508CB:1428C8,0000000D:8CB81681:-,000000FF:00000000:-")
    T.equal(run("-","0000000C,0000000D"),"spawned")
    T.equal(s.paint,12)
    T.equal(s.spoiler,13)
    T.equal(s.starts,1)
    T.equal(s.writes,3)
    T.truthy(s.released)
end)
T.test("Police Gauntlet preset is only reported as sent and rejected parts are reported",function()
    local s,run=fixture()
    T.equal(run("087D0BC4","-"),"presetSent")
    T.equal(s.preset,0x087D0BC4)
    T.equal(s.writes,0)
    local failed,retry=fixture()
    failed.refused=true
    T.equal(retry("-","0000000C,0000000D"),"spawnPartial")
    T.equal(failed.paint,11)
    T.equal(failed.starts,1)
end)
T.test("Do not start a car for invalid parts, preset, mission or seated player",function()
    local s,run=fixture()
    T.equal(run("526BC3A0","-"),"badPreset")
    T.equal(run("25A217E7","-"),"badPreset")
    T.equal(run("-","0000000E"),"badPart")
    T.equal(run("-","0000000D,0000000D"),"duplicateSlot")
    s.noColour=true
    T.equal(run("-","0000000C"),"badPart")
    s.mission=true
    T.equal(run("-","-"),"mission")
    s.seated=true
    T.equal(run("-","-"),"onFoot")
    s.invalid=true
    T.equal(run("-","-"),"badModel")
    T.equal(s.starts,0)
    T.truthy(not s.requested)
end)
T.test("Busy queue, occupied road, last vehicle, unconfirmed or unsafe spawn never get edited",function()
    for flag,value in {result=0,blocked=true,appearing=source,missing=true,heading=1,claimed=true,occupied=true,unloaded=true} do
        local s,run=fixture()
        s[flag]=value
        local why=({result="busy",blocked="noSpot",unloaded="failed"})[flag]
        T.equal(run("087D0BC4","0000000D"),why or "spawnUnverified")
        T.truthy(s.starts<=1 and not s.preset and s.released)
        T.equal(s.writes,0)
    end
end)
