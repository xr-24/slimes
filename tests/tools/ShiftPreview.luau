local Arena=require("../../src/shared/Levels/SandboxArenaLevel")
local Body=require("../../src/shared/Void/VoidBody")
local Raster=require("../../src/shared/Void/VoidRaster")
local Rig=require("../../src/shared/Void/RigProfile")
local Shift=require("./ShiftOptions")
local hex={}
for i=0,255 do hex[i]=string.format("%02x",i) end
local function frame(c)
	local s={}
	for i=0,buffer.len(c)-1 do s[i+1]=hex[buffer.readu8(c,i)] end
	print(table.concat(s))
end
Arena.load("practice_flat")
local forms={"Magma","Ice","Bloom","Water","Tempest","Geode","Gale"}
local sprite=Raster.newCanvas()
local prev="Gale"
for i=0,7 do
	local form=forms[i] or prev
	local b=Body.new(Rig.ByName[form])
	local src=buffer.create(buffer.len(sprite.colors))
	buffer.copy(src,0,sprite.colors)
	for j=0,59 do
		Body.advance(Arena,b,{x=500,y=536,simY=536,vx=0,vy=0,grounded=true,facingLeft=false,aimRadians=0,primordial=true,pose="Normal",poseBlend=0,scale=1,health=80,reabsorb=0,alive=true},1/60,j/60)
		if j%2==0 or j==59 then
			Raster.rasterize(Arena,b,sprite,"Red",500,536)
			if i>0 and j%2==0 then
				for kind=1,3 do
					frame(Shift.sample(kind,src,sprite.colors,prev,form,j/30,true))
				end
			end
		end
	end
	prev=form
end
