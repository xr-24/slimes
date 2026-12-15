--!strict
local Input = require("../src/shared/Sim/ControlInput")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Combat = require("../src/shared/Sim/CombatState")
local Actor = require("../src/shared/Sim/CombatTypes")
local Rules = require("../src/shared/Sim/DevolutionRules")
local Goo = require("../src/shared/Void/GooChunks")
local Codec = require("../src/shared/Net/BufferCodec")
local Relics = require("../src/shared/Config/RelicRegistry")
local Feedback = require("../src/shared/Slimes/BodyFeedback")
local Art = require("../src/shared/Slimes/AttackRaster")
local Comp = require("../src/shared/Void/VoidCompositor")
local Settings = require("../src/shared/Config/Settings")
local function control(form: string, m1: boolean, m2: boolean, space: boolean, shift: boolean): Input.Input
	local primary,alt,slot=Input.action(form,m1,m2,space,shift)
	return {moveX=0,jump=false,drop=false,primary=primary,alt=alt,slot=slot}
end
assert(Settings.sanitize({controls={Jump="Space"}}).controls.Jump=="W")
for _,form in Relics.Selectable do
	local kit = Combat.new(form)
	local m1 = control(form,true,false,false,false)
	local second = control(form,true,false,true,false)
	local m2 = control(form,false,true,false,false)
	assert(m1.slot==1 and m1.primary)
	if form=="Water" then
		assert(Combat.stepWeapons(kit,form,m2)=="Drop")
		assert(second.alt and Combat.stepWeapons(kit,form,second)=="Stream")
	elseif form=="Bloom" then
		assert(Combat.stepWeapons(kit,form,m2)=="Thorn")
		Combat.stepWeapons(kit,form,Input.Idle)
		assert(Combat.stepWeapons(kit,form,control(form,false,true,false,true))=="Lily")
		assert(Combat.stepWeapons(kit,form,second)=="Roots")
	elseif form=="Base" then
		assert(m2.alt and not control(form,false,false,true,false).primary)
	else
		assert(second.primary and second.slot==2)
		Combat.stepWeapons(kit,form,m1)
		local fire=Combat.stepWeapons(kit,form,second)
		if form=="Tempest" then assert(fire=="Bolt")
		elseif form=="Gale" then assert(fire=="Burst")
		elseif form=="Geode" then assert(fire=="Spire")
		elseif form=="Ice" then assert(fire=="Hail") end
	end
end
print("PASS direct secondary while holding primary, Water Drops and Surge, Bloom plants")
for _,form in Relics.Selectable do
	local actor: Actor.Actor = {userId=42,kind="Player",state=Movement.spawn("Red",form),
		combat=Combat.new(form),equipped=form,epoch=1,falls=0,aimX=0,aimY=0,goo=Goo.new(50)}
	Rules.damage(actor,999)
	local bytes=Codec.encodeSnapshot({
		tick=10,time=1,effects={},projectiles={},players={{
			userId=42,kind="Player",state=actor.state,combat=actor.combat,ack=2,epoch=1,falls=0,
			aimX=0,aimY=0,reabsorbTicks=0,reabsorbSequence=0,reabsorbDx=0,reabsorbDy=0,reabsorbTier=0,
		}},goo={{owner=42,team="Blue",core=form,x=10,y=20,vx=0,vy=0,tier=4,grounded=true,seek=-1,sequence=3}},
	})
	local page=assert(Codec.decodeSnapshotPage(bytes[1]))
	assert(page.players[1].state.core==form and page.players[1].state.formId=="Base")
	assert(page.goo[1].core==form and page.goo[1].team=="Blue" and page.goo[1].seek==-1)
	actor.combat.hp=50
	assert(Rules.step(actor) and actor.state.core==nil and actor.state.formId==form)
end
print("PASS core survives devolution and network round trip for crawler and chunks")
local signatures: {[string]:boolean}={}
for code in Actor.Hits do
	local c=Comp.new(100,100)
	Art.impact(c,{id=1,kind="Damage",x=50,y=50,team="Red",value=code},0.32)
	local key=buffer.tostring(c.pixels)
	assert(not signatures[key] and key~=string.rep("\0",40000))
	signatures[key]=true
end
local _,_,t=Feedback.rumble(0,30,1)
local x,y,finish=Feedback.rumble(0.24,30,1)
assert(t>0.7 and finish==0 and x==0 and y==0)
print("PASS distinct confirmed-hit patterns and SGG rumble falloff")

