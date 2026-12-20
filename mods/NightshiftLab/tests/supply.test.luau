local T=require("vise_test")
local Supply=require("ns_supply")
local Garage=require("ns_garage")
local Flow=require("ns_flow")
local Store=require("ns_store")
local Trade=require("ns_trade")

local function player(point)
    return {x=point.x,y=point.y,z=point.z,ped="actor",foot=true}
end
local function fixture(kits,site)
    local f={gen=1,writes=0,cleanups=0,probes=0,marks=0}
    local ui={}
    function ui.save_get() return f.gen,f.data end
    function ui.save_set(_,gen,blob)
        T.equal(gen,f.gen)
        f.writes+=1
        if f.error then return false end
        f.data=blob
        return true
    end
    local seed={kits=kits,stock=0,quality=0,level=0,site=site or 0,workers=0,batches=0}
    local items={read=function() return {inv=3,count=0} end}
    -- Unavailable wallet and no native event emitter. Supply runs need neither.
    function f.open()
        local store=Trade.new(Store.new(ui,{},seed),items,{on=function() end})
        T.equal(store:sync("actor",0,true),true)
        return store
    end
    f.store=f.open()
    local van={}
    function van:tick(_,ped,point)
        T.equal(ped,"actor")
        f.probes+=1
        f.point=point
        return f.status or "loading",f.vehicle
    end
    function van:cleanup() f.cleanups+=1 end
    f.reads,f.clears=0,0
    local nav={COLORS={OBJECTIVE=1}}
    function nav.add_coord_blip() f.marks+=1 return f.marks end
    function nav.remove_blip(id) T.equal(id,f.marks) f.dest=nil end
    function nav.clear_waypoint() f.clears+=1 f.wp=nil end
    local function navigate(point)
        f.dest=point
        if f.noWaypoint then return false end
        f.wp=table.clone(point)
        return true
    end
    local function readWaypoint()
        f.reads+=1
        if not f.wp then return false end
        return true,f.wp.x,f.wp.y,f.wp.z
    end
    f.run=Supply.new(f.store,van,Supply.marker(nav,navigate,readWaypoint))
    f.p=player(Garage.drive)
    function f.step(request,pending)
        return f.run:update(.25,f.p,request,pending)
    end
    function f.wait(n)
        local last
        for _=1,n do
            local _,msg=f.step()
            last=msg or last
        end
        return last
    end
    function f.start()
        local route,msg=f.step("order")
        T.equal(route,nil)
        assert(f.dest and msg)
        f.site=f.dest
        f.p=player(f.dest)
        f.vehicle=table.clone(f.p)
        f.vehicle.x+=22
        f.vehicle.speed=0
        f.status="parked"
        f.step()
        T.equal(f.point,f.site)
        T.equal(f.dest,f.vehicle)
    end
    function f.drive()
        f.status="driver"
        f.p=player(f.vehicle)
        f.p.foot=false
        f.step()
        T.equal(f.point,nil)
        f.drop=f.dest
        T.equal(f.drop.x,Garage.point(-6,0).x)
        f.p=player(f.drop)
        f.p.foot=false
        f.vehicle=table.clone(f.p)
        f.vehicle.speed=0
    end
    return f
end

T.test("Mia keeps the indoor cooler and outstanding requests separate from supply runs",function()
    local f=fixture(2)
    f.p=player(Garage.points.rack)
    T.equal(f.step("order"),"order")
    f.p=player(Garage.drive)
    T.equal(f.step("order","order"),"order")
    T.equal(f.step("order","upgrade"),nil)
    T.equal(f.step("route"),"route")
    T.equal(f.marks,0)
    f.step("order")
    local site=f.dest
    f.wait(5)
    T.equal(f.probes,0)
    T.equal(f.step("route"),nil)
    T.equal(f.dest,site)
    f.step("order")
    T.equal(f.dest,nil)
    T.equal(f.writes,0)
end)

