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
local tagAdd="ENTITY::_ADD_ENTITY_TAG"
local tagRemove="ENTITY::_REMOVE_ENTITY_TAG"
local function reconnect()
    gstart(false)
    T.fake_seq("VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE","u32",parts)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_ON","b",true)
    T.fake("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON","b",true)
end
T.test("A driver change releases our tag without waiting for another hotkey",function()
    reconnect()
    T.fake_seq("VEHICLE::_IS_LAW_ENFORCEMENT_VEHICLE","b",{false,false,true,true,false})
    tap("N")
    T.wait(255)
    T.assert_called(tagAdd,1)
    T.assert_not_called(tagRemove)
    T.fake("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h",50)
    T.wait(4300)
    T.assert_called(tagRemove,1)
    T.assert_not_called(traffic)
end)
