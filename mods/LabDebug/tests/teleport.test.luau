local T=require("vise_test")
local Debug=require("lab_debug")
local Garage=require("ns_garage")

local function setup()
    local f={ped="test",foot=true,dead=false,vehicle=false,switch=false,phone=false,
        moves=0,loads=0,requests=0,ctrl=false,visible=true,screen=false,probes=0}
    local host={gameui={phone={is_open=function() return f.phone end}},native={},events={},input={}}
    function host.on_tick(fn) f.tick=fn end
    function host.on_unload(fn) f.unload=fn end
    function host.events.on(key,fn)
        T.equal(key,"nightshift.debug.goto.v1")
        f.request=fn
    end
    function host.input.is_down(key) return key=="CTRL" and f.ctrl end
    function host.input.just_pressed(key) return f.key==key end
    function host.log(line) f.log=line end
    function host.native.available() return not f.loading end
    function host.native.call(name,sig,ped,y,z,out,normal)
        if name=="CAMERA::IS_SCREEN_FADED_IN" then return f.visible end
        if name=="DLC::GET_IS_LOADING_SCREEN_ACTIVE" then return f.screen end
        if name=="STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS" then return f.switch end
        if name=="STREAMING::SET_FOCUS_POS_AND_VEL" then f.focus=true return end
        if name=="STREAMING::CLEAR_FOCUS" then f.focus=false return end
        if name=="STREAMING::REQUEST_COLLISION_AT_COORD" then
            f.requests+=1
            f.q={x=ped,y=y,z=z}
            return
        end
        if name=="MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD" then
            assert(sig=="v3,buf,buf->b" and buffer.len(out)==4 and buffer.len(normal)==16)
            assert(f.q.x==ped and f.q.y==y and f.q.z==z)
            f.probes+=1
            if f.noFloor then return false end
            buffer.writef32(out,0,f.floor or (if z==3.15 then 1.807 else 1.927))
            return true
        end
        assert(ped==f.ped)
        if name=="ENTITY::IS_ENTITY_DEAD" then return f.dead end
        if name=="PED::IS_PED_ON_FOOT" then return f.foot end
        if name=="PED::IS_PED_IN_ANY_VEHICLE" then return f.vehicle end
        error(name)
    end
    local h={}
    function h.is_load_scene_active() return f.busy end
    function h.load_scene_start_sphere() f.scene=true return true end
    function h.load_scene_stop() f.scene=false end
    function h.player_ped() return f.ped end
    function h.teleport_entity(ped,x,y,z,yaw)
        assert(ped==f.ped)
        assert(x==f.q.x and y==f.q.y and z==f.q.z)
        f.moves+=1
        f.x,f.y,f.z,f.yaw=x,y,z,yaw
        return true
    end
    function h.entity_coords()
        if f.far and f.moves==0 then return true,-2951,-1702,2.75 end
        return true,f.x,f.y,f.z
    end
    Debug.start(host,function()
        f.loads+=1
        if f.missing then error("missing garage") end
        return h,Garage
    end)
    function f.advance()
        for _=1,20 do f.tick(.1) end
    end
    return f
end

T.test("no automatic moves and only four numeric debug destinations",function()
    local f=setup()
    f.key="1"
    f.advance()
    for _,value in {0,5,1.5,"2",true} do f.request(value) f.advance() end
    T.equal(f.loads,0)
    T.equal(f.moves,0)
end)

T.test("Tyrone shortcut lands on the upper walkway and rejects the street below",function()
    local f=setup()
    f.floor=6.017
    f.ctrl,f.key=true,"4"
    f.tick(.1)
    f.key=nil
    f.advance()
    T.equal(f.moves,1)
    T.near(f.x,-815.63,.01)
    T.near(f.y,1418.31,.01)
    T.near(f.z,7.15,.01)
    T.near(f.yaw,5.566,.001)
    T.equal(Garage.inside(f),false)
    local low=setup()
    low.floor=2.76
    low.request(4)
    low.advance()
    low.advance()
    T.equal(low.moves,0)
    assert(low.log:find("floor unavailable"))
end)

