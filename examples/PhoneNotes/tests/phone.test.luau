local T = require("vise_test")
local Phone = require("gm_phone")
local Notes = require("phone_notes_app")

-- Only the Game UI bridge is simulated. Reuse 7 deliberately after a rebind.
local function mock()
    local s = { online = true, gen = 1, queue = {}, pictures = 0, adds = 0, removed = {}, polls = 0 }
    local g = { phone = {} }
    function g.available() return s.online end
    function g.generation() return s.gen end
    function g.picture_rgba(name, w, h, rgba)
        s.pictures += 1
        s.icon = { name, w, h, buffer.len(rgba) }
        return "icon" .. s.gen
    end
    function g.phone.app_add(name, label, key)
        s.adds += 1
        s.request = { name, label, key }
        if s.busy then return false, "unavailable" end
        return 7
    end
    function g.phone.app_poll(id)
        s.polls += 1
        s.polled = id
        if s.lost then return false, "not_found" end
        return table.remove(s.queue, 1) or 0
    end
    function g.phone.app_remove(id)
        table.insert(s.removed, id)
        return true
    end
    function g.picture_release(key)
        table.insert(s.removed, key)
        return true
    end
    return g, s
end

local function tile(g)
    return Phone.new(g, "demo", "Demo", buffer.create(48 * 48 * 4))
end

T.test("idle, unrelated IDs and repeated polling do not trigger duplicate selections", function()
    local g, s = mock()
    local app = tile(g)
    s.queue = { 0, 10, 7 }
    T.equal(app:tick(0), false)
    T.equal(app:tick(0.01), false)
    T.equal(app:tick(0.01), true)
    T.equal(app:tick(10), false)
    T.equal(s.polled, 7)
    T.equal(s.adds, 1)
    T.equal(app:cleanup(), true)
    T.equal(app:cleanup(), true)
    T.equal(s.removed, { 7, "icon1" })
    T.equal(app:tick(5), false)
    T.equal(s.polls, 4)
end)

T.test("registration and a lost tile retry after three seconds using the same icon", function()
    local g, s = mock()
    local app = tile(g)
    s.online = false
    app:tick(1)
    T.equal(s.pictures, 0)
    s.online, s.busy = true, true
    app:tick(0)
    s.busy = false
    app:tick(2)
    T.equal(s.adds, 1)
    app:tick(1)
    T.equal(s.adds, 2)
    s.lost = true
    local selected, why = app:tick(0)
    T.equal(selected, false)
    T.equal(why, "not_found")
    s.lost = false
    app:tick(2)
    T.equal(s.adds, 2)
    app:tick(1)
    T.equal(s.adds, 3)
    T.equal(s.pictures, 1)
end)

T.test("rebind forgets stale handles before polling or cleanup", function()
    local g, s = mock()
    local app = tile(g)
    app:tick(0)
    s.gen, s.busy = 2, true
    app:tick(0)
    T.equal(s.polls, 1)
    T.equal(s.request, { "demo", "Demo", "icon2" })
    s.busy = false
    app:tick(3)
    T.equal(s.polls, 2)
    T.equal(s.removed, {})
    s.gen = 3
    T.equal(app:cleanup(), true)
    T.equal(s.removed, {})
end)

T.test("partial registration releases its icon and bridge failures stay contained", function()
    T.equal(tile(nil):tick(0), false)
    local g, s = mock()
    local app = tile(g)
    local upload = g.picture_rgba
    function g.picture_rgba() error("offline") end
    T.equal(app:tick(0), false)
    T.equal(s.adds, 0)
    g.picture_rgba = upload
    function g.phone.app_add() return 0 end
    T.equal(app:tick(3), false)
    T.equal(s.polls, 0)
    T.equal(app:cleanup(), true)
    T.equal(s.removed, { "icon1" })
end)

T.test("failed removal retains a picture that might still be in use", function()
    local g, s = mock()
    local app = tile(g)
    app:tick(0)
    function g.phone.app_remove() return false, "busy" end
    local ok, why = app:cleanup()
    T.equal(ok, false)
    T.equal(why, "busy")
    T.equal(app:cleanup(), false)
    T.equal(s.removed, {})
end)

T.test("an already removed tile frees its icon and reports release errors", function()
    local g, s = mock()
    local app = tile(g)
    app:tick(0)
    function g.phone.app_remove() return false, "not_found" end
    function g.picture_release(key)
        table.insert(s.removed, key)
        error("offline")
    end
    local ok, why = app:cleanup()
    T.equal(ok, false)
    T.equal(why, "bridge_error")
    T.equal(s.removed, { "icon1" })
end)

T.test("PhoneNotes changes only its preference on selection and reports confirmed writes", function()
    local g, s = mock()
    local host = { gameui = g, storage = vise.storage }
    function host.on_tick(fn) host.tick = fn end
    function host.on_unload(fn) host.unload = fn end
    function host.log(line) host.last = line end
    Notes.start(host)
    host.tick(0)
    T.equal(s.icon, { "gm_phone_notes", 48, 48, 48 * 48 * 4 })
    T.equal(s.request, { "gm_phone_notes", "Notes", "icon1" })
    T.equal(vise.storage.get("PhoneNotes.done"), nil)
    s.queue = { 7, 0, 7 }
    host.tick(0)
    T.equal(vise.storage.get("PhoneNotes.done"), true)
    T.equal(host.last, "[PhoneNotes] Done - Take a sunset photo.")
    host.tick(0)
    T.equal(vise.storage.get("PhoneNotes.done"), true)
    host.tick(0)
    T.equal(vise.storage.get("PhoneNotes.done"), false)
    host.unload("reload")
    T.equal(s.removed, { 7, "icon1" })
end)

T.test("PhoneNotes leaves corrupt data alone and reports a refused write once", function()
    local g, s = mock()
    local host = { gameui = g, storage = {}, writes = 0 }
    function host.on_tick(fn) host.tick = fn end
    function host.on_unload(fn) host.unload = fn end
    function host.log(line) host.last = line end
    function host.storage.get() return "bad" end
    function host.storage.set() host.writes += 1 return false end
    Notes.start(host)
    s.queue = { 7, 7 }
    host.tick(0)
    T.equal(host.last, "[PhoneNotes] invalid_value")
    T.equal(host.writes, 0)
    function host.storage.get() return false end
    host.tick(0)
    host.tick(0)
    T.equal(host.last, "[PhoneNotes] write_failed")
    T.equal(host.writes, 1)
    host.unload("shutdown")
    T.equal(s.removed, {})
end)
