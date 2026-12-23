local T=require("vise_test")

local function setup(seat,gameplay)
    T.reset()
    T.fake("ENTITY::_HAS_ENTITY_TAG","b",false)
    T.fake("CAMERA::IS_GAMEPLAY_CAM_RENDERING","b",gameplay)
    T.fake("CAMERA::IS_SCREEN_FADED_IN","b",true)
    T.fake("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","b",false)
    T.fake("PLAYER::PLAYER_PED_ID","h",37)
    T.fake("ENTITY::DOES_ENTITY_EXIST","b",true)
    T.fake("PED::IS_PED_SITTING_IN_ANY_VEHICLE","b",true)
    T.fake("PED::GET_VEHICLE_PED_IS_USING","h",48)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",seat)
    T.fake("ENTITY::GET_ENTITY_MODEL","u64",12)
    T.fake("VEHICLE::IS_VEHICLE_MODEL","b",false)
    T.fake("VEHICLE::IS_THIS_MODEL_A_CAR","b",true)
    T.fake("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","u32",0)
    T.fake("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","b",true)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON","b",false)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON","b",false)
    T.fake("VEHICLE::_GET_VEHICLE_MOD_ITEM_SLOT","u32",123)
    T.wait(35)
end

local function tap(k)
    T.hold(k)
    T.wait(35)
    T.release(k)
    T.wait(35)
end


local parts={0x7F85275C,0xA20F4FC3,0x9CCD770E,0x4FD248B1,0xE98F6CA0,0xECEABCD5,0xF9678BE7,0x5497BF7D,0x5A5C160C,0x56E03AD1}
local traffic="VEHICLE::_SET_VEHICLE_AI_CAN_USE_SIREN"
local function gstart(police)
    setup(37,true)
    T.fake("VEHICLE::IS_VEHICLE_MODEL","b",true)
    T.fake("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","b",police)
end
local tone="VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE"
local mute="VEHICLE::SET_VEHICLE_HAS_MUTED_SIRENS"
local flash="VEHICLE::_SET_VEHICLE_SPECIAL_LIGHTS"
local audio="VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON"
local on="VEHICLE::IS_VEHICLE_SIREN_ON"
local function start()
    gstart(false)
    T.fake_seq("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","u32",parts)
end
local brake="VEHICLE::_BRING_VEHICLE_TO_HALT_MS"
local unbrake="VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT"
local road="PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING"
local route="TASK::_TASK_VEHICLE_DRIVE_TO_COORD_2"
local relative="ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS"
local scale="VEHICLE::_SET_VEHICLE_DEFORMATION_SCALE"
local body="VEHICLE::SET_VEHICLE_BODY_HEALTH"
local engine="VEHICLE::SET_VEHICLE_ENGINE_HEALTH"
T.test("Existing damage is preserved, new losses are divided by five, a repair is respected",function()
    start()
    T.fake_seq("VEHICLE::GET_VEHICLE_BODY_HEALTH","f32",{.80,.55,.75,1,1})
    T.fake_seq("VEHICLE::GET_VEHICLE_ENGINE_HEALTH","f32",{.65,.55,.63,1,1})
    tap("B")
    T.assert_called(scale,1)
    T.assert_not_called(body)
    T.assert_not_called(engine)
    T.wait(420)
    local b=T.calls(body,"h,f32")
    local e=T.calls(engine,"h,f32")
    assert(#b==1 and math.abs(b[1][2]-.75)<.00001,"body loss")
    assert(#e==1 and math.abs(e[1][2]-.63)<.00001,"engine loss")
    tap("F")
    local sc=T.calls(scale,"h,f32")
    assert(#sc==2 and sc[1][2]==5 and sc[2][2]==1,"deformation reset")
    T.assert_not_called("VEHICLE::SET_VEHICLE_FIXED")
end)
T.test("Stock police model never gets the resistance change",function()
    gstart(true)
    tap("B")
    T.assert_not_called(scale)
    T.assert_not_called(body)
    T.assert_not_called(engine)
end)
