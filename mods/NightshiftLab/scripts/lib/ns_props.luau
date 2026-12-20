-- Single-player garage. All model names are resolved against the player's game.
-- Model catalogue: https://github.com/ACDevkit/Kerosene/blob/main/data/objects.txt
-- Queue and handle conventions: VISE 0.9 scripts/lib/body_prop.luau.
local Props = {}
Props.__index = Props

local function call(api,name,sig,...)
    local ok,a,b,c = pcall(api.native.call,name,sig,...)
    if ok then return a,b,c end
    return nil
end

-- Bounds may be unavailable before a drawable streams in. Use base pivots
-- then, and avoid treating the backboard on a workbench as a tabletop.
local function prepare(api,item)
    local model = api.mm3_64(item.name)
    if call(api,"STREAMING::IS_MODEL_VALID","u64->b",model) ~= true then return false end
    local low,high = buffer.create(32),buffer.create(32)
    local ok = pcall(api.native.call,"MISC::GET_MODEL_DIMENSIONS","u64,buf,buf->",model,low,high)
    local a,b = buffer.readf32(low,8), buffer.readf32(high,8)
    local z = item.anchor.z
    if item.parent then z += item.parent.height end
    if ok and a > -2 and a < 1 and b-a > 0.02 and b-a < 3 then
        z -= a
        if b-a > 0.10 and b-a < 1.10 then item.height=b-a end
        -- The streamed metal table reports 1.041 m including its raised
        -- parts. The working surface is 0.90 m above the actual pivot.
        if item.name=="prop_am_workbench_metal_01a" and b>=1.0 then item.height=.9-a end
    end
    item.model=model
    item.z=z
    return true
end

