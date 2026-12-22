local T = require("vise_test")
local Interior = require("interior_obj_remove")
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local PED = "PLAYER::PLAYER_PED_ID"
local EXISTS = "ENTITY::DOES_ENTITY_EXIST"
local COORDS = "ENTITY::GET_ENTITY_COORDS"
local CLOSEST = "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"
local DISABLED = "ENTITY::GET_ENTITY_COLLISION_DISABLED"
local SET = "ENTITY::SET_ENTITY_COLLISION"
local HASH = "ENTITY::GET_ENTITY_MODEL"
local OBJECT = "ENTITY::IS_ENTITY_AN_OBJECT"
local STATIC = "ENTITY::IS_ENTITY_STATIC"
local MODEL = "0xFEDCBA9876543211"
local PROP_HASH = 0x100000001
local slot = 0
local function prop(x)
    slot += 1
    return { model = MODEL, x = x, y = 20, z = 30, slot = slot,
        volumes = {{x,20,30,.1,0,0,0,.1,0,0,0,.1}} }
end
local function player(x, y, z)
    T.reset()
    T.fake(PED, "h", 1)
    T.fake(EXISTS, "b", true)
    T.fake(COORDS, "v3", x, y, z)
    T.fake("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION", "b", true)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "i32", 11)
    T.fake("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32", 2)
    T.fake_out_buf("SHAPETEST::GET_SHAPE_TEST_RESULT",2,"i32",0)
end

local function room(object)
    player(-110, 20, 30)
    T.fake(CLOSEST, "h", object)
    T.fake(OBJECT, "b", true)
    T.fake(STATIC, "b", true)
    T.fake(HASH, "u64", PROP_HASH)
    T.fake_seq(DISABLED, "b", { false, true })
end

local function toggle()
    T.hold("CTRL")
    T.hold("SHIFT")
    T.hold("I")
    T.wait(0)
    T.wait(0)
    T.release("I")
    T.release("SHIFT")
    T.release("CTRL")
    T.wait(0)
end

-- Exercise the full limit during real script initialization. The first pair,
-- eight guarded objects and the last prop are in separate rooms.
local rows = { prop(10), prop(10) }
rows[2].model = "0x0000000000000001"
rows[2].hide = {x = 14, y = 20, z = 30}
for i = 3, 255 do rows[i] = prop(200 + i * 0.25) end
for i = 1, 8 do
    rows[i + 2] = prop(1000 + i)
    rows[i + 2].model = "0x0000000100000001"
end
rows[256] = prop(-110)
rows[256].model = "0x0000000100000001"
local stop = Interior.start(rows)
-- A second model in the last room also has a restart-only bounds override.
local stopMounted = Interior.start({prop(-110)}, true)
rows[1].x = 999

T.test("InteriorObjRemove rejects the whole selection before registering or hiding", function()
    local function rejects(data)
        T.expect(function() Interior.start(data) end):to_throw("InteriorObjRemove")
    end
    rejects({ prop(0), [3] = prop(3) })
    rejects({ prop(0), extra = prop(2) })
    rejects({ prop(0), { model = MODEL, x = 1, y = 0, z = 0, radius = 3 } })
    rejects({ prop(0), { model = MODEL, x = 1, y = 0, z = 4000 } })
    rejects({ prop(0), { model = MODEL, x = 1, y = 0, z = 0, hide = {x = 1} } })
    rejects({ prop(0), { model = MODEL, x = 1, y = 0, z = 0, hide = {x = 10, y = 20, z = 30} },prop(10) })
    local oversized = table.clone(rows)
    oversized[257] = prop(1100)
    rejects(oversized)
    for _, value in ipairs({ 0 / 0, math.huge, -100000, "1" }) do
        rejects({ prop(0), prop(value) })
    end
    for _, model in ipairs({ 1, "0x0000000000000000", "0x1234", "0x123456789012345Z" }) do
        local p = prop(2)
        p.model = model
        rejects({ prop(0), p })
    end
    local p = prop(0.19)
    p.model = MODEL:lower()
    rejects({ prop(0), p })
    rejects({ prop(0), prop(0.20) })
    rejects({ prop(99999.005), prop(99999.206) }) -- 0.201 m becomes 0.1953125 m in f32
    T.expect(function() Interior.start({prop(1)}, 1) end):to_throw("InteriorObjRemove")
    T.wait(0)
    T.assert_not_called(CREATE)
    T.assert_not_called(REMOVE)
end)

