-- One generated entry per interior. Never delete an entity or claim ownership.
local Interior = {}
local call = vise.native.call
local scratch = buffer.create(4)
local function f32(value)
    buffer.writef32(scratch, 0, value)
    return buffer.readf32(scratch, 0)
end
local RADIUS = f32(0.10)
local ENTER, LEAVE = 80, 100

local function validPosition(x, y, z)
    return type(x) == "number" and math.abs(x) < 100000
        and type(y) == "number" and math.abs(y) < 100000
        and type(z) == "number" and math.abs(z) < 4000
end

local function distanceSquared(p, x, y, z)
    return (p.x - x)^2 + (p.y - y)^2 + (p.z - z)^2
end

-- A hide sphere touches at most eight 25 cm grid cells. Check only records
-- sharing a cell so a large room fits the VISE script initialization budget.
local function checkSpacing(points)
    local cells = {}
    local function register(grid, p)
        local r = p.radius
        for i = math.floor((p.x-r)*4), math.floor((p.x+r)*4) do
            for j = math.floor((p.y-r)*4), math.floor((p.y+r)*4) do
                for k = math.floor((p.z-r)*4), math.floor((p.z+r)*4) do
                    local key = i .. "/" .. j .. "/" .. k
                    local near = grid[key]
                    if not near then near = {}; grid[key] = near end
                    for _, q in ipairs(near) do
                        assert(q.slot == p.slot or distanceSquared(q, p.x, p.y, p.z) > (r + q.radius)^2,
                            "InteriorObjRemove overlapping prop")
                    end
                    table.insert(near, p)
                end
            end
        end
    end
    for _,p in ipairs(points) do
        local grid = cells[p.model]
        if not grid then grid = {}; cells[p.model] = grid end
        register(grid,p)
        if p.hide then register(grid,p.hide) end
        if p.retry then register(grid,p.retry) end
    end
end

local function probeVolumes(row)
    assert(type(row.volumes) == "table" and #row.volumes >= 1 and #row.volumes <= 16,
        "InteriorObjRemove needs collision volumes, export the project again")
    local volumes = {}
    for j = 1, #row.volumes do
        local b = row.volumes[j]
        assert(type(b) == "table" and #b == 12 and validPosition(b[1],b[2],b[3])
            and distanceSquared(row,b[1],b[2],b[3]) <= 100^2, "InteriorObjRemove invalid volume")
        for k = 4, 10, 3 do
            assert(validPosition(b[k],b[k+1],b[k+2]), "InteriorObjRemove invalid half-axis")
            local len = b[k]^2 + b[k+1]^2 + b[k+2]^2
            assert(len >= .009^2 and len <= 12.01^2, "InteriorObjRemove invalid half-axis length")
        end
        local det = b[4]*(b[8]*b[12]-b[9]*b[11]) - b[5]*(b[7]*b[12]-b[9]*b[10])
            + b[6]*(b[7]*b[11]-b[8]*b[10])
        assert(math.abs(det) > 1e-8, "InteriorObjRemove degenerate volume")
        volumes[j] = table.clone(b)
    end
    return volumes
end

local EPS = .006
local function vec(t, i)
    return vector.create(t[i], t[i+1], t[i+2])
end

