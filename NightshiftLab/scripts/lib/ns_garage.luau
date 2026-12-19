-- Local coordinates in metres from the middle of the VCIA garage shutter.
-- Depth is positive inside. The slab and the roof are separate collision surfaces.
local G={}
local originX,originY=-2947.10,-1695.60
local yaw=.219
local c,s=math.cos(yaw),math.sin(yaw)
function G.point(depth,lateral,base)
    return {x=originX-depth*c-lateral*s,y=originY-depth*s+lateral*c,z=base or 1.93,yaw=yaw}
end
function G.localCoords(p)
    local x,y=p.x-originX,p.y-originY
    return -x*c-y*s,-x*s+y*c
end
G.points={
    entry=G.point(5.45,-3.50,1.95),
    rack=G.point(1.04,-1.46),
    bench=G.point(3.55,1.21),
}
G.reach=1.21
-- The original side door swings into the garage. Leave the doorway clear.
G.drive=G.point(5.45,-4.25,1.95)
local function validFloor(p)
    return p and p.foot and math.abs(p.z-2.95)<1.17
end
function G.inside(p)
    if not validFloor(p) then return false end
    local depth,v=G.localCoords(p)
    return depth>.05 and depth<7.64 and v>=-2.57 and v<=2.57
end
return G
