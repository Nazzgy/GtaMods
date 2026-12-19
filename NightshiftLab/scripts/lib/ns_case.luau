-- Body-independent visual prop. Only the handle we identified from an
-- accepted spawn is ever passed to a mutating native. No tasks or attachment.
local Case={}
Case.__index=Case

local function read(self,name,sig,...)
    local ok,a,b,c=pcall(self.api.native.call,name,sig,...)
    if ok then return a,b,c end
end

function Case.new(api)
    return setmetatable({api=api,elapsed=0},Case)
end

local function palm(self,ped)
    if not self.bone then
        local tag=self.api.joaat("ph_r_hand")
        if tag>=2147483648 then tag-=4294967296 end
        local bone=read(self,"PED::GET_PED_BONE_INDEX","h,i32->i32",ped,tag)
        if type(bone)~="number" or bone<=0 or bone>=1024 then return end
        self.bone=bone
    end
    local x,y,z=read(self,"ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",ped,self.bone)
    local px,py,pz=read(self,"ENTITY::GET_ENTITY_COORDS","h,b->v3",ped,true)
    local yaw=read(self,"ENTITY::GET_ENTITY_HEADING","h->f32",ped)
    if not (x and y and z and px and py and pz and yaw) then return end
    if not ((x-px)^2+(y-py)^2+(z-pz)^2<1.6^2 and math.abs(yaw)<100) then return end
    local c,s=math.cos(yaw),math.sin(yaw)
    return {x=x+.025*c,y=y+.025*s,z=z-.218,yaw=yaw+math.pi/2,c=c,s=s}
end

local function lookup(self,p)
    for _,mission in {true,false} do
        local h=read(self,"OBJECT::GET_CLOSEST_OBJECT_OF_TYPE","v3,f32,u64,u64,b->h",
            p.x,p.y,p.z,.6,self.model,0,mission)
        if type(h)~="string" then return false end
        if self.api.native.handle_valid(h) then return true,h end
    end
    return true,nil
end

local function ours(self,h)
    if h==self.actor then return false end
    local exists=read(self,"ENTITY::DOES_ENTITY_EXIST","h->b",h)
    if exists~=true then return exists end
    local model=read(self,"ENTITY::GET_ENTITY_MODEL","h->u64",h)
    if type(model)~="string" then return nil end
    return model:upper()==self.model:upper()
end

local function resolve(self)
    local p=self.pending
    local ok,h=lookup(self,p)
    if not ok or not h or not ours(self,h) then return end
    local x,y,z=read(self,"ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if not (x and y and z and (x-p.x)^2+(y-p.y)^2+(z-p.z)^2<.09^2) then return end
    self.pending=nil
    self.handle=h
    self.discard=p.cancelled
end

local function discard(self)
    local h=self.handle
    if not h then return end
    self.discard=true
    local owned=ours(self,h)
    if owned==true then
        read(self,"OBJECT::DELETE_OBJECT","buf->",buffer.fromstring(h))
        owned=ours(self,h)
    end
    if owned==false then
        self.handle,self.placed,self.discard=nil,nil,nil
    end
end

local function place(self,p)
    local h=self.handle
    local owned=ours(self,h)
    if owned~=true then
        if owned==false then self.handle,self.placed=nil,nil end
        return
    end
    local call=self.api.native.call
    if not self.placed then
        if not pcall(call,"ENTITY::SET_ENTITY_COLLISION","h,b,b,b->",h,false,false,false)
            or not pcall(call,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",h,true) then
            discard(self)
            return
        end
        self.placed=true
    end
    pcall(call,"ENTITY::SET_ENTITY_HEADING","h,f32->",h,p.yaw)
    pcall(call,"ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",h,p.x,p.y,p.z,false,false,false,0)
end

function Case:tick(dt,ped,phase)
    if self.closed then return end
    local actor=if phase=="carry" and type(ped)=="string" and #ped==16 then ped else nil
    if actor~=self.actor then
        if self.pending then self.pending.cancelled=true end
        if self.handle then self.discard=true end
        self.actor,self.bone,self.elapsed=actor,nil,0
    end
    if self.pending then resolve(self) end
    if self.discard then discard(self) return end
    if not actor or self.pending then return end
    self.elapsed+=math.clamp(dt,0,.25)
    if not self.handle and self.elapsed<.45 and
        (read(self,"ENTITY::GET_ENTITY_SPEED","h->f32",actor) or 0)<.15 then return end
    local p=palm(self,actor)
    if not p then discard(self) return end
    if self.handle then place(self,p) return end
    if not self.model then
        local model=self.api.mm3_64("prop_am_fishing_tacklebox_01a")
        if read(self,"STREAMING::IS_MODEL_VALID","u64->b",model)~=true then return end
        self.model=model
    end
    -- Queue just outside the character's collision volume. Save the exact
    -- request location; the hand may move before streaming completes.
    local spawn={x=p.x+.42*p.c,y=p.y+.42*p.s,z=p.z}
    local healthy,existing=lookup(self,spawn)
    if not healthy or existing then return end
    local accepted=read(self,"VISE::_CREATE_OBJECT","u64,v3,b->i32",self.model,spawn.x,spawn.y,spawn.z,false)
    if accepted==1 then self.pending=spawn end
end

function Case:cleanup(reason)
    if self.closed then return end
    self.closed=true
    if reason=="shutdown" then return end
    if self.pending then resolve(self) end
    discard(self)
end
return Case