-- Revalidate immediately before deletion. Handles are opaque Luau strings.
local function matches(api,item,h,checkSettling)
    if call(api,"ENTITY::DOES_ENTITY_EXIST","h->b",h) ~= true then return false end
    local found = call(api,"ENTITY::GET_ENTITY_MODEL","h->u64",h)
    if type(found)~="string" or found:upper()~=item.model:upper() then return false end
    local x,y,z = call(api,"ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if type(x)~="number" or type(y)~="number" or type(z)~="number" then return false end
    local xy=(x-item.x)^2+(y-item.y)^2
    if checkSettling then
        -- Physics can drop a newly spawned package onto the shelf before
        -- the first poll. Only a clear preflight and the exact XY qualify.
        local dy=z-item.z
        local onShelf=item.parent and (item.pending or item.owned==h)
            and xy<.012^2 and dy>=-.86 and dy<=.23
        return onShelf or (xy<.018^2 and math.abs(dy)<.25),math.abs(dy)
    end
    return xy+(z-item.z)^2 < .1^2
end

local function place(api,item,h)
    -- Let the work surfaces carry collisions. Small tabletop objects can
    -- otherwise drift vertically when their streamed physics settles.
    if item.parent then call(api,"ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,false,false,false) end
    call(api,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true)
    call(api,"ENTITY::SET_ENTITY_HEADING","h,f32->",h,item.yaw)
    call(api,"ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",
        h,item.x,item.y,item.z,false,false,false,0.0)
end

-- An unhealthy lookup is NOT evidence that a space is free.
local function lookup(api,item)
    for _,mission in {true,false} do
        local h = call(api,"OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","v3,f32,u64,u64,b->h",
            item.x,item.y,item.z,if item.parent then 1.15 else .65,item.model,0,mission)
        if type(h)~="string" then return false,nil end
        if api.native.handle_valid(h) then return true,h end
    end
    return true,nil
end

local function remove(api,item)
    if item.owned and matches(api,item,item.owned) then
        call(api,"OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(item.owned))
    end
    item.owned=nil
end

local function update(api,item,near)
    if item.owned then
        if not near or (item.parent and not item.parent.owned) then
            remove(api,item)
        elseif call(api,"ENTITY::DOES_ENTITY_EXIST","h->b",item.owned)==false then
            item.owned=nil
        elseif item.settle>0 then
            item.settle-=1
            local verified,dz=matches(api,item,item.owned,true)
            if verified and dz>.006 then place(api,item,item.owned) end
        end
        return
    end
    if not item.pending and (not near or (item.parent and not item.parent.owned)) then return end
    if not item.model and not prepare(api,item) then return end

    local ok,h=lookup(api,item)
    if not ok then return end
    if item.pending then
        -- Accept a small vertical displacement for a pending tabletop model
        -- that was absent before the request. Never take a neighbouring item.
        -- Never requeue accepted requests on a timeout: a late answer duplicates them.
        if h and (matches(api,item,h) or (item.parent and item.wait<20 and matches(api,item,h,true))) then
            item.pending=false
            item.owned=h
            item.settle=10
            place(api,item,h)
            if not near or (item.parent and not item.parent.owned) then remove(api,item) end
        end
        return
    end
    if h then return end
    local queued = call(api,"VISE::_CREATE_OBJECT","u64,v3,b->i32",
        item.model,item.x,item.y,item.z,false)
    item.pending=type(queued)=="number" and queued~=0
    item.wait=0
end

function Props.new(api,stations)
    local self = setmetatable({api=api,items={},delay=0,near=false},Props)
    local function add(name,at,dx,dy,parent,visible)
        local yaw=at.yaw or 0
        local c,s=math.cos(yaw),math.sin(yaw)
        local item={name=name,anchor=at,x=at.x+dx*c-dy*s,y=at.y+dx*s+dy*c,
            height=0.90,parent=parent,yaw=yaw,visible=visible}
        table.insert(self.items,item)
        return item
    end
    local rack=add("prop_am_ld_drugs_meth_cooler_01a",stations.rack,0,0)
    rack.height=.505
    local bench=add("prop_am_workbench_metal_01a",stations.bench,0,0)
    -- Local bounds from ragetools/vi-data objects.json (Xbox Series 1.0.2.1).
    -- One desk. Keep the front-right pickup clear of the test tubes and glass.
    add("prop_am_lsd_apparatus_02a",stations.bench,-.675,.02,bench)
    add("prop_am_coke_scale_01a",stations.bench,-.307,-.043,bench)
    add("prop_am_lab_testtubes_01a",stations.bench,.132,.170,bench)
    add("prop_am_lab_beaker_01a",stations.bench,.035,-.158,bench)
    add("prop_am_ld_welcomebox_cellerica_01a",stations.bench,.594,.17,bench)
    add("prop_am_cleanser_cellerica_01a",stations.bench,.672,-.129,bench)
    -- This is a genuine stock pickup. There is only one possible world
    -- instance per prepared batch. Never mirror the player's pocket here.
    self.brick=add("prop_am_com_drugs_coke_bagged_01a",stations.bench,.32,-.135,bench,
        function(s) return (s.ready or 0)>0 end)
    -- Cellerica-style branded side station, away from the swing of the door.
    add("prop_am_ld_syccook_labvat_02a",stations.bench,1.45,.03)
    add("prop_am_clutter_chemicals_01b",stations.rack,-.185,0,rack)
    add("prop_am_ld_drugs_meth_crate_01a",stations.rack,.22,0,rack,
        function(s) return (s.kits or 0)>0 end)
    -- Never render inventory counts as world commodities. The title turns
    -- prop_am_com_drugs_* models into loot even when frozen and non-solid.
    return self
end

function Props:available(batch)
    local b=self.brick
    if b.batch~=batch or not b.owned or b.consumed or b.splitting then return false end
    return matches(self.api,b,b.owned)==true
end

function Props:reserveSplit(batch)
    if not self:available(batch) then return false end
    local b=self.brick
    local h=b.owned
    local ok=pcall(self.api.native.call,"OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(h))
    if not ok then return false end
    b.splitting=true
    b.owned=nil
    b.removing=h
    return true
end

function Props:removedForSplit()
    local b=self.brick
    return b.splitting and b.removing and call(self.api,"ENTITY::DOES_ENTITY_EXIST","h->b",b.removing)==false
end

function Props:releaseSplit()
    local b=self.brick
    if b.splitting and b.removing and matches(self.api,b,b.removing) then b.owned=b.removing end
    b.splitting,b.removing=nil,nil
end

function Props:tick(dt,near,state,generation)
    -- Batch numbers are local to a save. A pause without a generation must
    -- retain the consumed flag, even if the bench streams out and back in.
    if generation~=nil and generation~=self.generation then
        local b=self.brick
        self:releaseSplit()
        remove(self.api,b)
        -- Keep queued creates tracked until resolved to avoid a second spawn.
        b.batch,b.consumed=nil,false
        self.generation=generation
        self.delay=0
    end
    self.delay-=dt
    if self.near==near and self.delay>0 then
        local b=self.brick
        if near and state and state.ready and b.owned and b.batch==state.batches
                and call(self.api,"ENTITY::DOES_ENTITY_EXIST","h->b",b.owned)==false then
            b.consumed=true
            b.owned=nil
        end
        return
    end
    self.near=near
    self.delay=if near then 0.4 else 2
    for _,item in self.items do
        local show=near and (not item.visible or (state and item.visible(state)))
        -- A missing object is not a new order. If the engine takes it while
        -- the bench is streamed, do not manufacture a replacement this batch.
        local watched=item==self.brick and show and item.parent.owned
        local tracked=item.owned
        if item==self.brick and state then
            if not state.ready or item.batch~=state.batches then item.consumed=false end
            item.batch=state.batches
            if item.consumed or item.splitting then show=false end
        end
        update(self.api,item,show==true)
        if watched and tracked and not item.owned and not item.splitting then item.consumed=true end
        if item.pending and near and item.wait<20 then
            item.wait+=1
            self.delay=0
        end
    end
end

function Props:cleanup()
    for i=#self.items,1,-1 do update(self.api,self.items[i],false) end
end

return Props