T.test("first delivered kits survive a reload and make a real workbench batch",function()
    local f=fixture(0)
    f.start()
    f.drive()
    local msg=f.wait(4)
    assert(msg:find("Flux cases",1,true) and msg:find("2 slots free",1,true))
    f.wait(10)
    T.equal(f.writes,1)
    T.equal(f.cleanups,1)
    T.equal(f.clears,1)
    T.equal(f.dest,nil)
    f.gen+=1
    local store=f.open()
    T.equal(store.state.kits,2)
    local flow=Flow.new(store)
    local function press(pos)
        local p=player(pos)
        assert(flow:press(p,flow:update(.1,p)))
    end
    press(Garage.points.rack)
    press(Garage.points.bench)
    for _=1,28 do flow:update(.1,player(Garage.points.bench)) end
    press(Garage.points.bench)
    T.equal(store.state.kits,1)
    T.equal(f.open().state.ready,100)
    T.equal(f.writes,2)
end)

T.test("normal endings clear only the active last supply waypoint",function()
    for _,mode in {"lost","failed","cancel","expired","other","inactive","unmarked","old"} do
        local f=fixture(0)
        f.start()
        local previous=f.wp
        if mode=="unmarked" then f.noWaypoint=true end
        f.drive()
        f.wp=table.clone(f.drop)
        f.wp.z+=30
        f.wp.x+=.6
        if mode=="other" then f.wp.y+=1
        elseif mode=="inactive" then f.wp=nil
        elseif mode=="old" then f.wp=previous end
        if mode=="expired" then f.run:update(900,f.p,nil)
        elseif mode=="cancel" then f.step("order")
        else
            f.status=if mode=="failed" then "failed" else "lost"
            f.step()
        end
        f.wait(2)
        T.equal(f.dest,nil)
        local ours=mode=="lost" or mode=="failed" or mode=="cancel" or mode=="expired"
        T.equal(f.clears,if ours then 1 else 0)
        T.equal(f.reads,if mode=="unmarked" then 0 else 1)
    end
end)

T.test("each leg gets fifteen minutes and the receipt counts the full run",function()
    local f=fixture(0)
    f.step("order")
    f.run:update(900,f.p,nil)
    T.equal(f.dest,nil)
    f.start()
    f.run:update(899,f.p,nil)
    f.drive()
    f.vehicle.speed=5
    f.run:update(898,f.p,nil)
    f.vehicle.speed=0
    local msg=f.wait(4)
    assert(msg and msg:find("Nyx drums delivered in 1799s",1,true))
    T.equal(f.writes,1)
end)

T.test("reboarding the van never renews the return deadline",function()
    local f=fixture(0)
    f.start()
    f.drive()
    f.vehicle.speed=5
    f.run:update(899,f.p,nil)
    f.status="parked"
    f.step()
    f.status="driver"
    f.step()
    f.step("route")
    T.equal(f.dest,f.drop)
    local _,msg=f.step()
    assert(msg and msg:find("expired",1,true))
    T.equal(f.dest,nil)
    T.equal(f.writes,0)
end)

T.test("driver, drop height, distance and a continuous stop are required",function()
    local f=fixture(2)
    f.start()
    f.drive()
    f.vehicle.speed=6
    f.wait(6)
    f.vehicle.speed=0
    f.vehicle.z+=4
    f.wait(6)
    f.vehicle.z-=4
    f.vehicle.x+=7
    f.wait(6)
    f.vehicle.x-=7
    f.wait(3)
    f.status="parked"
    f.wait(6)
    T.equal(f.dest,f.vehicle)
    f.status="driver"
    f.wait(4)
    T.equal(f.writes,0)
    f.step()
    T.equal(f.writes,1)
    T.equal(f.store.state.kits,4)
    f.p=player(f.site)
    f.step()
    f.p=player(f.drop)
    f.wait(8)
    T.equal(f.writes,1)
end)

