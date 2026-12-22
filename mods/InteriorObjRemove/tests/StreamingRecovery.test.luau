local T = require("vise_test")
local Interior = require("interior_obj_remove")
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local COORDS = "ENTITY::GET_ENTITY_COORDS"
local CLOSEST = "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"
local MODEL = "ENTITY::GET_ENTITY_MODEL"
local DISABLED = "ENTITY::GET_ENTITY_COLLISION_DISABLED"
local SET = "ENTITY::SET_ENTITY_COLLISION"
local READY = "ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION"
local START = "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"
local RESULT = "SHAPETEST::GET_SHAPE_TEST_RESULT"

-- Register independent rooms at script load. Recovery must happen without
-- leaving the room, toggling the entry or reloading the script.
local stop = {}
for slot = 1, 4 do
    local pivot = (slot - 1) * 300
    local center = if slot == 4 then pivot + 90 else pivot
    stop[slot] = Interior.start({{
        slot = slot, model = "0x0000000000000001", x = pivot, y = 0, z = 10,
        volumes = {{center, 0, 10, 1, 0, 0, 0, 1, 0, 0, 0, 1}},
    }})
end

local function enter(x)
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake(COORDS, "v3", x, 0, 10)
    T.fake(CLOSEST, "h", 0)
    T.fake(READY, "b", true)
    T.fake(START, "i32", 11)
    T.fake(RESULT, "i32", 2)
    T.fake_out_buf(RESULT, 2, "i32", 0)
end

T.test("A wrong model at the pivot is untouched until the exact object streams in", function()
    enter(0)
    T.fake(CLOSEST, "h", 77)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT", "b", true)
    T.fake("ENTITY::IS_ENTITY_STATIC", "b", true)
    T.fake(MODEL, "u64", 0x100000001) -- Same low word as the target.
    T.wait(300)
    T.assert_called(MODEL)
    T.assert_not_called(SET)
    T.assert_not_called(CREATE)

    T.fake(CLOSEST, "h", 88)
    T.fake(MODEL, "u64", 1)
    T.fake_seq(DISABLED, "b", {false, true})
    T.wait(600)
    T.equal(T.calls(SET, "h,b,b,b"), {{88, false, true, false}})
    T.assert_called(CREATE, 1)
    T.assert_not_called(REMOVE)
    T.truthy(T.call_count(RESULT) >= 15)
    T.fake_seq(DISABLED, "b", {true, false})
    stop[1]("removed")
    T.assert_called(REMOVE, 1)
    T.equal(T.calls(SET, "h,b,b,b"), {{88, false, true, false}, {88, true, true, false}})
end)

T.test("Unloaded collision during a visible retry does not exhaust recovery", function()
    enter(300)
    T.fake_out_buf(RESULT, 2, "i32", 1)
    T.fake_out_buf(RESULT, 3, "v3", 300, 0, 10)
    T.fake_out_buf(RESULT, 4, "v3", 1, 0, 0)
    T.wait(300)
    T.assert_called(CREATE, 1)
    T.assert_called(REMOVE, 1)
    local checks, rays = T.call_count(READY), T.call_count(RESULT)
    T.truthy(rays > 0)

    T.fake(READY, "b", false)
    T.wait(1050)
    T.truthy(T.call_count(READY) > checks)
    T.assert_called(RESULT, rays)
    T.assert_called(CREATE, 1)

    T.fake(READY, "b", true)
    T.fake_out_buf(RESULT, 2, "i32", 0)
    T.wait(600)
    T.assert_called(CREATE, 2)
    T.assert_called(REMOVE, 1)
    T.truthy(T.call_count(RESULT) >= rays + 15)
    stop[2]("removed")
end)

T.test("A failed ray keeps the rule withdrawn until a complete clear scan", function()
    enter(600)
    T.fake(START, "i32", 0)
    T.wait(300)
    T.assert_called(START)
    T.assert_not_called(RESULT)
    T.equal(T.calls(REMOVE, "v3,f32,u64,b"), T.calls(CREATE, "v3,f32,u64,b"))
    local attempts = T.call_count(CREATE)
    T.fake(START, "i32", 11)
    T.wait(600)
    T.truthy(T.call_count(RESULT) >= 15)
    T.assert_called(CREATE, attempts + 1)
    T.assert_called(REMOVE, attempts)
    stop[3]("removed")
end)

T.test("A distant building pivot does not control proximity to the physical volume", function()
    enter(995)
    T.wait(300)
    T.assert_called(CREATE, 1)
    T.equal(T.calls(READY, "v3")[1][1].x, 990)
    T.equal(T.calls(CLOSEST, "v3,f32,u64,u64,b")[1][1].x, 900)
    T.truthy(T.call_count(RESULT) >= 15)
    T.fake(COORDS, "v3", 1081, 0, 10) -- 91 m from the volume.
    T.wait(300)
    T.assert_not_called(REMOVE)
    T.fake(COORDS, "v3", 1095, 0, 10)
    T.wait(300)
    T.assert_called(REMOVE, 1)
    stop[4]("removed")
end)
