local T = require("vise_test")
local UI = require("gm_ui")

T.test("the HUD draws only the latest unexpired prompt while available", function()
    local render
    local lines = {}
    local ready = false
    local prompt = UI.new({
        on_hud = function(callback) render = callback end,
        available = function() return ready end,
        draw_text = function(x, y, text) table.insert(lines, text) end,
    })
    prompt:show("First", 1)
    render()
    T.equal(#lines, 0)
    ready = true
    render()
    prompt:show("Second", 0.5)
    prompt:tick(0.25)
    render()
    prompt:tick(0.25)
    render()
    prompt:show("Cancelled", 1)
    prompt:clear()
    render()
    T.equal(lines, {"First", "Second"})
end)

T.test("HUD recovery does not revive an expired prompt", function()
    local render
    local ready, draws = false, 0
    local prompt = UI.new({
        on_hud = function(callback) render = callback end,
        available = function() return ready end,
        draw_text = function() draws += 1 end,
    })
    prompt:show("Transient", 0.25)
    render()
    prompt:tick(0.5)
    ready = true
    render()
    T.equal(draws, 0)
    prompt:show("New", 1)
    render()
    T.equal(draws, 1)
end)

T.test("missing or failed HUD hooks do not break the tick", function()
    UI.new(nil):tick(0.1)
    local render
    local ui = {
        on_hud = function() error("missing bridge") end,
        available = function() return true end,
        draw_text = function() error("failed draw") end,
    }
    UI.new(ui):show("No HUD", 1)
    ui.on_hud = function(callback) render = callback end
    local prompt = UI.new(ui)
    prompt:show("Cannot draw", 1)
    render()
    local count = 0
    ui.draw_text = function() count += 1 end
    render()
    prompt:show("Invalid duration", math.huge)
    render()
    T.equal(count, 1)
end)
