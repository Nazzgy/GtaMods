-- One in-world interaction. Only accept the price and action currently displayed.
local Prompt={}
Prompt.__index=Prompt
function Prompt.new(api,points)
    return setmetatable({api=api,points=points,delay=0},Prompt)
end
function Prompt:hide()
    if self.id and not self.api.remove(self.id) then return false end
    self.id=nil
    return true
end
function Prompt:poll(dt,offer)
    self.delay-=dt
    if not offer then self:hide() return false end
    local key=offer.station.."/"..offer.action.."/"..offer.serial.."/"..offer.delta
    if self.id and (self.key~=key or not self.api.exists(self.id)) then
        if not self:hide() then return false end
    end
    if not self.id then
        if self.delay>0 then return false end
        local spot=self.points[offer.station]
        local id,warning=self.api.at(spot.x,spot.y,spot.z+0.85,offer.label)
        if not id or warning then
            if id then self.api.remove(id) end
            self.delay=1
            if not self.warned then
                self.warned=true
                vise.log("Nightshift: prompt unavailable: "..tostring(warning))
            end
            return false
        end
        self.id,self.key,self.label,self.age=id,key,offer.label,0
        return false
    end
    if self.label~=offer.label then
        if not self.api.set_text(self.id,offer.label) then self:hide() return false end
        self.label=offer.label
    end
    self.age+=dt
    local pressed=self.api.pressed(self.id)
    if pressed and self.age>=0.15 then
        self.delay=.35
        self:hide()
        return true
    end
    return false
end
return Prompt
