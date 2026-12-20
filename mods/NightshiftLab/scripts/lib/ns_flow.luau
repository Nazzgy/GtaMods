local Flow={}
Flow.__index=Flow

local Garage=require("ns_garage")
local Store=require("ns_store")
Flow.points=Garage.points
local stationName={rack="supply cooler",bench="workbench"}
local where={order="rack",upgrade="bench",move="bench",hire="bench",shift="bench"}
local function room(s)
    return 2+s.level<=5-s.stock+Store.capacity(s)-(s.stored or 0)
end
local function labCount(s)
    return (s.stored or 0).."/"..Store.capacity(s)
end
local function pack(s,count,quality,storeAll)
    local carried=if storeAll then 0 else math.min(count,5-s.stock)
    local extra=count-carried
    if extra+(s.stored or 0)>Store.capacity(s) then return false end
    s.stock+=carried
    s.quality+=carried*quality
    s.stored=(s.stored or 0)+extra
    s.storedQuality=(s.storedQuality or 0)+extra*quality
    return true
end
local function splitCount(s)
    return 1+s.level+(if s.ready>=85 then 1 else 0)
end
local function range(p,q,r,z)
    return math.abs(p.z-q.z)<=z and (p.x-q.x)^2+(p.y-q.y)^2<=r*r
end
function Flow.near(p)
    return p~=nil and range(p,Flow.points.bench,45,9)
end
function Flow.inside(p)
    return Garage.inside(p)
end
local function at(p,station)
    return Flow.inside(p) and range(p,Flow.points[station],Garage.reach,1.55)
end
function Flow.new(store)
    return setmetatable({store=store,phase="idle",seconds=0,serial=0,shift=false,clock=0},Flow)
end
function Flow:reset()
    self.phase,self.seconds,self.pending="idle",0,nil
    self.shift,self.clock=false,0
    self.serial+=1
    self.owner=nil
    self.message=nil
end
function Flow:takeNotice()
    local msg=self.message
    self.message=nil
    return msg
end

local function quote(action,s,on)
    if action=="order" then
        if s.kits>=Store.kitCapacity(s) then return nil,"Kit storage is full." end
        return "Buy a Flux + Nyx kit  -$80",-80
    elseif action=="move" then
        if s.site>=2 then return nil,"Lab storage and crew capacity are fully upgraded." end
        local price=if s.site==0 then 900 else 3200
        return "Expand to "..(Store.capacity(s)+8).." baggies and add a crew slot  -$"..price,-price
    elseif action=="hire" then
        if s.workers>=s.site then return nil,"No crew slots available." end
        local price=if s.workers==0 then 550 else 900
        return "Hire a crew member  -$"..price,-price
    elseif action=="upgrade" then
        if s.level==2 then return nil,"Workbench fully upgraded." end
        if s.level>s.site then return nil,"Upgrade lab storage and crew capacity first." end
        local price=if s.level==0 then 420 else 1350
        return "Upgrade workbench  -$"..price,-price
    elseif action=="shift" then
        if on then return "End shift",0 end
        if s.workers==0 then return nil,"Hire a crew member first." end
        if not room(s) or s.kits==0 then return nil,"Check supplies and storage space." end
        return "Start shift  -$45 per batch",0
    end
    return nil,"Unknown request."
end

function Flow:context(p)
    if not p or not p.ped or not self.store.state then
        if self.owner then self:reset() end
        return false
    end
    if self.owner~=p.ped or self.gen~=self.store.gen then
        self:reset()
        self.owner,self.gen=p.ped,self.store.gen
    end
    return true
end

local function stopShift(self)
    self.shift,self.clock=false,0
    -- A queued stop must never become permission to restart a paid shift.
    if self.pending=="shift" then self.pending=nil end
    self.serial+=1
end