local Raster = require("../src/shared/Void/VoidRaster")
local Rig = require("../src/shared/Void/RigProfile")
local Body = require("../src/shared/Void/VoidBody")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Droplet = require("../src/shared/Void/VoidGoo")
local crawls, chunks = {}, {}
for _,form in Relics.Selectable do
	local sprite = Raster.newCanvas()
	local scratch = buffer.create(buffer.len(sprite.colors))
	for _,down in {true,false} do
		local body = Body.new(if down then Rig.Void else Rig.ByName[form] or Rig.Void)
		for tick=1,24 do
			Body.advance(Arena,body,{x=500,y=536,simY=536,vx=0,vy=0,grounded=true,facingLeft=false,
				aimRadians=0,primordial=true,pose=if down then "Melt" else "Normal",poseBlend=if down then 12 else 0,
				scale=1,health=50,reabsorb=0,alive=true},1/60,tick/60)
		end
		Raster.rasterize(Arena,body,sprite,"Blue",500,536,if down then form else nil)
		local original=buffer.tostring(sprite.colors)
		if down then
			local patch=Droplet.newPatch()
			Droplet.rasterize(Arena,patch,522,542,522,542,1,0,5,0,false,-1,0.5,"Red",form)
			local goo=buffer.tostring(patch.colors)
			assert(not crawls[original] and not chunks[goo],form)
			crawls[original],chunks[goo]=true,true
		else
			local prev=""
			for _,u in {0,0.3,0.55,1} do
				local c=Comp.new(110,100)
				Comp.begin(c,444,484)
				Feedback.draw(c,sprite,scratch,form,500,536,1,u,0,0,0)
				local pixels=buffer.tostring(c.pixels)
				assert(pixels~=prev and pixels~=string.rep("\0",buffer.len(c.pixels)))
				assert(buffer.tostring(sprite.colors)==original)
				prev=pixels
			end
		end
	end
end
print("PASS distinct crawler and chunk palettes, visible assembly and pristine sprite cache")

local Shift = require("../src/shared/Slimes/CoreShift")
local Preview = require("./tools/ShiftOptions")
local live = Raster.newCanvas()
local frames: {[string]:boolean} = {}
for i,form in Relics.Selectable do
	local src=buffer.tostring(live.colors)
	local swap=Shift.begin(live,Relics.Selectable[math.max(1,i-1)],form,false)
	local splash=Shift.begin(live,swap.from,form,false,true)
	local body=Body.new(Rig.ByName[form] or Rig.Void)
	Body.advance(Arena,body,{x=500,y=436,simY=436,vx=50,vy=-70,grounded=false,facingLeft=false,
		aimRadians=0,primordial=true,pose="Normal",poseBlend=0,scale=1,health=50,reabsorb=0,alive=true},1/60,1)
	Raster.rasterize(Arena,body,live,"Red",500,436)
	if i==1 then continue end
	local target=buffer.tostring(live.colors)
	assert(buffer.tostring(Shift.sample(swap,live,0,false).colors)==src)
	local mid=Shift.sample(swap,live,0.62,false)
	local key=buffer.tostring(mid.colors)
	assert(not frames[key] and key~=src and key~=target)
	frames[key]=true
	local nextSwap=Shift.begin(mid,form,"Water",true)
	assert(buffer.tostring(Shift.sample(nextSwap,live,0,false).colors)==key)
	for tick=1,29 do
		local u=tick/30
		local grounded=tick%2==0
		local frame=Shift.sample(swap,live,u,grounded)
		local expected=Preview.sample(2,swap.source,live.colors,swap.from,form,u,grounded)
		assert(buffer.tostring(frame.colors)==buffer.tostring(expected),form.." Orbit frame "..tick)
		local pool=Shift.sample(splash,live,u,grounded)
		local want=Preview.sample(3,swap.source,live.colors,swap.from,form,u,grounded)
		assert(buffer.tostring(pool.colors)==buffer.tostring(want),form.." Splash frame "..tick)
		assert(buffer.tostring(frame.colors)~=string.rep("\0",buffer.len(frame.colors)))
	end
	assert(Shift.sample(swap,live,1,true)==live and buffer.tostring(live.colors)==target)
end
print("PASS all elemental swaps preserve endpoints, interrupt continuously and leave the live rig intact")
