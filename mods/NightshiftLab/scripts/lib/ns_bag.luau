-- Single-player, 1.0.2.1. Read-only. Record layout and zero-based enumeration:
-- https://github.com/ACDevkit/Kerosene/blob/main/src/inventory.cpp
-- The Stash Bag is a child of the equipped carrier, not of the character.
local Bag={}
Bag.__index=Bag
local CHARACTER=0x4F31C2D3
local CARRIER,CARRIER_SLOT=0xADD53A2D,0x5E21B84F
local PRIMARY,SECONDARY=0x2A0DE6F6,0x42ED18B0
local BAG_TYPES={[0x970D49AE]=true,[0x8C703474]=true,[0x0F8B3AA4]=true}
local BRICK,GOODS_SLOT=0xE60D02F5,0xE2F17C38
local ZERO,INVALID=string.rep("\0",16),string.rep("\255",16)

function Bag.new(native)
    return setmetatable({native=native},Bag)
end

local function checkGuid(id)
    assert(id~=ZERO and id~=INVALID,"Missing inventory identifier.")
    return id
end

local function readInventory(native,ped)
    local call=native.call
    assert(type(ped)=="string" and native.handle_valid(ped) and call("PLAYER::PLAYER_PED_ID","->h")==ped,
        "Active character unavailable.")
    local inv=call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED","h->i32",ped)
    -- Character inventories may be negative signed IDs.
    assert(type(inv)=="number" and inv%1==0 and inv>=-2147483648 and inv<=2147483647
        and inv~=-1 and inv~=0,"Invalid inventory.")

    local function record(id)
        local key,out=buffer.create(64),buffer.create(160)
        buffer.writestring(key,0,checkGuid(id))
        assert(call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM","i32,buf,buf,b->b",inv,key,out,false)==true
            and buffer.readstring(out,0,16)==id and buffer.readu8(out,60)==0,"Inventory record missing or expired.")
        return out
    end
    local function anchor(item,slot)
        local key=buffer.create(64)
        local found=call("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID","i32,buf,u32,u32,buf->b",
            inv,buffer.create(64),item,slot,key)
        if found==false then return nil end
        assert(found==true,"Inventory lookup failed.")
        local row=record(buffer.readstring(key,0,16))
        assert(buffer.readu32(row,16)==item and buffer.readu32(row,36)==slot,"Unexpected anchor.")
        return checkGuid(buffer.readstring(row,20,16))
    end

    local character=anchor(0x350BCC77,0x3DABBFA7) or anchor(0x86C4F67D,0xDFB35A06)
    assert(character,"No active character inventory.")
    local owner=record(character)
    assert(buffer.readu32(owner,16)==CHARACTER,"Unexpected inventory owner.")
    -- Check identity across the entire scan, including cargo in different bags.
    local seen={[character]=true}
    local function children(parent,row,limit,visit)
        local n=buffer.readu32(row,56)
        assert(n<=limit,"Invalid child count.")
        local key=buffer.create(64)
        buffer.writestring(key,0,parent)
        for i=0,n-1 do
            local child=buffer.create(160)
            assert(call("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD","i32,buf,i32,buf->b",inv,key,i,child)==true
                and buffer.readstring(child,20,16)==parent and buffer.readu8(child,60)==0,"Incomplete inventory scan.")
            -- Quantity is a signed 64-bit field. Reject negatives and overflow.
            assert(buffer.readu32(child,52)==0 and buffer.readu32(child,48)>0,"Invalid child quantity.")
            local id=checkGuid(buffer.readstring(child,0,16))
            assert(not seen[id] and id~=parent,"Duplicate inventory record.")
            seen[id]=true
            visit(id,child)
        end
    end

    local parent,key=buffer.create(64),buffer.create(64)
    buffer.writestring(parent,0,character)
    assert(call("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID","i32,buf,u32,u32,buf->b",
        inv,parent,CARRIER,CARRIER_SLOT,key)==true,"No carried bag slot.")
    local carrier=checkGuid(buffer.readstring(key,0,16))
    local carrierRow=record(carrier)
    assert(carrier~=character and buffer.readstring(carrierRow,20,16)==character
        and buffer.readu32(carrierRow,16)==CARRIER and buffer.readu32(carrierRow,36)==CARRIER_SLOT,
        "Unexpected carrier.")
    seen[carrier]=true
    local result={inv=inv,character=character,carrier=carrier,bags=0,count=0}
    local slots={}
    children(carrier,carrierRow,2,function(id,row)
        local slot=buffer.readu32(row,36)
        assert((slot==PRIMARY or slot==SECONDARY) and not slots[slot] and BAG_TYPES[buffer.readu32(row,16)]
            and buffer.readu32(row,48)==1,"Unexpected bag.")
        slots[slot]={id=id,row=row}
        result.bags+=1
    end)
    -- Legacy .bag and .slot track the primary slot independently of child order.
    for _,slot in {PRIMARY,SECONDARY} do
        local bag=slots[slot]
        if not bag then continue end
        if not result.bag then result.bag,result.slot=bag.id,slot end
        children(bag.id,bag.row,64,function(_,row)
            assert(buffer.readu32(row,36)==GOODS_SLOT
                and buffer.readu32(row,56)==0,"Unexpected bag contents.")
            if buffer.readu32(row,16)==BRICK then
                local quantity=buffer.readu32(row,48)
                assert(quantity>0 and quantity+result.count<=65535,"Invalid commodity quantity.")
                result.count+=quantity
            end
        end)
    end
    assert(call("PLAYER::PLAYER_PED_ID","->h")==ped,"Active character changed.")
    return table.freeze(result)
end

function Bag:read(ped)
    local ok,result=pcall(readInventory,self.native,ped)
    if not ok then return nil,"Could not verify the active character's Stash Bag." end
    return result
end

return Bag
