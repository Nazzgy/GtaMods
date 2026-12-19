-- One instance per binding. Poll on every script tick, even when disabled.
local Input = {}
Input.__index = Input

function Input.new(key, debounce)
    assert(type(debounce) == "number" and debounce >= 0 and debounce < math.huge)
    return setmetatable({key = key, debounce = debounce, remaining = 0, armed = false}, Input)
end

function Input:poll(api, dt, enabled)
    if type(dt) ~= "number" or not (dt >= 0 and dt < math.huge) then
        self.armed = false
        return false
    end
    self.remaining = math.max(0, self.remaining - dt)
    if enabled ~= true or not api or not api.is_down then
        self.armed = false
        return false
    end
    local ok, down = pcall(api.is_down, self.key)
    -- Observe a release after startup, a disabled interval or a failed read.
    local pressed = ok and down == true and self.armed and self.remaining == 0
    self.armed = ok and down == false
    if pressed then self.remaining = self.debounce end
    return pressed
end

return Input
