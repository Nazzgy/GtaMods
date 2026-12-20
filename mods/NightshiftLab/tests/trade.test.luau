local T=require("vise_test")
local Store=require("ns_store")
local Trade=require("ns_trade")
local Flow=require("ns_flow")
local function fixture(count,stored)
    local f={cash=500,gen=1,count=count,ident="A",requests=0,removals=0,posted=0,ready=1}
    local ui={}
    function ui.save_get() return f.gen,f.data end
    function ui.save_set(_,g,value) if g~=f.gen or f.bad then return false end f.data=value return true end
    local wallet={}
    function wallet:balance() return f.cash end
    function wallet:apply(start,delta)
        T.equal(start,f.cash)
        f.cash+=delta
        f.posted+=1
        return "ok",f.cash
    end
    local items={}
    function items:read(ped)
        if ped~="p" then return nil end
        return {inv=f.inventory or 3,count=f.count,guid=if f.count>0 then string.rep(f.ident,16) else nil}
    end
    local bags={}
    function bags:read(_)
        return {inv=3,character="actor",bag=f.bag,count=f.bricks or 0}
    end
    local events={}
    function events.on(name,cb) f.reply=cb end
    function events.emit(name,n)
        assert(n<71,"Direct Stash Bag injection is disabled")
        if n>0 then
            f.requests+=1
            f.quantity=n%10
            T.equal(math.floor(n/10),f.count)
        end
        f.reply(if n>0 and f.grant then f.grant else f.ready)
    end
    local function open()
        local seed={kits=2,stock=0,quality=0,site=0,level=0,workers=0,batches=0}
        if stored then seed.stored,seed.storedQuality=stored,stored*80 end
        local store=Store.new(ui,wallet,seed)
        return Trade.new(store,items,events,bags)
    end
    local trade=open()
    T.equal(trade:sync("p",0,true),true)
    local function step()
        for _=1,10 do trade:sync("p",.1,true) end
    end
    return f,trade,step,open
end

T.test("Coke Baggie production is confirmed by the new count, not the queue result",function()
    local f,t,step,open=fixture(0)
    local n=table.clone(t.state)
    n.kits=1 n.stock=2 n.quality=200 n.batches=1
    T.equal(t:book(n,0),true)
    T.equal(t:book(n,0),false)
    T.equal(f.requests,1)
    T.equal(f.quantity,2)
    T.equal(t.state.kits,2)
    f.count=2
    step()
    T.equal(t.state.kits,1)
    T.equal(t.state.quality,200)
    T.equal(f.cash,500)
    local again=open()
    again:sync("p",0,true)
    T.equal(again.state.stock,2)
    T.equal(again.state.quality,200)
    f.count=1
    again:sync("p",0,true)
    T.equal(again.state.stock,1)
    T.equal(again.state.quality,100)
    f.ident="B"
    again:sync("p",0,true)
    T.equal(again.state.quality,70)
end)
T.test("custom sales and positive wallet entries are disabled",function()
    local f,t=fixture(3)
    local n=table.clone(t.state)
    T.equal(t:book(n,330),false)
    n.stock,n.quality=2,140
    T.equal(t:book(n,110),false)
    T.equal(f.posted,0)
end)
T.test("a failed grant cannot charge wages or spend a kit",function()
    local f,t,step=fixture(0)
    local n=table.clone(t.state)
    n.kits=1 n.stock=2 n.quality=128 n.batches=1
    T.equal(t:book(n,-45),true)
    for _=1,9 do step() end
    T.equal(t.state.kits,2)
    T.equal(f.requests,1)
    T.equal(f.posted,0)
end)
local function startBrick(f,t)
    local n=table.clone(t.state)
    n.ready=100 n.kits-=1 n.batches+=1
    T.equal(t:book(n,0),true)
end
T.test("only the game collects whole bricks; losing the pickup clears this batch once",function()
    local f,t,step,open=fixture(2)
    startBrick(f,t)
    local n=t.state.batches
    T.equal(t:collected(n+1),false)
    T.equal(t.state.ready,100)
    T.equal(t:collected(n),true)
    T.equal(t:collected(n),false)
    T.equal(t.state.ready,nil)
    T.equal(f.requests,0)
    T.equal(f.posted,0)
    local again=open()
    again:sync("p",0,true)
    T.equal(again.state.ready,nil)
end)
T.test("splitting a brick never grants a second batch on timeout",function()
    local f,t,step=fixture(0)
    startBrick(f,t)
    local n=table.clone(t.state)
    n.ready=nil n.stock=2 n.quality=200
    T.equal(t:book(n,0),true)
    T.equal(t:collected(n.batches),false)
    for _=1,7 do step() end
    T.equal(f.requests,1)
    T.equal(t.state.ready,100)
    T.equal(t.state.kits,1)
end)
T.test("reloading a waiting bench does not mint currency or send a grant",function()
    local f,t,step,open=fixture(1)
    startBrick(f,t)
    local fresh=open()
    fresh:sync("p",0,true)
    T.equal(fresh.state.ready,100)
    T.equal(f.requests,0)
    T.equal(f.posted,0)
end)

