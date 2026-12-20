local T = require("vise_test")

local function position(x,y)
    T.fake("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS","v3",x,y,0)
end

T.test("a blocked trunk walk tries the side and starts climbing only at the bumper",function()
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    for _,native in {
        "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT","ENTITY::DOES_ENTITY_EXIST",
        "ENTITY::IS_ENTITY_VISIBLE","ENTITY::IS_ENTITY_A_PED","PED::IS_PED_HUMAN",
        "PED::GET_PED_CONFIG_FLAG","PED::_GET_BLOCKING_OF_NON_TEMPORARY_EVENTS",
        "STREAMING::DOES_ANIM_DICT_EXIST","STREAMING::HAS_ANIM_DICT_LOADED",
        "ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY","ENTITY::IS_ENTITY_A_VEHICLE","VEHICLE::IS_THIS_MODEL_A_CAR",
    } do T.fake(native,"b",true) end
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",42)
    T.hold("1")
    T.wait(100)
    T.release("1")
    T.wait(2100)
    T.logged("Rear restraint started")

    -- With no model bounds the socket at -1.52 gives a walk target of -2.18.
    T.fake_out_buf("PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT",2,"u32",48)
    T.fake("VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO","f32",.95)
    position(0,-1.52)
    T.hold("5")
    T.wait(70)
    T.release("5")
    T.logged("Walking to open trunk")
    position(-.07,-3.82)
    T.wait(1150)
    T.assert_not_called("TASK::TASK_TURN_PED_TO_FACE_COORD")
    T.assert_not_called("ENTITY::ATTACH_ENTITY_TO_ENTITY")
    local steps=T.calls("TASK::TASK_GO_STRAIGHT_TO_COORD_RELATIVE_TO_ENTITY","h,h,v3,f32,i32,i32")
    local step=steps[#steps]
    T.equal(step[1],42)
    T.equal(step[2],48)
    T.truthy(math.abs(step[3].x)>.65 and step[3].y < -2.18)
    position(step[3].x,step[3].y)
    T.wait(250)
    local final=T.calls("TASK::TASK_GO_STRAIGHT_TO_COORD_RELATIVE_TO_ENTITY","h,h,v3,f32,i32,i32")
    T.equal(#final,#steps+1)
    T.near(final[#final][3].x,0,.001)
    T.near(final[#final][3].y,-2.18,.001)
    -- Same distance, but off to the side. The wider tolerance must not apply.
    position(.38,-2.18)
    T.wait(650)
    T.assert_not_called("TASK::TASK_TURN_PED_TO_FACE_COORD")
    position(-.02,-2.56)
    T.wait(950)
    T.assert_called("TASK::TASK_TURN_PED_TO_FACE_COORD",1)
    T.fake_seq("ENTITY::GET_ENTITY_HEADING","f32",{0,math.pi-.18})
    T.wait(250)
    T.logged("Hatch open, NPC at rear.")
    T.assert_called("ENTITY::ATTACH_ENTITY_TO_ENTITY")
    T.assert_not_called("ENTITY::SET_ENTITY_COORDS_NO_OFFSET")
end)
