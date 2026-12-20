local T = require("vise_test")

local function aim(id)
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",id)
end

local function tap(key)
    T.hold(key)
    T.wait(70)
    T.release(key)
    T.wait(70)
end

local function setup()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    for _,native in {
        "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","ENTITY::DOES_ENTITY_EXIST",
        "ENTITY::IS_ENTITY_VISIBLE","ENTITY::IS_ENTITY_A_PED","PED::IS_PED_HUMAN",
        "PED::GET_PED_CONFIG_FLAG","PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST","STREAMING::HAS_ANIM_DICT_LOADED",
        "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","ENTITY::IS_ENTITY_A_VEHICLE","VEHICLE::IS_THIS_MODEL_A_CAR",
        "ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT",
    } do T.fake(native,"b",true) end
end

T.test("death in a closed trunk keeps the passenger until an explicit unload",function()
    setup()
    aim(42)
    tap("1")
    T.wait(2100)
    T.logged("Rear restraint started")
    aim(48)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.95)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",0,-1.52,0)
    tap("5")
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",0,-2.18,0)
    T.fake_seq("ENTITY::GET_ENTITY_HEADING","f32",{0,math.pi-.18})
    T.wait(350)
    T.logged("Hatch open, NPC at rear.")
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","b",true)
    -- Vehicle movement while already pinned completes the transition to trunk.
    T.fake("ENTITY::GET_ENTITY_SPEED","f32",4)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",0)
    T.wait(300)
    T.logged("Trunk covered.")
    T.fake("ENTITY::IS_ENTITY_DEAD","b",true)
    T.wait(350)
    T.assert_not_called("ENTITY::DETACH_ENTITY")
    T.assert_not_called("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")
    T.assert_not_called("ENTITY::SET_PED_AS_NO_LONGER_NEEDED")
    T.equal(T.log_count("Death in trunk"),1)
    T.assert_called("ENTITY::SET_ENTITY_AS_MISSION_ENTITY",1)
    -- The host keeps only the last 64 calls. Isolate post-impact requests
    -- from the per-frame attachments issued during the climb.
    T.reset()
    setup()
    aim(48)
    T.fake("ENTITY::IS_ENTITY_DEAD","b",true)
    T.fake("ENTITY::GET_ENTITY_SPEED","f32",4)
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","b",false)
    T.wait(100)
    local attached=T.calls("ENTITY::ATTACH_ENTITY_TO_ENTITY","h,h")
    T.truthy(#attached>0)
    T.equal(attached[#attached],{42,48})
    T.fake("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY","b",true)
    T.fake("ENTITY::IS_ENTITY_DEAD","b",false)
    T.fake("ENTITY::GET_ENTITY_SPEED","f32",0)
    tap("5")
    T.assert_not_called("ENTITY::DETACH_ENTITY")
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.95)
    T.wait(150)
    T.logged("Trunk visible.")
    T.assert_not_called("ENTITY::DETACH_ENTITY")
    tap("5")
    T.assert_called("ENTITY::DETACH_ENTITY",1)
    T.assert_called("ENTITY::SET_ENTITY_COORDS_NO_OFFSET",1)
    T.assert_not_called("ENTITY::SET_PED_AS_NO_LONGER_NEEDED")
    aim(42)
    tap("1")
    T.assert_not_called("ENTITY::SET_ENTITY_AS_MISSION_ENTITY")
    T.assert_called("ENTITY::SET_PED_AS_NO_LONGER_NEEDED",1)
    T.assert_not_called("ENTITY::SET_ENTITY_HEALTH")
    T.assert_not_called("TASK::TASK_FLEE_PED")
    T.assert_not_called("PED::DELETE_PED")
end)