function Flow:crew(dt)
    if not self.shift or self.phase~="idle" then return end
    local s=self.store.state
    if s.kits==0 or not room(s) or s.workers==0 then
        stopShift(self)
        self.message="Shift ended. Check supplies and storage space."
        return
    end
    if s.ready then return end
    self.clock+=dt
    if self.clock<60/s.workers then return end
    self.clock=0
    local n=table.clone(s)
    if not pack(n,2+s.level,64+7*s.level,false) then stopShift(self) return end
    n.kits-=1
    n.batches+=1
    local ok,err=self.store:book(n,-45)
    self.message=if self.store.pending then "Checking crew delivery..."
        elseif ok then "Crew finished a batch. Lab "..labCount(n).."  /  Wages -$45" else err
    if ok then self.serial+=1 else stopShift(self) end
end

local function signal(seconds)
    return seconds>=2.6 and seconds<=3.65
end
function Flow:offer(p)
    local s=self.store.state
    if not s or self.store.pending or not Flow.inside(p) then return nil end
    local function make(action,station,label,delta)
        if not at(p,station) then return nil end
        return {action=action,station=station,label=label,delta=delta or 0,serial=self.serial,ped=p.ped,gen=self.gen}
    end
    if self.phase=="carry" then return make("start","bench","Place kit on workbench") end
    if self.phase=="cook" then
        if self.seconds<1 then return nil end
        local label=if signal(self.seconds) then "NOW! Finish the batch" elseif self.seconds<2.6 then "Wait for the cue" else "Collect batch"
        return make("stop","bench",label)
    end
    if s.ready then
        local count=splitCount(s)
        local label="Cocaine: take whole. E / D-pad right: split into "..count..(if count==1 then " baggie." else " baggies.")
            .." Hold Shift / A to store all. Lab "..labCount(s)
        local o=make("brick","bench",label)
        if o then o.split=count end
        return o
    end
    local a=self.pending
    if not a then
        if at(p,"rack") then
            if s.kits==0 then a="order"
            else return make("take","rack","Take a kit  /  "..s.kits.." in stock") end
        elseif at(p,"bench") then
            -- One verified grant accepts at most four units. A fifth needs a fresh press.
            local units=math.min(4,5-s.stock,s.stored or 0)
            if units>0 then
                local label="Take "..units..(if units==1 then " baggie" else " baggies").."  /  Lab "..labCount(s)
                local offer=make("withdraw","bench",label)
                offer.units=units
                return offer
            end
            return make("help","bench","Check lab status")
        end
    end
    if a then
        local label,delta=quote(a,s,self.shift)
        if label then return make(a,where[a],label,delta) end
    end
    return nil
end

function Flow:summary()
    local s=self.store.state
    if not s then return "Waiting for the game to load." end
    return "Abandoned Garage  /  Kits "..s.kits.."/"..Store.kitCapacity(s).."  /  Pocket "..s.stock.."/5  /  Lab "..labCount(s).."  /  Crew "..s.workers
end

function Flow:update(dt,p,request)
    if not self:context(p) then return nil end
    -- Leaving always ends the shift, even while a manual brick waits or
    -- the store is confirming a completed batch. Only the store settles it.
    if self.shift and not Flow.inside(p) then
        stopShift(self)
        if request=="shift" then request=nil end
        self.message="Shift ended. You left the lab or entered a vehicle."
    end
    if self.store.pending then return nil end
    dt=math.clamp(dt,0,0.25)
    if self.phase~="idle" then
        self.seconds+=dt
        if not Flow.inside(p) or (self.phase=="cook" and not at(p,"bench")) or self.seconds>60 then
            self.phase="idle"
            self.serial+=1
            self.message="Batch canceled. You kept the kit."
        elseif self.phase=="cook" and signal(self.seconds) and not signal(self.seconds-dt) then
            self.message="NOW! Finish the batch at the workbench."
        end
    end
    if self.pending then
        self.ttl-=dt
        if self.ttl<=0 then self.pending=nil self.serial+=1 end
    end
    if request=="route" then
        self.message=self:summary()
    elseif where[request] then
        if self.store.state.ready then self.message="Your brick is ready. Close the phone and collect it at the workbench."
        elseif self.phase~="idle" then self.message="Finish the current batch first."
        elseif request==self.pending then
            self.pending=nil self.serial+=1 self.message="Request canceled."
        else
            local label,detail=quote(request,self.store.state,self.shift)
            self.pending=if label then request else nil
            self.ttl=900
            self.serial+=1
            self.message=if label then label.."  /  Confirm at the "..stationName[where[request]].."." else detail
        end
    end
    self:crew(dt)
    if self.pending and self.store.state and not quote(self.pending,self.store.state,self.shift) then self.pending=nil end
    return self:offer(p)
