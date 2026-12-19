-- Pure 3D proximity checks for gm_snapshot results and world points.
local M = {}

local function finite(n)
    return type(n) == "number" and n > -math.huge and n < math.huge
end

local function point(p)
    return type(p) == "table" and finite(p.x) and finite(p.y) and finite(p.z)
end

function M.distance(a, b)
    if not point(a) or not point(b) then return nil end
    local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
    local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
    return if finite(distance) then distance else nil
end

function M.eligible(state, target, radius)
    if type(state) ~= "table" or state.native ~= true or state.player ~= true
        or state.inVehicle ~= false or not finite(radius) or radius < 0 then
        return false
    end
    local distance = M.distance(state.pos, target)
    return distance ~= nil and distance <= radius
end

return M
