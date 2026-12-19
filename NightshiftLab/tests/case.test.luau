local T=require("vise_test")
local Case=require("ns_case")
local ped=string.rep("p",16)
local box=string.rep("b",16)
local function fixture()
    local s={speed=0,hand={10.32,20,2},yaw=0,spawned=0,removed=0,moved=0}
    local function call(n,sig,a,b,c,d,e)
        if n=="PED::GET_PED_BONE_INDEX" then
            assert(a==ped and b==-1 and sig=="h,i32->i32")
            return 371
        elseif n=="ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE" then
            assert(a==ped and b==371 and sig=="h,i32->v3")
            return table.unpack(s.hand)
        elseif n=="ENTITY::GET_ENTITY_SPEED" then return s.speed
        elseif n=="ENTITY::GET_ENTITY_HEADING" then return s.yaw
        elseif n=="ENTITY::GET_ENTITY_COORDS" then
            if a==ped then return 10,20,2.2 end
            return table.unpack(s.pos)
        elseif n=="STREAMING::IS_MODEL_VALID" then return true
        elseif n=="OBJECT::GET_CLOSEST_OBJECT_OF_TYPE" then
            if s.bad then error("lookup unavailable") end
            return if s.pos then box else ""
        elseif n=="VISE::_CREATE_OBJECT" then
            s.spawned+=1
            s.queued={b,c,d}
            return 1
        elseif n=="ENTITY::DOES_ENTITY_EXIST" then return s.pos~=nil
        elseif n=="ENTITY::GET_ENTITY_MODEL" then return s.other or "case"
        elseif n=="OBJECT::DELETE_OBJECT" then
            assert(buffer.tostring(a)==box)
            s.removed+=1
            s.pos=nil
            return
        end
        if a~=box then s.unsafe=true error(n) end
        if n=="ENTITY::SET_ENTITY_COLLISION" then s.nonblocking=b==false
        elseif n=="ENTITY::FREEZE_ENTITY_POSITION" then s.fixed=b
        elseif n=="ENTITY::SET_ENTITY_HEADING" then s.angle=b
        elseif n=="ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then
            assert(s.nonblocking and s.fixed)
            s.pos={b,c,d}
            s.moved+=1
        else s.unsafe=true error(n) end
    end
    return Case.new({native={call=call,handle_valid=function(h)return h==box or h==ped end},
        joaat=function(name) assert(name=="ph_r_hand") return 4294967295 end,
        mm3_64=function(name) assert(name=="prop_am_fishing_tacklebox_01a") return "case" end}),s
end
T.test("one handheld case follows the right palm without touching player physics",function()
    local m,s=fixture()
    for _=1,4 do m:tick(.1,ped,"carry") end
    T.equal(s.spawned,0)
    m:tick(.1,ped,"carry")
    T.equal(s.spawned,1)
    s.pos=s.queued
    m:tick(.1,ped,"carry")
    assert(s.moved==1 and math.abs(s.pos[3]-1.782)<.01 and math.abs(s.angle-math.pi/2)<.01)
    s.yaw=math.pi/2
    s.hand={10,20.33,2.04}
    m:tick(.1,ped,"carry")
    assert(s.moved==2 and math.abs(s.pos[2]-20.355)<.01 and math.abs(s.angle-math.pi)<.01)
    m:tick(.1,ped,"cook")
    m:cleanup("reload")
    assert(not s.unsafe and s.removed==1 and s.spawned==1)
end)
T.test("walking shows the case promptly, late arrival after cancellation is cleared",function()
    local m,s=fixture()
    s.speed=1
    m:tick(.01,ped,"carry")
    T.equal(s.spawned,1)
    for _=1,100 do m:tick(.2,ped,"carry") end
    m:tick(.1,nil,"idle")
    s.pos=s.queued
    m:tick(.1,nil,"idle")
    assert(s.removed==1 and s.moved==0 and s.spawned==1)
end)
T.test("uncertain or occupied spawn and foreign objects are never commandeered",function()
    local m,s=fixture()
    s.speed=1
    s.bad=true
    m:tick(.01,ped,"carry")
    s.bad=false
    s.pos={10,20,2}
    m:tick(.1,ped,"carry")
    T.equal(s.spawned,0)
    s.pos=nil
    m:tick(.1,ped,"carry")
    T.equal(s.spawned,1)
    s.pos={s.queued[1]+.3,s.queued[2],s.queued[3]}
    m:tick(.1,ped,"carry")
    s.pos=s.queued
    s.other="unrelated"
    m:cleanup("reload")
    assert(s.removed==0 and s.moved==0)
end)
T.test("unload handles a just-arrived request and never duplicates",function()
    local m,s=fixture()
    s.speed=1
    m:tick(.01,ped,"carry")
    s.pos=s.queued
    m:cleanup("reload")
    m:cleanup("reload")
    m:tick(.01,ped,"carry")
    assert(s.removed==1 and s.spawned==1 and s.moved==0)
end)
T.test("switching character cancels the old request before any handoff",function()
    local m,s=fixture()
    s.speed=1
    m:tick(.01,ped,"carry")
    local other=string.rep("j",16)
    m:tick(.01,other,"carry")
    s.pos=s.queued
    m:tick(.01,other,"carry")
    assert(s.removed==1 and s.moved==0 and s.spawned==1)
end)
T.test("loss of actor immediately clears the moving prop; reused handles remain safe",function()
    for _,reused in {true,false} do
        local m,s=fixture()
        s.speed=1
        m:tick(.01,ped,"carry")
        s.pos=s.queued
        m:tick(.01,ped,"carry")
        if reused then s.other="replacement" end
        m:tick(.01,nil,"idle")
        T.equal(s.removed,if reused then 0 else 1)
        T.equal(s.moved,1)
        assert(not s.unsafe)
    end
end)
