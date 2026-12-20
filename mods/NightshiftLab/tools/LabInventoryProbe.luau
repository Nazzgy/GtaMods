-- Optional read-only test probe for a disposable session. Keep the log private.
-- Coordinates are in-game world units. wp is distance from the active waypoint
-- to the lab entrance, or -1 without a waypoint. Never logs item GUIDs.
local H=require("vise_helpers")
local G=require("ns_garage")
local W=require("ns_wallet").new(vise.native)
local B=require("ns_bag").new(vise.native)
local P=require("ns_pocket").new(vise.native)
local S=require("ns_store").new(vise.gameui,W,require("ns_seed"))
local preverr,elapsed=nil,0
local actor,previous=0,nil
local function run()
    local ped=H.player_ped()
    if not ped or H.is_player_switch_in_progress() then return end
    local ok,x,y,z=H.entity_coords(ped,true)
    if not ok or not S:sync() then return end
    local s=S.state
    if ped~=previous then actor+=1 previous=ped end
    local foot=vise.native.call("PED::IS_PED_ON_FOOT","h->b",ped)
    local inside=G.inside({x=x,y=y,z=z,foot=foot})
    local cash=W:balance()
    local bank=vise.native.call("VISE::_GET_BANK_BALANCE","u32->i64",0)

    local bag=B:read(ped)
    local pocket=P:read(ped)
    local has,wx,wy=H.get_waypoint_coords()
    local wp=if has then math.floor(((wx-G.drive.x)^2+(wy-G.drive.y)^2)^.5) else -1
    local a,b=G.localCoords({x=x,y=y})
    local h,head=H.entity_heading(ped)
    local okcam,_,_,rz=pcall(vise.native.call,"CAMERA::GET_GAMEPLAY_CAM_ROT","i32->v3",2)
    local yaw=if okcam and type(rz)=="number" then rz else -1
    local str=string.format("gen=%s pos=%.2f %.2f %.2f d=%.2f v=%.2f head=%.2f cam=%.2f wp=%d cash=%s bags=%s bricks=%s pocket=%s kits=%d batch=%d ready=%s site=%d crew=%d stored=%d phone=%s",
        tostring(S.gen),x,y,z,a,b,head or -1,yaw,wp,tostring(cash),tostring(bag and bag.bags),tostring(bag and bag.count),tostring(pocket and pocket.count),
        s.kits,s.batches,tostring(s.ready),s.site,s.workers,s.stored,tostring(vise.gameui.phone.is_open()))
    vise.log("NSQA "..str.." bank="..tostring(bank).." actor="..actor.." inside="..tostring(inside))
end
vise.on_tick(function(dt)
    if vise.input.just_pressed("ESCAPE") then vise.log("NSQA stop") end
    elapsed+=dt
    if elapsed<.55 then return end
    elapsed=0
    local ok,err=pcall(run)
    if not ok and err~=preverr then vise.log("NSQA error: "..tostring(err)) preverr=err end
end)
