-- Nightshift uses stock contact rows and one home tile. No HUD drawing required.
local Phone = {}
Phone.__index = Phone

local contacts = {
    {"Mia", "Nightshift / Supply run or kit in lab", "order"},
    {"Nico", "Nightshift / Equipment", "upgrade"},
    {"Dani", "Nightshift / Lab storage", "move"},
    {"Nightshift Crew", "Nightshift / Hiring", "hire"},
    {"Shift Manager", "Nightshift / Start or stop shift", "shift"},
}

-- Rounded dusk tile, striped sunset and a mint N. Little-endian RGBA8.
local function icon()
    local pixels = buffer.create(48 * 48 * 4)
    for y = 0,47 do
        for x = 0,47 do
            local u,v = math.max(0,math.abs(x-23.5)-14),math.max(0,math.abs(y-23.5)-14)
            if u*u+v*v <= 90 then
                local c = 0xFF2C1320
                if (x-29)^2+(y-18)^2 <= 196 and (y<20 or y%4~=0) then
                    c = if y<13 then 0xFF8FBBFF else 0xFF9060F0
                end
                if y>=13 and y<=36 and x>=10 and x<=34
                    and (x<=14 or x>=30 or math.abs(y-x-2)<=3) then
                    c = 0xFFD4F966
                end
                buffer.writeu32(pixels,4*(48*y+x),c)
            end
        end
    end
    return pixels
end

function Phone.new(gui)
    return setmetatable({gui=gui, ids={}, retry=0},Phone)
end

-- Without a picture the game clones the last stock contact's portrait.
-- Use one compact monogram per row, retaining its key until the row is gone.
local letters={
    {0xFF815523,17,27,21,21,17,17,17}, -- M
    {0xFF794AAF,17,25,25,21,19,19,17}, -- N
    {0xFF71640C,30,17,17,17,17,17,30}, -- D
    {0xFF3136AB,14,17,16,16,16,17,14}, -- C
    {0xFF902852,15,16,16,14,1,1,30},   -- S
}
local function avatar(index)
    local letter=letters[index]
    local data=buffer.create(48*48*4)
    for y=0,47 do
        for x=0,47 do
            if (x-23.5)^2+(y-23.5)^2<23.5^2 then
                local u,v=math.floor((x-14)/4),math.floor((y-10)/4)
                local bright=u>=0 and u<5 and v>=0 and v<7 and bit32.btest(letter[v+2],2^(4-u))
                buffer.writeu32(data,4*(48*y+x),if bright then 0xFFFFFFFF else letter[1])
            end
        end
    end
    return data
end
local function register(self)
    local g = self.gui
    local p = g.phone
    if not self.tile and p and p.app_add and p.app_poll and g.picture_rgba then
        if not self.key then
            local key = g.picture_rgba("nightshift_route",48,48,icon())
            if type(key)=="string" then self.key=key end
        end
        if self.key then
            local id = p.app_add("nightshift_route","Nightshift",self.key)
            if type(id)=="number" and id~=0 then self.tile=id end
        end
    end
    if g.phone_contact_add and g.phone_contact_poll then
        for index,row in ipairs(contacts) do
            if not self.ids[index] then
                if not self.pictures[index] and g.picture_rgba then
                    local key=g.picture_rgba("nightshift_"..row[3],48,48,avatar(index))
                    if type(key)=="string" then self.pictures[index]=key end
                end
                local id = g.phone_contact_add(row[1],row[2],self.pictures[index],nil)
                if type(id)=="number" and id~=0 then self.ids[index]=id end
            end
        end
    end
end

function Phone:tick(dt)
    local g = self.gui
    if self.closed or not g or not g.available or not g.available() then return nil end
    local gen = g.generation()
    if self.gen~=gen then
        -- A replaced bridge may have recycled IDs. Never remove its objects.
        self.gen, self.ids, self.tile, self.key, self.retry = gen, {}, nil, nil, 0
        self.pictures={}
    end
    self.retry -= dt
    if self.retry<=0 then
        self.retry=3
        register(self)
    end
    -- Poll returns 0 when idle. Luau treats zero as truthy.
    if self.tile then
        local selected,reason = g.phone.app_poll(self.tile)
        if selected==self.tile then return "route" end
        if reason=="not_found" then self.tile=nil end
    end
    for index,row in ipairs(contacts) do
        local id = self.ids[index]
        if id then
            local selected,reason = g.phone_contact_poll(id)
            if selected==id then return row[3] end
            if reason=="not_found" then self.ids[index]=nil end
        end
    end
    return nil
end

function Phone:cleanup()
    if self.closed then return end
    self.closed=true
    local g = self.gui
    if not self.gen or self.gen~=g.generation() then return end
    for _,id in pairs(self.ids) do g.phone_contact_remove(id) end
    if self.tile then g.phone.app_remove(self.tile) end
    for _,key in pairs(self.pictures) do g.picture_release(key) end
    if self.key then g.picture_release(self.key) end
end

return Phone
