-- One confirmation per sustained vertical movement, after a neutral reading.
local Axis = {}
Axis.__index = Axis

function Axis.new()
    return setmetatable({armed = false, direction = 0, held = 0}, Axis)
end

-- Pass nil for a disabled or unavailable control. The second result marks
-- the first sample in a direction. Only a completed hold returns a duration.
function Axis:poll(value, dt)
    if type(value) ~= "number" or not (value >= -1 and value <= 1)
        or type(dt) ~= "number" or not (dt >= 0 and dt <= 0.2) then
        self.armed, self.direction, self.held = false, 0, 0
        return false, false
    end
    if math.abs(value) < 0.3 then
        if math.abs(value) <= 0.15 then self.armed = true end
        self.direction, self.held = 0, 0
        return false, false
    end
    if not self.armed then return false, false end
    local direction = math.sign(value)
    -- Count only the interval between consecutive samples in one direction.
    local started = direction ~= self.direction
    self.held = if started then 0 else self.held + dt
    self.direction = direction
    if self.held < 0.3 then return false, started end
    self.armed = false
    return true, false, math.round(self.held * 1000)
end

return Axis
