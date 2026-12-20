-- Read-only player and world data for a single VISE script tick.
-- Always return a fresh table. Never retain player handles across ticks.
local M = {}

local function finite(v)
    return type(v) == "number" and v > -math.huge and v < math.huge
end

function M.read(native)
    local s = { native = native.available(), player = false, errors = 0 }
    if not s.native then return s end

    local function read(ok, value)
        if ok and value ~= nil and (type(value) ~= "number" or finite(value)) then
            return value
        end
        s.errors += 1
        return nil
    end

    local ped = read(pcall(native.call, "PLAYER::PLAYER_PED_ID", "->h"))
    if not ped or not native.handle_valid(ped) then return s end
    -- Only an explicit negative for a valid handle confirms player loss.
    local checked, exists = pcall(native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
    if read(checked and type(exists) == "boolean", exists) ~= true then
        if checked and exists == false then s.playerAbsent = true end
        return s
    end
    s.player = true
    local ok, x, y, z = pcall(native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if read(ok and finite(x) and finite(y) and finite(z), x) then
        s.pos = { x = x, y = y, z = z }
    end
    s.heading = read(pcall(native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped))
    s.inVehicle = read(pcall(native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false))
    s.health = read(pcall(native.call, "ENTITY::GET_ENTITY_HEALTH", "h->i32", ped))
    s.interior = read(pcall(native.call, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped))
    local h = read(pcall(native.call, "CLOCK::GET_CLOCK_HOURS", "->i32"))
    local m = read(pcall(native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32"))
    if h and m and read(h >= 0 and h < 24 and m >= 0 and m < 60, h) then
        s.clock = {hour = h, minute = m}
    end
    -- The VISE SDK's World::weather_state reads three output buffers.
    local prev, nextHash, blend = buffer.create(4), buffer.create(4), buffer.create(4)
    local weather = pcall(native.call, "MISC::GET_CURR_WEATHER_STATE", "buf,buf,buf->", prev, nextHash, blend)
    s.previousWeather = read(weather, buffer.readu32(prev, 0))
    return s
end

return M
