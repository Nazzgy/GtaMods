-- Pocket counts belong to the protagonist. Lab reserves live in the story
-- save and move into the pocket only after a confirmed native transfer.
local Store=require("ns_store")
local Trade={}
Trade.__index=Trade
local function tag(snapshot)
    if not snapshot.guid then return nil end
    return (snapshot.guid:gsub(".",function(c) return string.format("%02x",string.byte(c)) end))
end
local function reconcile(source,items)
    local s=table.clone(source)
    local id=tag(items)
    local common=if id and s.stack==id then math.min(s.stock,items.count) else 0
    s.quality=(if common>0 then math.floor(s.quality*common/s.stock) else 0)+(items.count-common)*70
    s.stock,s.stack=items.count,id
    return s
end

function Trade.new(base,pocket,events,bag)
    local self=setmetatable({base=base,pocket=pocket,events=events,bag=bag,ttl=0},Trade)
    events.on("nightshift.pocket.reply.v1",function(reply)
        if self.requesting then self.reply=reply end
    end)
    return self
end
function Trade:request(n)
    self.requesting=true self.reply=nil
    local ok=pcall(self.events.emit,"nightshift.pocket.v1",n)
    self.requesting=false
    return if ok then self.reply else nil
end
function Trade:takeNotice()
    local text=self.notice self.notice=nil return text
end

function Trade:fail(text)
    self.pending=nil self.ttl=0 self.state=nil self.base.state=nil
    self.notice=text
    return false,text
end
function Trade:restore(tx,message)
    if not self.base:put(tx.old) then return self:fail("Save failed. Load the previous save.") end
    self.pending=nil self.ttl=0
    self.notice=message
    return false,message
end

local function balancedWithdrawal(before,after,units,delta)
    if delta~=0 or units<1 or units>4 or before.stored-(after.stored or 0)~=units then return false end
    local moved=after.quality-before.quality
    if moved<40*units or moved>100*units or before.storedQuality-(after.storedQuality or 0)~=moved then
        return false
    end
    for _,field in ipairs({"kits","site","level","workers","batches","ready","stack"}) do
        if before[field]~=after[field] then return false end
    end
    return true
end

local function receipt(tx,result,cash)
    local change=result.stock-tx.snap.count
    local storage=(result.stored or 0).."/"..Store.capacity(result)
    local text=if tx.labDelta<0 then "Withdrew "..change else
        "Packed "..(change+tx.labDelta)..(if change+tx.labDelta==1 then " Coke Baggie." else " Coke Baggies.")
    text..="  Pocket "..result.stock.."/5"
    if tx.labDelta<0 then text..="  Lab "..storage
    elseif tx.labDelta>0 then text..="  Stored +"..tx.labDelta.." ("..storage..")" end
    if tx.delta<0 then text..="  -$"..(-tx.delta).."  /  Wallet $"..cash end
    return text
end

-- Native world pickups own the Stash Bag and the pickup animation. The
-- script only retires the confirmed batch, never grants a second brick.
function Trade:collected(batch)
    if self.pending or not self.state or not self.state.ready or batch~=self.state.batches then return false end
    local nextState=table.clone(self.state)
    nextState.ready=nil
    return self:book(nextState,0)
end

function Trade:poll(ped,dt)
    local tx=self.pending
    local ok,gen,raw,why=pcall(self.base.ui.save_get,self.base.key)
    if not ok or gen~=tx.gen or raw~=tx.journal or why=="not_read" or ped~=tx.ped then
        return self:fail("Character or save changed. Check the last save before trading.")
    end
    tx.t+=dt
    local now=self.pocket:read(ped)
    -- If a grant was observed and then consumed, restoring the old save
    -- would let the same batch or withdrawal be collected twice.
    if now and (now.inv~=tx.snap.inv or (tx.snap.guid and now.guid~=tx.snap.guid)
        or (now.count~=tx.snap.count and now.count~=tx.next.stock)
        or (tx.seen and (now.count~=tx.next.stock or now.guid~=tx.seen))) then
        return self:fail("Inventory changed unexpectedly. Load the previous save.")
    end
    if now and now.count==tx.next.stock then
        tx.seen=now.guid
        -- Acknowledgement is independent from submission. Wait at least two ticks.
        tx.confirmed+=1
        if tx.confirmed<2 then return true end
        local cash=tx.before
        if tx.delta~=0 then
            local status,amount=self.base.wallet:apply(cash,tx.delta)
            if status~="ok" then return self:fail("Wallet changed. Load your previous save.") end
            cash=amount
        end
        local result=tx.next
        result.stack=tag(now)
        if not self.base:put(self.base.encode(result)) then return self:fail("Save failed. Load your previous save.") end
        self.base.state,self.state,self.snap,self.source=result,result,now,self.base.raw
        self.pending=nil self.ttl=0
        self.notice=receipt(tx,result,cash)
        vise.log("Nightshift | pocket verified "..tx.snap.count.." -> "..now.count..", cash delta "..tx.delta)
        return true
    end
    tx.confirmed=0
    if tx.t<6 then return true end
    if tx.accepted and not tx.seen and now and now.count==tx.snap.count then
        -- No confirmed change. Do not retry on a subsequent tick.
        return self:restore(tx,"Pocket unchanged. Lab inventory restored.")
    end
    return self:fail("Inventory changed unexpectedly. Load the previous save.")
