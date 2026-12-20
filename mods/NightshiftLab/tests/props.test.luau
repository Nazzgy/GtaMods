local T = require("vise_test")
local Props = require("ns_props")

local stations = require("ns_garage").points
local bench = "prop_am_workbench_metal_01a"
local jar = "prop_am_lsd_apparatus_02a"
local brick = "prop_am_com_drugs_coke_bagged_01a"
local function fake()
    local game = {objects={}, created={}, deleted={}, empty=false}
    function game.add(model,x,y,z)
        game.objects[model] = {x,y,z}
    end
    local function call(name,sig,a,b,c,d,e,f,g)
        if name == "STREAMING::IS_MODEL_VALID" then return a ~= game.invalid end
        if name == "MISC::GET_MODEL_DIMENSIONS" then
            assert(sig=="u64,buf,buf->")
            buffer.writef32(b,8,-0.1)
            buffer.writef32(c,8,if a==bench then 0.8 else 0.23)
            if a==bench and game.loadedBounds then
                buffer.writef32(b,8,-.021)
                buffer.writef32(c,8,1.041)
            end
            return
        end
        if name == "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE" then
            assert(sig=="v3,f32,u64,u64,b->h" and f==0 and type(g)=="boolean")
            if game.fault then error("native unavailable") end
            return if game.objects[e] then e else ""
        end
        if name == "VISE::_CREATE_OBJECT" then
            assert(sig=="u64,v3,b->i32" and e==false)
            if game.busy then return 0 end
            game.created[a]=(game.created[a] or 0)+1
            if not game.empty then
                game.add(a,b,c,d)
                if game.fall and a=="prop_am_lab_beaker_01a" then
                    game.objects[a][3]-=.769
                end
            end
            return 1
        end
        if name == "ENTITY::DOES_ENTITY_EXIST" then return game.objects[a]~=nil end
        if name == "ENTITY::SET_ENTITY_HEADING" then
            -- The 1.0.2.1 lab apparatus can move upward after rotating on a table.
            if a==jar then game.objects[a][3]+=.194 end
            return
        end
        if name == "ENTITY::FREEZE_ENTITY_POSITION" then
            if a==jar then game.fixed=b end
            return
        end
        if name == "ENTITY::SET_ENTITY_COLLISION" then
            assert(sig=="h,b,b,b->")
            if a==jar then game.labCollision=b end
            if a==brick then game.brickCollision=b end
            if a==bench then game.benchCollision=b end
            return
        end
        if name == "ENTITY::SET_ENTITY_COORDS_NO_OFFSET" then
            if a~=jar or game.fixed then game.add(a,b,c,d) end
            return
        end
        if name == "ENTITY::GET_ENTITY_MODEL" then return a end
        if name == "ENTITY::GET_ENTITY_COORDS" then return table.unpack(game.objects[a]) end
        if name == "OBJECT::DELETE_OBJECT" then
            assert(sig=="buf->")
            local model=buffer.tostring(a)
            game.deleted[model]=true
            game.objects[model]=nil
            return
        end
        error(name)
    end
    local p=Props.new({mm3_64=function(s) return s end,native={call=call,handle_valid=function(h)return h~="" end}}, stations)
    function game.advance(near,n)
        for _=1,n do p:tick(0.25,near) end
    end
    return p,game
end

