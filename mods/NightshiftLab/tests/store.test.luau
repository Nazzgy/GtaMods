local T=require("vise_test")
local Store=require("ns_store")
local function fixture()
    local f={gen=1,cash=300,writes=0,mode="ok"}
    local ui={}
    function ui.save_get(_) return f.gen,f.payload,f.reason end
    function ui.save_set(_,gen,text)
        if gen~=f.gen or f.fail or (f.failCommit and f.writes>0) then return false end
        f.payload=text
        return true
    end
    local wallet={}
    function wallet:balance() return f.cash end
    function wallet:apply(before,delta)
        T.equal(before,f.cash)
        T.equal(string.sub(f.payload,1,1),"P")
        if f.mode=="rejected" then return f.mode,"rejected" end
        f.cash+=delta
        f.writes+=1
        return f.mode,f.cash
    end
    local function open()
        return Store.new(ui,wallet,{kits=0,stock=4,quality=380,site=0,level=0,workers=0,batches=2})
    end
    return f,open(),open
end

T.test("save generations isolate inventories, legacy cash never imported",function()
    local f,store,open=fixture()
    T.equal(store:sync(),true)
    local s=table.clone(store.state)
    T.equal(s.stock,4)
    T.equal(s.cash,nil)
    s.stock,s.quality=0,0
    local booked,balance=store:book(s,621)
    T.equal(booked,true)
    T.equal(balance,921)
    T.equal(f.cash,921)
    local fresh=open()
    T.equal(fresh:sync(),true)
    T.equal(fresh.state.stock,0)
    f.gen+=1
    f.payload=nil
    T.equal(store:book(s,621),false)
    T.equal(f.writes,1)
    T.equal(store:sync(),true)
    T.equal(store.state.stock,4)
    f.reason="not_read"
    T.equal(store:sync(),false)
end)
T.test("rejected funds restore the previous stock, storage failure blocks cash",function()
    local f,store=fixture()
    store:sync()
    local s=table.clone(store.state)
    s.kits=1
    f.mode="rejected"
    T.equal(store:book(s,-80),false)
    T.equal(store.state.kits,0)
    T.equal(store:sync(),true)
    f.mode="ok"
    f.fail=true
    T.equal(store:book(s,-80),false)
    T.equal(f.writes,0)
end)
T.test("unconfirmed and interrupted payments never repeat on restart",function()
    for _,mode in {"uncertain","failure"} do
        local f,store,open=fixture()
        store:sync()
        local s=table.clone(store.state)
        s.kits=1
        if mode=="failure" then f.failCommit=true else f.mode=mode end
        T.equal(store:book(s,-80),false)
        T.equal(store:book(s,-80),false)
        T.equal(open():sync(),false)
        T.equal(f.writes,1)
    end
end)
T.test("malformed saves fail closed",function()
    local f,store=fixture()
    f.payload="N2,10000,0,0,0,0,0,0"
    T.equal(store:sync(),false)
    T.equal(f.writes,0)
end)

local stack=string.rep("ab",16)
T.test("N2 through N4 keep pocket metadata and never turn it into lab stock",function()
    for _,row in {
        {"N2,0,8,560,0,0,0,2"},
        {"N3,0,4,380,0,0,0,2,"..stack,stack},
        {"N4,0,0,0,0,0,0,2,-,90",nil,90},
        {"N4,0,4,380,0,0,0,2,"..stack..",100",stack,100},
    } do
        local f,store,open=fixture()
        f.payload=row[1]
        T.equal(store:sync(),true)
        T.equal(f.payload,row[1])
        T.equal(store.state.stored,0)
        T.equal(store.state.storedQuality,0)
        T.equal(store.state.stack,row[2])
        T.equal(store.state.ready,row[3])
        local before=table.clone(store.state)
        T.equal(store:book(before,0),true)
        T.equal(f.payload:sub(1,3),"N5,")
        local loaded=open()
        T.equal(loaded:sync(),true)
        for key,value in pairs(before) do T.equal(loaded.state[key],value) end
        T.equal(f.writes,0)
    end
end)

T.test("lab capacity and quality survive a reload and stay in the selected save",function()
    local f,store,open=fixture()
    T.equal(store:sync(),true)
    T.equal(store.state.stored,0)
    T.equal(store.state.storedQuality,0)
    for site=0,2 do
        local s=table.clone(store.state)
        s.site=site
        T.equal(Store.capacity(s),8+8*site)
        s.stored=Store.capacity(s)
        s.storedQuality=s.stored*(40+30*site)
        s.ready,s.stack=88,stack
        T.equal(store:book(s,0),true)
        local loaded=open()
        T.equal(loaded:sync(),true)
        for key,value in pairs(s) do T.equal(loaded.state[key],value) end
        s=table.clone(loaded.state)
        s.stored+=1
        s.storedQuality+=70
        T.equal(loaded:book(s,-80),false)
    end
    local payload=f.payload
    f.gen,f.payload=2,nil
    T.equal(store:book(table.clone(store.state),-80),false)
    T.equal(store:sync(),true)
    T.equal(store.state.stored,0)
    T.equal(store.state.storedQuality,0)
    f.gen,f.payload=3,payload
    T.equal(store:sync(),true)
    T.equal(store.state.stored,24)
    T.equal(store.state.storedQuality,2400)
    T.equal(f.writes,0)
end)

T.test("invalid storage never changes inventory or wallet",function()
    local f,store=fixture()
    T.equal(store:sync(),true)
    for _,pair in {{-1,0},{1.5,90},{0,1},{1,39},{2,201},{1,50.5},{"1",60},{1,false},{nil,100},{1,nil}} do
        local s=table.clone(store.state)
        s.stored,s.storedQuality=pair[1],pair[2]
        T.equal(store:book(s,-80),false)
    end
    T.equal(f.payload,nil)
    T.equal(f.writes,0)
end)

T.test("truncated and noncanonical saves cannot discard storage or a ready brick",function()
    local f,store=fixture()
    local base="N5,0,0,0,0,0,0,1,"
    for _,payload in {
        base.."-,-",base.."-,-,1",base.."-,-,1,",base.."-,-,1,80,0",
        base.."-,-,00,0",base.."-,-,9,630",base.."-,-,x,0",base.."-,-,1,101",
        base.."invalid,-,0,0",base.."-,invalid,0,0","N4,0,0,0,0,0,0,1,-,-",
    } do
        f.payload=payload
        T.equal(store:sync(),false)
        T.equal(store.state,nil)
        T.equal(f.payload,payload)
    end
end)
