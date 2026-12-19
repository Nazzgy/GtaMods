local T=require("vise_test")
local Motion=require("ns_motion")
local ped=string.rep("x",16)
local function fixture()
    local s={starts={},stops={},releases={},ready=true,logs={},axes={},speed=0}
    local anim={}
    function anim.request_dict(dict) s.request=dict return not s.reject end
    function anim.has_dict_loaded(_) return s.ready end
    function anim.release_dict(name) table.insert(s.releases,name) end
    function anim.play(actor,dict,name,opts)
        table.insert(s.starts,{actor=actor,dict=dict,clip=name,options=opts})
        return {status=s.playStatus or "playing"}
    end
    function anim.stop(actor,dict,name)
        table.insert(s.stops,{actor=actor,dict=dict,clip=name})
    end
    return Motion.new({
        anim=anim,log=function(line) table.insert(s.logs,line) end,
        input={
            is_down=function(key) return s.key==key end,
            pad_axis=function(axis) return s.axes[axis] or 0 end,
        },
        native={call=function(name,sig,actor)
            assert(name=="ENTITY::GET_ENTITY_SPEED" and sig=="h->f32" and actor==ped)
            return s.speed
        end},
    }),s
end
T.test("cooler triggers just one finite upper-body reach, never a walking grip",function()
    local m,s=fixture()
    m:tick(.1,ped,"carry")
    local c=s.starts[1]
    T.equal(c.dict,"ambient@scenarios@carry@pickup@box@1@male_a@average@stand_enter")
    T.equal(c.clip,"enter_back_lf")
    local o=c.options
    assert(o.upper_body and o.secondary and o.movable and not o.loop and not o.hold_last_frame)
    assert(not o.auto_request and not o.pos and not o.rot and o.duration_ms>=800 and o.duration_ms<=1000)
    for _=1,7 do m:tick(.1,ped,"carry") end
    T.equal(#s.stops,0)
    for _=1,4 do m:tick(.1,ped,"carry") end
    T.equal(#s.stops,1)
    for _=1,600 do m:tick(.1,ped,"carry") end
    T.equal(#s.starts,1)
    T.equal(#s.logs,1)
    T.equal(#s.releases,1)
    T.equal(s.stops[1].clip,c.clip)
    T.equal(s.stops[1].dict,c.dict)
    m:tick(.1,ped,"cook")
    T.equal(s.starts[2].clip,"idle_a")
    m:tick(.1,ped,"idle")
    m:tick(.1,ped,"carry")
    m:cleanup("reload")
    T.equal(#s.stops,3)
    T.equal(#s.logs,3)
end)
T.test("walking, keyboard or left stick cancels the exact active clip and blocks replay",function()
    for _,phase in {"carry","cook"} do
        for _,source in {"speed","keys","stick"} do
            local m,s=fixture()
            m:tick(.01,ped,phase)
            if source=="speed" then s.speed=.35 elseif source=="keys" then s.key="A" else s.axes.LY=-.6 end
            m:tick(.01,ped,phase)
            T.equal(#s.stops,1)
            T.equal(s.stops[1].actor,ped)
            T.equal(s.stops[1].clip,s.starts[1].clip)
            T.equal(s.stops[1].dict,s.starts[1].dict)
            s.speed,s.key,s.axes=0,nil,{}
            m:tick(.01,ped,phase)
            T.equal(#s.starts,1)
        end
    end
end)
T.test("failed and moving requests cannot play later or stop another task",function()
    for _,source in {"moving","loading","denied","unavailable"} do
        local m,s=fixture()
        if source=="moving" then s.key="W"
        elseif source=="loading" then s.ready=false
        elseif source=="denied" then s.reject=true
        else s.playStatus="unavailable" end
        for _=1,7 do m:tick(.1,ped,"carry") end
        s.ready,s.reject,s.key,s.playStatus=true,false,nil,nil
        m:tick(.01,ped,"carry")
        m:tick(.1,ped,"idle")
        T.equal(#s.logs,0)
        T.equal(#s.stops,0)
        T.equal(#s.starts,if source=="unavailable" then 1 else 0)
    end
end)
T.test("only one short one-shot at the bench; no looping or retries",function()
    local m,s=fixture()
    for _=1,70 do m:tick(.1,ped,"cook") end
    T.equal(#s.starts,1)
    local clip=s.starts[1]
    T.equal(clip.actor,ped)
    T.equal(clip.clip,"idle_a")
    assert(clip.options.upper_body and clip.options.secondary and clip.options.movable)
    assert(not clip.options.loop and not clip.options.auto_request)
    assert(clip.options.duration_ms<=1800)
    T.equal(#s.stops,1)
    m:tick(.1,ped,"idle")
    T.equal(#s.releases,1)
    m:tick(.1,ped,"cook")
    m:tick(.1,nil,"idle")
    T.equal(#s.stops,2)
    m:cleanup("reload")
    T.equal(#s.stops,2)
end)
T.test("late animation cannot fire in the aisle",function()
    local m,s=fixture()
    s.ready=false
    m:tick(.1,ped,"cook")
    m:tick(.1,ped,"idle")
    s.ready=true
    m:tick(.1,ped,"pack")
    T.equal(#s.starts,0)
    T.equal(#s.releases,1)
end)
