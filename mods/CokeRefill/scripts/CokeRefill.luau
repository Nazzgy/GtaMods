-- VISE story mode. Num + refills the active player's pocket, never the stash.
local H = require("vise_helpers")
local call = vise.native.call
local item, capacity = 0x86C4F67D, 5
local down = vise.input.is_key_down
local held, request, notice, ttl = true, nil, "", 0

local function tell(text)
    notice, ttl = "Coke Baggie   /   " .. text, 2
    vise.log("[CokeRefill] " .. text)
end

-- Nightshift Pocket commits a change only if its own count still matches.
local waiting, reply = false,nil
local events = vise.events
if events then
    events.on("nightshift.pocket.reply.v1",function(result)
        if waiting then reply=result end
    end)
end
local function grant(n,units)
    if not events then return nil end
    waiting,reply=true,nil
    local ok=pcall(events.emit,"nightshift.pocket.v1",n*10+units)
    waiting=false
    if ok then return reply end
end

local function gameplay()
    if not vise.native.available() or H.is_player_switch_in_progress()
        or not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b")
        or not call("CAMERA::IS_SCREEN_FADED_IN", "->b")
        or not call("PLAYER::IS_PLAYER_PLAYING", "i32->b", call("PLAYER::GET_PLAYER_INDEX", "->i32")) then return nil end
    local ped = H.player_ped()
    if not ped or call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, false) then return nil end
    return ped
end

local function step(dt)
    ttl = math.max(0, ttl - dt)
    local pressed = down(0x6B)
    local edge = pressed and not held
    held = pressed
    if not request and not edge then return end
    -- Do not carry a key press across a camera transition, including Num /.
    if down(0x6F) or down(0x6A) then request = nil; return end
    if request then
        request.wait -= dt
        if request.wait > 0 then return end
    end
    local ped = gameplay()
    if not ped then request = nil; return end
    local inv = H.get_inventory_id_from_ped(ped)
    if not inv or (request and (request.ped ~= ped or request.inv ~= inv)) then
        request = nil
        return
    end
    local n = call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID", "i32,u32,b->i64", inv, item, false)
    if type(n) ~= "number" or n % 1 ~= 0 or n < 0 or n > capacity then
        request = nil
        tell("Počet nelze ověřit")
        return
    end
    if request then
        if n == request.before then
            request.polls -= 1
            if request.polls > 0 then request.wait = .15; return end
            request = nil
            tell("Beze změny   " .. n .. " / 5")
            return
        end
        if n ~= request.after then
            request = nil
            tell("Změna v kapse   " .. n .. " / 5")
            return
        end
        request = nil
    end
    if n == capacity then
        tell("5 / 5")
        return
    end
    -- At most four units per transaction. Only empty pockets need a second one.
    local units=math.min(4,capacity-n)
    local result=grant(n,units)
    if result==nil then
        tell("Nightshift Pocket není načtený. Restartuj hru.")
    elseif result~=1 then
        tell("Doplnění odmítnuto   " .. n .. " / 5")
    else
        request={ped=ped,inv=inv,before=n,after=n+units,wait=0,polls=20}
    end
end

vise.on_tick(function(dt)
    local ok, err = pcall(step, math.clamp(dt, 0, .25))
    if not ok then
        held, request = true, nil
        vise.log("[CokeRefill] " .. tostring(err))
    end
end)
if vise.ui and vise.ui.on_hud then
    vise.ui.on_hud(function()
        if ttl <= 0 then return end
        local ui = vise.ui
        local width, height = ui.viewport_size()
        if width < 400 or height < 180 then return end
        local size = ui.measure_text(notice)
        local left = math.floor((width - size) / 2)
        ui.draw_rect(left-15, 80, size+30, 34, .065,.074,.11,.88,10)
        ui.draw_text(left,88,notice,.86,.98,1,1)
    end)
end
vise.log("[CokeRefill] Nightshift Pocket | Num + | max 5")
