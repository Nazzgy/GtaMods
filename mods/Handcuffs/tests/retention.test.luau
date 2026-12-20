local T=require("vise_test")

T.test("wait out a brief lookup failure and distinguish death from a missing handle",function()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    for _,native in {
        "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","ENTITY::DOES_ENTITY_EXIST",
        "ENTITY::IS_ENTITY_VISIBLE","ENTITY::IS_ENTITY_A_PED","PED::IS_PED_HUMAN",
        "PED::GET_PED_CONFIG_FLAG","PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST","STREAMING::HAS_ANIM_DICT_LOADED",
        "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT",
    } do T.fake(native,"b",true) end
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",42)
    T.hold("1")
    T.wait(100)
    T.release("1")
    T.wait(2100)
    T.assert_called("ENTITY::SET_ENTITY_AS_MISSION_ENTITY",1)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",false)
    T.wait(350)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",true)
    T.wait(200)
    T.equal(T.log_count("Ped handle missing"),0)
    T.fake("ENTITY::IS_ENTITY_DEAD","b",true)
    T.wait(250)
    T.equal(T.log_count("Death in ground"),1)
    T.assert_not_called("ENTITY::SET_PED_AS_NO_LONGER_NEEDED")
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",false)
    T.wait(1350)
    T.equal(T.log_count("Ped handle missing in body, recorded dead=true"),1)
    T.assert_not_called("ENTITY::SET_PED_AS_NO_LONGER_NEEDED")
    T.assert_not_called("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")
end)
