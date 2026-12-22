local T = require("vise_test")
local Interior = require("interior_obj_remove")
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local RESULT = "SHAPETEST::GET_SHAPE_TEST_RESULT"
local row = {slot=9,model="0x0000000000000001",x=0,y=0,z=10,
    volumes={{0,0,10,1,0,0,0,1,0,0,0,1},{0,2,10,1,0,0,0,1,0,0,0,1}}}
Interior.start({row},true)

T.test("A blocked object stays visible on retry until both volumes are clear", function()
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID","h",1)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",true)
    T.fake("ENTITY::GET_ENTITY_COORDS","v3",1,1,10)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","h",0)
    T.fake("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION","b",true)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE","i32",100)
    T.fake(RESULT,"i32",2)
    T.fake_out_buf(RESULT,2,"i32",1)
    T.fake_out_buf(RESULT,3,"v3",0,0,10)
    T.wait(1500)
    T.assert_called(CREATE,1)
    T.assert_called(REMOVE,1)
    T.truthy(T.call_count(RESULT)>=2)
    T.fake_out_buf(RESULT,2,"i32",0)
    T.wait(2100)
    T.assert_called(CREATE,2)
    T.assert_called(REMOVE,1)
    T.logged("[InteriorObjRemove] rechecked clear slot=9")
    T.truthy(T.call_count(RESULT)>=60)
end)

T.test("No blind hide for legacy, empty or degenerate volumes", function()
    for _,volumes in ipairs({{},{{0,0,10,1,0,0,0,1,0,0,1,0}},{{0,0,10,1,0,0,0,1,0,0,0,math.huge}}}) do
        local p=table.clone(row)
        p.volumes=volumes
        T.expect(function() Interior.start({p}) end):to_throw("InteriorObjRemove")
    end
    local old=table.clone(row)
    old.volumes=nil
    T.expect(function() Interior.start({old}) end):to_throw("InteriorObjRemove")
end)
