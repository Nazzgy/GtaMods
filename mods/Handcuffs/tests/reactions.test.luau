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

T.test("no forced dialogue for cuffing or loading when mission state is unknown",function()
    setup()
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING","b",true)
    T.fake("AUDIO::CREATE_NEW_SCRIPTED_CONVERSATION","b",true)
    T.fake("AUDIO::IS_SCRIPTED_CONVERSATION_PLAYING","b",true)
    aim(42)
    tap("1")
    T.wait(2100)
    T.logged("Rear restraint started")
    T.wait(500)
    T.assert_not_called("AUDIO::ADD_PED_TO_CONVERSATION")
    T.fake("AUDIO::IS_SCRIPTED_CONVERSATION_PLAYING","b",false)
    T.wait(120)
    aim(48)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.95)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",0,-1.52,0)
    tap("5")
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",0,-2.18,0)
    T.fake_seq("ENTITY::GET_ENTITY_HEADING","f32",{0,math.pi-.18})
    T.wait(350)
    T.wait(450)
    T.logged("Hatch open, NPC at rear.")
    T.assert_not_called("AUDIO::ADD_PED_TO_CONVERSATION")
end)
