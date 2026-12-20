local Debug={}
local destinations={
    {name="outside",depth=5.45,lateral=-5.70,z=3.15,floor=1.807},
    {name="cooler",depth=1.20,lateral=-.52,z=3.10,floor=1.927,turn=math.pi},
    {name="bench",depth=3.21,lateral=.26,z=3.10,floor=1.927},
}

-- A ready player can precede the collision mesh. Probe below the roof at
-- the exact destination and compare with its measured slab elevation.
local function floorReady(host,q,expected)
    local z,normal=buffer.create(4),buffer.create(16)
    local found=host.native.call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD",
        "v3,buf,buf->b",q.x,q.y,q.z,z,normal)
    return found==true and math.abs(buffer.readf32(z,0)-expected)<=.25
end

local function player(host,h)
    local call=host.native.call
    if not host.native.available() or host.gameui.phone.is_open()~=false
        or call("CAMERA::IS_SCREEN_FADED_IN","->b")~=true
        or call("DLC::GET_IS_LOADING_SCREEN_ACTIVE","->b")~=false
        or call("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","->b")~=false then return nil end
    local ped=h.player_ped()
    if not ped or call("ENTITY::IS_ENTITY_DEAD","h->b",ped)~=false
        or call("PED::IS_PED_ON_FOOT","h->b",ped)~=true
        or call("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,true,false,false)~=false then return nil end
    return ped
end

function Debug.start(host,dependencies)
    local job
    local function log(message) host.log("[NightshiftDebug] "..message) end
    local function request(id)
        -- The event callback may be outside the game tick. Only queue an ID.
        if not job and (id==1 or id==2 or id==3) then job={target=destinations[id]} end
    end
    local function tick(dt)
        if not job and host.input.is_down("CTRL") then
            if host.input.just_pressed("1") then request(1)
            elseif host.input.just_pressed("2") then request(2)
            elseif host.input.just_pressed("3") then request(3) end
        end
        if not job then return end
        local dest=job.target
        if not job.h then job.h,job.garage=dependencies() end
        local h=job.h
        local ped=player(host,h)
        if not ped or (job.ped and job.ped~=ped) then
            job=nil
            log("blocked "..dest.name)
            return
        end
        if not job.ped then
            local q=job.garage.point(dest.depth,dest.lateral,dest.z)
            job.ped,job.point,job.wait=ped,q,.25
            job.remaining,job.hits=3,0
            host.native.call("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",q.x,q.y,q.z)
            return
        end
        if not job.moved then
            job.remaining-=dt
            if job.remaining<=0 then
                job=nil
                log("blocked "..dest.name.." | floor unavailable")
                return
            end
        end
        job.wait-=dt
        if job.wait>0 then return end
        local q=job.point
        if not job.moved then
            job.hits=if floorReady(host,q,dest.floor) then job.hits+1 else 0
            if job.hits<2 then
                job.wait=.25
                host.native.call("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",q.x,q.y,q.z)
                return
            end
            job.moved,job.wait=true,1
            if not h.teleport_entity(ped,q.x,q.y,q.z,q.yaw+(dest.turn or 0)) then
                job=nil
                log("failed "..dest.name)
            end
            return
        end
        job=nil
        local ok,x,y,z=h.entity_coords(ped,true)
        if not ok then log("failed to verify "..dest.name) return end
        local landed=(q.x-x)^2+(q.y-y)^2<.75^2 and math.abs(q.z-z)<.65
            and floorReady(host,q,dest.floor)
        log(string.format("%s %s x=%.3f y=%.3f z=%.3f",if landed then "landed" else "missed",dest.name,x,y,z))
    end
    host.events.on("nightshift.debug.goto.v1",request)
    host.on_tick(function(dt)
        local ok,reason=pcall(tick,dt)
        if not ok then
            job=nil
            log("failed "..tostring(reason))
        end
    end)
    log("ready | Ctrl+1 outside, Ctrl+2 cooler, Ctrl+3 bench")
end

return Debug
