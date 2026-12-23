local T=require("vise_test")

local function setup(seat,gameplay)
    T.reset()
    T.fake("ENTITY::_HAS_ENTITY_TAG","b",false)
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING","b",gameplay)
    T.fake("CAMERA::IS_SCREEN_FADED_IN","b",true)
    T.fake("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","b",false)
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",true)
    T.fake("PED::IS_PED_SITTING_IN_ANY_VEHICLE","b",true)
    T.fake("PED::GET_VEHICLE_PED_IS_USING","h",48)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",seat)
    T.fake("ENTITY::GET_ENTITY_MODEL","u64",12)
    T.fake("VEHICLE::IS_VEHICLE_MODEL","b",false)
    T.fake("VEHICLE::IS_THIS_MODEL_A_CAR","b",true)
    T.fake("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","u32",0)
    T.fake("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","b",true)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON","b",false)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON","b",false)
    T.fake("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32",123)
    T.wait(35)
end

local function tap(k)
    T.hold(k)
    T.wait(35)
    T.release(k)
    T.wait(35)
end


local parts={0x7F85275C,0xA20F4FC3,0x9CCD770E,0x4FD248B1,0xE98F6CA0,0xECEABCD5,0xF9678BE7,0x5497BF7D,0x5A5C160C,0x56E03AD1}
local traffic="VEHICLE::_SET_VEHICLE_AI_CAN_USE_SIREN"
local function gstart(police)
    setup(37,true)
    T.fake("VEHICLE::IS_VEHICLE_MODEL","b",true)
    T.fake("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","b",police)
end
local tone="VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE"
local mute="VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS"
local flash="VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS"
local audio="VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON"
local on="VEHICLE::IS_VEHICLE_SIREN_ON"
local function start()
    gstart(false)
    T.fake_seq("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","u32",parts)
end
local brake="VEHICLE::_BRING_VEHICLE_TO_HALT_MS"
local unbrake="VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT"
local road="PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING"
local route="TASK::_TASK_VEHICLE_DRIVE_TO_COORD_2"
local relative="ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"
local scale="VEHICLE::_SET_VEHICLE_DEFORMATION_SCALE"
local body="VEHICLE::SET_VEHICLE_BODY_HEALTH"
local engine="VEHICLE::SET_VEHICLE_ENGINE_HEALTH"
local function trafficAhead(mission)
    start()
    T.fake(on,"b",true)
    T.fake("ITEMSETS::CREATE_ITEMSET","i32",4)
    T.fake("ITEMSETS::IS_ITEMSET_VALID","b",true)
    T.fake("ITEMSETS::GET_ITEMSET_SIZE","i32",1)
    T.fake("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET","i32",7)
    T.fake("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM","h",49)
    T.fake("ENTITY::IS_ENTITY_A_VEHICLE","b",true)
    T.fake("ENTITY::IS_ENTITY_A_MISSION_ENTITY","b",mission)
    T.fake("ENTITY::GET_ENTITY_HEADING","f32",0)
    T.fake("ENTITY::GET_ENTITY_COORDS","v3",0,10,0)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","v3",0,18,0)
    T.fake(relative,"v3",0,10,0)
    T.fake(road,"b",false)
    T.fake("ENTITY::GET_ENTITY_SPEED","f32",0)
    T.fake_seq("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",{37,37,51,37})
end
T.test("B ignores a mission car and disposes its query",function()
    trafficAhead(true)
    tap("B")
    T.assert_called("AUDIO::BLIP_SIREN",1)
    T.assert_called("ITEMSETS::DESTROY_ITEMSET",1)
    T.assert_not_called(route)
    T.assert_not_called(brake)
    tap("F")
end)
T.test("B routes to a right shoulder then cancels on exit",function()
    trafficAhead(false)
    T.fake(road,"b",true)
    T.fake_out_buf(road,4,"v3",2,18,0)
    T.fake_seq(relative,"v3",{{0,10,0},{2,8,0}})
    tap("B")
    T.assert_called(route,1)
    T.assert_not_called(brake)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",51)
    tap("F")
    T.assert_called("TASK::TASK_VEHICLE_DRIVE_WANDER",1)
end)
T.test("B without a shoulder brakes only the car ahead and releases on lights off",function()
    trafficAhead(false)
    tap("B")
    T.assert_called(brake,1)
    T.assert_not_called(route)
    T.fake(on,"b",false)
    T.fake_seq("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",{37,51,37})
    T.wait(300)
    T.assert_called(unbrake,1)
    T.assert_called("ENTITY::_GET_ENTITIES_NEAR_POINT",1)
    tap("F")
end)
T.test("Silent lights renew a stop beyond the initial brake and passing releases it",function()
    trafficAhead(false)
    tap("B")
    local seats={}
    for i=1,28 do
        table.insert(seats,37)
        table.insert(seats,51)
    end
    T.fake_seq("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",seats)
    T.wait(3250)
    T.assert_not_called(unbrake)
    T.assert_called(brake,2)
    T.assert_called("ENTITY::_GET_ENTITIES_NEAR_POINT",1)
    T.fake(relative,"v3",1,-3,0)
    T.wait(240)
    T.assert_called(unbrake,1)
    tap("F")
end)
