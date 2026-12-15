--!strict
local Atlas = require("../src/client/UI/HudAtlas")
local Sheet = require("../src/shared/Maps/PixelSheet")
local Layout = require("../src/shared/UI/MarkerLayout")
local Collision = require("../src/shared/Sim/WorldCollision")
local Relics = require("../src/shared/Config/RelicRegistry")

local s=Atlas.sheet
assert(s.w<=1024 and s.h<=1024)
local data=Sheet.decode(s)
assert(buffer.len(data)==4*s.w*s.h)
local function check(rect: {number})
	local x,y,w,h=rect[1],rect[2],rect[3],rect[4]
	assert(x>=0 and y>=0 and x+w<=s.w and y+h<=s.h and w>0 and h>0)
	for j=y,y+h-1 do
		for i=x,x+w-1 do
			if buffer.readu8(data,4*(j*s.w+i)+3)>0 then return end
		end
	end
	error("Empty sprite")
end
for _,rect in Atlas.sprites do check(rect) end
for _,core in Relics.Selectable do assert(Atlas.sprites[core]) end
assert(#Atlas.fonts==6)
for _,face in Atlas.fonts do
	for b in string.gmatch("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!","." ) do
		check(face.glyphs[string.byte(b)-31])
	end
end
print("PASS HUD atlas decodes all portraits, panel sprites and both font families")

for _,y in {2,124,500} do
	local placed: {Layout.Box}={}
	for _,name in {"You","Ally Slime","Enemy Slime"} do
		local rect=Atlas.sprites[name]
		local box={left=0,bottom=0,width=rect[3],height=rect[4]}
		Layout.place(box,placed,400,y,800,600)
		assert(box.left>=0 and box.left+box.width<=800 and box.bottom>=box.height)
		for _,p in placed do
			assert(box.left>=p.left+p.width or p.left>=box.left+box.width or box.bottom<=p.bottom-p.height or p.bottom<=box.bottom-box.height)
		end
		table.insert(placed,box)
	end
end
assert(Collision.isHostile("FFA",1,"Red",2,"Red"))
assert(not Collision.isHostile("KOTH",1,"Red",2,"Red"))
assert(Collision.isHostile("Practice",1,"Red",-1000002,"Blue"))
print("PASS overhead tag separation, team, FFA and Practice hostility")

local hp,trail=Layout.gauge(60,120,72,0.1)
assert(hp==36 and trail==62)
hp,trail=Layout.gauge(60,120,trail,0.4)
assert(hp==36 and trail==36)
hp,trail=Layout.gauge(100,120,trail,0.1)
assert(hp==60 and trail==60)
assert(Layout.gauge(1,200,0,0)==1)
assert(Layout.gauge(25,50,0,0)==36)
assert(Layout.gauge(300,200,0,0)==72)
print("PASS overhead health fill, recent damage, healing and crawler recovery")
