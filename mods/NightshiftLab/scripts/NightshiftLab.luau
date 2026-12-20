-- Nightshift Lab 0.4.5 | VISE 0.9.1 | offline story mode
local H=require("vise_helpers")
local Nav=require("world_nav")
local Wallet=require("ns_wallet").new(vise.native)
local Profile=require("ns_store").new(vise.gameui,Wallet,require("ns_seed"))
local Store=require("ns_trade").new(Profile,require("ns_pocket").new(vise.native),vise.events)
local Phone=require("ns_phone").new(vise.gameui)
local Flow=require("ns_flow")
local flow=Flow.new(Store)
local Props=require("ns_props").new(vise,Flow.points)
local Collection=require("ns_collection").new(Props,Store,flow,require("ns_bag").new(vise.native))
local Motion=require("ns_motion").new(vise)
local Case=require("ns_case").new(vise)
local Prompt=require("ns_prompt").new(require("prompt_helpers"),Flow.points)
local Garage=require("ns_garage")
local home=Garage.points.entry
local navId,saveGen
local navRetry,probe,diagnostics=0,0,0
local wasClose,wasInside,announced=false,false,false
local previousError,lastStatus,lastStatusLine
local function log(line) vise.log("Nightshift 0.4 | "..line) end
local function status(line)
    if line~=lastStatus then lastStatus=line log(line) end
end
local function notice(line)
    if not line then return end
    if vise.subtitle and vise.subtitle.show then
        local ok,id=pcall(vise.subtitle.show,line,if flow.phase=="cook" then 1550 else 4200)
        if ok and id then return end
    end
    if vise.gameui and vise.gameui.notice then pcall(vise.gameui.notice,"toast","Nightshift",line,nil,4) end
end

