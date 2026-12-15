--!strict
local Combat = require("../src/shared/Sim/CombatState")
local Types = require("../src/shared/Sim/CombatTypes")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Player = require("../src/shared/Sim/PlayerState")
local Goo = require("../src/shared/Void/GooChunks")
local Codec = require("../src/shared/Net/BufferCodec")
local Relics = require("../src/shared/Config/RelicRegistry")

local function actor(id: number, form: Relics.FormId, x: number): Types.Actor
	return { userId = id, kind = "Player", state = Player.new(x, 536, "Red", form), combat = Combat.new(form),
		equipped = form, epoch = 1, falls = 0, aimX = 805, aimY = 536, goo = Goo.new(100) }
end

local Hill = require("../src/shared/Sim/HillMatch")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Canvas = require("../src/shared/Void/VoidCompositor")
local Raster = require("../src/shared/Slimes/HillRaster")
Arena.configure(true)

for _=1,100 do
	local mask = Hill.draft().mask
	assert(not Hill.owns(mask,"Base") and Hill.owns(mask,"Water"))
	local function one(forms: {Relics.FormId})
		local count=0
		for _,f in forms do if Hill.owns(mask,f) then count+=1 end end
		assert(count==1)
	end
	one({"Tempest","Magma","Geode"})
	one({"Ice","Gale","Bloom"})
end
print("PASS one core per role")

for _,f in Relics.Selectable do
	for _,side in {"Red","Blue"} do
		local dir = if side=="Red" then 1 else -1
		local b = Movement.spawn(if dir==1 then "Red" else "Blue",f)
		for _=1,500 do
			local x = if dir==1 then b.x else 1600-b.x
			if x>=800 then break end
			b = Movement.step(b,{moveX=dir,jump=b.grounded and x>233 and x<730,drop=false,primary=false,alt=false,slot=1})
		end
		if f=="Base" then
			assert(Movement.sheltered(b) and b.pose=="Melt")
		else
			assert((b.x-800)*dir>=0,f)
		end
	end
end
print("PASS mirrored routes for every kit and Base spawn confinement")

local a,b = actor(1,"Ice",800),actor(2,"Water",800)
b.state.team="Blue"
local actors, members = {a,b},{Hill.draft(),Hill.draft()}
local v = Hill.new(1)
local function advance(n:number)
	for _=1,n do Hill.step(v,actors,members) end
end
advance(Hill.Setup)
assert(v.phase=="Live" and v.progress==0)
advance(10)
assert(v.contested and v.progress==0)
b.state.devolved=true
advance(90)
assert(v.progress==90 and not v.contested)
b.state.devolved=false
advance(60)
assert(v.progress==90 and v.contested)
b.state.x=300
advance(90)
assert(v.owner=="Red" and v.red==Hill.Hold-1)
v.red=1
b.state.x=800
advance(1)
assert(v.phase=="Overtime")
a.state.x=300
advance(Hill.Capture)
assert(v.owner=="Blue" and v.phase=="Live")
v.blue=1
b.state.x=350
a.state.x=800
advance(20)
a.state.x=300
advance(10)
assert(v.phase=="Victory" and v.owner=="Blue" and v.timer==Hill.Victory)
print("PASS contest, devolution, overtime steal and interrupted capture")

v=Hill.new(2)
advance(Hill.Setup)
a.state.x,a.state.y=482,450
local m=members[1]
local drop=v.drops[1]
drop.form=if Hill.owns(m.mask,"Ice") then "Ice" elseif Hill.owns(m.mask,"Bloom") then "Bloom" else "Gale"
advance(1)
assert(drop.wait==0)
drop.form=if Hill.owns(m.mask,"Ice") then "Bloom" else "Ice"
advance(1)
assert(drop.wait==1200 and Hill.owns(m.mask,drop.form))
local mask=m.mask
a.state.x,a.state.y=800,372
advance(898)
assert(m.prime==Hill.Prime and v.drops[3].wait==2700)
advance(Hill.Prime)
assert(m.prime==0 and mask==m.mask and drop.wait==0)
print("PASS duplicate protection, pickup respawn and Primordial expiry")

local c = Canvas.new(800,300)
Canvas.begin(c,400,300)
Raster.draw(c,v,1)
assert(Canvas.finish(c))
local Packets = require("../src/shared/Net/PacketTypes")
local rows: {Packets.PlayerSnapshot} = {}
for i=1,12 do
	local state=Movement.spawn("Red","Ice")
	state.groundedOneWay="crown"
	rows[i]={
		userId=i,kind="Player",state=state,combat=Combat.new("Ice"),member=m,
		ack=2,epoch=8,falls=0,aimX=600,aimY=100,reabsorbTicks=0,
		reabsorbSequence=0,reabsorbDx=0,reabsorbDy=0,reabsorbTier=0,
	}
end
v.phase,v.owner,v.taking,v.progress,v.contested="Overtime","Blue","Red",178,true
m.prime=710
local pages=Codec.encodeSnapshot({tick=5,time=1,players=rows,projectiles={},effects={},goo={},hill=v})
assert(#pages==2)
local n=0
for i,page in pages do
	assert(buffer.len(page)<=940)
	local snap=assert(Codec.decodeSnapshotPage(page))
	if i==1 then
		local view=assert(snap.hill)
		assert(view.owner=="Blue" and view.taking=="Red" and view.progress==178 and view.contested)
		assert(view.phase=="Overtime" and view.drops[3].wait==v.drops[3].wait)
	end
	for _,row in snap.players do
		local data=assert(row.member)
		assert(data.mask==mask and data.prime==710 and data.presence==m.presence)
		assert(row.state.groundedOneWay=="crown")
		n+=1
	end
end
assert(n==12)
print("PASS hill raster and multi-page match snapshots")