end

function Trade:sync(ped,dt,force)
    if self.pending then return self:poll(ped,dt) end
    local ok,msg=self.base:sync()
    if not ok then self.state=nil return false,msg end
    self.ttl-=dt
    if self.ttl>0 and not force and self.state and self.ped==ped and self.gen==self.base.gen and self.source==self.base.raw then
        return true
    end
    local now,reason=self.pocket:read(ped)
    if not now then self.state=nil return false,reason end
    self.gen,self.source=self.base.gen,self.base.raw
    self.state=reconcile(self.base.state,now)
    self.ped,self.snap,self.ttl=ped,now,.35
    return true
end

function Trade:book(nextState,delta)
    if self.pending or not self.state or not self.base.valid(nextState) then return false,"Inventory busy." end
    if delta>0 then return false,"Only story Fences can buy loot." end
    local previous,inventory=self.state,self.snap.inv
    local owner,gen,raw=self.ped,self.gen,self.source
    if not self:sync(owner,0,true) or self.gen~=gen or self.source~=raw or self.snap.inv~=inventory
        or previous.stock~=self.state.stock or previous.stack~=self.state.stack then
        return false,"Inventory changed. Confirm again."
    end
    local units=nextState.stock-self.state.stock
    local labDelta=(nextState.stored or 0)-(self.state.stored or 0)
    if labDelta<0 and not balancedWithdrawal(self.state,nextState,units,delta) then
        return false,"Check your lab withdrawal."
    end
    -- A stale result must not refill consumed items or charge another wage.
    -- New inventory always comes from a withdrawal, a brick or a fresh kit.
    if labDelta>=0 and (units>0 or labDelta>0) and not (self.state.ready and not nextState.ready)
        and not (nextState.batches==self.state.batches+1 and nextState.kits==self.state.kits-1) then
        return false,"No new batch to collect."
    end
    if units==0 then
        if delta~=0 and self.base.encode(nextState)==self.base.encode(self.state) then
            return false,"This purchase has already been processed."
        end
        local ok,receipt=self.base:book(nextState,delta)
        self.ttl=0
        if ok then self.state=nextState self.source=self.base.raw end
        return ok,receipt
    end
    if units<0 or units>4 or nextState.stock>5 then
        return false,"Check your pocket capacity."
    end
    if self:request(0)~=1 then return false,"Nightshift Pocket unavailable. Check VISE plugins." end
    local cash,reason=self.base.wallet:balance()
    if not cash then return false,reason end
    if cash+delta<0 then return false,"Not enough cash." end
    local before=self.base.encode(self.state)
    local journal=table.concat({"P3",before,self.base.encode(nextState),tostring(cash),tostring(delta)},"|")
    if not self.base:put(journal) then return false,"Save unavailable." end
    local tx={journal=journal,old=before,ped=owner,gen=gen,before=cash,snap=self.snap,next=table.clone(nextState),
        delta=delta,labDelta=labDelta,t=0,confirmed=0}
    self.pending=tx
    local reply=self:request(self.snap.count*10+units)
    if reply==-1 then return self:restore(tx,"Pocket unavailable. Lab inventory restored.") end
    tx.accepted=reply==1
    vise.log("Nightshift | awaiting pocket "..self.snap.count.." -> "..nextState.stock)
    return true,nil
end
return Trade
