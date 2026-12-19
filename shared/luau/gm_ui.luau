-- Register once at script initialization. Only the HUD callback draws.
local Prompt = {}
Prompt.__index = Prompt

function Prompt.new(ui)
    local self = setmetatable({remaining = 0}, Prompt)
    if ui and ui.on_hud and ui.available and ui.draw_text then
        local function draw()
            if ui.available() then
                ui.draw_text(32, 96, self.text, 1, 1, 1, 1)
            end
        end
        pcall(ui.on_hud, function()
            if self.text then pcall(draw) end
        end)
    end
    return self
end

function Prompt:clear()
    self.text = nil
    self.remaining = 0
end

function Prompt:show(text, seconds)
    if type(text) ~= "string" or text == "" or type(seconds) ~= "number"
        or not (seconds > 0 and seconds < math.huge) then
        self:clear()
        return
    end
    self.text, self.remaining = text, seconds
end

function Prompt:tick(dt)
    if type(dt) ~= "number" or not (dt >= 0 and dt < self.remaining) then
        self:clear()
        return
    end
    self.remaining -= dt
end

return Prompt
