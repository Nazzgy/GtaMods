-- Scalar preferences in the entry script's vise.storage JSON file.
local Storage = {}
Storage.__index = Storage

local function validName(name)
    return type(name) == "string" and name:match("^[A-Za-z0-9_]+$") ~= nil
end

local function scalar(value)
    return type(value) == "boolean" or type(value) == "string"
        or (type(value) == "number" and value > -math.huge and value < math.huge)
end

function Storage.new(api, namespace, defaults)
    assert(validName(namespace), "invalid storage namespace")
    local schema = {}
    for key, value in pairs(defaults) do
        assert(validName(key) and scalar(value), "invalid preference name or default")
        schema[key] = value
    end
    return setmetatable({ api = api, prefix = namespace .. ".", defaults = schema }, Storage)
end

function Storage:get(key)
    local default = self.defaults[key]
    if default == nil then return nil, "unknown_key" end
    if not self.api or type(self.api.get) ~= "function" then return nil, "unavailable" end
    local ok, value = pcall(self.api.get, self.prefix .. key)
    if not ok then return nil, "read_failed" end
    if value == nil then return default end
    if type(value) ~= type(default) or not scalar(value) then return nil, "invalid_value" end
    return value
end

function Storage:set(key, value)
    local default = self.defaults[key]
    if default == nil then return false, "unknown_key" end
    if type(value) ~= type(default) or not scalar(value) then return false, "invalid_value" end
    if not self.api or type(self.api.set) ~= "function" then return false, "unavailable" end
    local ok, written = pcall(self.api.set, self.prefix .. key, value)
    if not ok or written ~= true then return false, "write_failed" end
    return true
end

return Storage
