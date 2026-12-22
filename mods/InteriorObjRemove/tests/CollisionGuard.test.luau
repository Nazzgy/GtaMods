local T = require("vise_test")
local Interior = require("interior_obj_remove")
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local READY = "ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION"
local START = "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"
local GET = "SHAPETEST::GET_SHAPE_TEST_RESULT"
local CLOSEST = "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"
local DISABLED = "ENTITY::GET_ENTITY_COLLISION_DISABLED"
local SET = "ENTITY::SET_ENTITY_COLLISION"

-- Each case enters a different room, beyond the previous rule's leave radius.
local rows = {}
for slot = 1, 8 do
    local x = (slot - 1) * 200
    rows[slot] = {
        model = "0x0000000000000001", x = x, y = 0, z = 10, slot = slot,
        volumes = {{x, 0, 10, 1, 0, 0, 0, 1, 0, 0, 0, 1}},
    }
end
Interior.start(rows)

local function enter(slot)
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", rows[slot].x, 0, 10)
    T.fake(CLOSEST, "h", 0)
    T.fake(READY, "b", true)
    T.fake(START, "i32", 11)
    T.fake(GET, "i32", 2)
    T.fake_out_buf(GET, 2, "i32", 0)
end

local function solid(slot)
    -- World geometry can block the player without returning an entity handle.
    T.fake_out_buf(GET, 2, "i32", 1)
    T.fake_out_buf(GET, 3, "v3", rows[slot].x, 0, 10)
    T.fake_out_buf(GET, 4, "v3", 0, 0, 1)
    T.fake_out_buf(GET, 5, "u32", 0)
end

local function visible()
    T.equal(T.calls(REMOVE, "v3,f32,u64,b"), T.calls(CREATE, "v3,f32,u64,b"))
end

local function clearRoom(slot)
    enter(slot)
    T.wait(320)
    T.assert_called(READY)
    T.assert_called(CREATE, 1)
    T.assert_not_called(REMOVE)
    T.truthy(T.call_count(START) >= 3)
    T.equal(T.call_count(GET), T.call_count(START))
end

T.test("A solid center without an entity handle keeps the prop visible", function()
    enter(1)
    solid(1)
    T.wait(320)
    T.assert_called(GET)
    T.assert_not_called(SET)
    visible()
end)

T.test("An unfinished synchronous probe cannot certify a clear volume", function()
    enter(2)
    T.fake(GET, "i32", 1)
    T.wait(320)
    T.assert_called(GET)
    visible()
end)

T.test("A zero probe ID cannot certify a clear volume", function()
    enter(3)
    T.fake(START, "i32", 0)
    T.wait(320)
    T.assert_called(START)
    T.assert_not_called(GET)
    visible()
end)

T.test("A ready status without a hit flag keeps the prop visible", function()
    enter(4)
    T.unfake(GET)
    T.fake(GET, "i32", 2)
    T.wait(320)
    T.assert_called(GET)
    visible()
end)

T.test("Unloaded collision cannot certify a clear volume", function()
    enter(5)
    T.fake(READY, "b", false)
    T.wait(320)
    T.assert_called(READY)
    visible()
end)

T.test("An ignored collision setter keeps the matching static object visible", function()
    enter(6)
    T.fake(CLOSEST, "h", 77)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT", "b", true)
    T.fake("ENTITY::IS_ENTITY_STATIC", "b", true)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 1)
    T.fake(DISABLED, "b", false)
    T.wait(320)
    T.equal(T.calls(SET, "h,b,b,b")[1], {77, false, true, false})
    T.truthy(T.call_count(DISABLED) >= 2)
    visible()
end)

T.test("Losing collision readiness restores an already hidden prop", function()
    clearRoom(7)
    T.fake(READY, "b", false)
    T.wait(900)
    visible()
    T.fake("PLAYER::PLAYER_PED_ID","h",0)
    T.wait(280)
end)

T.test("A returning solid restores a hidden prop while the player stays nearby", function()
    clearRoom(8)
    local before = T.call_count(GET)
    solid(8)
    T.wait(900)
    T.truthy(T.call_count(GET) > before)
    visible()
end)
