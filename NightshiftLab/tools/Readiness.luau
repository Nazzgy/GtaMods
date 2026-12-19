-- Optional short-lived QA check. No movement, registration, spawning, or save writes.
-- Copy into scripts temporarily during an active story session, then remove it.
local H=require("vise_helpers")
local Flow=require("ns_flow")
local props=require("ns_props").new(vise,Flow.points)
local finished=false
local timer=0
vise.on_tick(function(dt)
    if finished then return end
    timer+=dt
    if timer<.6 or not H.player_ped() then return end
    finished=true
    local ready=0
    for _,item in props.items do
        local model=item.name
        local accepted,found=pcall(vise.native.call,"STREAMING::IS_MODEL_VALID","u64->b",vise.mm3_64(model))
        if accepted and found then ready+=1 else vise.log("NS check: missing "..model) end
    end
    local spot=Flow.points.bench
    local has,x,y=H.get_waypoint_coords()
    local match=has and (x-spot.x)^2+(y-spot.y)^2<75^2
    local ok,fx,fy,fz=H.entity_coords(H.player_ped(),true)
    local near=ok and Flow.near({x=fx,y=fy,z=fz})
    vise.log("NS check: models="..ready.."/"..#props.items.." active_waypoint="..tostring(has).." garage_route="..tostring(match).." near_garage="..tostring(near))
    for _,name in {"VISE::_ADD_CASH","VISE::_CREATE_OBJECT","VISE::_SET_INTERACTION_PROMPT_TEXT","PLAYER::_REGISTER_STANDALONE_INTERACTION"} do
        if not vise.native.resolve(name) then vise.log("NS check: missing native "..name) end
    end
    vise.log("NS check: complete")
end)
