-- One VISE home tile. The caller owns the tick and unload callbacks.
local Phone = {}
Phone.__index = Phone

local function call(fn, ...)
    if type(fn) ~= "function" then return false, "unavailable" end
    local ok, value, reason = pcall(fn, ...)
    if not ok then return false, "bridge_error" end
    return value, reason
end

function Phone.new(gui, name, label, pixels)
    assert(type(name) == "string" and name ~= "", "missing phone app name")
    assert(type(label) == "string" and label ~= "", "missing phone app label")
    assert(type(pixels) == "buffer" and buffer.len(pixels) == 48 * 48 * 4, "expected 48x48 RGBA8")
    return setmetatable({ gui = gui, name = name, label = label, pixels = pixels, retry = 0 }, Phone)
end

function Phone:tick(dt)
    if self.closed then return false, "closed" end
    local g = self.gui
    if not g or call(g.available) ~= true then return false, "unavailable" end
    local p = g.phone
    if not p or type(p.app_poll) ~= "function" or type(p.app_remove) ~= "function"
        or type(p.app_add) ~= "function" or type(g.picture_release) ~= "function" then
        return false, "unavailable"
    end
    local gen = call(g.generation)
    if type(gen) ~= "number" then return false, "unavailable" end
    if gen ~= self.gen then
        -- A new bridge can reuse both the ID and the picture key.
        self.gen, self.id, self.key, self.retry = gen, nil, nil, 0
    end

    if not self.id then
        self.retry -= dt
        if self.retry > 0 then return false, "waiting" end
        self.retry = 3
        if not self.key then
            local key, why = call(g.picture_rgba, self.name, 48, 48, self.pixels)
            if type(key) ~= "string" or key == "" or key:match("^0x0+$") then
                return false, why or "icon_failed"
            end
            self.key = key
        end
        local id, reason = call(p.app_add, self.name, self.label, self.key)
        if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then
            return false, reason or "add_failed"
        end
        self.id = id
    end

    local selected, reason = call(p.app_poll, self.id)
    if reason == "not_found" then
        self.id, self.retry = nil, 3
    end
    -- Idle is numeric zero, which is truthy in Luau.
    return self.id ~= nil and selected == self.id, reason
end

local function release(self)
    local g = self.gui
    if not self.key then return true end
    local gen = call(g.generation)
    if type(gen) ~= "number" then return false, "unavailable" end
    if gen ~= self.gen then return true end
    if self.id then
        local removed, reason = call(g.phone and g.phone.app_remove, self.id)
        if removed ~= true and reason ~= "not_found" then
            -- The tile could still be using this picture.
            return false, reason or "remove_failed"
        end
    end
    local released, reason = call(g.picture_release, self.key)
    if released ~= true and reason ~= "not_found" then return false, reason or "release_failed" end
    return true
end

function Phone:cleanup()
    if not self.closed then
        self.closed = true
        self.cleaned, self.problem = release(self)
    end
    return self.cleaned, self.problem
end

return Phone
