-- Resolve the game's helpers and Nightshift coordinates only on request.
local function dependencies()
    return require("vise_helpers"),require("ns_garage")
end
require("lab_debug").start(vise,dependencies)
