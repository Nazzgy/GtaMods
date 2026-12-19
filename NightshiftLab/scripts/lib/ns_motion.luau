-- Only one bounded reach per phase. Never bind a prop or loop a carry task:
-- the stock grip can prevent locomotion even with secondary + movable.
local Motion={}
Motion.__index=Motion
local gestures={
    carry={
        dict="ambient@scenarios@carry@pickup@box@1@male_a@average@stand_enter",
        clip="enter_back_lf",duration=950,rate=2.3,loadWindow=.35,
    },
    cook={
        dict="ambient@scenarios@stand@workbench@clean@carpart@male_a@average@idles@idle_lo",
        clip="idle_a",duration=1650,rate=1,loadWindow=.6,
    },
}

function Motion.new(api)
    return setmetatable({anim=api.anim,api=api},Motion)
end

local function moving(api,ped)
    local input=api.input
    if input and input.is_down then
        for _,k in {"W","A","S","D"} do
            if input.is_down(k) then return true end
        end
    end
    if input and input.pad_axis then
        if math.abs(input.pad_axis("LX"))>.08 or math.abs(input.pad_axis("LY"))>.08 then return true end
    end
    if api.native then
        local speed=api.native.call("ENTITY::GET_ENTITY_SPEED","h->f32",ped)
        return type(speed)~="number" or speed>.15
    end
    return false
end

function Motion:release()
    local g=self.gesture
    if self.started then pcall(self.anim.stop,self.actor,g.dict,g.clip,8) end
    if self.loaded then pcall(self.anim.release_dict,g.dict) end
    self.started,self.loaded,self.done=false,false,true
end

function Motion:tick(dt,ped,phase)
    if not self.anim or self.closed then return end
    local g=gestures[phase]
    if not g or type(ped)~="string" or #ped~=16 then
        self:release()
        self.actor,self.gesture=nil,nil
        return
    end
    if self.actor~=ped or self.gesture~=g then
        self:release()
        self.actor,self.gesture,self.time,self.done=ped,g,0,false
    end
    if self.done then return end
    -- Cancel even before animation playback if the player already moved.
    -- Keep the phase latched so releasing a key cannot replay the reach.
    local checked,walking=pcall(moving,self.api,ped)
    if not checked or walking then self:release() return end
    self.time+=math.clamp(dt,0,.25)
    if self.started then
        if self.time>=g.duration/1000 then self:release() end
        return
    end
    if self.time>g.loadWindow then self:release() return end
    if not self.loaded then
        local ok,accepted=pcall(self.anim.request_dict,g.dict)
        if not ok or not accepted then self:release() return end
        self.loaded=true
    end
    local ok,ready=pcall(self.anim.has_dict_loaded,g.dict)
    if not ok or not ready then return end
    local played,result=pcall(self.anim.play,ped,g.dict,g.clip,{
        blend_in=5,blend_out=5,rate=g.rate,loop=false,hold_last_frame=false,
        upper_body=true,secondary=true,movable=true,duration_ms=g.duration,auto_request=false,
    })
    if not played or type(result)~="table" or result.status~="playing" then
        self:release()
        return
    end
    self.started,self.time=true,0
    if self.api.log then pcall(self.api.log,"Nightshift | gesture "..phase.." started: "..g.clip) end
end

function Motion:cleanup()
    self:release()
    self.closed=true
end
return Motion
