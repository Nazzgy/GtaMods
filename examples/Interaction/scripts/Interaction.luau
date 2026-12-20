-- Do not anchor to the temporary player location used during loading.
local Snapshot = require("gm_snapshot")
local Interaction = require("gm_interaction")
local Input = require("gm_input")
local UI = require("gm_ui")
local Axis = require("interaction_axis")

local prompt = UI.new(vise.ui)
local key = Input.new("E", 0.3)
local stick = Input.new(vise.joaat("INPUT_LOOK_BEHIND"), 0.3)
local axis = Axis.new()
local moveUD = vise.joaat("INPUT_MOVE_UD")
local radius = 3
local marker, nearby, acknowledged = nil, false, false
local candidate, stable = nil, 0
local firstPlacement, settling = true, 0
local loggedNearby = false
local axisStart
local elapsed = 0
local nextReport, peak, reads, failures = 5, 0, 0, 0

local function uptime()
    local ok, stats = pcall(vise.stats)
    local ms = ok and type(stats) == "table" and stats.uptime_ms
    if type(ms) ~= "number" or not (ms >= 0 and ms < math.huge) then return nil end
    return math.floor(ms)
end

local function report(event, heldMs)
    local ms = uptime()
    if not ms then return false end
    local line = string.format("[Interaction] %s ms=%d", event, ms)
    if heldMs then
        if not axisStart or axisStart > ms then return false end
        -- VISE uptime and the simulated tick deltas can advance differently.
        vise.log(string.format("[Interaction] Axis significant ms=%d", axisStart))
        line ..= string.format(" held_ms=%d", heldMs)
    end
    vise.log(line)
    return true
end

-- Read the game's action so a pad supplied by VODKA follows the same path.
-- gm_input protects this call and disarms on a missing or failed read.
local controls = {}
function controls.is_down(action)
    if not vise.native.available() then return nil end
    return vise.native.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, action)
end

local function readAxis()
    if not vise.native.available() then return nil end
    return vise.native.call("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, moveUD)
end

local function sample()
    local ok, state = pcall(Snapshot.read, vise.native)
    if not ok then state = {} end
    if state.playerAbsent then marker, acknowledged, settling = nil, false, 0 end
    -- A temporary loading position can itself remain stable for seven samples.
    -- Discard the first unused marker only on an immediate, large on-foot jump.
    if marker and settling > 0 then
        local distance = Interaction.distance(state.pos, marker)
        if nearby and distance and distance >= 50 and Interaction.eligible(state, state.pos, 0) then
            marker, loggedNearby = nil, false
            report("Rechecking spawn")
        end
        if not Interaction.eligible(state, marker, radius) then settling = 0 end
    end
    if not marker then
        if not Interaction.eligible(state, state.pos, 0) then
            candidate, stable = nil, 0
        else
            if not Interaction.eligible(state, candidate, 0.5) then
                candidate, stable = state.pos, 0
            end
            stable += 1
            if stable >= 7 then
                marker, candidate, stable = state.pos, nil, 0
                if firstPlacement then firstPlacement, settling = false, 2 end
            end
        end
    end
    nearby = Interaction.eligible(state, marker, radius)
    if not nearby then
        -- An unknown reading disables input but does not end a visit.
        local distance = Interaction.distance(state.pos, marker)
        if state.inVehicle == true or (distance and distance > radius) then
            acknowledged = false
        end
        prompt:clear()
    elseif not acknowledged then
        if not loggedNearby then loggedNearby = report("Marker nearby") end
        prompt:show("[E / R3] or hold left stick up/down for 0.3 s to acknowledge", 0.4)
    end
end

vise.on_tick(function(dt)
    prompt:tick(dt)
    settling = math.max(0, settling - dt)
    elapsed += dt
    local sampled = elapsed >= 0.2
    if sampled then
        elapsed = 0
        sample()
    end
    local enabled = nearby and not acknowledged
    local pressedE = key:poll(vise.input, dt, enabled)
    local pressedR3 = stick:poll(controls, dt, enabled)
    local value
    if enabled then
        local ok, reading = pcall(readAxis)
        if ok and type(reading) == "number" and math.abs(reading) <= 1 then
            value = reading
            reads += 1
            peak = math.max(peak, math.abs(value))
        else
            failures += 1
        end
    end
    nextReport -= dt
    if nextReport <= 0 then
        report(string.format("Range=%s axis_reads=%d failed=%d peak=%.3f", tostring(nearby), reads, failures, peak))
        nextReport, peak, reads, failures = 5, 0, 0, 0
    end
    local heldAxis, started, heldMs = axis:poll(value, dt)
    if started then axisStart = uptime() end
    if not pressedE and not pressedR3 and not heldAxis then return end

    -- Confirm the player is still in range before acknowledging.
    if not sampled then sample() end
    if not nearby then return end
    if not pressedE then
        if pressedR3 then
            if not report("R3 acknowledged") then return end
        elseif not report("Axis acknowledged", heldMs) then return end
    end
    acknowledged, settling = true, 0
    prompt:show("Marker acknowledged", 1)
    vise.log("[Interaction] Marker acknowledged")
end)
