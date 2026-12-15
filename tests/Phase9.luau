--!strict
-- Cursor flight and committed air jumps share the movement and replay path.
local Combat = require("../src/shared/Sim/CombatState")
local Types = require("../src/shared/Sim/CombatTypes")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Player = require("../src/shared/Sim/PlayerState")
local Field = require("../src/shared/Sim/FieldAbilities")
local Rules = require("../src/shared/Config/WeaponRegistry")
local Goo = require("../src/shared/Void/GooChunks")
local Codec = require("../src/shared/Net/BufferCodec")
local Relics = require("../src/shared/Config/RelicRegistry")

local flight = { moveX = 0, jump = false, drop = false, primary = true, alt = false, slot = 2 }
local function actor(id: number, form: Relics.FormId, x: number): Types.Actor
	return { userId = id, kind = "Player", state = Player.new(x, 536, "Red", form), combat = Combat.new(form),
		equipped = form, epoch = 1, falls = 0, aimX = 805, aimY = 536, goo = Goo.new(100) }
end


local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Art = require("../src/shared/Slimes/AttackRaster")
local Canvas = require("../src/shared/Void/VoidCompositor")
local caster = actor(1,"Magma",300)
local k = caster.combat
local function fly(x:number,y:number)
	caster.state=Movement.step(caster.state,flight,k,x,y)
	assert(Combat.stepWeapons(k,"Magma",flight)==nil)
end
fly(300,100)
assert(caster.state.x==300 and caster.state.y==530.5 and k.motion==90)
fly(750,539.5)
assert(caster.state.vx==330 and caster.state.vy==0)
for _=3,90 do fly(750,539.5) end
assert(k.motion==1 and caster.state.x==750 and caster.state.vx==0)
fly(750,539.5)
assert(k.motion==0 and k.lance==150)
for _=1,149 do fly(900,100) end
assert(k.lance==1 and k.motion==0)
fly(900,100)
assert(k.motion==90 and k.lance==0)
caster.state=Movement.step(caster.state,Movement.Idle,k)
assert(k.motion==0 and k.lance==150)
print("PASS Wildfire steers, hovers, expires and recharges after timeout or release")

Arena.configure(true)
k.lance=0
caster.state=Movement.spawn("Red","Magma")
fly(800,100)
assert(k.motion==0)
caster.state=Player.new(800,340,"Red","Magma")
for _=1,36 do fly(800,650) end
assert(caster.state.y==536 and k.motion>0)
for _=1,54 do fly(800,-100) end
assert(k.motion==1 and caster.state.y==239)
caster.state=Player.new(800,28,"Red","Magma")
k.motion=15
for _=1,6 do fly(800,-100) end
assert(Player.bounds(caster.state).top==0)
Arena.configure(false)
print("PASS Wildfire respects spawn, passes ledges and stops at solid floor and ceiling")

local enemy=actor(2,"Ice",500)
enemy.state.team="Blue"
local friend=actor(3,"Water",500)
local field=Field.new({caster,enemy,friend},function(victim,amount)
	victim.combat.hp-=amount
end,function() end,function() end,function() return 1 end)
caster.state=Player.new(500,536,"Red","Magma")
enemy.state.x=570
field.cast(enemy,"Shock",570,542,-1,0)
field.explode("Blue",2,500,542,"Bolt",nil)
field.step()
assert(k.hp==120 and k.motion>0 and friend.combat.hp<120)
enemy.state.x=510
field.step()
assert(k.motion==0 and k.lance==150 and enemy.combat.hp==170 and enemy.combat.burn==8)
field.step()
assert(enemy.combat.hp==170)
print("PASS Wildfire ignores allied bodies and hostile area damage, then hits and ignites once")

local temp=actor(4,"Tempest",400)
temp.state.y=320
local jump={moveX=-1,jump=true,drop=false,primary=false,alt=false,slot=1}
local other=actor(5,"Tempest",400)
other.state.y=320
for i=1,18 do
	local old=temp.state
	temp.state=Movement.step(old,jump,temp.combat,600,650)
	other.state=Movement.step(other.state,jump,other.combat,0,0)
	assert(temp.state.x==other.state.x and temp.state.y==other.state.y)
	assert(temp.state.x<old.x and temp.state.y<old.y and temp.combat.motion==19-i)
	if i>1 then assert(temp.state.vy>old.vy) end
end
assert(temp.state.x<265 and temp.state.y<275)
temp.state=Movement.step(temp.state,Movement.Idle,temp.combat)
assert(temp.combat.motion==0 and temp.state.vy<0 and temp.state.airJumpsRemaining==0)
local neutral=actor(6,"Tempest",400)
neutral.state.y=320
local up={moveX=0,jump=true,drop=false,primary=false,alt=false,slot=1}
neutral.state=Movement.step(neutral.state,up,neutral.combat,1300,520)
assert(neutral.state.x==400 and neutral.state.vy<0)
for _=1,6 do neutral.state=Movement.step(neutral.state,jump,neutral.combat) end
assert(neutral.state.vx < -450)
temp.state=Movement.step(temp.state,jump,temp.combat,600,50)
assert(temp.combat.motion==0)
temp.state=Player.new(400,20,"Red","Tempest")
for _=1,3 do temp.state=Movement.step(temp.state,jump,temp.combat,400,0) end
assert(temp.combat.motion==0 and Player.bounds(temp.state).top>=0)
print("PASS plasma jump ignores aim, arcs and steers, consumes one jump and respects ceilings")

local c=Canvas.new(180,100)
for _,f in {"Magma","Tempest"} do
	local kit=Combat.new(if f=="Magma" then "Magma" else "Tempest")
	kit.motion=if f=="Magma" then Rules.Embers.FlightTicks else Rules.Tempest.ZipTicks
	local bytes=Codec.encodeSnapshot({tick=1,time=1,projectiles={},effects={},goo={},players={{
		userId=1,kind="Player",state=if f=="Magma" then caster.state else temp.state,combat=kit,
		ack=2,epoch=8,falls=0,aimX=600,aimY=100,reabsorbTicks=0,
		reabsorbSequence=0,reabsorbDx=0,reabsorbDy=0,reabsorbTier=0,
	}}})
	local frame=assert(Codec.decodeSnapshotPage(bytes[1]))
	assert(frame.players[1].combat.motion==kit.motion)
	Canvas.begin(c,0,0)
	local draw=if f=="Magma" then Art.wildfire else Art.ball
	draw(c,"Blue",110,50,330,0,0.5,1)
	local rect=assert(Canvas.finish(c))
	assert(rect.x1-rect.x0>35 and rect.y1-rect.y0>18)
end
print("PASS flight timers replicate and both transformed bodies render")
