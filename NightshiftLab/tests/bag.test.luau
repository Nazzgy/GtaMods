local T=require("vise_test")
local Bag=require("ns_bag")
local ped=string.rep("P",16)
local inv=-1073741822
local function guid(id) return string.rep(id,16) end
local function game()
    local g={ped=ped,inv=inv,seen={},unexpected=false}
    local rows={
        W={0x350BCC77,"C",0x3DABBFA7},
        K={0x86C4F67D,"C",0xDFB35A06},
        C={0x4F31C2D3,"R",0xD07C7F8D,{"W","V","A","K"}},
        A={0xADD53A2D,"C",0x5E21B84F,{"B"}},
        V={1234,"C",777,{"Y"}},
        Y={0x8C703474,"V",444},
        B={0x8C703474,"A",0x2A0DE6F6,{"1","2","3"}},
        ["1"]={0xE60D02F5,"B",0xE2F17C38,{},2},
        ["2"]={0xE60D02F5,"B",0xE2F17C38,{},1},
        ["3"]={0xC4068DE5,"B",0xE2F17C38,{},5},
        ["4"]={0xE60D02F5,"B",0xDFB35A06,{},9},
    }
    g.rows=rows
    local function fill(out,id)
        assert(buffer.len(out)>=160)
        local r=rows[id]
        if not r then return false end
        buffer.writestring(out,0,guid(r.alias or id))
        buffer.writeu32(out,16,r[1])
        buffer.writestring(out,20,guid(r[2]))
        buffer.writeu32(out,36,r[3])
        buffer.writeu32(out,48,r[5] or 1)
        buffer.writeu32(out,56,r[6] or #(r[4] or {}))
        buffer.writeu8(out,60,r.expired or 0)
        buffer.writeu32(out,52,r.high or 0)
        return true
    end
    local function call(name,sig,a,b,c,d,e)
        if name=="PLAYER::PLAYER_PED_ID" then return g.ped end
        if name=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then
            assert(sig=="h->i32" and a==ped)
            return g.inv
        end
        assert(a==inv and buffer.len(b)>=16)
        local parent=buffer.readstring(b,0,16)
        if name=="INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID" then
            assert(sig=="i32,buf,u32,u32,buf->b")
            if c==0xADD53A2D then
                assert(parent==guid("C") and d==0x5E21B84F)
                if not rows.A then return false end
                buffer.writestring(e,0,guid("A"))
                return true
            end
            assert(parent==guid("\0"))
            local key=if c==0x350BCC77 and d==0x3DABBFA7 then "W" elseif c==0x86C4F67D and d==0xDFB35A06 then "K" else nil
            assert(key)
            if not rows[key] then return false end
            buffer.writestring(e,0,guid(key))
            return true
        end
        if name=="INVENTORY::INVENTORY_GET_INVENTORY_ITEM" then
            assert(sig=="i32,buf,buf,b->b" and d==false)
            return fill(c,string.sub(parent,1,1))
        end
        if name=="INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD" then
            assert(sig=="i32,buf,i32,buf->b")
            local key=string.sub(parent,1,1)
            g.seen[key]=true
            if g.drop then error("missing child") end
            return fill(d,rows[key][4][c+1])
        end
        g.unexpected=true
        error(name)
    end
    return Bag.new({call=call,handle_valid=function(h)return h==ped end}),g
end

T.test("bag: count only full bricks in the carried bag and never descend into vehicles",function()
    local b,g=game()
    local s=b:read(ped)
    assert(s.inv==inv and s.character==guid("C") and s.bag==guid("B") and s.bags==1 and s.count==3 and s.slot==0x2A0DE6F6)
    assert(s.carrier==guid("A") and g.seen.A and g.seen.B and not g.seen.C and not g.seen.V and not g.unexpected)
    g.rows.B[4]={}
    assert(b:read(ped).count==0)
end)

T.test("bag: missing bag differs from invalid inventory, pocket is an alternate anchor",function()
    local b,g=game()
    g.rows.W=nil
    g.rows.C[4]={"K","V","A"}
    assert(b:read(ped).count==3)
    g.rows.A[4]={}
    local s=b:read(ped)
    assert(s.carrier==guid("A") and not s.bag and s.bags==0 and s.count==0 and not s.slot and not g.seen.V)
    g.rows.K=nil
    assert(not b:read(ped))
end)

local function both()
    local b,g=game()
    g.rows.A[4]={"D","B"}
    g.rows.B[1]=0x970D49AE
    g.rows.B[4]={"1","3"}
    g.rows["1"][5]=8
    g.rows.D={0x970D49AE,"A",0x42ED18B0,{"5"}}
    g.rows["5"]={0xE60D02F5,"D",0xE2F17C38,{},8}
    return b,g
end

T.test("bag: both carried slots contribute without counting other goods or depending on child order",function()
    local b,g=both()
    local s=b:read(ped)
    assert(s.bags==2 and s.count==16 and s.bag==guid("B") and s.slot==0x2A0DE6F6)
    g.rows.A[4]={"B","D"}
    g.rows.D[1]=0x0F8B3AA4
    local swapped=b:read(ped)
    assert(swapped.count==16 and swapped.bag==s.bag and swapped.slot==s.slot)
    g.rows.A[4]={"D"}
    local second=b:read(ped)
    assert(second.bags==1 and second.bag==guid("D") and second.slot==0x42ED18B0 and second.count==8)
end)

T.test("bag: duplicate slots, repeated GUIDs across bags and invalid second bags fail closed",function()
    for _,mutate in {
        function(g)g.rows.D[3]=0x2A0DE6F6 end,
        function(g)g.rows["5"].alias="1" end,
        function(g)g.rows.D.alias="B" end,
        function(g)g.rows.A[4]={"B","D","D"} end,
        function(g)g.rows.D.expired=1 end,
        function(g)g.rows.D[1]=0x123 end,
        function(g)g.rows["5"][2]="B" end,
    } do
        local b,g=both()
        mutate(g)
        assert(not b:read(ped))
    end
end)

T.test("bag: ambiguous owners, bad records and incomplete scans never imply an empty bag",function()
    for _,mutate in {
        function(g)g.rows.B[2]="V" end,
        function(g)g.rows["1"][2]="V" end,
        function(g)g.rows.B[4]={"1","1"} end,
        function(g)g.rows.A[4]={"B","Y"} end,
        function(g)g.rows.A=nil end,
        function(g)g.rows.A[2]="V" end,
        function(g)g.rows.A[3]=0x123 end,
        function(g)g.rows.A[1]=0x123 end,
        function(g)g.rows.A.expired=1 end,
        function(g)g.rows.B.expired=1 end,
        function(g)g.rows.B[1]=0x123 end,
        function(g)g.rows.B[3]=0x123 end,
        function(g)g.rows.B[5]=2 end,
        function(g)g.rows.B.high=1 end,
        function(g)g.rows["1"].high=1 end,
        function(g)g.rows["1"].expired=1 end,
        function(g)g.rows.B[4]={"4"} end,
        function(g)g.rows.C[1]=0x123 end,
        function(g)g.rows.B[6]=65 end,
        function(g)g.rows["1"][5]=0xffffffff end,
        function(g)g.inv=-1 end,
        function(g)g.ped=guid("X") end,
        function(g)g.drop=true end,
    } do
        local b,g=game()
        mutate(g)
        local s,why=b:read(ped)
        assert(not s and type(why)=="string" and not g.unexpected)
    end
end)
