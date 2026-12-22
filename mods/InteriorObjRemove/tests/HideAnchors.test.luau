local T = require("vise_test")
local Interior = require("interior_obj_remove")
local CREATE = "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS"
local REMOVE = "ENTITY::REMOVE_MODEL_HIDE"
local CLOSEST = "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"
local COORDS = "ENTITY::GET_ENTITY_COORDS"
local SET = "ENTITY::SET_ENTITY_COLLISION"
local DISABLED = "ENTITY::GET_ENTITY_COLLISION_DISABLED"
local RESULT = "SHAPETEST::GET_SHAPE_TEST_RESULT"
local RULE = "v3,f32,u64,b"
local LOOKUP = "v3,f32,u64,u64,b"

local function f32(value)
    local bytes = buffer.create(4)
    buffer.writef32(bytes, 0, value)
    return buffer.readf32(bytes, 0)
end

local function point(x)
    return {x = x, y = 0, z = 10}
end

local function prop(slot, x, radius)
    return {
        model = "0x0000000000000001", slot = slot, x = x, y = 0, z = 10, radius = radius,
        volumes = {{x+.75, 0, 10, 1, 0, 0, 0, 1, 0, 0, 0, 1}},
    }
end

-- A small gap between a 2 cm and a 10 cm rule must survive validation.
local a, b = prop(1, -320, .02), prop(2, -300, .10)
a.hide, a.retry = point(-319), point(-310)
b.hide, b.retry = point(-299), point(-309.879)
local closePair = Interior.start({a, b})

local pivot, primary, radius = .123456789, .87654321, .041234567
local small = prop(1, pivot, radius)
small.hide, small.retry = point(primary), point(1.25)
local approved = prop(2, 300, .02)
approved.hide, approved.retry = point(300.25), point(301.25)
local original = prop(3, 600, .10)
local copy = prop(4, 900, .02)
copy.retry = point(901.25)
local stop = {}
for i, row in ipairs({small, approved, original, copy}) do
    stop[i] = Interior.start({row})
end

T.test("Hide radii and retry coordinates are validated before registration", function()
    closePair("removed")
    for _, value in ipairs({0, .01999, .10001, math.huge, 0/0, false, "0.02"}) do
        T.expect(function() Interior.start({prop(1, 0, value)}) end):to_throw("invalid radius")
    end
    for _, anchor in ipairs({point(101), point(0/0), {x = 0, y = 0}}) do
        local p = prop(1, 0, .02)
        p.retry = anchor
        T.expect(function() Interior.start({p}) end):to_throw("invalid hide point")
    end
end)

T.test("Every pivot, primary and retry pair shares the same radius overlap check", function()
    local function collision(first, second, r, s, gap)
        local left = prop(1, if first == "pivot" then 0 else -5, r)
        local right = prop(2, if second == "pivot" then gap else 5, s)
        if first ~= "pivot" then left[first] = point(0) end
        if second ~= "pivot" then right[second] = point(gap) end
        T.expect(function() Interior.start({left, right}) end):to_throw("overlapping prop")
    end
    local fields = {"pivot", "hide", "retry"}
    for _, first in ipairs(fields) do
        for _, second in ipairs(fields) do
            collision(first, second, .02, .10, .119)
        end
    end
    collision("retry", "retry", .02, .02, .039)
    collision("retry", "retry", .10, .10, .199)
    collision("retry", "retry", .10, .02, .119)
end)

local function enter(x)
    T.reset()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 1)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake(COORDS, "v3", x, 0, 10)
    T.fake(CLOSEST, "h", 0)
    T.fake("ENTITY::GET_ENTITY_MODEL", "u64", 1)
    T.fake("ENTITY::IS_ENTITY_AN_OBJECT", "b", true)
    T.fake("ENTITY::IS_ENTITY_STATIC", "b", true)
    T.fake("ENTITY::IS_ENTITY_VISIBLE", "b", true)
    T.fake("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION", "b", true)
    T.fake("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "i32", 11)
    T.fake(RESULT, "i32", 2)
    T.fake_out_buf(RESULT, 2, "i32", 0)
end

local function rule(x, r)
    return {point(f32(x)), f32(r), 1, false}
end

local function checkLookup(x, r)
    local calls = T.calls(CLOSEST, LOOKUP)
    T.truthy(#calls > 0)
    for _, args in ipairs(calls) do
        T.equal(args, {point(f32(x)), f32(r), 1, 0, false})
    end
end

T.test("A late same-model copy outside the small radius withdraws the hide without muting it", function()
    enter(pivot)
    T.wait(300)
    local expected = rule(primary, radius)
    T.equal(T.calls(CREATE, RULE), {expected})
    T.assert_not_called(REMOVE)

    -- The new candidate would match the old fixed 10 cm identity check.
    T.fake(CLOSEST, "h", 77)
    T.fake(COORDS, "v3", pivot + .06, 0, 10)
    T.wait(300)
    T.equal(T.calls(REMOVE, RULE), {expected})
    T.assert_not_called(SET)

    T.fake(CLOSEST, "h", 88)
    T.fake(COORDS, "v3", pivot, 0, 10)
    T.fake_seq(DISABLED, "b", {false, true})
    T.wait(600)
    checkLookup(pivot, radius)
    T.equal(T.calls(SET, "h,b,b,b"), {{88, false, true, false}})
    T.equal(T.calls(CREATE, RULE), {expected, expected})
    T.equal(T.calls(REMOVE, RULE), {expected})
    T.fake_seq(DISABLED, "b", {true, false})
    stop[1]("removed")
    T.equal(T.calls(REMOVE, RULE), {expected, expected})
    T.equal(T.calls(SET, "h,b,b,b"), {{88, false, true, false}, {88, true, true, false}})
end)

local function retryAfterHit(row, offset, nextX)
    enter(row.x + offset)
    T.fake_out_buf(RESULT, 2, "i32", 1)
    T.fake_out_buf(RESULT, 3, "v3", row.x + .75, 0, 10)
    T.fake_out_buf(RESULT, 5, "u32", 77)
    T.wait(300)
    local first = rule((row.hide or row).x, row.radius)
    T.equal(T.calls(CREATE, RULE), {first})
    T.equal(T.calls(REMOVE, RULE), {first})
    T.fake_out_buf(RESULT, 2, "i32", 0)
    T.wait(1000)
    local second = rule(nextX, row.radius)
    T.equal(T.calls(CREATE, RULE), {first, second})
    T.equal(T.calls(REMOVE, RULE), {first})
    checkLookup(row.x, row.radius)
    T.truthy(T.call_count(RESULT) >= 31)
    stop[row.slot]("removed")
    T.equal(T.calls(REMOVE, RULE), {first, second})
    T.assert_not_called(SET)
end

T.test("A self-hit switches to the approved retry point after restoring the primary", function()
    retryAfterHit(approved, 0, 301.25)
end)

T.test("Without an approved retry point a self-hit cannot invent a center hide", function()
    retryAfterHit(original, 0, 600)
end)

T.test("A nearby copy outside the slot radius cannot authorize a retry point", function()
    retryAfterHit(copy, .06, 900)
end)
