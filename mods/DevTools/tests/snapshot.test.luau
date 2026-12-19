local T = require("vise_test")
local Snapshot = require("gm_snapshot")

T.test("no world reads when the native bridge is missing", function()
    local state = Snapshot.read({available = function() return false end})
    T.equal(state.native, false)
    T.equal(state.player, false)
    T.equal(state.playerAbsent, nil)
    T.equal(state.errors, 0)
    T.equal(state.pos, nil)
end)

T.test("do not retain coordinates when the active player disappears", function()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 37)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("ENTITY::GET_ENTITY_COORDS", "v3", 3, 4, 5)
    T.fake("PED::IS_PED_IN_ANY_VEHICLE", "b", false)
    local first = Snapshot.read(vise.native)
    T.equal(first.pos, { x = 3, y = 4, z = 5 })
    T.equal(first.inVehicle, false)
    T.equal(first.playerAbsent, nil)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", false)
    local second = Snapshot.read(vise.native)
    T.equal(second.player, false)
    T.equal(second.playerAbsent, true)
    T.equal(second.pos, nil)
    T.equal(first.pos.y, 4)
end)

T.test("a failed existence check cannot confirm the player is gone", function()
    local state = Snapshot.read({
        available = function() return true end,
        handle_valid = vise.native.handle_valid,
        call = function(name)
            if name == "PLAYER::PLAYER_PED_ID" then return T.handle(37) end
            error("read failed")
        end,
    })
    T.equal(state.player, false)
    T.equal(state.playerAbsent, nil)
    T.equal(state.errors, 1)
end)
