local T=require("vise_test")
local Flow=require("ns_flow")
local function setup()
    local store={state={kits=2,stock=0,quality=0,level=0,site=0,workers=0,batches=0},money=10000,writes=0,gen=1}
    function store:book(s,d)
        if self.money+d<0 then return false,"cash" end
        self.money+=d
        self.writes+=1
        self.state=s
        return true,self.money
    end
    local f=Flow.new(store)
    local function at(station)
        local pos=if station=="pack" then require("ns_garage").point(3.64,-1.26) else table.clone(Flow.points[station])
        pos.ped="one"
        pos.foot=true
        return pos
    end
    local function tap(pos,action)
        local offer=f:update(0.1,pos,action)
        if not offer then error("missing offer") end
        return f:press(pos,offer)
    end
    return f,store,at,tap
end

T.test("English station directions and timed cue match the physical route",function()
    local f,_,at,tap=setup()
    local function expect(text,part) T.equal(string.find(text,part,1,true)~=nil,true) end
    f:update(0.1,at("rack"),"order")
    expect(f:takeNotice(),"supply cooler")
    f:update(0.1,at("rack"),"order")
    tap(at("rack"))
    expect(f:takeNotice(),"workbench")
    tap(at("bench"))
    for _=1,28 do f:update(0.1,at("bench")) end
    expect(f:takeNotice(),"NOW!")
    expect(f:offer(at("bench")).label,"NOW!")
    tap(at("bench"))
    expect(f:takeNotice(),"brick")
end)

T.test("no work from street, wrong floor, car or stale interaction",function()
    local f,s,at,tap=setup()
    local p=at("rack")
    local offer=f:update(0,p)
    T.equal(offer.action,"take")
    for _,v in {{"x",9000},{"z",p.z+3.1},{"foot",false},{"ped","two"}} do
        local far=at("rack")
        far[v[1]]=v[2]
        T.equal(f:press(far,offer),false)
    end
    T.equal(s.writes,0)
    tap(p)
    T.equal(f.phase,"carry")
    local nextPos=at("bench")
    nextPos.z+=3.1
    f:update(0.1,nextPos)
    T.equal(f.phase,"idle")
    T.equal(s.state.kits,2)
end)
T.test("one finished brick on the bench can be split exactly once",function()
    local f,s,at,tap=setup()
    tap(at("rack"))
    T.equal(f:update(0.1,at("pack")),nil)
    tap(at("bench"))
    for _=1,28 do f:update(0.1,at("bench")) end
    tap(at("bench"))
    T.equal(s.state.ready,100)
    T.equal(s.state.kits,1)
    f:reset()
    local offer=f:update(.1,at("bench"))
    T.equal(offer.action,"brick")
    T.equal(offer.split,2)
    T.equal(f:press(at("pack"),offer,true),false)
    T.equal(f:press(at("bench"),offer,true),true)
    T.equal(f:press(at("bench"),offer,true),false)
    T.equal(s.state.stock,2)
    T.equal(s.state.kits,1)
    T.equal(s.state.quality,200)
    T.equal(s.state.ready,nil)
    T.equal(s.money,10000)
    T.equal(f:update(.1,at("pack"),"sale"),nil)
end)
T.test("whole brick remains available with a full pocket or no bag",function()
    local f,s,at,tap=setup()
    s.state.stock=5 s.state.quality=350
    tap(at("rack"))
    tap(at("bench"))
    for _=1,28 do f:update(.1,at("bench")) end
    tap(at("bench"))
    local offer=f:update(.1,at("bench"))
    T.equal(f:press(at("bench"),offer,true),false)
    T.equal(s.state.ready,100)
    function s:whole() return false,"No bag" end
    offer=f:update(.1,at("bench"))
    T.equal(f:press(at("bench"),offer),false)
    T.equal(s.state.ready,100)
    T.equal(s.state.stock,5)
    T.equal(s.money,10000)
end)
T.test("phone never spends remotely, current character must confirm",function()
    local f,s,at,tap=setup()
    local far=at("rack")
    far.x+=600
    T.equal(f:update(0.1,far,"order"),nil)
    T.equal(s.writes,0)
    local offer=f:update(0.1,at("rack"))
    T.equal(offer.action,"order")
    local other=at("rack")
    other.ped="two"
    T.equal(f:press(other,offer),false)
    f:update(0.1,other)
    T.equal(f:update(0.1,at("rack")).action,"take")
    tap(at("rack"),"order")
    T.equal(s.money,9920)
    T.equal(s.state.kits,3)
end)

T.test("a ready brick has explicit guidance instead of the unfinished batch message",function()
    local f,s,at=setup()
    s.state.ready=95
    f:update(.1,at("bench"),"order")
    assert(f:takeNotice():find("brick is ready",1,true))
    T.equal(s.writes,0)
    T.equal(f:offer(at("bench")).action,"brick")
end)
T.test("losing sight of the bench aborts, bad timing affects quality",function()
    local f,s,at,tap=setup()
    tap(at("rack"))
    tap(at("bench"))
    f:update(0.1,at("rack"))
    T.equal(f.phase,"idle")
    T.equal(s.writes,0)
    tap(at("rack"))
    tap(at("bench"))
    for _=1,60 do f:update(0.1,at("bench")) end
    tap(at("bench"))
    local offer=f:update(.1,at("bench"))
    T.equal(offer.split,1)
    T.equal(f:press(at("bench"),offer,true),true)
    T.equal(s.state.stock,1)
end)
T.test("staff requires confirmed expansion, shift stops on change of character",function()
    local f,s,at,tap=setup()
    tap(at("bench"),"move")
    tap(at("bench"),"hire")
    tap(at("bench"),"shift")
    T.equal(s.state.workers,1)
    for _=1,601 do f:update(0.1,at("bench")) end
    T.equal(s.state.stock,2)
    T.equal(s.money,10000-900-550-45)
    local other=at("bench")
    other.ped="other"
    for _=1,601 do f:update(0.1,other) end
    T.equal(s.state.stock,2)
end)
