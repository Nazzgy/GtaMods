local T=require("vise_test")
local Collection=require("ns_collection")
local function setup()
    local store={state={batches=3,ready=92,stock=1},gen=1,pending=false}
    local props={brick={batch=3,consumed=false},shown=true,removed=false}
    local flow={serial=2}
    local offer={action="brick",label="Split",split=2,serial=2}
    local player={ped="test"}
    local events={withdrawals=0,splits=0,goods=0,releases=0}
    local bag={}
    function bag:read() return {count=events.goods,character="a"} end
    function store:collected(batch)
        assert(batch==3)
        events.withdrawals+=1 self.state.ready=nil return true
    end
    function props:available() return self.shown end
    function props:reserveSplit() self.shown=false return true end
    function props:releaseSplit() self.shown=true events.releases+=1 end
    function props:removedForSplit() return self.removed end
    function flow:press(p,o,split)
        assert(p==player and o==offer and split)
        events.splits+=1 store.pending=true return true
    end
    local c=Collection.new(props,store,flow,bag)
    local function step(alt,normal,away)
        c:tick(.2,player,if away then nil else offer,alt,normal)
    end
    return events,props,store,step
end
T.test("native pickup retires exactly one saved brick and never gives a scripted item",function()
    local e,p,s,step=setup()
    step()
    step(true,true)
    e.goods=1
    for _=1,10 do step() end
    T.equal(e.withdrawals,1)
    T.equal(e.splits,0)
    T.equal(s.state.ready,nil)
end)
T.test("an item that disappears before inventory catches up is not reissued",function()
    local e,p,s,step=setup()
    step()
    p.brick.consumed=true
    for _=1,10 do step(false,false,true) end
    T.equal(e.withdrawals,1)
    T.equal(e.splits,0)
end)
T.test("the secondary choice requires confirmed deletion then sends just one request",function()
    local e,p,s,step=setup()
    step() step(true)
    T.equal(e.splits,0)
    p.removed=true
    step() step()
    T.equal(e.splits,1)
    T.equal(e.withdrawals,0)
    s.state.ready=nil s.pending=false
    step()
    T.equal(e.releases,1)
end)
T.test("leaving or lacking pocket space cannot consume a brick",function()
    local e,p,s,step=setup()
    s.state.stock=5
    step() step(true)
    T.equal(p.shown,true)
    s.state.stock=0
    step(true)
    step(false,false,true)
    T.equal(e.splits,0)
    T.equal(p.shown,true)
end)
