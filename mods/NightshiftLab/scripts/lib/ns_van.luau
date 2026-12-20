-- VISE 0.9.1 queues vehicle creation without returning a handle. Only follow
-- a new, empty Burrito at the requested position and never take over traffic.
local Van={}
Van.__index=Van

local function finite(n)
    return type(n)=="number" and math.abs(n)<math.huge
end

local function releaseModel(self)
    if self.requested then
        pcall(self.native.call,"STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",self.model)
        self.requested=false
    end
end

local function matches(self,h)
    local call=self.native.call
    if call("ENTITY::DOES_ENTITY_EXIST","h->b",h)~=true then return false end
    local model=call("ENTITY::GET_ENTITY_MODEL","h->u64",h)
    return type(model)=="string" and model:upper()==self.model:upper()
end

local function empty(call,h)
    return call("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",h,-1)==true
        and call("VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS","h->i32",h)==0
end

local function releaseParked(self)
    local h,call=self.handle,self.native.call
    if h and matches(self,h) and empty(call,h)
        and call("ENTITY::IS_ENTITY_A_MISSION_ENTITY","h->b",h)==false then
        call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED","buf->",buffer.fromstring(h))
    end
end

function Van.new(api)
    return setmetatable({native=api.native,api=api},Van)
end

function Van:cleanup()
    releaseModel(self)
    -- Neither a missing handle nor a driver still in the van permits deletion.
    pcall(releaseParked,self)
    self.pending,self.handle,self.ended=nil,nil,nil
end

-- SDK vise_game.hpp Pathfind::closest_vehicle_node uses a packed vector
-- and a heading in radians. A landmark can be inside an inaccessible building.
local function road(self,site)
    local call=self.native.call
    local i=self.probe
    self.probe=(i+1)%9
    local angle=i*math.pi/4
    local radius=if i==0 then 0 else 28
    local pos,yaw=buffer.create(16),buffer.create(4)
    if call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING","v3,buf,buf,i32->b",
        site.x+radius*math.cos(angle),site.y+radius*math.sin(angle),site.z,pos,yaw,1)~=true then return end
    local x,y,z=buffer.readf32(pos,0),buffer.readf32(pos,4),buffer.readf32(pos,8)
    local heading=buffer.readf32(yaw,0)
    if not (finite(heading) and (x-site.x)^2+(y-site.y)^2<=55^2 and math.abs(z-site.z)<8) then return end
    local height,normal=buffer.create(4),buffer.create(16)
    if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,z+2,height,normal)~=true then return end
    local ground=buffer.readf32(height,0)
    if not (math.abs(z-ground)<2) or call("PATH::IS_POINT_ON_ROAD","v3->b",x,y,ground)~=true then return end
    return {x=x,y=y,z=ground+.5,heading=heading}
end

-- Use the same search flags before and after queueing as in the CarryLab
-- trial. A failed read cannot establish that the space was empty.
local function closest(self,p,radius,model)
    local native=self.native
    for _,flags in {71,0,70,127} do
        local h=native.call("VEHICLE::GET_CLOSEST_VEHICLE","v3,f32,u64,i32->h",p.x,p.y,p.z,radius,model,flags)
        if type(h)~="string" then error("vehicle lookup unavailable") end
        if native.handle_valid(h) then return h end
    end
end

local function clear(self,p,ped)
    local call=self.native.call
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",ped,true)
    if not ((x-p.x)^2+(y-p.y)^2+(z-p.z)^2>6^2) then return false end
    if closest(self,p,6,0) or closest(self,p,12,self.model) then return false end
    return call("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
        p.x,p.y,p.z,4,true,true,buffer.create(16),false,false,false,false)==false
end

local function findSpawn(self)
    local p,call=self.pending,self.native.call
    local h=closest(self,p,2,self.model)
    if not h then return nil end
    if not matches(self,h) or not empty(call,h) then return false end
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    local heading=call("ENTITY::GET_ENTITY_HEADING","h->f32",h)
    if (x-p.x)^2+(y-p.y)^2<.5^2 and math.abs(z-p.z)<1.5
        and math.cos(heading-p.heading)>.95 then return h end
    return false
end

local function poll(self,ped)
    local h,call=self.handle,self.native.call
    if not matches(self,h) or call("ENTITY::IS_ENTITY_DEAD","h->b",h)~=false
        or call("VEHICLE::IS_VEHICLE_DRIVEABLE","h,b,b->b",h,false,false)~=true then return "lost" end
    local x,y,z=call("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",h)
    if not (finite(x) and finite(y) and finite(z) and finite(speed) and speed>=0) then return "lost" end
    local driver=call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",h,-1)
    local driving=driver==ped and call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)==h
    return if driving then "driver" else "parked",{x=x,y=y,z=z,speed=speed}
end

local function update(self,dt,ped,site)
    local call=self.native.call
    if not self.native.handle_valid(ped) then return "failed" end
    if self.handle then return poll(self,ped) end
    if not self.requested then
        if not site then return "lost" end
        self.model=self.api.mm3_64("burrito")
        if call("STREAMING::IS_MODEL_A_VEHICLE","u64->b",self.model)~=true then return "failed" end
        call("STREAMING::REQUEST_MODEL","u64->",self.model)
        self.requested,self.elapsed,self.probe=true,0,0
    end
    self.elapsed+=dt
    if self.pending then
        local h=findSpawn(self)
        if h==false then return "failed" end
        if not h then return if self.elapsed<4 then "loading" else "failed" end
        self.handle,self.pending=h,nil
        releaseModel(self)
        return poll(self,ped)
    end
    if self.elapsed>=10 then return "failed" end
    if site and call("STREAMING::HAS_MODEL_LOADED","u64->b",self.model)==true then
        local p=road(self,site)
        if p and clear(self,p,ped) then
            local rc=call("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",self.model,p.x,p.y,p.z,p.heading)
            if rc==1 then self.pending,self.elapsed=p,0
            elseif rc~=0 then return "failed" end
        end
    end
    return "loading"
end

-- Terminal outcomes are latched until the caller explicitly cleans up the run.
function Van:tick(dt,ped,site)
    if self.ended then return self.ended end
    local ok,state,point=pcall(update,self,dt,ped,site)
    if not ok then state=if self.handle then "lost" else "failed" end
    if state=="failed" or state=="lost" then
        releaseModel(self)
        self.ended=state
    end
    return state,point
end

return Van
