-- Offline story mode only. No UI, input, storage, or game mutations.
local seq = 0
local hudDraws = 0
local elapsed = 0
local diagnosticElapsed = 0
local diagnosticSeq = 0

-- Only count callbacks here. All native calls and logging belong on the tick.
if vise.ui and vise.ui.on_hud then
    vise.ui.on_hud(function()
        hudDraws += 1
    end)
end

local Snapshot = require("gm_snapshot")
local Diagnostics = require("dev_diagnostics")

local function sample()
    seq += 1
    local snapshot = Snapshot.read(vise.native)
    local errors = snapshot.errors
    local fields = {}
    local function add(name, value)
        if value ~= nil then
            table.insert(fields, ',"' .. name .. '":' .. tostring(value))
        end
    end

    local ok, stats = pcall(vise.stats)
    if not ok then
        errors += 1
        stats = nil
    end
    local function finite(value)
        return type(value) == "number" and value > -math.huge and value < math.huge
    end
    if stats and finite(stats.uptime_ms) then
        add("ms", math.floor(stats.uptime_ms))
    end

    local player = snapshot.player
    if not snapshot.native then add("native", false) end
    if snapshot.pos then
        local p = snapshot.pos
        add("pos", string.format("[%.2f,%.2f,%.2f]", p.x, p.y, p.z))
    end
    if snapshot.heading then add("heading", string.format("%.3f", snapshot.heading)) end
    add("car", snapshot.inVehicle)
    add("hp", snapshot.health)
    add("int", snapshot.interior)
    if snapshot.clock then
        add("clock", string.format("[%d,%d]", snapshot.clock.hour, snapshot.clock.minute))
    end
    add("wx", snapshot.previousWeather)
    if stats and finite(stats.ticks) then
        add("ticks", math.floor(stats.ticks))
    end

    -- Keep the record below the 256-byte VISE log limit by dropping whole fields.
    local line = string.format(
        '[GtaModsDev] {"schema":1,"event":"sample","seq":%d,"player":%s,"hud_draws":%d,"errors":%d',
        seq, tostring(player), hudDraws, errors
    )
    for _, field in ipairs(fields) do
        if #line + #field + 1 <= 255 then
            line ..= field
        end
    end
    vise.log(line .. "}")
end

vise.on_tick(function(dt)
    elapsed += dt
    if elapsed >= 1 then
        elapsed = 0 -- at most one sample even after a stall
        sample()
    end
    diagnosticElapsed += dt
    if diagnosticElapsed >= 5 then
        diagnosticElapsed = 0
        diagnosticSeq += 1
        vise.log(Diagnostics.line(vise, diagnosticSeq))
    end
end)
