--!strict
-- Team gates affect trajectories, so compare matched poses and casts on the flat map.
local Body = require("../src/shared/Void/VoidBody")
local Raster = require("../src/shared/Void/VoidRaster")
local Profiles = require("../src/shared/Void/RigProfile")
local Canvas = require("../src/shared/Void/VoidCompositor")
local Goo = require("../src/shared/Void/VoidGoo")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Art = require("../src/shared/Slimes/AttackRaster")
local Relics = require("../src/shared/Config/RelicRegistry")
local Palette = require("../src/shared/Config/PaletteRegistry")
local Types = require("../src/shared/Sim/CombatTypes")
local Collision = require("../src/shared/Sim/WorldCollision")

local seen: {[number]:boolean} = {}
for _,form in Relics.Selectable do
	local accent = assert(Palette.forms[form])
	assert(not seen[accent])
	seen[accent]=true
	local b = Body.new(Profiles.ByName[if form=="Base" then "Void" else form])
	local red,blue = Raster.newCanvas(),Raster.newCanvas()
	for i=1,60 do
		local x=640+math.max(0,i-20)*2
		Body.advance(Arena,b,{
			x=x,y=536,simY=536,vx=if i>20 then 120 else 0,vy=0,
			grounded=true,facingLeft=false,aimRadians=-0.3,primordial=true,
			pose="Normal",poseBlend=0,scale=1,health=100,reabsorb=0,alive=true,
			firing=i>40,special=form=="Water" and i>40,
		},1/60,i/60)
		if i%20==0 then
			Raster.rasterize(Arena,b,red,"Red",x,536)
			Raster.rasterize(Arena,b,blue,"Blue",x,536)
			assert(buffer.tostring(red.colors)==buffer.tostring(blue.colors),form)
		end
	end
end
print("PASS unique accents and team-independent Base and elemental bodies at rest, running and casting")

local function paint(team: Collision.Team): string
	local c=Canvas.new(260,180)
	local frames={}
	local function capture()
		table.insert(frames,buffer.tostring(c.pixels))
		buffer.fill(c.pixels,0,0)
	end
	Canvas.begin(c,500,380)
	local shots: {Types.ProjectileKind} = {"Flame","Orb","Shard","Hail","Drop","BoltMark","Bubble","Crystal",
		"Spire","Fuse","RootMark","Roots","Thorn","Lily","Seed"}
	for _,kind in shots do
		Art.shot(c,{id=1,kind=kind,team=team,x=620,y=485,age=30,angle=0},620,485,1)
		capture()
	end
	local effects: {Types.EffectKind} = {"Steam","Burst","Bolt","Shock","Fracture","Pop","Splash","Wilt","Shatter","Fizzle","Uproot"}
	for _,kind in effects do
		Art.impact(c,{id=2,kind=kind,team=team,x=620,y=485,value=15},0.4)
		capture()
	end
	Art.grasp(c,620,485,1,1,1)
	capture()
	Art.wildfire(c,team,620,485,330,0,1,1)
	capture()
	Art.ball(c,team,620,485,540,0,1,1)
	capture()
	Art.jet(c,team,620,485,0,1)
	Art.stream(c,team,620,510,700,520,1,true)
	Art.shield(c,team,620,460,1)
	capture()
	local patch=Goo.newPatch()
	Goo.rasterize(Arena,patch,600,530,630,525,0,0,2,0,true,0.5,1,team)
	table.insert(frames,buffer.tostring(patch.colors))
	return table.concat(frames)
end
assert(paint("Red")==paint("Blue"))
print("PASS team-independent projectiles, impacts, transformations, healing and goo")
