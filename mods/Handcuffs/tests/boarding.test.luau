local T = require("vise_test")

local function aim(id)
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","b",true)
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",id)
end

local function tap(key)
    T.hold(key)
    T.wait(70)
    T.release(key)
    T.wait(60)
end

T.test("cancelling and losing a reserved seat release the hinge without seating anyone",function()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    for _,native in {
        "ENTITY::DOES_ENTITY_EXIST","ENTITY::IS_ENTITY_VISIBLE","ENTITY::IS_ENTITY_A_PED",
        "PED::IS_PED_HUMAN","PED::GET_PED_CONFIG_FLAG","PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST","STREAMING::HAS_ANIM_DICT_LOADED",
        "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","ENTITY::IS_ENTITY_A_VEHICLE","VEHICLE::IS_VEHICLE_SEAT_FREE",
    } do T.fake(native,"b",true) end
    aim(42)
    T.fake("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","b",true)
    tap("1")
    T.wait(2100)
    T.logged("Rear restraint started")

    -- Select a front passenger door, with the detainee on the opposite side.
    aim(48)
    T.fake("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","i32",1)
    T.fake("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","i32",-1)
    T.fake_seq("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","v3",{{3,0,0},{1,0,0}})
    tap("3")
    T.wait(360)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.95)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",-1.6,.15,0)
    aim(42)
    tap("3")
    T.logged("Boarding through door 2 into seat 0")
    T.wait(1100)
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","b",false)
    tap("2")
    T.logged("Boarding stopped: cancelled")
    aim(42)
    tap("3")
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",99)
    T.wait(250)
    T.logged("Boarding stopped: seat occupied")
    T.equal(T.log_count("Released hinge 2 in boarding"),2)
    T.assert_not_called("TASK::TASK_ENTER_VEHICLE")
    T.assert_not_called("PED::SET_PED_INTO_VEHICLE")
    -- If ownership changed, releasing the detainee must leave the new claim alone.
    T.fake("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT","b",false)
    tap("1")
    T.assert_called("ENTITY::SET_ENTITY_AS_MISSION_ENTITY",1)
    T.assert_not_called("ENTITY::SET_PED_AS_NO_LONGER_NEEDED")
end)