T.test("one workbench holds the apparatus, scale, glass and test tubes",function()
    local p,g=fake()
    g.advance(false,10)
    assert(next(g.created)==nil)
    g.advance(true,50)
    assert(g.objects[bench] and g.objects[jar])
    T.near(g.objects[bench][3],stations.bench.z+.1,0.01)
    T.near(g.objects[jar][3],stations.bench.z+1,0.01)
    assert(g.objects.prop_am_coke_scale_01a and g.objects.prop_am_lab_beaker_01a)
    assert(not g.objects.prop_am_kettle_01a)
    local rack=false
    for name,pos in g.objects do
        assert(g.created[name]==1)
        if pos[1]==stations.rack.x then rack=true end
    end
    assert(rack and not g.objects.prop_am_workbench_wood_02a)
    assert(not g.objects.prop_am_ld_vape_bulkbox_cellerica_01a)
    for _,name in {"prop_am_coke_scale_01a","prop_am_lab_testtubes_01a","prop_am_lab_beaker_01a"} do
        local x,y,z=table.unpack(g.objects[name])
        assert((x-stations.bench.x)^2+(y-stations.bench.y)^2<.85^2)
        T.near(z,stations.bench.z+1,.002)
    end
    p:cleanup()
    p:cleanup()
    assert(next(g.objects)==nil)
end)
T.test("Do not adopt existing props or delete a moved object",function()
    local p,g=fake()
    g.add(bench,stations.bench.x,stations.bench.y,stations.bench.z+.1)
    g.advance(true,12)
    assert(not g.created[bench] and not g.created[jar])
    local other=next(g.created)
    assert(other)
    g.objects[other][1]+=4
    p:cleanup()
    assert(not g.deleted[bench] and not g.deleted[other])
end)
T.test("Reject failed lookups, retry refused queues, avoid duplicate queued props",function()
    local p,g=fake()
    g.fault=true
    g.advance(true,8)
    assert(not next(g.created))
    g.fault=false
    g.busy=true
    g.advance(true,16)
    assert(not next(g.created))
    g.busy=false
    g.empty=true
    g.advance(true,80)
    assert(g.created[bench]==1 and not g.created[jar])
    p:cleanup()
    assert(not next(g.deleted))
end)
T.test("A missing bench cannot leave floating decorations",function()
    local p,g=fake()
    g.invalid=bench
    g.advance(true,20)
    assert(not g.created[bench] and not g.created[jar])
    p:cleanup()
end)

T.test("a delayed package that fell to the lower shelf is returned to the packing surface",function()
    local p,g=fake()
    g.fall=true
    for _=1,18 do p:tick(.2,true,{kits=0,stock=1}) end
    local id="prop_am_lab_beaker_01a"
    local entry=nil
    for _,v in p.items do if v.name==id then entry=v end end
    T.near(g.objects[id][3],entry.z,.005)
    T.equal(g.created[id],1)
    p:cleanup()
    T.equal(g.objects[id],nil)
end)

T.test("streamed tabletop models settle even if the engine applies a delayed upward shift",function()
    local p,g=fake()
    g.advance(true,9)
    local original=g.objects[jar][3]
    g.objects[jar][3]+=.195
    g.advance(true,12)
    T.near(g.objects[jar][3],original,.002)
    T.equal(g.labCollision,false)
    T.equal(g.benchCollision,nil)
    p:cleanup()
    T.equal(g.deleted[jar],true)
end)

T.test("streamed bench rails do not count as part of the working surface",function()
    local p,g=fake()
    g.loadedBounds=true
    for _=1,16 do p:tick(.25,true,{ready=100}) end
    T.near(g.objects[brick][3]-.10,g.objects[bench][3]+.90,.003)
end)
T.test("product and supply props follow the actual inventory",function()
    local p,g=fake()
    for _=1,16 do p:tick(.25,true,{stock=4,kits=1,level=0}) end
    -- GTA treats these as real pickups. A pocket quantity must never mint loot.
    for name in pairs(g.created) do assert(not name:find("prop_am_com_drugs_"),name) end
    assert(g.objects.prop_am_ld_drugs_meth_crate_01a)
    for _=1,12 do p:tick(.25,true,{stock=0,kits=0,level=0}) end
    assert(not g.objects.prop_am_com_drugs_coke_bagged_01a)
    assert(not g.objects.prop_am_com_drugs_coke_bagged_07a)
    assert(not g.objects.prop_am_ld_drugs_meth_crate_01a)
    assert(g.objects.prop_am_coke_scale_01a)
end)

