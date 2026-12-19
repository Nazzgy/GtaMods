local T=require("vise_test")
local Store=require("ns_store")
local Trade=require("ns_trade")
local Flow=require("ns_flow")
local function fixture(count)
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
        return {inv=3,count=f.count,guid=if f.count>0 then string.rep(f.ident,16) else nil}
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
        f.reply(f.ready)
    end
    local function open()
        local store=Store.new(ui,wallet,{kits=2,stock=0,quality=0,site=0,level=0,workers=0,batches=0})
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
