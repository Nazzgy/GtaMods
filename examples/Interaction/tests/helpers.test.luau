local T = require("vise_test")
local Interaction = require("gm_interaction")
local Input = require("gm_input")

local origin = {x = 0, y = 0, z = 0}
local state = {native = true, player = true, inVehicle = false, pos = {x = 3, y = 0, z = 4}}

T.test("3D radius includes its boundary and counts height", function()
    T.equal(Interaction.distance(origin, state.pos), 5)
    T.equal(Interaction.eligible(state, origin, 5), true)
    T.equal(Interaction.eligible(state, origin, 4.99), false)
    T.equal(Interaction.eligible(state, state.pos, 0), true)
end)

T.test("missing data, vehicles and invalid numbers are ineligible", function()
    for _, field in ipairs({"native", "player", "pos", "inVehicle"}) do
        local partial = table.clone(state)
        partial[field] = nil
        T.equal(Interaction.eligible(partial, origin, 5), false)
    end
    local driving = table.clone(state)
    driving.inVehicle = true
    T.equal(Interaction.eligible(driving, origin, 5), false)
    T.equal(Interaction.eligible(state, origin, -1), false)
    T.equal(Interaction.eligible(state, origin, math.huge), false)
    T.equal(Interaction.eligible(state, nil, 5), false)
    T.equal(Interaction.distance(origin, {x = 0, y = 0, z = 0 / 0}), nil)
    T.equal(Interaction.distance(origin, {x = 0, y = 0}), nil)
end)

T.test("only a fresh press outside the debounce window fires", function()
    local key = Input.new("E", 0.25)
    local down = true
    local api = {is_down = function(name) return name == "E" and down end}
    T.equal(key:poll(api, 0, true), false)
    down = false
    T.equal(key:poll(api, 0, true), false)
    down = true
    T.equal(key:poll(api, 0, true), true)
    down = false
    T.equal(key:poll(api, 0.05, true), false)
    down = true
    T.equal(key:poll(api, 0.05, true), false)
    T.equal(key:poll(api, 1, true), false)
    down = false
    key:poll(api, 0, true)
    down = true
    T.equal(key:poll(api, 0, true), true)
end)

T.test("unavailable input and disabled intervals require another release", function()
    local key = Input.new("E", 0)
    local up = {is_down = function() return false end}
    local held = {is_down = function() return true end}
    for _, api in ipairs({{}, {is_down = function() error("offline") end}, {is_down = function() return nil end}}) do
        key:poll(up, 0, true)
        T.equal(key:poll(api, 0, true), false)
        T.equal(key:poll(held, 0, true), false)
    end
    key:poll(up, 0, true)
    T.equal(key:poll(held, 0, false), false)
    T.equal(key:poll(held, 0, true), false)
    key:poll(up, 0, true)
    T.equal(key:poll(held, 0, true), true)
end)
