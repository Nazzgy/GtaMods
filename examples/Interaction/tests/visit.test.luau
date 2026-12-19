local T = require("vise_test")
local Snapshot = require("gm_snapshot")
local marker = "[Interaction] Marker acknowledged"

local function position(z)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 10, 20, z)
    T.wait(300)
end

local function checkPress(count)
    T.press("E")
    T.wait(50)
    T.equal(T.log_count(marker), count)
end

T.test("invalid coordinates and an unknown player cannot begin a second visit", function()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 37)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", false)
    position(30)
    T.wait(1350)
    checkPress(1)
    -- Finite in the test event, non-finite when the native returns an f32.
    position(1e100)
    T.equal(Snapshot.read(vise.native).pos, nil)
    checkPress(1)
    position(30)
    checkPress(1)

    -- No valid handle means the existence check cannot run.
    T.fake("PLAYER::PLAYER_PED_ID", "h", 0)
    T.wait(300)
    T.fake("PLAYER::PLAYER_PED_ID", "h", 37)
    T.wait(1650)
    checkPress(1)
end)

T.test("only a confirmed departure opens a new visit", function()
    position(34)
    checkPress(1)
    position(30)
    checkPress(2)
end)
