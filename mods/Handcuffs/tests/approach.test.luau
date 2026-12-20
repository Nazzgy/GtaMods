local T = require("vise_test")

local function aim(id)
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "b", true)
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", 2, "u32", id)
end

local function tap(key)
    T.hold(key)
    T.wait(80)
    T.release(key)
    T.wait(70)
end

local function setup()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 37)
    for _,native in {
        "ENTITY::DOES_ENTITY_EXIST", "ENTITY::IS_ENTITY_VISIBLE", "ENTITY::IS_ENTITY_A_PED",
        "PED::IS_PED_HUMAN", "PED::GET_PED_CONFIG_FLAG", "PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST",
        "STREAMING::HAS_ANIM_DICT_LOADED", "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY",
        "ENTITY::IS_ENTITY_A_VEHICLE", "VEHICLE::IS_THIS_MODEL_A_CAR", "VEHICLE::IS_VEHICLE_SEAT_FREE",
    } do T.fake(native, "b", true) end
    aim(42)
end

T.test("recover a stalled arrest, cancel the trunk walk and board through the selected rear door",function()
    setup()
    tap("1")
    T.wait(2050)
    T.assert_called("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY")
    T.assert_called("TASK::TASK_GO_STRAIGHT_TO_COORD_RELATIVE_TO_ENTITY")
    T.assert_called("PED::SET_ENABLE_HANDCUFFS",1)
    T.logged("Rear restraint started")
    T.assert_not_called("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")
    -- Calls are capped at 64. Clear the arrest's input history before checking transport.
    T.reset()
    setup()
    aim(48)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.95)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",0,-1.9,0)
    tap("5")
    T.logged("Walking to open trunk")
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","b",false)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",1.3,-2.6,0)
    T.wait(1050)
    T.assert_called("TASK::TASK_GO_STRAIGHT_TO_COORD_RELATIVE_TO_ENTITY",1)
    T.assert_not_called("PAD::DISABLE_CONTROL_ACTION")
    tap("2")
    T.logged("Hatch approach cancelled")
    T.assert_not_called("ENTITY::ATTACH_ENTITY_TO_ENTITY")

    -- Simulate a passenger stalled beside the open right rear door.
    aim(48)
    T.fake("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","i32",3)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",0)
    T.fake("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","i32",-1)
    local far={3,0,0}
    T.fake_seq("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","v3",{far,far,far,{1,0,0}})
    tap("3")
    T.logged("Selected panel 3")
    T.wait(350)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.94)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",2.23,-2.38,0)
    aim(42)
    tap("3")
    T.logged("Boarding through door 3 into seat 2")
    T.wait(1200)
    T.assert_not_called("PAD::DISABLE_CONTROL_ACTION")
    T.assert_called("TASK::TASK_ENTER_VEHICLE",1)
    local args=T.calls("TASK::TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32")[1]
    T.equal(args[1],42)
    T.equal(args[2],48)
    T.equal(args[4],2)
    T.assert_not_called("PED::SET_PED_INTO_VEHICLE")
end)
