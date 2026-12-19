local Entities = require("gm_entities")
local Vehicles = require("gm_vehicles")
local M = {}

local function available(bridge)
    if not bridge or not bridge.available then return false end
    local ok, ready = pcall(bridge.available)
    return ok and ready == true
end

-- Use only the DevTools entry. Profiler rows are sorted by cost and can move.
local function scriptTiming(runtime)
    if not runtime.perf or not runtime.perf.stats then return false end
    local ok, stats = pcall(runtime.perf.stats)
    if not ok or type(stats) ~= "table" or type(stats.scripts) ~= "table" then return false end
    for _, script in ipairs(stats.scripts) do
        if script.name == "GtaModsDevTools" or script.name == "GtaModsDevTools.luau" then
            if type(script.ticks) == "number" and script.ticks > 0 then
                return true, script.avg_ms, script.max_ms
            end
            break
        end
    end
    return true
end

local function microseconds(ms)
    if type(ms) == "number" and ms >= 0 and ms * 1000 < math.huge then
        return math.floor(ms * 1000 + 0.5)
    end
    return nil
end

function M.line(runtime, seq)
    local native = runtime.native
    local bridge = available(native)
    local ui = available(runtime.ui)
    local perf, avg, peak = scriptTiming(runtime)
    local player, vehicle, model = {}, {}, {}
    local errors = 0
    if bridge then
        player, vehicle = Vehicles.current(native)
        errors = player.errors + vehicle.errors
        if player.exists then
            model = Entities.modelStatus(native, runtime.mm3_64("banshee"))
            errors += model.errors
        end
    end

    local line = string.format(
        '[GtaModsDiag] {"schema":1,"event":"diag","seq":%d,"errors":%d,"native":%s,"ui":%s,"perf":%s,"model":"banshee"',
        seq, errors, tostring(bridge), tostring(ui), tostring(perf)
    )
    local function add(name, value)
        if value == nil then return end
        local field = ',"' .. name .. '":' .. tostring(value)
        if #line + #field + 1 <= 255 then line ..= field end
    end
    add("valid", model.valid)
    add("loaded", model.loaded)
    if player.model then add("ped", '"' .. player.model .. '"') end
    if vehicle.model then add("vehicle", '"' .. vehicle.model .. '"') end
    if vehicle.mps then add("mps", string.format("%.2f", vehicle.mps)) end
    add("avg_us", microseconds(avg))
    add("max_us", microseconds(peak))
    return line .. "}"
end

return M
