--!strict
-- Stock core timing, targeting, and wire format at 60 Hz.
local Combat = require("../src/shared/Sim/CombatState")
local Types = require("../src/shared/Sim/CombatTypes")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Player = require("../src/shared/Sim/PlayerState")
local Stream = require("../src/shared/Sim/WaterStream")
local Rules = require("../src/shared/Config/WeaponRegistry")
local Goo = require("../src/shared/Void/GooChunks")
local Codec = require("../src/shared/Net/BufferCodec")
local Relics = require("../src/shared/Config/RelicRegistry")

local primary = { moveX = 1, jump = false, drop = false, primary = true, alt = false, slot = 1 }
local alt = { moveX = 0, jump = false, drop = false, primary = false, alt = true, slot = 1 }
local second = { moveX = 0, jump = false, drop = false, primary = true, alt = false, slot = 2 }
local rest = { moveX = 0, jump = false, drop = false, primary = false, alt = false, slot = 2 }

local magma = Combat.new("Magma")
assert(Combat.stepWeapons(magma, "Magma", alt) == nil)
assert(Combat.stepWeapons(magma, "Magma", primary) == "Flame")
assert(magma.energy == 198.2)
for _ = 1, 14 do Combat.stepWeapons(magma, "Magma", Movement.Idle) end
assert(magma.energy == 198.2)
Combat.stepWeapons(magma, "Magma", Movement.Idle)
assert(magma.energy == 199.1)
Combat.ignite(magma, 8, 70, true)
assert(magma.burnTicks == 20)
for _ = 1, 20 do Combat.stepAfterburn(magma) end
assert(magma.burn == 0)
print("PASS Magma without Burst, fractional refill and reduced burn duration")

local ice = Combat.new("Ice")
local shards = 0
for _ = 1, 60 do
	if Combat.stepWeapons(ice, "Ice", primary) == "Shard" then shards += 1 end
end
assert(shards == 15 and ice.energy == 169.5)
local body = Movement.spawn("Red", "Ice")
assert(Movement.step(body, primary, ice).movementScale == 0.375)
ice.hp = 20
for _ = 1, 124 do assert(not Combat.stepWeapons(ice, "Ice", alt)) end
assert(math.abs(ice.hp - 120) < 0.01 and ice.freeze == 124)
assert(Movement.step(body, primary, ice).vx == 0)
Combat.stepWeapons(ice, "Ice", Movement.Idle)
Combat.stepWeapons(ice, "Ice", alt)
assert(ice.freeze == 0 and ice.recovery == 5400)
for i = 1, 121 do
	local fired = Combat.stepWeapons(ice, "Ice", second)
	assert((fired == "Hail") == ((i - 1) % 40 == 0))
end
assert(ice.clip == 0)
for _ = 1, 70 do Combat.stepWeapons(ice, "Ice", rest) end
assert(ice.clip == 1)
print("PASS Ice cadence, movement, healing, cancellation and single-shell reload")

local water = Combat.new("Water")
for i = 1, 235 do
	local fired = Combat.stepWeapons(water, "Water", second)
	assert((fired == "Drop") == ((i - 1) % 6 == 0))
end
assert(water.clip == 0)
for _ = 1, 115 do Combat.stepWeapons(water, "Water", Movement.Idle) end
assert(water.clip == 0 and water.reload == 1)
Combat.stepWeapons(water, "Water", primary)
assert(water.clip == 40)
print("PASS Water cadence, automatic magazine reload while returning to Stream")

local function actor(id: number, form: Relics.FormId, x: number): Types.Actor
	return { userId = id, kind = "Player", state = Player.new(x, 536, "Red", form), combat = Combat.new(form),
		equipped = form, epoch = 1, falls = 0, aimX = 805, aimY = 536, goo = Goo.new(100) }
end
local healer, patient, near = actor(1, "Water", 660), actor(9500000001, "Ice", 804), actor(-2, "Magma", 730)
local actors = { [1] = healer, [patient.userId] = patient, [-2] = near }
local function unexpectedDamage(): number
	error("friendly stream dealt damage")
end
patient.combat.hp = 50
for _ = 1, 60 do Stream.step(healer, actors, true, false, unexpectedDamage) end
assert(healer.combat.link == patient.userId and patient.combat.hp == 80 and healer.combat.charge == 75)
healer.aimX = 500
patient.combat.hp = 100
for _ = 1, 60 do Stream.step(healer, actors, true, false, unexpectedDamage) end
assert(patient.combat.hp == 115)
healer.combat.charge = Rules.Water.Charge
Stream.step(healer, actors, true, true, unexpectedDamage)
assert(healer.combat.surge == 480 and patient.combat.shield == 6)
patient.state.x = 970
Stream.step(healer, actors, true, false, unexpectedDamage)
assert(healer.combat.link == 0)
patient.state.x, patient.state.devolved = 805, true
healer.aimX, near.state.devolved = 805, true
Stream.step(healer, actors, true, false, unexpectedDamage)
assert(healer.combat.link == 0)
healer.state.x, patient.state.x, patient.state.devolved = 300, 515, false
healer.aimX = 515
Stream.step(healer, actors, true, false, unexpectedDamage)
assert(healer.combat.link == patient.userId, "clear across the flat floor")
print("PASS Water lock, healing tiers, Surge, range, teams, devolution and flat sight lines")

