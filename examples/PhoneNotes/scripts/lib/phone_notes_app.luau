local Phone = require("gm_phone")
local Storage = require("gm_storage")
local Notes = {}

-- A lined notepad in RGBA8, with a folded corner.
local function icon()
    local pixels = buffer.create(48 * 48 * 4)
    for y = 2, 45 do
        for x = 5, 42 do
            if x - y <= 31 then
                local color = 0xFFE1F4FF
                if y < 11 and x > 33 then
                    color = 0xFF659FE6
                elseif y >= 16 and y % 7 == 2 and x >= 12 and x <= 35 then
                    color = 0xFF66533C
                end
                buffer.writeu32(pixels, 4 * (48 * y + x), color)
            end
        end
    end
    return pixels
end

function Notes.start(host)
    local tile = Phone.new(host.gameui, "gm_phone_notes", "Notes", icon())
    local prefs = Storage.new(host.storage, "PhoneNotes", { done = false })

    local function log(message)
        host.log("[PhoneNotes] " .. message)
    end
    local function describe(done)
        return (if done then "Done" else "To do") .. " - Take a sunset photo."
    end

    local current, problem = prefs:get("done")
    log(if current == nil then problem else describe(current))

    host.on_tick(function(dt)
        if not tile:tick(dt) then return end
        local done, reason = prefs:get("done")
        if done == nil then
            log(reason)
            return
        end
        local ok, err = prefs:set("done", not done)
        if not ok then
            log(err)
            return
        end
        local message = describe(not done)
        log(message)
        if host.gameui.notice then
            pcall(host.gameui.notice, "toast", "Notes", message, nil, 4)
        end
    end)

    host.on_unload(function(reason)
        if reason == "shutdown" then return end
        local ok, err = tile:cleanup()
        if not ok then log("cleanup: " .. err) end
    end)
end

return Notes
