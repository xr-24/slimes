--!strict
local Registry = require("../src/shared/Maps/MapRegistry")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Query = require("../src/shared/Levels/ArenaQuery")
local Player = require("../src/shared/Sim/PlayerState")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Relics = require("../src/shared/Config/RelicRegistry")
local Runtime = require("../src/shared/Runtime/WorldRuntime")
local Pixels = require("../src/shared/Maps/VesperPixels")
local manifest = require("../src/client/VesperData/Manifest")
local map = Arena.load("ctf_vesper")
assert(map.width==4458 and map.height==1614 and not map.hill)
assert(not table.find(Registry.kothRotation(),map.id))
local count = 0
for _,c in map.colliders do
	local b=c.bounds
	if c.kind == "Solid" and b.left>=0 and b.right<=map.width and b.top>=0 then
		count+=(b.right-b.left)*(b.bottom-b.top)/36
	end
end
assert(count==101029)
local slow = {colliders=table.clone(map.colliders)}
for x=0,4458,47 do
	for y=0,1614,71 do
		assert(Query.solidAt(Arena,x,y)==Query.solidAt(slow,x,y))
		assert(Query.surfaceY(Arena,x,y,16,20)==Query.surfaceY(slow,x,y,16,20))
		assert(Query.firstOverlap(Arena,x,y,24,46)==Query.firstOverlap(slow,x,y,24,46))
	end
end
print("PASS Vesper geometry, indexed collision and live rotation exclusion")

for _,team in {"Red","Blue"} do
	local side = if team=="Red" then "Red" else "Blue"
	for _,form in Relics.Selectable do
		local state = Movement.spawn(if side=="Red" then "Red" else "Blue",form)
		local b=Player.bounds(state)
		assert(state.grounded and not Query.firstOverlap(Arena,b.left,b.top,b.right-b.left,b.bottom-b.top))
	end
	local world=Runtime.new({mapId=map.id,mode="Practice",enableDummies=true,enemyBots=2,friendlyBots=0})
	world.addPlayer(5,"Test",if side=="Red" then "Red" else "Blue")
	world.step()
	local frame = world.snapshot(0)
	assert(#frame.players==5)
	for _,actor in frame.players do
		local b=Player.bounds(actor.state)
		assert(not Query.firstOverlap(Arena,b.left,b.top,b.right-b.left,b.bottom-b.top))
	end
end
print("PASS Vesper Practice spawns, bots and dummies on both sides")

for _,grate in Arena.platforms do
	local x = (grate.bounds.left+grate.bounds.right)/2
	local team: "Red" | "Blue" = if x<2000 then "Red" else "Blue"
	for _,form in Relics.Selectable do
		local state = Movement.spawn(team,form)
		state.x = x
		for _=1,10 do state = Movement.step(state,Movement.Idle) end
		assert(state.groundedOneWay==grate.id and state.y==888)
		local drop = {moveX=0,jump=false,drop=true,primary=false,alt=false,slot=1}
		for _=1,40 do state = Movement.step(state,drop) end
		assert(state.y==948 and state.grounded)
		for _,dir in {-1,1} do
			local moving = Movement.spawn(team,form)
			local walk = {moveX=dir,jump=false,drop=false,primary=false,alt=false,slot=1}
			for _=1,110 do moving = Movement.step(moving,walk) end
			assert((moving.x-Arena.playerSpawns[team].x)*dir>125,form)
		end
	end
end
print("PASS all forms cross target positions and only drop through spawn grates on demand")

-- Use actual input queues and actor snapshots to exercise contact in Practice.
for _,dir in {-1,1} do
	local world=Runtime.new({mapId=map.id,mode="Practice",enableDummies=true,enemyBots=0,friendlyBots=0})
	world.addPlayer(5,"Walker","Red")
	local function actor(id: number)
		for _,row in world.snapshot(0).players do
			if row.userId==id then return row end
		end
		error("Missing Practice actor")
	end
	world.action(5,"SelectMagma",actor(5).epoch)
	local start=actor(5)
	assert(start.state.formId=="Magma")
	local target=if dir==1 then -1000002 else -1000001
	local x=actor(target).state.x
	local crossed=false
	for i=1,90 do
		local controls={moveX=dir,jump=false,drop=false,primary=false,alt=false,slot=1}
		world.receive(5,{epoch=start.epoch,inputs={{seq=i,controls=controls,aimX=x,aimY=888}}})
		world.step()
		local player=actor(5)
		local dummy=actor(target)
		assert(dummy.state.x==x and dummy.state.y==888 and dummy.state.grounded)
		if math.abs(player.state.x-x)<5 then crossed=true end
	end
	assert(crossed and (actor(5).state.x-x)*dir>12)
end
print("PASS Magma crosses live ally and enemy dummies without stopping or displacing them")

local decks,skies=0,0
for _,s in manifest do
	assert(s.w<=1024 and s.h<=1024)
	local image=Pixels.decode(s)
	assert(buffer.len(image)==s.w*s.h*4)
	if s.fx==1 then decks+=s.w else skies+=1 end
end
assert(decks==2229 and skies==7)
print("PASS packed Vesper art for seven moving planes and three deck tiles")
