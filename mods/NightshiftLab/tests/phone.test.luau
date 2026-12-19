local T = require("vise_test")
local Phone = require("ns_phone")

local function mock()
    local state = { gen = 1, online = true, attempts = {}, calls = {}, ids = {}, ready = {}, removed = {} }
    local ui = { phone = {} }
    function ui.available() return state.online end
    function ui.generation() return state.gen end
    function ui.picture_rgba(name, w, h, rgba)
        T.equal(w,h)
        T.equal(if type(rgba) == "buffer" then buffer.len(rgba) else #rgba, w*h*4)
        state.pictures = (state.pictures or 0) + 1
        if name=="nightshift_route" then return "0x00000000D0D0D0D0" end
        return "0x"..string.format("%016x",state.pictures)
    end
    function ui.picture_release(key) table.insert(state.removed,key) end
    local function add(name)
        state.attempts[name] = (state.attempts[name] or 0) + 1
        if name == state.offline then return false,"unavailable" end
        local id = state.gen * 100 + #state.calls + 1
        table.insert(state.calls,name)
        state.ids[name] = id
        return id
    end
    function ui.phone.app_add(_, label, key)
        T.equal(key,"0x00000000D0D0D0D0")
        return add(label)
    end
    function ui.phone_contact_add(name,subtitle,picture)
        T.equal(type(subtitle),"string")
        T.equal(type(picture),"string")
        state.icons=state.icons or {}
        for owner,pic in pairs(state.icons) do
            if owner~=name then assert(pic~=picture) end
        end
        state.icons[name]=picture
        return add(name)
    end
    local function poll(id)
        if id == state.lost then return false,"not_found" end
        if state.ready[id] then state.ready[id] = nil return id end
        return 0
    end
    local function remove(id) table.insert(state.removed,id) end
    ui.phone_contact_poll = poll
    ui.phone.app_poll = poll
    ui.phone_contact_remove = remove
    ui.phone.app_remove = remove
    return Phone.new(ui), state
end

T.test("Phone routes only selected contacts and never duplicates actions",function()
    local app, sim = mock()
    T.equal(app:tick(0),nil)
    T.equal(sim.ids.Leo,nil)
    T.equal(#sim.calls,6)
    for name,action in { Nightshift="route", Mia="order", Nico="upgrade", Dani="move",
        ["Nightshift Crew"]="hire", ["Shift Manager"]="shift" } do
        sim.ready[sim.ids[name]] = true
        T.equal(app:tick(0.02),action)
        T.equal(app:tick(0.02),nil)
    end
    app:tick(8)
    T.equal(#sim.calls,6)
    app:cleanup()
    app:cleanup()
    T.equal(#sim.removed,12)
    T.equal(sim.removed[12],"0x00000000D0D0D0D0")
end)

T.test("Phone handles offline, missing and stale registrations",function()
    local app, sim = mock()
    sim.online = false
    app:tick(1)
    T.equal(#sim.calls,0)
    sim.online = true
    sim.offline = "Mia"
    app:tick(10)
    T.equal(#sim.calls,5)
    sim.offline = nil
    app:tick(0.01)
    T.equal(sim.attempts.Mia,1)
    app:tick(10)
    T.equal(#sim.calls,6)
    sim.lost = sim.ids.Nico
    app:tick(0.01)
    app:tick(10)
    T.equal(#sim.calls,7)
    T.equal(sim.pictures,6)
    sim.ready[sim.ids.Mia] = true
    sim.gen += 1
    T.equal(app:tick(10),nil)
    T.equal(#sim.calls,13)
    T.equal(#sim.removed,0)
    T.equal(sim.pictures,12)
    app:cleanup()
    T.equal(#sim.removed,12)
end)
