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