end

function Flow:press(p,offer,split,storeAll)
    if not offer or not p or not self.store.state or self.owner~=p.ped or self.gen~=self.store.gen then return false end
    local current=self:offer(p)
    if not current or current.serial~=offer.serial or current.action~=offer.action
        or offer.delta~=current.delta or offer.units~=current.units or offer.split~=current.split
        or offer.ped~=p.ped or offer.gen~=self.gen then return false end
    local action=current.action
    local s=table.clone(self.store.state)
    self.serial+=1
    if action=="help" then
        self.message=self:summary().."  /  Start at the supply cooler."
    elseif action=="withdraw" then
        local units=current.units
        local quality=math.floor(s.storedQuality*units/s.stored)
        s.stored-=units
        s.storedQuality-=quality
        s.stock+=units
        s.quality+=quality
        local ok,reason=self.store:book(s,0)
        self.message=if ok then "Checking pocket inventory..." else reason
        if not ok then return false end
    elseif action=="take" then
        self.phase="carry"
        self.message="Carry the kit to the workbench."
    elseif action=="start" then
        self.phase="cook"
        self.message="Stay at the workbench and wait for the cue."
    elseif action=="stop" then
        s.ready=if signal(self.seconds) then 100 else math.max(45,math.floor(92-math.abs(self.seconds-3.1)*20))
        s.kits-=1
        s.batches+=1
        local ok,reason=self.store:book(s,0)
        if not ok then self.message=reason return false end
        self.phase="idle"
        self.message="Your brick is on the workbench. Take it whole or split it."
    elseif action=="brick" then
        if not split then return false end -- the game's Cocaine interaction handles whole bricks
        local n=splitCount(s)
        if not pack(s,n,s.ready,storeAll) then
            self.message="Not enough room. The brick stays on the bench."
            return false
        end
        s.ready=nil
        local ok,reason=self.store:book(s,0)
        self.message=if not ok then reason elseif self.store.pending then "Checking inventory..."
            else "Batch packed. Pocket "..s.stock.."/5  /  Lab "..labCount(s)
        if not ok then return false end
    elseif action=="shift" then
        self.shift=not self.shift
        self.clock=0
        self.message=if self.shift then "Shift started. Leaving the garage ends the shift." else "Shift ended."
    else
        local msg
        if action=="order" then s.kits+=1 msg="Kit delivered."
        elseif action=="move" then s.site+=1 msg="Lab storage expanded. Added one crew slot."
        elseif action=="upgrade" then s.level+=1 msg="Workbench upgraded. Now "..(2+s.level).." units per batch."
        elseif action=="hire" then s.workers+=1 msg="Crew member hired."
        else return false end
        local ok,receipt=self.store:book(s,current.delta)
        if not ok then self.message=receipt self.pending=nil return false end
        local d=current.delta
        self.message=msg..(if d==0 then "" elseif d>0 then "  +$"..d else "  -$"..(-d))
        if d~=0 and type(receipt)=="number" then self.message..="  /  Wallet $"..receipt end
        if self.store.pending then self.message="Checking pocket inventory..." end
        self.phase="idle"
    end
    self.pending=nil
    self.seconds=0
    return true
end
return Flow
