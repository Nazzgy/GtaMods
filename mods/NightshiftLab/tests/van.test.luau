local T=require("vise_test")
local Van=require("ns_van")
local site={x=10,y=20,z=2}
local ped,van,other=string.rep("p",16),string.rep("v",16),string.rep("o",16)
local function fixture()
    local s={requests=0,attempts=0,releases=0,returned=0,model="Burrito",speed=0,passengers=0}
    local function call(n,sig,a,b,c,d,e,f)
        if s.fault==n then error("native unavailable") end
        if n=="STREAMING::IS_MODEL_A_VEHICLE" then return a=="burrito"
        elseif n=="STREAMING::REQUEST_MODEL" then s.requests+=1
        elseif n=="STREAMING::HAS_MODEL_LOADED" then return not s.unloaded
        elseif n=="STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED" then s.releases+=1
        elseif n=="PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING" then
            assert(sig=="v3,buf,buf,i32->b" and buffer.len(d)==16 and buffer.len(e)==4 and f==1)
            s.probeX=a
            buffer.writef32(d,0,s.roadX or 20)
            buffer.writef32(d,4,30)
            buffer.writef32(d,8,2)
            buffer.writef32(e,0,.75)
            return true
        elseif n=="MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD" then
            assert(sig=="v3,buf,buf->b" and buffer.len(e)==16)
            buffer.writef32(d,0,2.25)
            return not s.noGround
        elseif n=="PATH::IS_POINT_ON_ROAD" then return not s.offRoad
        elseif n=="VEHICLE::GET_CLOSEST_VEHICLE" then
            assert(sig=="v3,f32,u64,i32->h")
            if s.badLookup then return nil end
            if s.blocked and f==127 and e==s.blocked then return other end
            if s.present and e=="burrito" then return van end
            return ""
        elseif n=="PED::GET_CLOSEST_PED" then return s.crowded==true
        elseif n=="VISE::_CREATE_VEHICLE" then
            assert(sig=="u64,v3,f32->i32" and a=="burrito")
            s.attempts+=1
            s.spawn={b,c,d,e}
            return s.result or 1
        elseif n=="ENTITY::DOES_ENTITY_EXIST" then return s.present and a==van
        elseif n=="ENTITY::GET_ENTITY_MODEL" then return s.model
        elseif n=="ENTITY::GET_ENTITY_COORDS" then
            if a==ped then return s.playerX or 40,30,3 end
            assert(a==van)
            return s.x or 20,30,3
        elseif n=="ENTITY::GET_ENTITY_HEADING" then return s.yaw or .75
        elseif n=="ENTITY::GET_ENTITY_SPEED" then return s.speed
        elseif n=="ENTITY::IS_ENTITY_DEAD" then return s.dead==true
        elseif n=="VEHICLE::IS_VEHICLE_DRIVEABLE" then return not s.wreck
        elseif n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" then
            assert(a==van and b==-1)
            return s.driver or ""
        elseif n=="PED::GET_VEHICLE_PED_IS_USING" then
            assert(a==ped and b==false)
            return s.inCar or ""
        elseif n=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return not s.driver
        elseif n=="VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS" then return s.passengers
        elseif n=="ENTITY::IS_ENTITY_A_MISSION_ENTITY" then return s.mission==true
        elseif n=="ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED" then
            assert(sig=="buf->" and buffer.tostring(a)==van)
            s.returned+=1
        else s.unsafe=n error(n) end
    end
    local function valid(h) return type(h)=="string" and #h==16 end
    return Van.new({native={call=call,handle_valid=valid},mm3_64=function(name)return name end}),s
end
local function parked()
    local v,s=fixture()
    T.equal(v:tick(.25,ped,site),"loading")
    s.present=true
    T.equal(v:tick(.25,ped,nil),"parked")
    return v,s
end