T.test("InteriorObjRemove hides only nearby models once and restores the same rules beyond 100 m", function()
    player(10, 20, 111)
    T.wait(250)
    T.assert_not_called(CREATE)
    T.fake(COORDS, "v3", 10, 20, 110)
    T.wait(250)
    T.fake(COORDS, "v3", 10, 20, 130)
    T.wait(250)
    T.assert_not_called(REMOVE)
    T.fake(COORDS, "v3", 10, 20, 131)
    T.wait(250)
    for _, name in ipairs({ CREATE, REMOVE }) do
        local calls = T.calls(name, "v3,f32,u64,b")
        T.equal(#calls, 2)
        for i, args in ipairs(calls) do
            T.equal(args[1].x, if i == 2 then 14 else 10)
            T.equal(args[1].y, 20)
            T.equal(args[1].z, 30)
            T.near(args[2], 0.10)
            T.equal(args[4], false)
        end
        -- The host reports u64 as a double. Check the low bits separately.
        T.equal(calls[1][3], tonumber("FEDCBA9876543211", 16))
        T.equal(T.calls(name, "v3,f32,u32,b")[1][3], 0x76543211)
        T.equal(calls[2][3], 1)
    end
    for _, args in ipairs(T.calls(CLOSEST, "v3,f32,u64,u64,b")) do
        T.equal(args[1].x, 10)
    end
    T.assert_not_called("ENTITY::DELETE_ENTITY")
    T.assert_not_called(SET)
end)

T.test("Ctrl+Shift+I leaves mounted bounds alone and player loss restores both entries", function()
    room(77)
    -- The second, co-located model has no matching object handle.
    T.fake_seq(CLOSEST,"h",{77,0})
    T.wait(250)
    T.press("I")
    T.assert_called(CREATE, 2)
    T.assert_not_called(REMOVE)
    local lookup = T.calls(CLOSEST, "v3,f32,u64,u64,b")
    T.equal(lookup[1][1].x, -110)
    T.near(lookup[1][2], 0.10)
    T.equal(lookup[1][3], PROP_HASH)
    T.equal(lookup[1][4], 0)
    T.equal(lookup[1][5], false)
    T.wait(0)
    T.fake_seq(DISABLED, "b", {true,false})
    toggle()
    T.assert_called(REMOVE, 1)
    T.equal(T.calls(REMOVE, "v3,f32,u64,b")[1][3], PROP_HASH)
    T.assert_called(CREATE, 2)
    T.fake_seq(DISABLED, "b", { false, true })
    T.fake(CLOSEST,"h",77)
    toggle()
    T.assert_called(CREATE, 3)
    T.fake(PED, "h", 0)
    -- Simulate one ignored restore followed by a successful retry.
    T.fake_seq(DISABLED, "b", {true, true, true, false})
    T.wait(550)
    T.assert_called(REMOVE, 3)
    T.equal(T.calls(SET, "h,b,b,b"), {
        {77, false, true, false}, {77, true, true, false},
        {77, false, true, false}, {77, true, true, false},
        {77, true, true, false},
    })
    stopMounted("removed")
end)

T.test("InteriorObjRemove skips mismatched, moving, protected and already noncolliding objects", function()
    player(1000, 20, 30)
    T.fake_seq(CLOSEST, "h", {71, 72, 73, 74, 75, 76, 77, 78, 0})
    -- One rejection per guard. Only #78 should reach the collision query.
    T.fake_seq(OBJECT, "b", {false, true})
    T.fake_seq(HASH, "u64", {1, PROP_HASH}) -- same low 32 bits
    T.fake_seq(COORDS, "v3", {
        {1000, 20, 30}, {1003, 20, 30.11}, {1004, 20, 30}, {1005, 20, 30},
        {1006, 20, 30}, {1007, 20, 30}, {1008, 20, 30},
    })
    T.fake_seq(STATIC, "b", {false, true})
    T.fake_seq("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "b", {true, false})
    T.fake_seq("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT", "b", {true, false})
    T.fake_seq("ENTITY::IS_ENTITY_ATTACHED", "b", {true, false})
    T.fake(DISABLED, "b", true)
    T.wait(400)
    T.assert_called(CREATE, 1)
    T.equal(T.calls(DISABLED, "h"), {{78}})
    T.fake(PED, "h", 0)
    T.wait(250)
    T.assert_called(REMOVE, 1)
    T.assert_not_called(SET)
    T.assert_not_called("ENTITY::SET_ENTITY_AS_MISSION_ENTITY")
    T.assert_not_called("ENTITY::SET_ENTITY_COMPLETELY_DISABLE_COLLISION")
end)

T.test("InteriorObjRemove handles late stream-in, replacement and distance without restoring a stale handle", function()
    room(0)
    T.wait(250)
    T.assert_not_called(SET)
    T.fake(CLOSEST, "h", 55)
    T.wait(250)
    T.fake_seq(EXISTS, "b", {true, false, true}) -- player, retired object, new object
    T.fake(CLOSEST, "h", 66)
    T.fake_seq(DISABLED, "b", {false, true})
    T.wait(250)
    T.fake_seq(COORDS, "v3", {{-240, 20, 30}, {-110, 20, 30}, {-240, 20, 30}})
    T.fake_seq(DISABLED, "b", {true, false})
    T.wait(250)
    T.assert_called(CREATE, 1)
    T.assert_called(REMOVE, 1)
    T.equal(T.calls(SET, "h,b,b,b"), {
        {55, false, true, false}, {66, false, true, false}, {66, true, true, false},
    })
end)

T.test("InteriorObjRemove refuses to restore a handle reused for another model", function()
    room(90)
    T.fake(PED, "h", 0)
    toggle()
    T.fake(PED, "h", 1)
    toggle()
    T.fake(HASH, "u64", 1)
    toggle()
    T.fake(PED, "h", 0)
    toggle()
    T.equal(T.calls(SET, "h,b,b,b"), {{90, false, true, false}})
end)

T.test("InteriorObjRemove unload cleanup is idempotent and stops new hides", function()
    room(99)
    T.wait(250)
    T.fake_seq(DISABLED, "b", {true, false})
    stop("reload")
    stop("removed")
    T.wait(0)
    T.assert_called(CREATE, 1)
    T.assert_called(REMOVE, 1)
    T.equal(T.calls(REMOVE, "v3,f32,u64,b")[1][1].x, -110)
    T.equal(T.calls(SET, "h,b,b,b"), {{99, false, true, false}, {99, true, true, false}})
end)
