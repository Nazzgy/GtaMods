-- Read on a script tick with an available VISE native bridge.
local M = {}

-- A model hash must stay a string. Converting a u64 to a number loses bits.
local function modelHash(value)
    return type(value) == "string" and #value == 18 and string.match(value, "^0x[0-9A-F]+$")
        and value ~= "0x0000000000000000"
end

function M.read(native, handle)
    local state = { exists = false, errors = 0 }
    if not native.handle_valid(handle) then return state end
    local ok, exists = pcall(native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
    if not ok or type(exists) ~= "boolean" then
        state.errors += 1
        return state
    end
    if not exists then return state end
    state.exists = true
    local read, hash = pcall(native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", handle)
    if read and modelHash(hash) then
        state.model = hash
    else
        state.errors += 1
    end
    return state
end

-- The second return value is for immediate use on this tick only.
function M.player(native)
    local ok, ped = pcall(native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if not ok then return { exists = false, errors = 1 }, nil end
    local player = M.read(native, ped)
    return player, if player.exists then ped else nil
end

function M.modelStatus(native, hash)
    local state = { errors = 0 }
    if not modelHash(hash) then return { errors = 1 } end
    local ok, valid = pcall(native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
    if not ok or type(valid) ~= "boolean" then return { errors = 1 } end
    state.valid = valid
    if valid then
        local read, loaded = pcall(native.call, "STREAMING::HAS_MODEL_LOADED", "u64->b", hash)
        if read and type(loaded) == "boolean" then
            state.loaded = loaded
        else
            state.errors += 1
        end
    end
    return state
end

return M
