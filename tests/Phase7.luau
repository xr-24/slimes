--!strict
-- Field casts run after movement on the server at 60 Hz.
local Combat = require("../src/shared/Sim/CombatState")
local Types = require("../src/shared/Sim/CombatTypes")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Player = require("../src/shared/Sim/PlayerState")
local Field = require("../src/shared/Sim/FieldAbilities")
local Rules = require("../src/shared/Config/WeaponRegistry")
local Goo = require("../src/shared/Void/GooChunks")
local Codec = require("../src/shared/Net/BufferCodec")
local Relics = require("../src/shared/Config/RelicRegistry")

local primary = { moveX = 1, jump = false, drop = false, primary = true, alt = false, slot = 1 }
local function actor(id: number, form: Relics.FormId, x: number): Types.Actor
	return { userId = id, kind = "Player", state = Player.new(x, 536, "Red", form), combat = Combat.new(form),
		equipped = form, epoch = 1, falls = 0, aimX = 805, aimY = 536, goo = Goo.new(100) }
end

local a, b = actor(1,"Tempest",660), actor(2,"Ice",740)
a.state.grounded, b.state.grounded, b.state.team = true, true, "Blue"
local events: {Types.Effect} = {}
local seeds, serial = 0, 0
local field = Field.new({a,b}, function(target, amount)
	target.combat.hp -= amount
end, function(kind,team,x,y,value)
	table.insert(events,{kind=kind,team=team,x=x,y=y,value=value,id=#events+1})
end, function(_,_,_,vx,vy)
	assert(math.abs(math.sqrt(vx*vx+vy*vy)-Rules.Bloom.SeedSpeed)<0.01)
	seeds += 1
end, function()
	serial += 1
	return serial
end)
local function advance(count: number)
	for _ = 1, count do field.step() end
end
local function objects(): {Types.ProjectileView}
	local list: {Types.ProjectileView} = {}
	field.snapshot(list)
	return list
end
local function cast(action: Combat.Attack)
	field.cast(a, action, 660, 542, 1, 0)
end

for i = 1, 270 do
	local action = Combat.stepWeapons(a.combat, "Tempest", primary)
	assert(action == (if i <= 201 and i%40 == 1 then "Shock" else nil))
end
assert(Combat.stepWeapons(a.combat,"Tempest",primary) == "Shock")
cast("Shock")
assert(b.combat.hp == 152)
a.aimX, a.aimY = 400, 496
cast("Bolt")
a.aimX, a.aimY = 700, 510
b.state.x, b.state.y = 400, 496
advance(89)
assert(objects()[1].x == 400 and b.combat.hp == 152)
advance(1)
assert(b.combat.hp == 94 and #objects() == 0)
local jump = table.clone(primary)
jump.jump = true
local air = Movement.step(a.state,jump,a.combat)
air = Movement.step(air,Movement.Idle,a.combat)
air = Movement.step(air,jump,a.combat,300,air.y+150)
assert(air.vx > 450 and air.vy < 0 and air.airJumpsRemaining == 0 and a.combat.motion == 18)
print("PASS Tempest cadence, reload, cone, fixed bolt target, fuse and directional double jump")

a.state.formId, a.combat = "Gale", Combat.new("Gale")

b.state.x, b.state.y = 940, 536
a.aimX, a.aimY = 1000, 542
cast("Bubble")
advance(60)
assert(objects()[1].x == 875 and objects()[1].hp == 30)
local node = assert((field.intercept("Blue",940,542,-90,0,1)))
field.hurt(node,29)
assert(objects()[1].hp == 1)
field.hurt(node,1)
assert(events[#events].kind=="Fizzle")
assert(#objects() == 0 and b.combat.hp == 94)
a.aimX = 710
cast("Bubble")
advance(15)
assert(objects()[1].x == 710)
cast("Burst")
advance(1)
assert(objects()[1].x == 719)
advance(30)
assert(#objects() == 0 and b.combat.hp < 94)
cast("Bubble")
cast("Pop")
assert(#objects() == 0)
print("PASS Gale hover, reach, hostile deflation, launch, contact and manual pop")

a.state.formId, a.combat = "Geode", Combat.new("Geode")
a.aimX, a.aimY = 805, 498
assert(not Field.ground(a,true))
a.aimY = 560
cast("Spire")
advance(5)
assert(objects()[1].kind == "Spire")
b.state.x, b.combat.hp = 805, 200
advance(90)
assert(objects()[1].kind == "Fuse" and b.combat.hp == 200)
advance(1)
assert(b.combat.hp == 145 and #objects() == 0)
print("PASS Geode solid placement, proximity timer and point-blank damage")

a.state.formId, a.combat = "Bloom", Combat.new("Bloom")
a.aimX, a.aimY = 760, 560
b.state.x = 710
local hp = b.combat.hp
local function lash()
	a.combat.flame, a.combat.motion = 0, 0
	assert(not Combat.stepWeapons(a.combat,"Bloom",primary,a.aimX,a.aimY))
	for tick = 1, 17 do
		assert(not Combat.stepWeapons(a.combat,"Bloom",Movement.Idle,660,400))
		assert(a.combat.motion == 0)
	end
	assert(Combat.stepWeapons(a.combat,"Bloom",Movement.Idle,660,400) == "Vine")
	cast("Vine")
end
lash()
assert(a.combat.motion == 0 and b.combat.hp == hp - Rules.Bloom.Damage)
assert(Movement.step(a.state, Movement.Idle, a.combat).x == 660)
b.state.team = "Red"
lash()
assert(a.combat.motion > 0 and b.combat.hp == hp - Rules.Bloom.Damage)
b.state.team, b.state.x = "Blue", 805
lash()
assert(a.combat.motion > 0)
local pulled = a.state
for tick = 1, 46 do
	pulled = Movement.step(pulled,Movement.Idle,a.combat)
	Combat.stepWeapons(a.combat,"Bloom",Movement.Idle)
	assert(math.abs(pulled.vx) <= 260)
	if tick == 16 then assert(pulled.x < 730 and a.combat.motion > 0) end
end
assert(pulled.x >= 750 and pulled.x <= 770 and pulled.grounded and a.combat.motion == 0)
a.aimX, a.aimY = 840, 560
lash()
assert(a.combat.motion == 0 and b.combat.hp == hp - Rules.Bloom.Damage)
b.state.grounded = true
a.aimX = 805
cast("Roots")
advance(90)
assert(objects()[1].age == 45 and objects()[1].kind == "RootMark")
advance(89)
assert(objects()[1].kind == "RootMark" and b.combat.rooted == 0)
advance(1)
assert(objects()[1].kind == "Roots")
advance(1)
assert(Movement.step(b.state,Movement.Idle,b.combat).movementScale == 0.8)
a.aimX, a.combat.hp = 715, 70
local build = table.clone(primary)
build.primary, build.alt = false, true
assert(Combat.stepWeapons(a.combat,"Bloom",build) == "Thorn")
cast("Thorn")
Combat.stepWeapons(a.combat,"Bloom",Movement.Idle)
build.slot = 2
assert(Combat.stepWeapons(a.combat,"Bloom",build) == "Lily" and a.combat.energy == 1)
cast("Lily")
advance(60)
assert(seeds == 2 and math.abs(a.combat.hp-82)<0.001)
b.state.devolved = true
advance(48)
assert(seeds == 2, "Thorn must ignore a devolved enemy")
assert((objects()[2].age or 0) > Rules.Bloom.Interval + 7, "idle Thorn must not recoil")
b.state.devolved = false
advance(24)
assert(seeds == 3, "Thorn must reacquire a reformed enemy")
local thorn = objects()[2]
local plant = assert((field.intercept("Blue",thorn.x-25,thorn.y,50,0,1)))
field.hurt(plant,Rules.Bloom.Health)
local destroyed = events[#events]
assert(destroyed.kind=="Uproot" and destroyed.value==1)
print("PASS Gale deflation and Thorn destruction emit distinct effects")
a.combat = Combat.new("Bloom")
advance(1)
assert(#objects() == 0)
print("PASS Bloom floor pull, delayed roots, speed, seed costs, plants and cleanup")

local function growthTest(team: "Red" | "Blue", distance: number, expected: number)
	local gardener = actor(3,"Bloom",710)
	gardener.state.team = team
	gardener.aimX, gardener.aimY = 805-distance, 560
	local garden = Field.new({a,b,gardener}, function() end, function() end, function() end, function() return 1 end)
	garden.cast(gardener,"Lily",710,542,1,0)
	a.aimX, a.aimY = 805, 560
	garden.cast(a,"Roots",660,542,1,0)
	gardener.combat = Combat.new("Bloom") -- Lily disappears after the cast
	for _ = 1, expected-1 do garden.step() end
	local shots: {Types.ProjectileView} = {}
	garden.snapshot(shots)
	assert(#shots == 1 and shots[1].kind == "RootMark" and shots[1].age == 89)
	garden.step()
	table.clear(shots)
	garden.snapshot(shots)
	assert(shots[1].kind == "Roots" and shots[1].age == 0)
end
growthTest("Red", Rules.Bloom.HealRadius, 90)
growthTest("Red", Rules.Bloom.HealRadius+1, 180)
growthTest("Blue", 0, 180)
print("PASS whip hit priority and cast-time Lily team, radius and warning timing")

local function roundTrip(form: Relics.FormId, kit: Combat.State): Combat.State
	local bytes = Codec.encodeSnapshot({
		tick = 10, time = 1, goo = {}, effects = {destroyed}, players = {{
			userId = 42, kind = "Player", state = Movement.spawn("Red", form), combat = kit,
			ack = 2, epoch = 8, falls = 0, aimX = 600, aimY = 100, reabsorbTicks = 0,
			reabsorbSequence = 0, reabsorbDx = 0, reabsorbDy = 0, reabsorbTier = 0,
		}}, projectiles = {{ id = 2, kind = "Bubble", team = "Red", x = 3, y = 4, angle = -1.5, hp = 29, age = 37 }},
	})
	local frame = assert(Codec.decodeSnapshotPage(bytes[1]))
	assert(frame.effects[1].kind=="Uproot" and frame.effects[1].value==1)
	local shot = frame.projectiles[1]
	assert(shot.kind == "Bubble" and shot.hp == 29 and shot.age == 37 and math.abs((shot.angle or 0) + 1.5) < 0.02)
	return frame.players[1].combat
end

a.combat.motion, a.combat.hit, a.combat.rooted = 17, 9, 2
a.combat.hookX, a.combat.hookY, a.combat.lance = 123.5, 234.5, 240
local decoded = roundTrip("Bloom",a.combat)
assert(decoded.motion == 17 and decoded.hit == 9 and decoded.rooted == 2 and decoded.lance == 240)
assert(decoded.hookX == 123.5 and decoded.hookY == 234.5)
print("PASS field object and movement snapshots")
