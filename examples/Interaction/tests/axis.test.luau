local T = require("vise_test")
local Axis = require("interaction_axis")

T.test("hold timing starts at the first qualifying sample and requires neutral to rearm", function()
    local a = Axis.new()
    T.equal(a:poll(0.7, 0.1), false)
    a:poll(0.15, 0.1)
    T.equal(a:poll(0.3, 0.2), false)
    T.equal(a:poll(0.3, 0.15), false)
    T.equal(a:poll(0.3, 0.15), true)
    T.equal(a:poll(0.7, 0.2), false)
    a:poll(0.2, 0.1)
    for _ = 1, 4 do T.equal(a:poll(0.6, 0.1), false) end
    a:poll(0, 0.1)
    a:poll(-0.3, 0.1)
    T.equal(a:poll(-0.5, 0.2), false)
    T.equal(a:poll(-1, 0.15), true)
end)

T.test("invalid samples, missing input and a tick gap disarm the axis", function()
    local function interrupted(value, dt)
        local a = Axis.new()
        a:poll(0, 0.1)
        a:poll(1, 0.1)
        a:poll(1, 0.2)
        local accepted, started = a:poll(value, dt)
        T.equal(accepted, false)
        T.equal(started, false)
        for _ = 1, 5 do T.equal(a:poll(1, 0.1), false) end
    end
    for _, value in ipairs({1.01, -1.01, 0 / 0, math.huge, "1"}) do interrupted(value, 0.1) end
    interrupted(nil, 0.1)
    interrupted(1, 0.5)
end)

T.test("a reversal or subthreshold reading interrupts a hold", function()
    local a = Axis.new()
    a:poll(0, 0)
    for i, value in ipairs({1, 1, -1, -1, -0.29, -1, -1}) do
        local accepted, started, heldMs = a:poll(value, 0.2)
        T.equal(accepted, false)
        T.equal(started, i == 1 or i == 3 or i == 6)
        T.equal(heldMs, nil)
    end
    local accepted, _, heldMs = a:poll(-1, 0.125)
    T.equal(accepted, true)
    T.equal(heldMs, 325)
end)

local control = "PAD::GET_CONTROL_NORMAL"
local axis = "[Interaction] Axis acknowledged ms="
local start = "[Interaction] Axis significant ms="
local marker = "[Interaction] Marker acknowledged"
local function move(value)
    T.fake(control, "f32", value)
end

T.test("a deliberate game action acknowledges once without a position change", function()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 37)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", false)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 1, 2, 3)
    move(0.7)
    T.wait(1650)
    T.equal(T.calls(control, "i32,u32")[1], {0, 0xFDA83190})
    T.equal(T.log_count(axis), 0)
    move(0)
    T.wait(80)
    move(0.65)
    T.wait(180)
    T.equal(T.log_count(start), 0)
    local before = math.floor(vise.stats().uptime_ms)
    move(-0.65)
    T.wait(200)
    local after = math.floor(vise.stats().uptime_ms)
    T.equal(T.log_count(marker), 0)
    T.wait(600)
    T.equal(T.log_count(axis), 1)
    T.equal(T.log_count(start), 1)
    T.equal(T.log_count(" held_ms=3"), 1)
    local current = false
    for ms = before, after do
        if T.log_count(start .. tostring(ms)) == 1 then
            current = true
            break
        end
    end
    T.truthy(current, "start belongs to the final, uninterrupted direction")
    T.equal(T.log_count(marker), 1)
    T.equal(T.log_count("[Interaction] R3 acknowledged"), 0)
end)

T.test("out of range at confirmation rejects a second action and bounds diagnostics", function()
    move(0)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 1, 2, 8)
    T.wait(300)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 1, 2, 3)
    T.wait(300)
    move(0.65)
    T.wait(240)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 1, 2, 8)
    T.wait(350)
    T.equal(T.log_count(axis), 1)
    T.equal(T.log_count(marker), 1)
    T.equal(T.log_count("[Interaction] Marker nearby ms="), 1)
    T.equal(T.log_count(start), 1)
end)

T.test("a later visit reports a new pair for the successful gesture", function()
    move(0)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 1, 2, 3)
    T.wait(300)
    move(0.8)
    T.wait(500)
    T.equal(T.log_count(start), 2)
    T.equal(T.log_count(axis), 2)
    T.equal(T.log_count(" held_ms=3"), 2)
    T.equal(T.log_count(marker), 2)
end)
