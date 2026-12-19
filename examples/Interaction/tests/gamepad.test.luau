local T = require("vise_test")
local control = "PAD::IS_CONTROL_PRESSED"
local marker = "[Interaction] Marker acknowledged"
local r3 = "[Interaction] R3 acknowledged ms="

local function position(z)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 10, 20, z)
end

T.test("wait for a player and a released game action", function()
    T.hold("E")
    T.fake(control, "b", true)
    T.wait(250)
    T.assert_not_called(control)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 37)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", false)
    position(30)
    T.wait(1650)
    local calls = T.calls(control, "i32,u32")
    T.truthy(#calls > 0)
    T.equal(calls[1], {0, 0x9959A6F0})
    T.equal(T.log_count(r3), 0)
    T.equal(T.log_count(marker), 0)
end)

T.test("a new R3 edge with E held emits one timed acknowledgement", function()
    T.fake(control, "b", false)
    T.wait(50)
    local before = math.floor(vise.stats().uptime_ms)
    T.fake(control, "b", true)
    T.wait(50)
    local after = math.floor(vise.stats().uptime_ms)
    local timed = false
    for ms = before, after do
        if T.log_count(r3 .. tostring(ms)) == 1 then
            timed = true
            break
        end
    end
    T.truthy(timed)
    T.wait(400)
    T.fake(control, "b", false)
    T.release("E")
    T.wait(50)
    T.fake(control, "b", true)
    T.press("E")
    T.wait(50)
    T.equal(T.log_count(r3), 1)
    T.equal(T.log_count(marker), 1)
end)

T.test("a fresh range check rejects an R3 press after moving away", function()
    T.fake(control, "b", false)
    position(40)
    T.wait(300)
    position(30)
    local before = T.call_count(control)
    for _ = 1, 16 do
        T.wait(20)
        if T.call_count(control) > before then break end
    end
    T.truthy(T.call_count(control) > before)
    position(40)
    T.fake(control, "b", true)
    T.wait(50)
    T.equal(T.log_count(r3), 1)
    T.equal(T.log_count(marker), 1)
end)

T.test("E works with R3 held on entry and records no gamepad action", function()
    position(30)
    T.wait(300)
    T.press("E")
    T.wait(50)
    T.equal(T.log_count(r3), 1)
    T.equal(T.log_count(marker), 2)
end)

T.test("simultaneous edges count once without claiming an R3-only press", function()
    T.fake(control, "b", false)
    position(40)
    T.wait(300)
    position(30)
    T.wait(300)
    T.fake(control, "b", true)
    T.press("E")
    T.wait(50)
    T.equal(T.log_count(r3), 1)
    T.equal(T.log_count(marker), 3)
end)