local function mixed(t)
    local n=table.clone(t.state)
    n.stock+=1 n.quality+=80
    n.stored=(n.stored or 0)+1 n.storedQuality=(n.storedQuality or 0)+80
    n.kits-=1 n.batches+=1
    return n
end
local function withdraw(t,units)
    local n=table.clone(t.state)
    n.stock+=units n.quality+=units*80
    n.stored-=units n.storedQuality-=units*80
    return n
end
T.test("a mixed crew batch settles pocket, overflow and wages once after two readings",function()
    local f,t,step,open=fixture(4,2)
    local n=mixed(t)
    T.equal(t:book(n,-45),true)
    T.equal(f.quantity,1)
    f.count=5
    T.equal(t:sync("p",.1,true),true)
    T.equal(t.state.stored,2)
    T.equal(f.posted,0)
    T.equal(open():sync("p",0,true),false)
    T.equal(t:book(n,-45),false)
    step()
    T.equal(f.requests,1)
    T.equal(f.posted,1)
    T.equal(f.cash,455)
    T.equal(t:book(n,-45),false)
    T.equal(f.posted,1)
    local receipt=t:takeNotice()
    for _,part in ipairs({"Pocket 5/5","Stored +1","3/8","-$45"}) do
        T.equal(string.find(receipt,part,1,true)~=nil,true)
    end
    T.equal(t:takeNotice(),nil)
    local fresh=open()
    T.equal(fresh:sync("p",0,true),true)
    T.equal(fresh.state.stored,3)
    T.equal(fresh.state.storedQuality,240)
    T.equal(fresh.state.kits,1)
    f.count=2
    fresh:sync("p",0,true)
    T.equal(fresh.state.stock,2)
    T.equal(fresh.state.stored,3)
    T.equal(f.requests,1)
end)
T.test("a declined or unchanged mixed batch keeps original storage, supplies and wages",function()
    for _,reply in ipairs({-1,1}) do
        local f,t,step,open=fixture(4,2)
        f.grant=reply
        T.equal(t:book(mixed(t),-45),reply==1)
        for _=1,7 do step() end
        local fresh=open()
        T.equal(fresh:sync("p",0,true),true)
        T.equal(fresh.state.stored,2)
        T.equal(fresh.state.kits,2)
        T.equal(f.requests,1)
        T.equal(f.posted,0)
    end
end)
T.test("withdrawal moves the same quantity and quality without charging or consuming a batch",function()
    local f,t,step,open=fixture(1,6)
    local n=withdraw(t,4)
    T.equal(t:book(n,0),true)
    T.equal(t:book(n,0),false)
    T.equal(t.state.stored,6)
    T.equal(f.quantity,4)
    f.count=5
    step()
    local receipt=t:takeNotice()
    for _,part in ipairs({"Withdrew 4","Pocket 5/5","Lab 2/8"}) do
        T.equal(string.find(receipt,part,1,true)~=nil,true)
    end
    local fresh=open()
    T.equal(fresh:sync("p",0,true),true)
    T.equal(fresh.state.quality,390)
    T.equal(fresh.state.stored,2)
    T.equal(fresh.state.storedQuality,160)
    T.equal(fresh.state.batches,0)
    f.count=1
    fresh:sync("p",0,true)
    T.equal(fresh:book(n,0),false)
    T.equal(f.requests,1)
    T.equal(f.posted,0)
end)
T.test("reject unbalanced withdrawals and stale inventory before sending a request",function()
    local f,t=fixture(1,6)
    local n=withdraw(t,2)
    T.equal(t:book(n,-45),false)
    for key,value in pairs({stock=4,quality=220,kits=1,ready=100,site=1,batches=1,storedQuality=300}) do
        local changed=table.clone(n)
        changed[key]=value
        T.equal(t:book(changed,0),false)
    end
    n.stock,n.quality=1,70
    T.equal(t:book(n,0),false)
    f.inventory=9
    T.equal(t:book(withdraw(t,2),0),false)
    f.count=2
    T.equal(t:book(withdraw(t,2),0),false)
    T.equal(f.requests,0)
    T.equal(f.data,nil)
end)
T.test("a changed stack or a consumed grant cannot replay a withdrawal",function()
    for _,change in ipairs({"stack","consumed","save","write"}) do
        local f,t,step,open=fixture(1,6)
        T.equal(t:book(withdraw(t,2),0),true)
        f.count=3
        t:sync("p",.1,true)
        if change=="stack" then f.ident="B"
        elseif change=="save" then f.gen+=1
        elseif change=="write" then f.bad=true
        else f.count=1 end
        for _=1,7 do step() end
        T.equal(open():sync("p",0,true),false)
        T.equal(f.requests,1)
        T.equal(f.posted,0)
    end
end)
T.test("an uncertain grant without a confirmed count stays blocked after timeout and reload",function()
    local f,t,step,open=fixture(4,2)
    f.grant=-2
    T.equal(t:book(mixed(t),-45),true)
    for _=1,7 do step() end
    T.equal(t.state,nil)
    T.equal(open():sync("p",0,true),false)
    T.equal(f.requests,1)
    T.equal(f.posted,0)
end)
