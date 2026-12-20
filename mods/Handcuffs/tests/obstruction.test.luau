local T = require("vise_test")

T.test("obstructed standing arrest releases controls and cannot cuff through a wall", function()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",42)
    for _,native in {
        "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","ENTITY::DOES_ENTITY_EXIST",
        "ENTITY::IS_ENTITY_VISIBLE","ENTITY::IS_ENTITY_A_PED","PED::IS_PED_HUMAN",
        "PED::GET_PED_CONFIG_FLAG","PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST","STREAMING::HAS_ANIM_DICT_LOADED",
    } do T.fake(native,"b",true) end
    T.fake("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","b",false)
    T.hold("1")
    T.wait(100)
    T.release("1")
    T.wait(4150)
    T.assert_called("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY")
    T.logged("Arrest cancelled: approach timeout")
    T.assert_not_called("PED::SET_ENABLE_HANDCUFFS")
    T.assert_not_called("TASK::_CUFF_PED")
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",true)
    T.wait(300)
    T.assert_not_called("PAD::DISABLE_CONTROL_ACTION")
end)
