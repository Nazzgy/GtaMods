local T=require("vise_test")
local Prompt=require("ns_prompt")
local function mock()
    local state={pressed=false,created=0,removed=0}
    local api={}
    function api.at(x,y,z,text)
        state.created+=1
        state.label=text
        return state.created,state.warn
    end
    function api.remove(_) state.removed+=1 return true end
    function api.exists(_) return true end
    function api.set_text(_,label) state.label=label return true end
    function api.pressed(_) return state.pressed end
    return state,Prompt.new(api,{bench={x=10,y=20,z=30}})
end
T.test("revoke old interactions before accepting a new offer",function()
    local sim,p=mock()
    local offer={station="bench",serial=1,label="Buy",action="order",delta=-80}
    p:poll(.01,offer)
    sim.pressed=true
    T.equal(p:poll(.02,offer),false)
    T.equal(p:poll(.2,offer),true)
    local nextOffer=table.clone(offer)
    nextOffer.serial=2
    T.equal(p:poll(.01,nextOffer),false)
    T.equal(sim.removed,1)
    -- A new prompt must wait for the 350ms debounce, then can be revoked independently.
    T.equal(sim.created,1)
    sim.pressed=false
    T.equal(p:poll(.35,nextOffer),false)
    T.equal(sim.created,2)
    p:poll(.1,nil)
    T.equal(sim.removed,2)
end)
T.test("never accept purchases with a missing text label",function()
    local sim,p=mock()
    sim.warn="no words"
    sim.pressed=true
    local offer={station="bench",serial=1,label="Buy",action="order",delta=-80}
    p:poll(.2,offer)
    T.equal(p:poll(.3,offer),false)
    T.equal(sim.removed>=1,true)
end)