T.test("stream once, retry a busy queue and wait for the requested van",function()
    local v,s=fixture()
    s.unloaded=true
    T.equal(v:tick(.25,ped,site),"loading")
    T.equal(s.attempts,0)
    s.unloaded,s.result=false,0
    T.equal(v:tick(.25,ped,site),"loading")
    T.equal(s.probeX,site.x)
    s.result=1
    for _=1,3 do T.equal(v:tick(.25,ped,site),"loading") end
    assert(s.probeX~=site.x and s.attempts==2 and s.requests==1 and s.releases==0)
    T.equal(s.spawn,{20,30,2.75,.75})
    s.present=true
    T.equal(v:tick(.25,ped,site),"parked")
    v:cleanup()
    v:cleanup()
    assert(s.releases==1 and s.returned==1 and not s.unsafe)
end)

T.test("skip busy roads, bad heights, distant nodes and any existing van",function()
    local v,s=fixture()
    for k,value in {noGround=true,offRoad=true,roadX=92,crowded=true,playerX=21} do
        s[k]=value
        T.equal(v:tick(.25,ped,site),"loading")
        s[k]=nil
    end
    for _,model in {0,"burrito"} do
        s.blocked=model
        T.equal(v:tick(.25,ped,site),"loading")
    end
    s.blocked,s.badLookup=nil,true
    T.equal(v:tick(.25,ped,site),"failed")
    assert(s.attempts==0 and s.releases==1 and s.returned==0)
end)

T.test("refusal, stalled queue, loading timeout and cancellation release the model",function()
    for k,value in {result=-1,unloaded=true,delayed=true,fault="VISE::_CREATE_VEHICLE"} do
        local v,s=fixture()
        s[k]=value
        for _=1,41 do v:tick(.25,ped,site) end
        T.equal(v:tick(.25,ped,site),"failed")
        v:cleanup()
        assert(s.releases==1 and s.attempts<=1 and not s.unsafe)
    end
    local v,s=fixture()
    v:tick(.25,ped,site)
    v:cleanup()
    s.present=true
    T.equal(v:tick(.25,ped,site),"loading")
    assert(s.releases==1 and s.returned==0 and s.attempts==1)
    v:cleanup()
end)

T.test("a nearby unrelated vehicle cannot satisfy an accepted request",function()
    for k,value in {x=21,yaw=2,driver=other,passengers=1,model="Other"} do
        local v,s=fixture()
        v:tick(.25,ped,site)
        s.present,s[k]=true,value
        T.equal(v:tick(.25,ped,site),"failed")
        v:cleanup()
        assert(s.returned==0 and s.releases==1 and not s.unsafe)
    end
end)

T.test("driver seat and player's current vehicle must both match the queued van",function()
    local v,s=parked()
    s.driver,s.inCar=other,van
    T.equal(v:tick(.25,ped,nil),"parked")
    s.driver,s.inCar=ped,other
    T.equal(v:tick(.25,ped,nil),"parked")
    s.inCar,s.x,s.speed=van,82,3
    local state,where=v:tick(.25,ped,nil)
    T.equal(state,"driver")
    T.equal(where,{x=82,y=30,z=3,speed=3})
    v:cleanup()
    assert(s.returned==0 and s.releases==1 and not s.unsafe)
end)

T.test("van loss is final and invalid telemetry cannot count as a stop",function()
    for k,value in {present=false,model="Other",dead=true,wreck=true,x=math.huge,speed=0/0,fault="ENTITY::GET_ENTITY_SPEED"} do
        local v,s=parked()
        s.driver,s.inCar,s[k]=ped,van,value
        T.equal(v:tick(.25,ped,nil),"lost")
        T.equal(v:tick(.25,ped,site),"lost")
        v:cleanup()
        assert(s.attempts==1 and s.returned==0 and not s.unsafe)
    end
end)

T.test("cleanup leaves occupied, repurposed and unverified vehicles alone",function()
    for k,value in {driver=other,passengers=1,mission=true,model="Other",present=false,fault="ENTITY::GET_ENTITY_MODEL"} do
        local v,s=parked()
        s[k]=value
        v:cleanup()
        assert(s.returned==0 and not s.unsafe)
    end
end)
