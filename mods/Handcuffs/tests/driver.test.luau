local T=require("vise_test")

local function stopDriver()
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    for _,native in {
        "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","ENTITY::DOES_ENTITY_EXIST",
        "ENTITY::IS_ENTITY_VISIBLE","ENTITY::IS_ENTITY_A_PED","PED::IS_PED_HUMAN",
        "PED::GET_PED_CONFIG_FLAG","PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST","STREAMING::HAS_ANIM_DICT_LOADED",
        "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","ENTITY::IS_ENTITY_A_VEHICLE","VEHICLE::IS_THIS_MODEL_A_CAR",
    } do T.fake(native,"b",true) end
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",42)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",42)
    T.fake("PED::GET_VEHICLE_PED_IS_USING","h",48)
    -- Player on foot, driver seated, then the same checks in trafficTick.
    T.fake_seq("PED::IS_PED_IN_ANY_VEHICLE","b",{false,true,false,true,false})
    T.hold("T")
    T.wait(100)
    T.release("T")
    T.assert_called("TASK::TASK_LEAVE_ANY_VEHICLE",1)
    T.assert_not_called("TASK::CLEAR_PED_TASKS_IMMEDIATELY")
    T.fake("PED::IS_PED_ON_FOOT","b",true)
    T.wait(300)
    T.assert_called("TASK::TASK_HANDS_UP",1)
end

T.test("stop a driver, interrupt a return to the same car and retry a lost approach",function()
    stopDriver()
    T.hold("1")
    T.wait(150)
    T.release("1")
    T.assert_called("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY")

    -- A pending entry is reported before the ped actually sits down.
    T.fake("PED::GET_VEHICLE_PED_IS_ENTERING","h",48)
    T.fake_seq("PED::IS_PED_IN_ANY_VEHICLE","b",{false,true,false})
    T.wait(100)
    T.fake("PED::GET_VEHICLE_PED_IS_ENTERING","h",0)
    T.equal(T.log_count("Arrest cancelled: target lost"),0)
    T.logged("Stopped return to original vehicle")
    T.assert_called("PED::RESET_PED_LAST_VEHICLE")
    -- Exceed arrest reach but stay within the traffic stop. The original
    -- target remains available to key 1 even after the crosshair moves.
    T.fake_seq("ENTITY::GET_ENTITY_COORDS","v3",{{0,0,0},{4,0,0},{0,0,0}})
    T.wait(300)
    T.logged("Traffic stop resumed")
    T.fake("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","b",false)
    T.hold("1")
    T.wait(100)
    T.release("1")
    T.wait(2200)
    T.logged("Rear restraint started")
    T.assert_called("TASK::TASK_LEAVE_ANY_VEHICLE",1)
    T.assert_not_called("TASK::TASK_ENTER_VEHICLE")
end)

T.test("a driver who has already sat down is not pulled out by an arrest retry",function()
    T.reload("Handcuffs.luau")
    stopDriver()
    T.hold("1")
    T.wait(150)
    T.release("1")
    T.fake("PED::GET_VEHICLE_PED_IS_ENTERING","h",48)
    T.fake("PED::IS_PED_SITTING_IN_ANY_VEHICLE","b",true)
    T.wait(300)
    T.logged("Arrest cancelled: target lost")
    T.assert_not_called("TASK::CLEAR_PED_TASKS_IMMEDIATELY")
    T.assert_not_called("PED::SET_ENABLE_HANDCUFFS")
    T.assert_called("TASK::TASK_LEAVE_ANY_VEHICLE",1)
end)
