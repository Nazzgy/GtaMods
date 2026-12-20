-- A job belongs to one player and one loaded story save. Only delivered kits
-- persist. A reloaded script has no authority over a van left in the world.
local Garage=require("ns_garage")
local Store=require("ns_store")
local Supply={}
Supply.__index=Supply

-- Search origins, not parking spaces. See locations.json (xboxsx-930).
local sites={
    {name="San4San, La Perle",x=-785.29,y=1703.52,z=5.8,cargo="Flux cases",kits=2},
    {name="Kolt, Port Gellhorn",x=-6364.7,y=4329.2,z=12.9,cargo="Nyx drums",kits=4},
}
local drop=Garage.point(-6,0)
local legSeconds=15*60
local function close(p,q,r,h)
    return p and math.abs(p.z-q.z)<=h and (p.x-q.x)^2+(p.y-q.y)^2<=r*r
end
local function space(s)
    return Store.kitCapacity(s)-s.kits
end
local function objective(job)
    if job.driving then return "Park the supply van outside the VCIA garage shutter." end
    if job.van then return "Take the marked Burrito. Drive it to the VCIA garage." end
    local site=job.site
    return site.name.." / "..site.cargo.." for "..site.kits.." kits. Find the supply van."
end

function Supply.new(store,van,mark)
    return setmetatable({store=store,van=van,mark=mark,nextSite=1},Supply)
end

-- A blip is ours. The player can replace the shared waypoint at any time.
function Supply.marker(nav,navigate,readWaypoint)
    local blip,target
    return function(q,finished)
        if blip then nav.remove_blip(blip) blip=nil end
        local previous=target
        target=nil
        if q then
            blip=nav.add_coord_blip(q.x,q.y,q.z,{color=nav.COLORS.OBJECTIVE,scale=.9})
            if navigate(q) then target={x=q.x,y=q.y} end
        elseif finished and previous then
            -- The game may snap Z to the road. Compare only X/Y within one metre.
            local active,x,y=readWaypoint()
            if active and type(x)=="number" and type(y)=="number"
                and (x-previous.x)^2+(y-previous.y)^2<=1 then nav.clear_waypoint() end
        end
    end
end

function Supply:reset(finished)
    if not self.job then return end
    self.job=nil
    self.van:cleanup()
    self.mark(nil,finished)
end

local function finish(self,message)
    self:reset(true)
    return message
end

local function start(self,p)
    local free=space(self.store.state)
    for offset=0,#sites-1 do
        local index=(self.nextSite+offset-1)%#sites+1
        local site=sites[index]
        if site.kits<=free then
            self.nextSite=index%#sites+1
            self.job={site=site,ped=p.ped,gen=self.store.gen,elapsed=0,stopped=0}
            self.mark(site)
            return objective(self.job)
        end
    end
    return "Need room for 2 kits. Use supplies or expand storage with Dani."
end

local function unload(self,job)
    local current=self.store.state
    local site=job.site
    local free=space(current)
    if free<site.kits then
        if job.blocked==free then return nil end
        job.blocked=free
        return "Van still loaded. Need "..site.kits.." kit slots, "..free.." free."
    end
    local updated=table.clone(current)
    updated.kits+=site.kits
    -- Retire the job before the single guarded booking. Even an ambiguous
    -- write must never be retried on the next frame or on re-entry.
    self.job=nil
    self.van:cleanup()
    local ok,reason=self.store:book(updated,0)
    self.mark(nil,ok)
    if not ok then return reason or "Save unavailable. Check your lab supplies." end
    return site.cargo.." delivered in "..math.ceil(job.elapsed).."s. +"..site.kits.." kits ("
        ..updated.kits.."/"..Store.kitCapacity(updated).."). "..space(updated).." slots free."
end

local function advance(self,job,dt,p)
    local site=job.site
    if not job.searching then
        if not close(p,site,80,30) then return nil end
        job.searching=true
    end
    if not job.van and not close(p,site,140,45) then
        return finish(self,"Left the pickup area. Call Mia outside to retry.")
    end
    local state,v=self.van:tick(dt,p.ped,if job.van then nil else site)
    if state=="loading" and not job.van then return nil end
    if state=="failed" then return finish(self,"No clear pickup. Call Mia outside to try again.") end
    if not v or (state~="parked" and state~="driver") or (not job.van and not close(v,site,60,15)) then
        return finish(self,"Supply van lost. Call Mia outside to try again.")
    end
    if state=="parked" then
        job.stopped=0
        if not close(p,v,200,75) then return finish(self,"Supply van abandoned. Call Mia outside to retry.") end
        if job.driving or not job.van or not close(v,job.van,12,5) then
            job.driving=false
            job.van=v
            self.mark(v)
            return objective(job)
        end
        return nil
    end
    if not job.driving then
        if not job.pickedUpAt then
            if not close(v,site,100,20) then
                return finish(self,"Van left the pickup without you. Call Mia outside to retry.")
            end
            job.pickedUpAt=job.elapsed
        end
        job.driving=true
        job.van=v
        self.mark(drop)
        return objective(job)
    end
    if not close(v,drop,5.5,2.5) or not close(p,v,6,3) or not (v.speed and v.speed>=0 and v.speed<=.5) then
        job.stopped,job.blocked=0,nil
        return nil
    end
    job.stopped+=dt
    if job.stopped>=1 and not self.store.pending then return unload(self,job) end
    return nil
end

-- Return the unconsumed phone action for the existing station workflow.
function Supply:update(dt,p,request,pending)
    local job=self.job
    if job and (not p or job.ped~=p.ped or job.gen~=self.store.gen or not self.store.state) then
        self:reset()
        return nil,"Supply run canceled. Character or save changed."
    end
    if not job then
        if request~="order" or Garage.inside(p) or pending=="order" then return request end
        if not p or not self.store.state or self.store.pending or pending then
            return nil,"Finish or cancel the current request first."
        end
        return nil,start(self,p)
    end
    if request=="order" then return nil,finish(self,"Supply run canceled.") end
    job.elapsed+=dt
    if job.elapsed-(job.pickedUpAt or 0)>=legSeconds then
        return nil,finish(self,"Supply run expired. Call Mia outside to try again.")
    end
    local message=advance(self,job,dt,p)
    if request=="route" then
        if message or not self.job then return nil,message end
        self.mark(if job.driving then drop else job.van or job.site)
        local s=self.store.state
        return nil,"Kits "..s.kits.."/"..Store.kitCapacity(s).."  /  "..objective(job)
    end
    return request,message
end
return Supply