T.test("A ready brick occupies the clear side of the bench until collected",function()
    local p,g=fake()
    local function step(quality)
        for _=1,8 do p:tick(.25,true,{stock=0,kits=1,ready=quality}) end
    end
    step(nil)
    step(0)
    assert(not g.created[brick] and not g.objects.prop_am_lsd_apparatus_01a)
    step(83)
    local obj=g.objects[brick]
    assert(obj and g.created[brick]==1 and g.brickCollision==false)
    local at=stations.bench
    local dx,dy=obj[1]-at.x,obj[2]-at.y
    local x=dx*math.cos(at.yaw)+dy*math.sin(at.yaw)
    local y=-dx*math.sin(at.yaw)+dy*math.cos(at.yaw)
    -- Measured stock package bounds, not the larger non-interactive bale.
    assert(x-.076>0 and x+.072<.85 and math.abs(y)+.135<.35)
    T.near(obj[3],at.z+1,.002)
    obj[3]+=.195
    step(83)
    T.near(g.objects[brick][3],at.z+1,.002)
    step(nil)
    assert(g.deleted[brick] and not g.objects[brick])
    assert(g.objects[jar] and g.objects.prop_am_ld_welcomebox_cellerica_01a)
    assert(g.objects.prop_am_lab_testtubes_01a and g.objects.prop_am_coke_scale_01a)
    step(57)
    assert(g.created[brick]==2)
    p:cleanup()
    assert(not next(g.objects))
end)

T.test("An asynchronously delivered brick is removed if already collected",function()
    local p,g=fake()
    g.advance(true,10)
    g.empty=true
    for _=1,8 do p:tick(.25,true,{ready=60}) end
    assert(g.created[brick]==1)
    for _,item in p.items do
        if item.name==brick then g.add(brick,item.x,item.y,item.z) end
    end
    g.advance(true,5)
    assert(g.deleted[brick] and not g.objects[brick])
    p:cleanup()
end)

T.test("collecting a display cannot farm more world loot from the same batch",function()
    local p,g=fake()
    local function settle(quality,number)
        for _=1,36 do p:tick(.25,true,{stock=5,ready=quality,batches=number}) end
    end
    settle(nil,11)
    for model in pairs(g.created) do
        assert(not model:find("prop_am_com_drugs_"),model)
    end
    settle(93,12)
    T.equal(g.created[brick],1)
    g.objects[brick]=nil
    settle(93,12)
    T.equal(p.brick.consumed,true)
    T.equal(g.created[brick],1)
    settle(nil,12)
    settle(93,13)
    T.equal(g.created[brick],2)
    settle(nil,13)
    T.equal(g.objects[brick],nil)
end)

T.test("only a different save can reuse a collected batch number",function()
    local p,g=fake()
    local s={ready=96,batches=32,stock=2}
    for _=1,12 do p:tick(.2,true,s,1) end
    assert(p:available(32))
    g.objects[brick]=nil
    p:tick(.01,true,s,1)
    T.equal(p.brick.consumed,true)
    p:tick(.1,false)
    for _=1,12 do p:tick(.2,true,s,1) end
    T.equal(g.created[brick],1)
    p:tick(.1,false)
    p:tick(.01,false,s,2)
    T.equal(p.brick.consumed,false)
    for _=1,12 do p:tick(.2,true,s,2) end
    T.equal(g.created[brick],2)
    assert(p:available(32))
end)

T.test("a pending split in another save cannot hide the new save's pickup",function()
    local p,g=fake()
    local s={ready=96,batches=32,stock=2}
    for _=1,12 do p:tick(.2,true,s,1) end
    assert(p:reserveSplit(32))
    for _=1,12 do p:tick(.2,true,s,2) end
    T.equal(g.created[brick],2)
    assert(p:available(32))
    assert(not p:removedForSplit())
end)

T.test("splitting must remove the real pickup before a pocket grant",function()
    local p,g=fake()
    local s={ready=96,batches=32,stock=2}
    for _=1,12 do p:tick(.2,true,s) end
    assert(p:available(32))
    T.equal(p:reserveSplit(33),false)
    T.equal(p:reserveSplit(32),true)
    T.equal(p:available(32),false)
    T.equal(g.objects[brick],nil)
    for _=1,20 do p:tick(.2,true,s) end
    T.equal(g.created[brick],1)
    T.equal(p.brick.consumed,false)
    p:releaseSplit()
    for _=1,12 do p:tick(.2,true,s) end
    T.equal(g.created[brick],2)
    T.equal(p:available(32),true)
end)
