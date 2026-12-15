--!strict

local AABB = require("../src/shared/Math/AABB")
local ArenaMovement = require("../src/shared/Sim/ArenaMovement")
local Combat = require("../src/shared/Sim/CombatState")
local Types = require("../src/shared/Sim/CombatTypes")
local Rules = require("../src/shared/Sim/DevolutionRules")
local Projectile = require("../src/shared/Sim/ProjectileSim")
local PlayerState = require("../src/shared/Sim/PlayerState")
local Codec = require("../src/shared/Net/BufferCodec")
local Packets = require("../src/shared/Net/PacketTypes")
local GooChunks = require("../src/shared/Void/GooChunks")

local flame = { moveX = 0, jump = false, drop = false, primary = true, alt = false, slot = 1 }
local burst = { moveX = 0, jump = false, drop = false, primary = false, alt = true, slot = 1 }
local flight = { moveX = 0, jump = false, drop = false, primary = true, alt = false, slot = 2 }

local kit = Combat.new("Magma")
local flames = 0
for _ = 1, 60 do
	if Combat.stepWeapons(kit, "Magma", flame) == "Flame" then
		flames += 1
	end
end
assert(flames == 30 and kit.energy == 146)
assert(Combat.stepWeapons(kit, "Magma", burst) == nil and kit.energy == 146)
assert(Combat.stepWeapons(kit, "Magma", flight) == nil)
assert(Combat.stepWeapons(kit, "Base", flame) == nil)
print("PASS Embers resource use, 30 flames per second, no Burst or secondary projectile")

Combat.ignite(kit, 2)
Combat.ignite(kit, 2)
assert(kit.burn == 4)
for _ = 1, 14 do assert(Combat.stepAfterburn(kit) == 0) end
assert(Combat.stepAfterburn(kit) == 1)
Combat.extinguish(kit)
assert(kit.burn == 0 and kit.burnTicks == 0 and Combat.stepAfterburn(kit) == 0)
print("PASS stacking afterburn deals timed damage and can be extinguished")

local actor: Types.Actor = {
	userId = -1, kind = "Player", state = ArenaMovement.spawn("Red", "Magma"), combat = Combat.new("Magma"),
	equipped = "Magma", epoch = 1, falls = 0, aimX = 0, aimY = 0, goo = GooChunks.new(120),
}
Combat.ignite(actor.combat, 3)
local _, changed = Rules.damage(actor, 130)
local base = actor.state
assert(changed and base.devolved and base.formId == "Base" and base.scale == 0.25 and actor.combat.hp == 1 and actor.combat.burn == 0)
assert(base.pose == "Melt" and base.poseBlend == 12 and actor.goo.suppress)
assert(PlayerState.bounds(base).bottom == 560)
-- The forced crawl ignores M1 and grants 80% damage resistance (0.20x incoming damage) while devolved.
actor.state = ArenaMovement.step(base, flame)
assert(actor.state.pose == "Melt" and actor.state.poseBlend == 12 and not actor.state.split and actor.state.movementScale == 1)
local actual = Rules.damage(actor, 2.5)
assert(math.abs(actual - 0.5) < 1e-9 and math.abs(actor.combat.hp - 0.5) < 1e-9)
Rules.step(actor)
assert(actor.state.scale == 0.25)
Rules.reabsorb(actor)
assert(math.abs(actor.combat.hp - (3.5 + 8.2 / 60)) < 1e-9 and actor.combat.regenBoost == 180)
Combat.stepRegen(actor.combat, 50)
assert(actor.combat.regenBoost == 179)
for _ = 1, 30 do assert(not Rules.step(actor)) end
assert(actor.state.scale > 0.25)
local _, reset = Rules.damage(actor, 60)
assert(reset and actor.combat.hp == 1 and actor.state.scale == 0.25 and actor.combat.regenBoost == 0)
for _ = 1, 358 do assert(not Rules.step(actor)) end
assert(Rules.step(actor) and not actor.state.devolved and actor.state.formId == "Magma" and actor.state.pose == "Normal")
assert(actor.combat.hp == 120 and actor.combat.energy == 200 and PlayerState.bounds(actor.state).bottom == 560)
print("PASS lethal damage forces Void's locked crawl, goo reabsorb regen, repeat lethal reset, and six-second reformation")

local hit = Projectile.hitTime(AABB.fromEdges(100, 0, 102, 30), 0, 15, 200, 0, 2)
assert(hit == 0.49)
assert(Projectile.hitTime(AABB.fromEdges(100, 0, 102, 30), 0, 40, 200, 0, 2) == nil)
assert(Projectile.worldHit("Blue", 160, 510, 30, 0, 0) == nil)
assert(Projectile.worldHit("Red", 160, 510, 30, 0, 0) == nil)
assert(Projectile.worldHit("Blue", 8, 530, 1584, 0, 0) == nil)
for x = 1, 1599 do
	assert(Projectile.worldHit("Red", x, 10, 0, 600, 0) == 550/600)
end
print("PASS swept attacks, unobstructed sight lines and continuous flat floor")

local commands: { Packets.Input } = { { seq = 9, controls = flight, aimX = 200, aimY = 10 } }
local batch = assert(Codec.decodeInputs(Codec.encodeInputs(1, commands)))
assert(batch.inputs[1].controls.primary and batch.inputs[1].controls.slot == 2)
local frame = Codec.encodeSnapshot({
	tick = 13, time = 1010, players = {}, goo = {},
	projectiles = { { id = 13, kind = "Orb", team = "Blue", x = 3.25, y = 4.5 } },
	effects = { { id = 15, kind = "Damage", team = "Red", x = 1, y = 2, value = 45 } },
})
local page = assert(Codec.decodeSnapshotPage(frame[1]))
assert(page.projectiles[1].id == 13 and page.projectiles[1].kind == "Orb" and page.projectiles[1].x == 3.25)
assert(page.effects[1].kind == "Damage" and page.effects[1].value == 45)
print("PASS combat inputs and projectile/effect rows survive the network codec")
