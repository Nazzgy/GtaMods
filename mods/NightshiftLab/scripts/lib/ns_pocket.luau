-- Read-only view of the current protagonist's pocket stack.
local Pocket={}
Pocket.__index=Pocket
local ITEM,SLOT=0x86C4F67D,0xDFB35A06
local function integer(x,min,max)
    return type(x)=="number" and x>=min and x<=max and x%1==0
end

function Pocket.new(native)
    return setmetatable({native=native},Pocket)
end

local function inspect(native,ped)
    local call=native.call
    if type(ped)~="string" or not native.handle_valid(ped) or call("PLAYER::PLAYER_PED_ID","->h")~=ped then
        return nil,"Active character unavailable or changed."
    end

    -- VISE returns signed i32 IDs. Negative values other than -1 can be valid.
    local inv=call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED","h->i32",ped)
    if not integer(inv,-2147483648,2147483647) or inv==0 or inv==-1 then
        return nil,"Invalid character inventory."
    end
    local count=call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID","i32,u32,b->i64",inv,ITEM,false)
    if not integer(count,0,5) then return nil,"Unknown stack size." end
    if count==0 then return {inv=inv,count=0} end

    local g=buffer.create(64)
    if call("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID","i32,buf,u32,u32,buf->b",
        inv,buffer.create(64),ITEM,SLOT,g)~=true then return nil,"Stack not found." end
    local guid=buffer.readstring(g,0,16)
    if guid==string.rep("\0",16) or guid==string.rep("\255",16) then
        return nil,"Invalid stack identifier."
    end
    local data=buffer.create(160)
    if call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM","i32,buf,buf,b->b",inv,g,data,false)~=true
        or buffer.readstring(data,0,16)~=guid or buffer.readu32(data,16)~=ITEM
        or buffer.readu32(data,36)~=SLOT or buffer.readu32(data,48)~=count then
        return nil,"Stack quantity could not be confirmed."
    end
    return {inv=inv,count=count,guid=guid}
end

local function checked(native,ped)
    local ok,s,reason=pcall(inspect,native,ped)
    if not ok then return nil,"Inventory unavailable." end
    return s,reason
end

function Pocket:read(ped)
    local s,reason=checked(self.native,ped)
    if not s then return nil,reason end
    table.freeze(s)
    return s
end

return Pocket
