-- Temporary marker at the first valid position outside a vehicle.
local Snapshot = require("gm_snapshot")
local Interaction = require("gm_interaction")
local Input = require("gm_input")
local UI = require("gm_ui")

local prompt = UI.new(vise.ui)
local key = Input.new("E", 0.3)
local stick = Input.new(vise.joaat("INPUT_LOOK_BEHIND"), 0.3)
local marker, nearby, acknowledged = nil, false, false
local elapsed = 0

-- Read the game's action so a pad supplied by VODKA follows the same path.
-- gm_input protects this call and disarms on a missing or failed read.
local controls = {}
function controls.is_down(action)
    if not vise.native.available() then return nil end
    return vise.native.call("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, action)
end

local function sample()
    local ok, state = pcall(Snapshot.read, vise.native)
    if not ok then state = {} end
    if not state.player then marker = nil end
    if not marker and state.inVehicle == false then marker = state.pos end
    nearby = Interaction.eligible(state, marker, 3)
    if not nearby then
        acknowledged = false
        prompt:clear()
    elseif not acknowledged then
        prompt:show("[E / R3] Acknowledge marker", 0.4)
    end
end

vise.on_tick(function(dt)
    prompt:tick(dt)
    elapsed += dt
    local sampled = elapsed >= 0.2
    if sampled then
        elapsed = 0
        sample()
    end
    local enabled = nearby and not acknowledged
    local pressedE = key:poll(vise.input, dt, enabled)
    local pressedR3 = stick:poll(controls, dt, enabled)
    if not pressedE and not pressedR3 then return end

    -- Confirm the player is still in range before acknowledging.
    if not sampled then sample() end
    if not nearby then return end
    if pressedR3 and not pressedE then
        local ok, stats = pcall(vise.stats)
        local ms = ok and type(stats) == "table" and stats.uptime_ms
        if type(ms) ~= "number" or not (ms >= 0 and ms < math.huge) then return end
        vise.log(string.format("[Interaction] R3 acknowledged ms=%d", math.floor(ms)))
    end
    acknowledged = true
    prompt:show("Marker acknowledged", 1)
    vise.log("[Interaction] Marker acknowledged")
end)
