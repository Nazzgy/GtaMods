-- Storage and wallet writes run on the game thread, never at module load.
local Store={}
Store.__index=Store
local KEY="NightshiftLab.2"
local fields={"kits","stock","quality","site","level","workers","batches"}

function Store.capacity(s)
    return 8+8*s.site
end

function Store.kitCapacity(s)
    return 4*2^s.site
end

local function validStorage(s)
    local count,quality=s.stored,s.storedQuality
    if count==nil and quality==nil then return true end -- Original seed format.
    return type(count)=="number" and count%1==0 and count>=0 and count<=Store.capacity(s)
        and type(quality)=="number" and quality%1==0 and quality>=40*count and quality<=100*count
end

local function valid(s)
    if type(s)~="table" then return false end
    for _,key in fields do
        local n=s[key]
        if type(n)~="number" or n%1~=0 or n<0 or n>100000000 then return false end
    end
    return (s.ready==nil or (type(s.ready)=="number" and s.ready%1==0 and s.ready>=40 and s.ready<=100))
        and (s.stack==nil or (type(s.stack)=="string" and #s.stack==32 and not s.stack:find("[^0-9a-f]")))
        and s.site<=2 and s.level<=math.min(2,s.site+1) and s.workers<=s.site
        and s.kits<=Store.kitCapacity(s) and s.stock<=8+8*s.site and validStorage(s)
        and s.quality>=40*s.stock and s.quality<=100*s.stock
end

-- Old saves still need a canonical byte comparison. All new writes use N5,
-- with fixed slots for the pocket GUID, ready brick and both storage totals.
local function serialize(s,legacy)
    local version="N5"
    if legacy then version=if s.ready then "N4" elseif s.stack then "N3" else "N2" end
    local values={version}
    for _,key in fields do table.insert(values,tostring(s[key])) end
    if version~="N2" then table.insert(values,s.stack or "-") end
    if version=="N4" or version=="N5" then table.insert(values,tostring(s.ready or "-")) end
    if not legacy then
        table.insert(values,tostring(s.stored or 0))
        table.insert(values,tostring(s.storedQuality or 0))
    end
    return table.concat(values,",")
end

local function encode(s)
    return serialize(s,false)
end

local function decode(blob)
    if type(blob)~="string" then return nil end
    local items=string.split(blob,",")
    local version=items[1]
    if not ((version=="N2" and #items==#fields+1) or (version=="N3" and #items==#fields+2)
        or (version=="N4" and #items==#fields+3) or (version=="N5" and #items==#fields+5)) then return nil end
    -- Old stock is pocket metadata only. Never award it as stored goods.
    local s={stored=0,storedQuality=0}
    for i,k in fields do s[k]=tonumber(items[i+1]) end
    local stack=items[#fields+2]
    if stack and stack~="-" then s.stack=stack end
    if version=="N4" or version=="N5" then s.ready=tonumber(items[#fields+3]) end
    if version=="N5" then
        s.stored=tonumber(items[#fields+4])
        s.storedQuality=tonumber(items[#fields+5])
        if not s.stored or not s.storedQuality then return nil end
    end
    if not valid(s) or serialize(s,version~="N5")~=blob then return nil end
    return s
end

Store.encode=encode
Store.valid=valid
Store.key=KEY

function Store.new(ui,wallet,seed)
    assert(valid(seed),"invalid local inventory")
    seed=table.clone(seed)
    seed.stored,seed.storedQuality=seed.stored or 0,seed.storedQuality or 0
    return setmetatable({ui=ui,wallet=wallet,seed=seed},Store)
end

function Store:sync()
    local ok,gen,blob,why=pcall(self.ui.save_get,KEY)
    if not ok or type(gen)~="number" or why=="not_read" then
        self.state=nil
        return false,"Loading save."
    end
    if self.gen~=gen or not self.state or self.raw~=blob then
        self.gen,self.raw=gen,blob
        self.state=if blob==nil then table.clone(self.seed) else decode(blob)
    end
    if not self.state then
        if type(blob)=="string" and string.sub(blob,1,1)=="P" then
            return false,"Payment unconfirmed. Load your previous save."
        end
        return false,"Lab profile unreadable. Saving disabled."
    end
    return true
end

function Store:put(payload)
    local ok,wrote=pcall(self.ui.save_set,KEY,self.gen,payload)
    if not ok or wrote~=true then return false end
    self.raw=payload
    return true
end

function Store:book(nextState,delta)
    if not self.state or not valid(nextState) then return false,"Invalid inventory." end
    local gen,before=self.gen,self.raw
    if not self:sync() or gen~=self.gen or before~=self.raw then
        return false,"Save changed. Confirm again."
    end
    local result=encode(nextState)
    local receipt
    if delta~=0 then
        local amount,reason=self.wallet:balance()
        if amount==nil then return false,reason end
        local original=encode(self.state)
        -- A torn transaction stays pending. Never automatically repeat a booking.
        local journal=table.concat({"P",original,result,tostring(amount),tostring(delta)},"|")
        if not self:put(journal) then return false,"Save unavailable." end
        self.state=nil
        local status,detail=self.wallet:apply(amount,delta)
        if status=="rejected" and self:put(original) then
            self.state=decode(original)
            return false,detail
        end
        if status~="ok" then return false,"Payment unconfirmed. Do not retry." end
        receipt=detail
    end
    if not self:put(result) then return false,"Save failed. Load your previous save." end
    self.state=nextState
    return true,receipt
end

return Store
