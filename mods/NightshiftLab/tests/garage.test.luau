local T=require("vise_test")
local G=require("ns_garage")
local function player(point)
    local p=table.clone(point)
    p.foot,p.ped,p.z=true,"actor",2.96
    return p
end
T.test("walk through the original side door without a mod teleport",function()
    T.equal(G.gate,nil)
    T.equal(G.cross,nil)
    T.equal(G.inside(player(G.points.entry)),false)
    T.equal(G.inside(player(G.drive)),false)
    T.equal(G.inside(player(G.point(5.45,-2))),true)
    T.equal(G.points.pack,nil)
end)
T.test("workstations are inside the walls, off the door landing and outside each other's reach",function()
    for _,key in {"rack","bench"} do
        local p=player(G.points[key])
        T.equal(G.inside(p),true)
        for _,k in {"rack","bench"} do
            local q=G.points[k]
            if key~=k then T.equal((p.x-q.x)^2+(p.y-q.y)^2>(2*G.reach)^2,true) end
        end
    end
    T.equal(G.inside(player(G.point(3.55,3.35))),false)
    T.equal(G.inside(player(G.point(3.55,-3.35))),false)
    T.equal(G.inside(player(G.point(8.5,0))),false)
end)