local function supportVolumes(row)
    if row.supports == nil then return nil end
    assert(type(row.supports) == "table" and #row.supports <= 48, "InteriorObjRemove invalid support count")
    local shapes = {}
    for i = 1, #row.supports do
        local shape = row.supports[i]
        assert(type(shape) == "table" and (#shape == 9 or #shape == 12), "InteriorObjRemove invalid support")
        for j = 1, #shape, 3 do
            assert(validPosition(shape[j],shape[j+1],shape[j+2]), "InteriorObjRemove invalid support vector")
        end
        local a,b,c = vec(shape,1),vec(shape,4),vec(shape,7)
        assert(distanceSquared(row,a.x,a.y,a.z) <= 100^2, "InteriorObjRemove distant support")
        if #shape == 9 then
            assert(distanceSquared(row,b.x,b.y,b.z) <= 100^2 and distanceSquared(row,c.x,c.y,c.z) <= 100^2, "InteriorObjRemove distant triangle")
            local normal = vector.cross(b-a,c-a)
            assert(vector.magnitude(normal) > 1e-6, "InteriorObjRemove collapsed support face")
            shapes[i] = {a,b,c,normal=vector.normalize(normal)}
        else
            local d = vec(shape,10)
            assert(math.max(vector.magnitude(b),vector.magnitude(c),vector.magnitude(d))<=12.01
                and math.abs(vector.dot(vector.normalize(b),vector.cross(vector.normalize(c),vector.normalize(d))))>.999, "InteriorObjRemove collapsed support box")
            shapes[i] = {a,b,c,d}
        end
    end
    return shapes
end

-- A floor, wall or rail is retained only at its actual bounded face, with
-- the expected normal. Continue the ray beyond it to detect another solid.
local function supportExit(shapes, point, normal, direction)
    if not shapes then return nil end
    for _,shape in ipairs(shapes) do
        local q = point - shape[1]
        if shape.normal then
            if math.abs(vector.dot(shape.normal,normal)) < .999 or math.abs(vector.dot(shape.normal,q)) > EPS then
                continue
            end
            local inside = true
            for i = 1,3 do
                local edge = shape[i%3+1] - shape[i]
                local side = vector.dot(vector.cross(edge,point-shape[i]),shape.normal)
                if side < -EPS*vector.magnitude(edge) then inside=false;break end
            end
            if inside then return 0 end
        else
            local exit,face,inside = math.huge,false,true
            for i = 2,4 do
                -- Quantised box axes are not perfectly perpendicular. The
                -- other two edges determine the plane of this exact face.
                local axis = vector.normalize(vector.cross(shape[2+(i-1)%3],shape[2+i%3]))
                local half = math.abs(vector.dot(axis,shape[i]))
                local offset = vector.dot(axis,q)
                if math.abs(offset)>half+EPS then inside=false;break end
                if math.abs(math.abs(offset)-half)<=EPS and math.abs(vector.dot(axis,normal))>=.999 then
                    face=true
                end
                local rate = vector.dot(direction,axis)
                if math.abs(rate) > .00001 then
                    local boundary = if rate>0 then half else -half
                    exit = math.min(exit, (boundary-offset)/rate)
                end
            end
            if inside and face and exit<math.huge then return math.max(0,exit) end
        end
    end
    return nil
end

local function prepare(rows)
    assert(type(rows) == "table" and #rows <= 256, "InteriorObjRemove expects up to 256 props")
    for i in pairs(rows) do
        assert(type(i) == "number" and i % 1 == 0 and i >= 1 and i <= #rows, "InteriorObjRemove expects an array")
    end
    local points = {}
    local slots, volumeCount, supportCount, models = {}, 0, 0, {}
    for i = 1, #rows do
        local row = rows[i]
        assert(type(row) == "table" and validPosition(row.x, row.y, row.z), "InteriorObjRemove invalid prop at " .. i)
        for field in pairs(row) do
            assert(field == "model" or field == "x" or field == "y" or field == "z" or field == "hide"
                or field == "supports" or field == "slot" or field == "volumes" or field == "radius"
                or field == "retry", "InteriorObjRemove unexpected field at " .. i)
        end
        local model = row.model
        assert(type(model) == "string" and #model == 18 and model:match("^0x%x+$")
            and model:find("[1-9a-fA-F]"), "InteriorObjRemove invalid model at " .. i)
        -- Validate and retain precisely the coordinates the native will receive.
        local p = { model = model:lower(), x = f32(row.x), y = f32(row.y), z = f32(row.z), hidden = false }
        p.volumes = probeVolumes(row)
        volumeCount += #p.volumes
        assert(volumeCount<=512 and type(row.slot)=="number" and row.slot%1==0 and row.slot>=0
            and row.slot<=4294967295 and not slots[row.slot], "InteriorObjRemove invalid slot or volume count")
        p.supports=supportVolumes(row)
        supportCount += if p.supports then #p.supports else 0
        assert(supportCount<=512, "InteriorObjRemove too many supports")
        p.models=models
        models[p.model]=models[p.model] or {}
        table.insert(models[p.model],p)
        p.slot=row.slot
        slots[p.slot]=true
        assert(row.radius == nil or (type(row.radius) == "number" and row.radius >= .02 and row.radius <= .10),
            "InteriorObjRemove invalid radius at " .. i)
        p.radius = if row.radius then f32(row.radius) else RADIUS
        for _,field in ipairs({"hide","retry"}) do
            local anchor = row[field]
            if anchor == nil then continue end
            assert(type(anchor) == "table" and validPosition(anchor.x, anchor.y, anchor.z)
                and distanceSquared(p, anchor.x, anchor.y, anchor.z) <= 100^2, "InteriorObjRemove invalid hide point at " .. i)
            p[field] = { x = f32(anchor.x), y = f32(anchor.y), z = f32(anchor.z), radius = p.radius, slot = p.slot }
        end
        points[i] = p
    end
    checkSpacing(points)
    return points
end

local function playerPosition()
    local ok, ped = pcall(call, "PLAYER::PLAYER_PED_ID", "->h")
    if not ok or not vise.native.handle_valid(ped) then return end
    local checked, exists = pcall(call, "ENTITY::DOES_ENTITY_EXIST", "h->b", ped)
    if not checked or not exists then return end
    local found, x, y, z = pcall(call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    if found and validPosition(x, y, z) then return x, y, z, ped end
end

-- The closest result is only a candidate. Validate the entire handle, model and
-- placement again before restoring it, even if the player just left the room.
local function matches(p, object)
    if not vise.native.handle_valid(object)
        or not call("ENTITY::DOES_ENTITY_EXIST", "h->b", object)
        or not call("ENTITY::IS_ENTITY_AN_OBJECT", "h->b", object)
        or call("ENTITY::GET_ENTITY_MODEL", "h->u64", object):lower() ~= p.model then return false end
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", object, true)
    return validPosition(x, y, z) and distanceSquared(p, x, y, z) <= p.radius^2
end

local function syncCollision(p, hide)
    local object = p.disabledObject
    if object and not matches(p, object) then
        -- Streamed out, moved or replaced. Never restore a different object.
        p.disabledObject = nil
        object = nil
    end
    if not object then
        if not hide then return end
        -- GTA VI has a padding cell between the full model hash and mission flag.
        object = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
            p.x, p.y, p.z, p.radius, p.model, 0, false)
        -- A building's static geometry can have no handle at all. Its volumes
        -- must still pass every line test. A conflicting handle blocks the edit.
        if not vise.native.handle_valid(object) then return true end
        if not matches(p, object) then return false end
    end
    if (hide and not call("ENTITY::IS_ENTITY_STATIC", "h->b", object))
        or call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", object)
        or call("ENTITY::DOES_ENTITY_BELONG_TO_THIS_SCRIPT", "h->b", object)
        or call("ENTITY::IS_ENTITY_ATTACHED", "h->b", object) then return end

    -- Only retain a handle if we switched its collision off. A pre-disabled
    -- prop, even at this exact placement, must never be enabled by this entry.
    local disabled = call("ENTITY::GET_ENTITY_COLLISION_DISABLED", "h->b", object)
    if hide then
        if disabled == false then
            call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", object, false, true, false)
            p.disabledObject = object
            disabled = call("ENTITY::GET_ENTITY_COLLISION_DISABLED", "h->b", object)
        end
        return disabled == true
    else
        if disabled then
            call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", object, true, true, false)
            -- The setter returns void. Keep a pending restore for the next tick
            -- if the engine has not yet switched the collision back on.
            disabled = call("ENTITY::GET_ENTITY_COLLISION_DISABLED", "h->b", object)
        end
        if disabled == false then p.disabledObject = nil end
    end
end

-- Probe from just outside the oriented box. The far endpoint stops inside it
-- so the floor below a prop does not count as a remnant of that prop.
local START = "SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"
local RESULT = "SHAPETEST::GET_SHAPE_TEST_RESULT"
local hit, position, normal, entity = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
-- Only a different, visible object may occlude a probe. Never suppress
-- its physics: recast the same segment with that one handle excluded.
local function classify(p, object)
    if not call("ENTITY::DOES_ENTITY_EXIST","h->b",object) then return "stale" end
    local model = call("ENTITY::GET_ENTITY_MODEL","h->u64",object):lower()
    if not call("ENTITY::IS_ENTITY_VISIBLE","h->b",object) then return "not visible "..model end
    -- Interior fixtures can be map entities rather than script objects.
    -- A live actor or vehicle crossing the line defers the edit.
    if not call("ENTITY::IS_ENTITY_AN_OBJECT","h->b",object)
        and (call("ENTITY::IS_ENTITY_A_PED","h->b",object) ~= false
            or call("ENTITY::IS_ENTITY_A_VEHICLE","h->b",object) ~= false) then return "occupied" end
    if model=="0x0000000000000000" then return "unknown" end
    local x,y,z = call("ENTITY::GET_ENTITY_COORDS","h,b->v3",object,true)
    if not validPosition(x,y,z) then return "unknown" end
    local selected
    for _,q in ipairs(p.models[model] or {}) do
        if distanceSquared(q,x,y,z)<=q.radius^2 then
            if selected then return "unknown" end
            selected=q
        end
    end
    if selected==p then return "self" end
    if selected and selected.hidden then return "hidden slot "..selected.slot end
    if not selected and model==p.model then return "unresolved copy" end
    return "neighbour"
end

local function trace(p,ped,from,to)
    local ignore = ped
    local contact = "unresolved line"
    local overlapFace
    for _=1,6 do
        local id = call(START, "v3,v3,i32,h,i32->i32",
            from.x,from.y,from.z, to.x,to.y,to.z, -1,ignore,4)
        if not id or id==0 then return "invalid ray" end
        buffer.writei32(hit,0,-1)
        buffer.fill(entity,0,0)
        buffer.fill(normal,0,0)
        buffer.fill(position,0,255)
        local status = call(RESULT, "i32,buf,buf,buf,buf,b->i32", id,hit,position,normal,entity,false)
        if status~=2 then return "incomplete ray" end
        local didHit=buffer.readi32(hit,0)
        if didHit==0 then return nil end
        if didHit~=1 then return "unknown hit" end
        local hx,hy,hz=buffer.readf32(position,0),buffer.readf32(position,4),buffer.readf32(position,8)
        if not validPosition(hx,hy,hz) then return "invalid contact" end
        contact=string.format("contact %.3f %.3f %.3f",hx,hy,hz)
        local point=vector.create(hx,hy,hz)
        local direction=vector.normalize(to-from)
        local along=vector.dot(point-from,direction)
        local length=vector.magnitude(to-from)
        local onSegment=along>=-EPS and along<=length+EPS and vector.magnitude(point-from-direction*along)<=EPS
        local object=buffer.readstring(entity,0,16)
        if vise.native.handle_valid(object) then
            local kind=classify(p,object)
            if kind=="self" then
                -- A retry sees the restored prop itself. Permit only the
                -- precheck to pass. The post-hide test still has to be clear.
                if not p.hidden then return nil end
                p.selfHit=onSegment
                return contact.." target"
            end
            if kind~="neighbour" then return contact.." "..kind end
            if not onSegment then return contact.." invalid" end
            -- The preceding part of this line has already been tested. If
            -- another visible object intervenes, recast from just before
            -- its surface, keeping a small overlap rather than skipping a gap.
            if ignore~=ped then
                -- Two visible fixtures can meet at a seam, for example a
                -- tray on a desk. A recast with 2 mm of overlap can report
                -- either face again. Advance once only at that proven seam.
                local seam=overlapFace and along>0 and vector.magnitude(point-overlapFace)<=.002
                if along<=.002 and not seam then return contact.." no progress" end
                if ignore==object or seam then
                    -- Some placed map fixtures still report the same face
                    -- with an exclusion. Step past only that proven visible
                    -- contact and retest the remaining line, never its AABB.
                    if along>=length-.002 then return nil end
                    from=point+direction*.002
                    overlapFace=nil
                else
                    from=point-direction*.002
                    overlapFace=point
                end
            end
            ignore=object
        else
            local n=vector.create(buffer.readf32(normal,0),buffer.readf32(normal,4),buffer.readf32(normal,8))
            if not onSegment or not (math.abs(vector.magnitude(n)-1)<=.01) then return contact.." invalid" end
            local exit=supportExit(p.supports,point,n,direction)
            if not exit then return contact.." world" end
            if along+exit>=length-.002 then return nil end
            from=point+direction*(exit+.002)
            ignore=ped
            overlapFace=nil
        end
    end
    return contact.." unresolved"
end

local function line(p,ped, b, axis, u, v, reverse)
    local j = if axis == 10 then 4 else axis + 3
    local k = if j == 10 then 4 else j + 3
    local x = b[1] + u*b[j] + v*b[k]
    local y = b[2] + u*b[j+1] + v*b[k+1]
    local z = b[3] + u*b[j+2] + v*b[k+2]
    local a, d, e = b[axis], b[axis+1], b[axis+2]
    local length = math.sqrt(a*a+d*d+e*e)
    local sign = if reverse then -1 else 1
    -- Downward for the vertical axis, irrespective of how the box was authored.
    if math.abs(e) > length*.75 then sign = if e < 0 then -1 else 1 end
    local near = sign*(1 + .035/length)
    local far = sign*math.max(.65, 1 - .025/length)
    return trace(p,ped,vector.create(x+near*a,y+near*d,z+near*e),vector.create(x-far*a,y-far*d,z-far*e))
end

local function verify(p,ped)
    for _, b in ipairs(p.volumes) do
        for axis = 4,10,3 do
            local reason = line(p,ped,b,axis,0,0,false) or line(p,ped,b,axis,.64,.64,false)
                or line(p,ped,b,axis,-.64,-.64,true) or line(p,ped,b,axis,.64,-.64,true)
                or line(p,ped,b,axis,-.64,.64,false)
            if reason then return reason end
        end
    end
    return nil
end

local function setHide(p,hide)
    if p.hidden == hide then return end
    local name = if hide then "ENTITY::CREATE_MODEL_HIDE_EXCLUDING_SCRIPT_OBJECTS" else "ENTITY::REMOVE_MODEL_HIDE"
    local target = p.hide or p
    call(name,"v3,f32,u64,b->",target.x,target.y,target.z,p.radius,p.model,false)
    p.hidden = hide
end

local function restore(p)
    -- Undo the visual rule first. Retain ownership on a native failure and retry.
    if p.hidden then
        local ok = pcall(setHide,p,false)
        if not ok then return false end
    end
    if p.disabledObject then pcall(syncCollision,p,false) end
    return not p.disabledObject
end

local function ready(p,interior)
    for _, b in ipairs(p.volumes) do
        if not call("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION", "v3->b", b[1],b[2],b[3]) then
            return false
        end
        if interior then
            -- Refuse the original branch if the map or add-on failed to mount.
            local id=call("INTERIOR::GET_INTERIOR_AT_COORDS_WITH_TYPE","v3,u64->i32",b[1],b[2],b[3],interior)
            if not id or id<=0 or not call("INTERIOR::IS_INTERIOR_READY","i32->b",id) then return false end
        end
    end
    return true
end

-- Authored pivots can be far from their physical parts.
local function inRange(p,x,y,z)
    local limit = if p.hidden then LEAVE else ENTER
    for _,b in ipairs(p.volumes) do
        if (b[1]-x)^2 + (b[2]-y)^2 + (b[3]-z)^2 <= limit^2 then return true end
    end
    return false
end

local function attempt(p,ped,interior)
    if not ready(p,interior) then return "stream" end
    -- A neighbouring selection may still be streaming or waiting for its turn.
    -- Recheck with the blocked prop VISIBLE so a real obstacle never blinks.
    if p.blocked then
        -- Only the exporter can check unselected siblings. Switch rules only
        -- once the previous rule and any owned collision have been restored.
        if p.selfHit and p.retry then p.hide,p.retry=p.retry,nil end
        p.selfHit=nil
        local reason = verify(p,ped)
        if reason then return reason end
    end
    if not p.hidden and not syncCollision(p,true) then return "unconfirmed object collision" end
    -- Never leave a new hide in effect across ticks without probing it.
    setHide(p,true)
    return verify(p,ped)
end

function Interior.start(rows, requiresRestart, interior)
    assert(requiresRestart == nil or type(requiresRestart) == "boolean", "InteriorObjRemove invalid restart option")
    assert(interior == nil or (requiresRestart == true and type(interior) == "string" and #interior == 18
        and interior:match("^0x%x+$") and interior:find("[1-9a-fA-F]")), "InteriorObjRemove invalid private variant")
    local points = prepare(rows)
    if #points == 0 then return end
    local enabled, stopped, elapsed, now = true, false, 0.25, 0
    local cursor = 1
    local x, y, z, ped
    local lastReport = ""
    local function defer(p,reason)
        local undone=restore(p)
        if reason=="stream" and undone and not p.blocked then
            p.nextCheck=now+.5
            if not p.waiting then vise.log("[InteriorObjRemove] waiting for collision slot="..p.slot) end
            p.waiting=true
            return
        end
        if not p.blocked then vise.log("[InteriorObjRemove] blocked slot="..p.slot.." "..reason) end
        p.blocked=true
        -- Recover without requiring a room exit. Persistent obstructions get
        -- infrequent visible prechecks, including after a streaming transition.
        local delay=.5
        if reason~="stream" then
            p.retries=math.min(5,(p.retries or 0)+1)
            if p.retries>1 or string.sub(reason,1,8)=="contact " then delay=p.retries end
        end
        p.retryAt=now+delay
    end
    local function report()
        local active, hidden, blocked, pending, unchecked = 0,0,0,0,0
        for _,p in ipairs(points) do
            if p.active then
                active += 1
                if p.blocked then blocked += 1 end
                if p.hidden and not p.blocked then hidden += 1 end
                if not p.hidden and not p.blocked then unchecked += 1 end
            end
            if p.blocked and (p.hidden or p.disabledObject) then pending += 1 end
        end
        if active>0 and unchecked==0 then
            local message=string.format("[InteriorObjRemove] checked=%d hidden=%d blocked=%d restorePending=%d",active,hidden,blocked,pending)
            if message~=lastReport then vise.log(message);lastReport=message end
        elseif active==0 then lastReport="" end
    end
    local function stop(reason)
        stopped = true
        if reason == "shutdown" then return end
        for _,p in ipairs(points) do
            if not restore(p) then vise.log("[InteriorObjRemove] cleanup incomplete slot="..p.slot) end
        end
    end
    vise.on_unload(stop)
    vise.on_tick(function(dt)
        if stopped then return end
        if not requiresRestart and vise.input.just_pressed("I")
            and vise.input.is_down("CTRL") and vise.input.is_down("SHIFT") then
            enabled = not enabled
            elapsed = 0.25
            vise.log(if enabled then "[InteriorObjRemove] enabled" else "[InteriorObjRemove] disabled")
        end
        now += dt
        elapsed += dt
        if not vise.native.available() then return end
        if elapsed >= .25 then
            elapsed = 0
            x, y, z, ped = nil,nil,nil,nil
            if enabled then x,y,z,ped = playerPosition() end
            for _,p in ipairs(points) do
                local nearby = ped ~= nil and inRange(p,x,y,z)
                if not nearby then
                    p.blocked, p.nextCheck, p.waiting, p.selfHit = nil, nil, nil, nil
                    p.retryAt, p.retries = nil, nil
                    if not restore(p) then p.blocked,p.retryAt=true,now+.5 end
                elseif p.blocked then
                    restore(p)
                elseif p.hidden then
                    local ok,disabled=pcall(syncCollision,p,true)
                    if not ok or not disabled then
                        defer(p,"object state changed")
                    end
                end
                p.active=nearby
            end
            report()
        end
        if not ped then return end
        -- Round-robin limits work even if hundreds of placements stream in together.
        local budget = 3
        for _=1,#points do
            local p=points[cursor]
            cursor=cursor%#points+1
            local retry = p.blocked and p.retryAt and now>=p.retryAt and not p.hidden and not p.disabledObject
            if p.active and (retry or (not p.blocked and (not p.nextCheck or now>=p.nextCheck))) then
                p.retryAt=nil
                local ok, reason=pcall(attempt,p,ped,interior)
                if not ok or reason then
                    defer(p,tostring(reason))
                else
                    if p.blocked then vise.log("[InteriorObjRemove] rechecked clear slot="..p.slot) end
                    p.blocked,p.waiting,p.retries=nil,nil,nil
                    p.nextCheck=now+.6
                end
                budget -= #p.volumes
                if budget<=0 then break end
            end
        end
    end)
    return stop
end

return Interior
