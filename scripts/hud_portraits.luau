--!strict
-- Sample the same procedural rigs used on the field for the HUD medallions.
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Body = require("../src/shared/Void/VoidBody")
local Raster = require("../src/shared/Void/VoidRaster")
local Rig = require("../src/shared/Void/RigProfile")
local Relics = require("../src/shared/Config/RelicRegistry")
Arena.load("practice_flat")
for _,form in Relics.Selectable do
	local sprite = Raster.newCanvas()
	local body = Body.new(if form=="Base" then Rig.Void else Rig.ByName[form])
	for i=1,48 do
		Body.advance(Arena,body,{x=500,y=536,simY=536,vx=0,vy=0,grounded=true,facingLeft=false,
			aimRadians=-0.2,primordial=true,pose="Normal",poseBlend=0,scale=1,health=80,
			reabsorb=0,alive=true},1/60,i/60)
	end
	Raster.rasterize(Arena,body,sprite,"Red",500,536)
	local words = {}
	for i=0,buffer.len(sprite.colors)-1,4 do
		table.insert(words,string.format("%08x",bit32.byteswap(buffer.readu32(sprite.colors,i))))
	end
	print(form.." "..table.concat(words))
end
