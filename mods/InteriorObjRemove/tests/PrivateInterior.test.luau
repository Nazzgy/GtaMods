local T = require("vise_test")
local Interior = require("interior_obj_remove")
local GET = "INTERIOR::GET_INTERIOR_AT_COORDS_WITH_TYPE"
local READY = "INTERIOR::IS_INTERIOR_READY"
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local LOOKUP = "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"
local variant = "0x0000000100000002"
local items = {{model="0x0000000000000001", slot=8, x=1, y=2, z=3,
    volumes={{1,2,4,0.5,0,0,0,0.5,0,0,0,0.5}}}}
local stop = Interior.start(items,true,variant)

T.test("A private map requires a full identity and a restart",function()
    for _,id in ipairs({"0x0000000000000000", "0x1", "0x123456789abcdefg", 5}) do
        T.expect(function() Interior.start(items,true,id) end):to_throw("invalid private variant")
    end
    T.expect(function() Interior.start(items,false,variant) end):to_throw("invalid private variant")
end)

T.test("Never hide a prop or mute its collision unless the private interior is loaded",function()
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID","h",1)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",true)
    T.fake("ENTITY::GET_ENTITY_COORDS","v3",1,2,3)
    T.fake("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION","b",true)
    T.fake(LOOKUP,"h",0)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE","i32",11)
    local result="SHAPETEST::GET_SHAPE_TEST_RESULT"
    T.fake(result,"i32",2)
    T.fake_out_buf(result,2,"i32",0)
    T.fake(GET,"i32",0)
    T.wait(320)
    T.equal(T.calls(GET,"v3,u64")[1],{{x=1,y=2,z=4},4294967298})
    T.assert_not_called(LOOKUP)
    T.assert_not_called(CREATE)
    T.fake(GET,"i32",88)
    T.fake(READY,"b",false)
    T.wait(600)
    T.assert_not_called(CREATE)
    T.fake(READY,"b",true)
    T.wait(600)
    T.assert_called(CREATE,1)
    T.fake(GET,"i32",0)
    T.wait(900)
    T.assert_called(REMOVE,1)
    stop("removed")
end)