T.test("stream a distant walkway only for this request and release focus on cancellation",function()
    for _,mode in {"success","switch","timeout","unload","busy"} do
        local f=setup()
        f.far=true
        f.floor=6.017
        f.busy=mode=="busy"
        f.request(4)
        f.tick(.1)
        if f.busy then
            assert(not f.scene and not f.focus)
        else
            assert(f.scene and f.focus)
        end
        if mode=="switch" then f.switch=true end
        if mode=="timeout" then f.noFloor=true end
        if mode=="unload" then f.unload("removed") end
        for _=1,7 do f.advance() end
        assert(not f.scene and not f.focus)
        T.equal(f.moves,if mode=="success" then 1 else 0)
    end
end)

T.test("Ctrl shortcuts queue the requested approach, cooler and workbench",function()
    for id,expected in {{5.45,-5.7,3.15,.219},{1.20,-.52,3.10,.219+math.pi},{3.21,.26,3.10,.219}} do
        local f=setup()
        f.ctrl,f.key=true,tostring(id)
        f.tick(.1)
        f.key=nil
        T.equal(f.requests,1)
        T.equal(f.moves,0)
        f.request(1)
        f.advance()
        T.equal(f.moves,1)
        assert(f.probes>=2)
        local depth,lateral=Garage.localCoords(f)
        T.near(depth,expected[1],.001)
        T.near(lateral,expected[2],.001)
        T.equal(f.z,expected[3])
        T.near(f.yaw,expected[4],.001)
        T.equal(Garage.inside(f),id~=1)
        if id~=1 then
            local station=if id==2 then Garage.points.rack else Garage.points.bench
            assert((station.x-f.x)^2+(station.y-f.y)^2<=Garage.reach^2)
        end
        assert(f.log:find("landed"))
    end
end)

T.test("a change of actor or unsafe state cancels the queued move permanently",function()
    for field,value in {ped="other",switch=true,dead=true,vehicle=true,foot=false,phone=true,visible=false,screen=true} do
        local f=setup()
        f.request(2)
        f.tick(.1)
        local before=f[field]
        f[field]=value
        f.tick(.1)
        f[field]=before
        f.advance()
        T.equal(f.moves,0)
        assert(f.log:find("blocked"))
    end
end)

T.test("loading and a faded screen reject the request before streaming",function()
    local f=setup()
    f.screen=true
    f.request(1)
    f.tick(.1)
    f.screen=false
    f.visible=false
    f.request(2)
    f.tick(.1)
    f.visible=true
    f.advance()
    T.equal(f.requests,0)
    T.equal(f.moves,0)
end)

T.test("missing or wrong destination floor expires without a delayed move",function()
    for _,height in {false,0,2.4,6.0} do
        local f=setup()
        f.noFloor=height==false
        f.floor=height
        f.request(1)
        f.advance()
        f.advance()
        f.floor=nil
        f.noFloor=false
        f.advance()
        T.equal(f.moves,0)
        assert(f.log:find("blocked outside"))
    end
end)

T.test("a stale floor hit cannot count towards consecutive readings",function()
    local f=setup()
    f.request(2)
    f.tick(.1)
    f.tick(.25)
    T.equal(f.probes,1)
    f.noFloor=true
    f.tick(.25)
    f.noFloor=false
    f.tick(.25)
    T.equal(f.moves,0)
    f.tick(.25)
    T.equal(f.moves,1)
    f.noFloor=true
    f.advance()
    assert(f.log:find("missed cooler"))
    T.equal(f.moves,1)
end)

T.test("a blocked request never fires after closing the phone or loading the lab",function()
    local f=setup()
    f.phone=true
    f.request(3)
    f.tick(.1)
    f.phone=false
    f.advance()
    T.equal(f.moves,0)
    f.missing=true
    f.request(3)
    f.tick(.1)
    f.missing=false
    f.advance()
    T.equal(f.moves,0)
end)

T.test("requests made without a live player expire on the first tick",function()
    local f=setup()
    f.loading=true
    f.request(1)
    f.tick(.1)
    f.loading=false
    f.ped=nil
    f.request(2)
    f.tick(.1)
    f.ped="other"
    f.advance()
    T.equal(f.requests,0)
    T.equal(f.moves,0)
end)

T.test("read back the actual position after one move without retrying a miss",function()
    local f=setup()
    f.request(1)
    for _=1,7 do f.tick(.1) end
    T.equal(f.moves,1)
    f.z+=3
    f.advance()
    assert(f.log:find("missed outside"))
    T.equal(f.moves,1)
end)