T.test("a larger warehouse accepts both site loads without partial credits",function()
    local f=fixture(2,1)
    f.start()
    local first=f.site
    f.drive()
    f.wait(4)
    f.start()
    assert(f.site.x~=first.x)
    f.drive()
    local msg=f.wait(4)
    assert(msg:find("Nyx drums",1,true) and msg:find("8/8",1,true))
    T.equal(f.open().state.kits,8)
    f.step("order")
    T.equal(f.dest,nil)
    T.equal(f.writes,2)
end)

T.test("checking the map cannot hide movement, reuse a stop or revive a lost van",function()
    local f=fixture(0)
    f.start()
    f.drive()
    f.wait(3)
    f.vehicle.speed=4
    local request,msg=f.step("route")
    T.equal(request,nil)
    assert(msg:find("Kits 0/4",1,true))
    f.vehicle.speed=0
    f.wait(3)
    T.equal(f.writes,0)
    f.status="lost"
    f.step("route")
    T.equal(f.dest,nil)
    T.equal(f.writes,0)
end)

T.test("never queue after leaving the site or accept a van first driven at the garage",function()
    local f=fixture(0)
    f.step("order")
    f.p=player(f.dest)
    f.step()
    f.p=player(Garage.drive)
    f.step()
    T.equal(f.probes,1)
    T.equal(f.dest,nil)
    f.start()
    f.p=player(Garage.point(-6,0))
    f.vehicle=table.clone(f.p)
    f.vehicle.speed=0
    f.status="driver"
    f.wait(8)
    T.equal(f.dest,nil)
    T.equal(f.writes,0)
end)

T.test("space is rechecked at handoff and a blocked van can unload later",function()
    local f=fixture(2)
    f.start()
    f.drive()
    local changed=table.clone(f.store.state)
    changed.kits=3
    assert(f.store:book(changed,0))
    assert(f.wait(8):find("still loaded",1,true))
    T.equal(f.writes,1)
    T.equal(f.wait(5),nil)
    changed=table.clone(f.store.state)
    changed.site=1
    assert(f.store:book(changed,0))
    f.wait(4)
    T.equal(f.writes,3)
    T.equal(f.open().state.kits,5)
end)

T.test("failed dispatch, lost van and leaving it behind allow a fresh attempt",function()
    local f=fixture(2)
    f.step("order")
    f.p=player(f.dest)
    f.status="failed"
    f.step()
    T.equal(f.dest,nil)
    f.start()
    f.status="lost"
    f.step()
    T.equal(f.dest,nil)
    f.start()
    f.p.x+=300
    f.step()
    T.equal(f.dest,nil)
    T.equal(f.writes,0)
    f.start()
    f.drive()
    f.wait(4)
    T.equal(f.open().state.kits,4)
end)

T.test("save, character and script changes invalidate in-flight cargo",function()
    for _,mode in {"generation","ped","reset","cancel","timeout"} do
        local f=fixture(0)
        f.start()
        f.drive()
        f.wait(3)
        if mode=="generation" then
            f.gen+=1
            assert(f.store:sync("actor",0,true))
        elseif mode=="ped" then f.p.ped="other"
        elseif mode=="reset" then f.run:reset()
        elseif mode=="timeout" then f.run:update(900,f.p,nil)
        else f.step("order") end
        f.wait(8)
        T.equal(f.cleanups,1)
        T.equal(f.writes,0)
        T.equal(f.dest,nil)
        if mode=="generation" or mode=="ped" or mode=="reset" then T.equal(f.reads,0) end
    end
end)

T.test("a changed save at booking and a failed write cannot replay on re-entry",function()
    for _,mode in {"changed","failed"} do
        local f=fixture(0)
        f.start()
        f.drive()
        f.wait(3)
        if mode=="changed" then f.gen+=1 else f.error=true end
        f.step()
        f.error=false
        f.wait(8)
        T.equal(f.writes,if mode=="changed" then 0 else 1)
        T.equal(f.reads,0)
        T.equal(f.open().state.kits,0)
        T.equal(f.dest,nil)
    end
end)
