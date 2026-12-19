-- Whole bricks are stock world pickups. Only splitting requests a pocket
-- grant, and only after the spawned collectible has been removed.
local Collection={}
Collection.__index=Collection
function Collection.new(props,store,flow,bag)
    return setmetatable({props=props,store=store,flow=flow,bag=bag,hint=0,poll=0,lock=0},Collection)
end

function Collection:reset()
    if self.split then self.props:releaseSplit() end
    self.split,self.baseline,self.batch,self.hint,self.poll,self.lock=nil,nil,nil,0,0,0
end

function Collection:tick(dt,p,offer,alt,normal)
    local store=self.store
    local s=store.state
    if not s or not s.ready then
        if self.batch then self:reset() end
        return nil
    end
    if self.batch~=s.batches or self.gen~=store.gen or self.actor~=p.ped then
        self:reset()
        self.batch,self.gen,self.actor=s.batches,store.gen,p.ped
    end
    local item=self.props.brick
    if store.pending then return nil end
    if self.split and self.split.sent then
        -- A rejected grant returns the original ready record.
        self:reset()
        return nil
    end
    if not self.split and item.batch==self.batch and item.consumed then
        -- The engine has already taken the pickup. Never issue another item.
        if store:collected(self.batch) then
            self.flow.serial+=1
            vise.log("Nightshift | stock pickup left the bench, batch closed")
            self:reset()
        end
        return nil
    end
    local close=offer and offer.action=="brick"
    self.hint-=dt self.poll-=dt self.lock=math.max(0,self.lock-dt)
    if normal then self.lock=1 end
    if not close then
        self.hint=0
        if self.split then self:reset() end
        return nil
    end
    if self.poll<=0 or alt or self.split then
        self.poll=.4
        local b=self.bag:read(p.ped)
        if b then
            if self.baseline and b.character==self.baseline.character and b.count>self.baseline.count then
                item.consumed=true
                if store:collected(self.batch) then
                    self.flow.serial+=1
                    vise.log("Nightshift | native Stash Bag pickup verified")
                    self:reset()
                end
                return nil
            end
            self.baseline=b
        end
    end
    if self.split then
        self.split.t+=dt
        if self.split.t>1.5 or self.lock>0 then
            self:reset()
            return "Collection canceled. Check the workbench."
        end
        if self.props:removedForSplit() and self.split.t>=.16 then
            local ok=self.flow:press(p,self.split.offer,true)
            if ok then self.split.sent=true else self:reset() end
        end
        return nil
    end
    if not self.props:available(self.batch) then return nil end
    if alt and self.lock==0 then
        if s.stock+offer.split>5 then return "Not enough pocket space. The brick stays here." end
        if self.props:reserveSplit(self.batch) then self.split={offer=offer,t=0} end
        return nil
    end
    if self.hint<=0 then self.hint=7 return offer.label end
    return nil
end
return Collection
