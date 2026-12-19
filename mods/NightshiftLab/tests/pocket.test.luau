local T=require("vise_test")
local Pocket=require("ns_pocket")
local ped=string.rep("A",16)
local other=string.rep("B",16)
local guid=string.rep("G",16)

local function fake()
    local g={ped=ped,inv=-1073741822,count=2,guid=guid,writes=0,lookups=0,code=1}
    local function call(name,sig,a,b,c,d,e)
        if g.fail==name then error("native offline") end
        if name=="PLAYER::PLAYER_PED_ID" then return g.ped end
        if name=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then
            assert(sig=="h->i32" and a==g.ped)
            return g.inv
        end
        if name=="INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID" then
            assert(sig=="i32,u32,b->i64" and a==g.inv and b==0x86C4F67D and c==false)
            return g.count
        end
        if name=="INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID" then
            g.lookups+=1
            assert(sig=="i32,buf,u32,u32,buf->b" and a==g.inv and buffer.len(b)==64 and buffer.len(e)==64)
            assert(c==0x86C4F67D and d==0xDFB35A06)
            buffer.writestring(e,0,g.guid)
            return not g.noGuid
        end
        if name=="INVENTORY::INVENTORY_GET_INVENTORY_ITEM" then
            assert(sig=="i32,buf,buf,b->b" and a==g.inv and buffer.readstring(b,0,16)==g.guid)
            assert(buffer.len(c)==160 and d==false)
            buffer.writestring(c,0,g.guid)
            buffer.writeu32(c,16,g.item or 0x86C4F67D)
            buffer.writeu32(c,36,g.slot or 0xDFB35A06)
            buffer.writeu32(c,48,g.detail or g.count)
            return not g.noItem
        end
        error(name)
    end
    return Pocket.new({call=call,handle_valid=function(h)return h==ped or h==other end}),g
end

T.test("pocket: signed inventory ID, exact GUID and stack size. No write when empty",function()
    local p,g=fake()
    g.count=0
    local s=p:read(ped)
    assert(s.count==0 and s.guid==nil and s.inv==g.inv and g.lookups==0)
    assert(p.remove==nil and g.writes==0)
    g.count=5
    s=p:read(ped)
    assert(s.count==5 and s.guid==guid and s.inv==g.inv and g.writes==0)
end)

T.test("pocket: bad quantities, invalid inventory, unavailable natives and inconsistent reads fail closed",function()
    for key,value in {inv=0,count=6,detail=4,item=123,slot=1,guid=string.rep("\0",16),noGuid=true,noItem=true,
        fail="INVENTORY::INVENTORY_GET_INVENTORY_ITEM",ped=other} do
        local p,g=fake()
        g[key]=value
        local s,why=p:read(ped)
        assert(not s and type(why)=="string" and g.writes==0,key)
    end
    for _,count in {-1,1.5,math.huge,"1"} do
        local p,g=fake()
        g.count=count
        assert(not p:read(ped))
    end
end)

T.test("pocket is read only and stops following a previous character",function()
    local p,g=fake()
    assert(p:read(ped))
    g.ped=other
    T.equal(p:read(ped),nil)
    T.equal(p.remove,nil)
end)