local function roundTrip(form: Relics.FormId, kit: Combat.State, moving: Player.State?): Combat.State
	local bytes = Codec.encodeSnapshot({
		tick = 10, time = 1, goo = {}, effects = {}, players = {{
			userId = 42, kind = "Player", state = moving or Movement.spawn("Red", form), combat = kit,
			ack = 2, epoch = 8, falls = 0, aimX = 600, aimY = 100, reabsorbTicks = 0,
			reabsorbSequence = 0, reabsorbDx = 0, reabsorbDy = 0, reabsorbTier = 0,
		}}, projectiles = {{ id = 2, kind = "Hail", team = "Red", x = 3, y = 4, angle = -1.5, age = 37 }},
	})
	local frame = assert(Codec.decodeSnapshotPage(bytes[1]))
	if moving then assert(frame.players[1].state.bounceY == moving.bounceY) end
	local shot = frame.projectiles[1]
	assert(shot.kind == "Hail" and shot.age == 37 and math.abs((shot.angle or 0) + 1.5) < 0.02)
	return frame.players[1].combat
end
water.link, water.surge, water.charge = patient.userId, 480, 1791.875
local decoded = roundTrip("Water", water)
assert(decoded.link == patient.userId and decoded.surge == 480 and decoded.charge == 1791.875)
ice.freeze, ice.recovery, ice.burnTicks = 248, 5400, 420
local block = roundTrip("Ice", ice)
assert(block.freeze == 248 and block.recovery == 5400 and block.burnTicks == 420)
assert(roundTrip("Magma", magma).energy == magma.energy)
print("PASS form-specific snapshot timers, full user IDs and projectile orientation")

local baseline = Combat.new("Ice")
baseline.hp = 25
local replay = roundTrip("Ice", baseline)
for tick = 1, 320 do
	local buttons = if tick == 1 or tick == 64 then alt elseif tick < 140 then primary else second
	local actual = Combat.stepWeapons(baseline, "Ice", buttons)
	local predicted = Combat.stepWeapons(replay, "Ice", buttons)
	assert(actual == predicted and baseline.clip == replay.clip and baseline.energy == replay.energy)
	assert(baseline.freeze == replay.freeze and baseline.recovery == replay.recovery)
	if tick % 3 == 0 then replay = roundTrip("Ice", baseline) end
end
print("PASS replicated Ice cooldowns and actions agree through replay")

local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Resolver = require("../src/shared/Runtime/CombatResolver")
Arena.load("practice_flat","FFA")
local caster, enemy = actor(1,"Water",300), actor(2,"Ice",425)
caster.aimX, caster.combat.hp, enemy.combat.hp = 425, 50, 100
local resolver = Resolver.new({[1]=caster,[2]=enemy})
for i=1,60 do resolver.step(i,{[1]=primary}) end
assert(math.abs(enemy.combat.hp-93)<0.001)
assert(math.abs(caster.combat.hp-58.25)<0.001) -- 3 passive + 5.25 siphoned
assert(caster.combat.charge==0 and roundTrip("Water",caster.combat).draining)
enemy.combat.shield = 5
resolver.step(61,{[1]=primary})
assert(caster.combat.link==0 and not caster.combat.draining)
enemy.combat.shield, enemy.combat.hp = 0, 0.04
resolver.step(62,{[1]=primary})
assert(enemy.state.devolved and math.abs(caster.combat.hp-58.28)<0.001)
print("PASS FFA Stream damage, siphon, shield immunity and overkill cap")

local jumper = Movement.spawn("Red","Water")
local held = table.clone(rest)
held.jump = true
local rebounds = 0
for _=1,240 do
	local prev = jumper.vy
	jumper = Movement.step(jumper,held,water)
	if prev>0 and jumper.vy<0 then
		rebounds+=1
		assert(not jumper.grounded and jumper.bounceY)
		if rebounds==3 then break end
	end
end
assert(rebounds==3)
assert(roundTrip("Water",water,jumper).energy == water.energy)
local falling = table.clone(jumper)
falling.y -= 3
falling.vy = -jumper.vy*1.5
falling.bounceY = falling.y-100
local lower = Movement.step(falling,held,water)
assert(lower.vy < jumper.vy)
falling.bounceY = jumper.bounceY
local flat = Movement.step(falling,held,water)
assert(flat.vy == jumper.vy)
for _=1,120 do jumper = Movement.step(jumper,rest,water) end
assert(jumper.grounded and not jumper.bounceY)
print("PASS Water chains three held rebounds and settles on release")
