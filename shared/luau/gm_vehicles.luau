-- Read-only vehicle telemetry. Include gm_entities in the same shared.txt.
local Entities = require("gm_entities")
local M = {}

function M.read(native, handle)
    local state = Entities.read(native, handle)
    if not state.exists then return state end
    local ok, speed = pcall(native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", handle)
    if ok and type(speed) == "number" and speed >= 0 and speed < math.huge then
        state.mps = speed
    else
        state.errors += 1
    end
    return state
end

-- Return fresh player and vehicle snapshots without retaining either handle.
function M.current(native)
    local player, ped = Entities.player(native)
    if not ped then return player, { exists = false, errors = 0 } end
    local ok, handle = pcall(native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if not ok then return player, { exists = false, errors = 1 } end
    return player, M.read(native, handle)
end

return M
