local T = require("vise_test")
local Interior = require("interior_obj_remove")
local START = "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"
local GET = "SHAPETEST::GET_SHAPE_TEST_RESULT"
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local COORDS = "ENTITY::GET_ENTITY_COORDS"
local PED, OBJECT = 1, 77

-- Each room's first probe travels along -X through the center of the prop.
local rows = {}
for slot = 1, 11 do
    local x = (slot - 1) * 200
    rows[slot] = {
        model = "0x0000000000000001", slot = slot, x = x, y = 0, z = 10,
        volumes = {{x, 0, 10, 1, 0, 0, 0, 1, 0, 0, 0, 1}},
        supports = {{x+.5, -1, 9, x+.5, 1, 9, x+.5, 0, 11}},
    }
end
-- A thick wall spans X + 0.25 to X + 0.50.
rows[2].supports = {{200.375, 0, 10, .125, 0, 0, 0, 1, 0, 0, 0, 1}}
-- The center is inside this triangle's bounding box but outside its three edges.
rows[5].supports = {{800.5, -1, 9.25, 800.5, 1, 9.25, 800.5, 1, 10.25}}
Interior.start(rows)

local function enter(slot)
    T.reset()
    local x = rows[slot].x
    T.fake("PLAYER::PLAYER_PED_ID", "h", PED)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake(COORDS, "v3", x, 0, 10)
    T.fake("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "h", 0)
    T.fake("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION", "b", true)
    T.fake(START, "i32", 11)
    T.fake(GET, "i32", 2)
    -- The host repeats these writes on *every* ray, including follow-ups.
    T.fake_out_buf(GET, 2, "i32", 1)
    T.fake_out_buf(GET, 3, "v3", x+.5, 0, 10)
    T.fake_out_buf(GET, 4, "v3", 1, 0, 0)
    T.fake_out_buf(GET, 5, "u32", 0)
end

local function objectHit(model, visible)
    T.fake_out_buf(GET, 5, "u32", OBJECT)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", model)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT", "b", true)
    T.fake("ENTITY::IS_ENTITY_STATIC", "b", true)
    T.fake("ENTITY::IS_ENTITY_VISIBLE", "b", visible)
end

local function blocked(slot)
    T.wait(350)
    T.assert_called(CREATE, 1)
    local hides = T.calls(CREATE, "v3,f32,u64,b")
    T.equal(hides[1][1].x, rows[slot].x)
    T.equal(T.calls(REMOVE, "v3,f32,u64,b"), hides)
    T.assert_not_called("ENTITY::SET_ENTITY_COLLISION")
    T.assert_not_called("ENTITY::SET_ENTITY_COMPLETELY_DISABLE_COLLISION")
    T.assert_not_called("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY")
    local rays = T.calls(START, "v3,v3,i32,h,i32")
    T.assert_called(GET, #rays)
    T.near(rays[1][1].x, rows[slot].x + 1.035)
    T.near(rays[1][2].x, rows[slot].x - .975)
    T.equal(rays[1][4], PED)
    return rays
end

local function continued(slot, exit)
    local rays = blocked(slot)
    T.truthy(#rays >= 2)
    T.near(rays[2][1].x, rows[slot].x + exit - .002, .0002)
    T.equal(rays[2][1].y, 0)
    T.equal(rays[2][1].z, 10)
    T.equal(rays[2][2], rays[1][2])
    T.equal(rays[2][4], PED)
end

T.test("A matching retained triangle continues behind its face and still checks the result", function()
    enter(1)
    continued(1, .5)
end)

T.test("A matching retained box continues beyond its far face", function()
    enter(2)
    continued(2, .25)
end)

T.test("A world contact away from the support plane blocks immediately", function()
    enter(3)
    T.fake_out_buf(GET, 3, "v3", rows[3].x + .4, 0, 10)
    T.equal(#blocked(3), 1)
end)

T.test("A contact on the face with the wrong normal blocks immediately", function()
    enter(4)
    T.fake_out_buf(GET, 4, "v3", 0, 1, 0)
    T.equal(#blocked(4), 1)
end)

T.test("A coplanar contact beyond the triangle edges blocks immediately", function()
    enter(5)
    T.equal(#blocked(5), 1)
end)

T.test("A visible neighbour is excluded only on the repeated segment", function()
    enter(6)
    objectHit(2, true)
    local rays = blocked(6)
    T.equal(#rays, 3)
    T.equal(rays[2], {rays[1][1], rays[1][2], -1, OBJECT, 4})
    T.near(rays[3][1].x, rows[6].x+.498, .0002)
    T.equal(rays[3][2],rays[1][2])
end)

T.test("An invisible neighbour cannot be excluded from a ray", function()
    enter(7)
    objectHit(2, false)
    T.equal(#blocked(7), 1)
end)

T.test("An unmatched copy of the same model cannot be excluded", function()
    enter(8)
    objectHit(1, true)
    local x = rows[8].x
    T.fake_seq(COORDS, "v3", {{x, 0, 10}, {x + .5, 0, 10}})
    T.equal(#blocked(8), 1)
end)

T.test("The selected object must clear its own post-hide probes even on retry", function()
    enter(9)
    objectHit(1, true)
    T.equal(#blocked(9), 1)
    T.wait(1100)
    T.assert_called(CREATE, 2)
    T.equal(T.calls(REMOVE, "v3,f32,u64,b"), T.calls(CREATE, "v3,f32,u64,b"))
    for _, ray in ipairs(T.calls(START, "v3,v3,i32,h,i32")) do
        T.equal(ray[4], PED)
    end
    T.assert_not_called("ENTITY::SET_ENTITY_COLLISION")
end)

T.test("Visible map fixtures can be excluded for a second measurement", function()
    enter(10)
    objectHit(2, true)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT","b",false)
    T.fake("ENTITY::IS_ENTITY_A_PED","b",false)
    T.fake("ENTITY::IS_ENTITY_A_VEHICLE","b",false)
    local rays=blocked(10)
    T.equal(#rays,3)
    T.equal(rays[2][4],OBJECT)
    T.near(rays[3][1].x, rows[10].x+.498, .0002)
end)

T.test("A person crossing the probe is not a map fixture", function()
    enter(11)
    objectHit(2, true)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT","b",false)
    T.fake("ENTITY::IS_ENTITY_A_PED","b",true)
    T.equal(#blocked(11),1)
end)