local function position()
    if not vise.native.available() or H.is_player_switch_in_progress() then return nil end
    local ped=H.player_ped()
    if not ped then return nil end
    local ok,x,y,z=H.entity_coords(ped,true)
    if not ok or type(x)~="number" or type(y)~="number" or type(z)~="number" or (x==0 and y==0) then return nil end
    local okAlive,dead=pcall(vise.native.call,"ENTITY::IS_ENTITY_DEAD","h->b",ped)
    if not okAlive or dead~=false then return nil end
    local p={ped=ped,x=x,y=y,z=z,foot=false}
    if Flow.near(p) then
        local okFoot,foot=pcall(vise.native.call,"PED::IS_PED_ON_FOOT","h->b",ped)
        local okVeh,inVeh=pcall(vise.native.call,"PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,true,false,false)
        p.foot=okFoot and foot==true and okVeh and inVeh==false
    end
    return p
end
local function navigate(q)
    -- This waypoint belongs to the player. Never clear a later player waypoint on unload.
    local ok=pcall(vise.native.call,"HUD::_SET_NEW_WAYPOINT_AT_COORD","f32,f32,f32,i32->",q.x,q.y,q.z,0)
    if not ok then log("waypoint unavailable") end
    return ok
end
local Van=require("ns_van")
local Supply=require("ns_supply")
local supply=Supply.new(Store,Van.new(vise),Supply.marker(Nav,navigate,H.get_waypoint_coords))
local function pause()
    supply:reset()
    Collection:reset()
    Prompt:hide()
    flow:reset()
    wasInside,wasClose=false,false
    Motion:tick(.1,nil,"idle")
    Case:tick(.1,nil,"idle")
    Props:tick(.1,false)
end
local function mapTick(dt)
    Nav.tick()
    navRetry-=dt
    if navRetry<=0 then
        navRetry=5
        if navId then
            local ok,found=pcall(vise.native.call,"MAP::DOES_BLIP_EXIST","i32->b",navId)
            if ok and found==false then
                local good,x,y=pcall(vise.native.call,"MAP::GET_BLIP_COORDS","i32->v3",navId)
                if good and x==0 and y==0 then Nav.remove_blip(navId) navId=nil end
            end
        end
        if not navId then
            navId=Nav.add_coord_blip(home.x,home.y,home.z,{style=0xFA79D23F,color=Nav.COLORS.YELLOW,scale=.85})
            if navId then log("Abandoned Garage blip registered") end
        end
    end
end
local function tick(dt)
    dt=math.clamp(dt,0,.25)
    local request=Phone:tick(dt)
    probe+=dt
    if not wasClose and not request and probe<.25 then return end
    local elapsed=probe
    probe=0
    local p=position()
    if not p then
        if wasClose or flow.owner or supply.job then pause() end
        status("waiting for player")
        return
    end
    local ready,reason=Store:sync(p.ped,elapsed,request~=nil)
    local receipt=Store:takeNotice()
    if receipt then
        flow.serial+=1
        if not ready then flow.shift=false end
        notice(receipt)
    end
    if not ready then
        if wasClose or flow.owner or supply.job then pause() end
        status("save unavailable: "..tostring(reason))
        if request then notice(reason) end
        return
    end
    if saveGen~=Store.gen then
        if saveGen~=nil then
            pause()
            if navId then Nav.remove_blip(navId) navId=nil end
        end
        saveGen=Store.gen
        navRetry=0
    end
    status("player and save ready")
    mapTick(elapsed)
    local near=Flow.near(p)
    Props:tick(elapsed,near,Store.state,Store.gen)
    wasClose=near
    diagnostics-=elapsed
    if diagnostics<=0 then
        diagnostics=15
        local n=0
        for _ in pairs(Phone.ids) do n+=1 end
        local reading=Wallet:balance()
        local summary="phone="..tostring(Phone.tile~=nil).." contacts="..n.." wallet="..tostring(reading~=nil).." map="..tostring(navId~=nil)
        if summary~=lastStatusLine then log(summary) lastStatusLine=summary end
        if not announced and Phone.tile and navId then
            announced=true
            notice("Select Nightshift for the garage. Call Mia outside for a supply run.")
        end
    end
    if request then log("phone action: "..request) end
    local supplyMessage
    request,supplyMessage=supply:update(elapsed,p,request,flow.pending)
    if request=="route" then navigate(Garage.drive) end
    local offer=flow:update(elapsed,p,request)
    local inside=Flow.inside(p)
    if inside and not wasInside and Store.state then
        log("arrived inside the Abandoned Garage")
        if Store.state.ready then notice("Your brick is waiting on the workbench.")
        elseif Store.state.stored>0 then notice("Lab storage: "..Store.state.stored.." baggies. Refill at the workbench.")
        else notice("Start at the cooler. Call Mia inside for a kit or outside for a van.") end
    end
    wasInside=inside
    local phoneOpen=vise.gameui.phone and vise.gameui.phone.is_open and vise.gameui.phone.is_open()
    local shown=if phoneOpen then nil else offer
    -- Let the native Cocaine pickup own Interact and the Stash Bag animation.
    local interact=Prompt:poll(elapsed,if shown and shown.action=="brick" then nil else shown)
    local splitKey=vise.input.just_pressed("E")
    local splitPad=vise.input.pad_just_pressed("DPAD_RIGHT")
    local nativeKey=vise.input.is_down("F") or vise.input.pad_is_down("Y")
    local storeAll=(splitKey and vise.input.is_down("SHIFT")) or (splitPad and vise.input.pad_is_down("A"))
    local hint=Collection:tick(elapsed,p,shown,splitKey or splitPad,nativeKey,storeAll)
    if hint then notice(hint) end
    if interact then
        local fresh=position()
        if fresh and Store:sync(fresh.ped,0,true) and Store.gen==saveGen then
            local accepted=flow:press(fresh,offer,false)
            log("interaction "..offer.action.." accepted="..tostring(accepted))
        end
    end
    Motion:tick(elapsed,p.ped,flow.phase)
    Case:tick(elapsed,p.ped,flow.phase)
    local message=flow:takeNotice()
    if supplyMessage then log(supplyMessage) end
    notice(supplyMessage or message)
end
local retry=0
vise.on_tick(function(dt)
    retry-=dt
    if retry>0 then return end
    local ok,err=pcall(tick,dt)
    if not ok then
        if previousError~=tostring(err) then previousError=tostring(err) log("tick error: "..previousError) end
        retry=1
        pcall(pause)
    end
end)
vise.on_unload(function(reason)
    if reason~="shutdown" then
        pcall(supply.reset,supply)
        pcall(Collection.reset,Collection)
        pcall(Prompt.hide,Prompt)
        pcall(Motion.cleanup,Motion,reason)
        pcall(Case.cleanup,Case,reason)
        pcall(Props.cleanup,Props)
        pcall(Phone.cleanup,Phone)
        pcall(Nav.cleanup)
    end
end)
log("script loaded")
