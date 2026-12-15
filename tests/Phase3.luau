--!strict

local Codec = require("../src/shared/Net/BufferCodec")
local Packets = require("../src/shared/Net/PacketTypes")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Combat = require("../src/shared/Sim/CombatState")
local Rules = require("../src/shared/Void/VoidRules")

local inputs: { Packets.Input } = {
	{ seq = 49, controls = { moveX = -1, jump = false, drop = true, primary = false, alt = false, slot = 1 }, aimX = -123.6, aimY = 700 },
	{ seq = 50, controls = { moveX = 1, jump = true, drop = false, primary = false, alt = false, slot = 1 }, aimX = 1602, aimY = -120 },
}
local encoded = Codec.encodeInputs(5, inputs)
local decoded = Codec.decodeInputs(encoded)
assert(decoded and decoded.epoch == 5 and #decoded.inputs == 2)
assert(decoded.inputs[1].seq == 49 and decoded.inputs[1].controls.drop and decoded.inputs[1].aimX == -124)
assert(decoded.inputs[2].seq == 50 and decoded.inputs[2].controls.moveX == 1 and decoded.inputs[2].controls.jump)
assert(decoded.inputs[2].aimY == -120)
print("PASS redundant input batch round-trips direction, button edges, sequence, epoch, and aim")

assert(not Codec.decodeInputs("invalid"))
assert(not Codec.decodeInputs(buffer.create(9)))
assert(not Codec.decodeInputs(buffer.create(8 + (Packets.InputBatchSize + 1) * 5)))
buffer.writeu8(encoded, 8, 3)
assert(not Codec.decodeInputs(encoded))
buffer.writeu8(encoded, 8, 0)
buffer.writeu32(encoded, 4, 0xFFFFFFFF)
assert(not Codec.decodeInputs(encoded))
print("PASS malformed inputs and overflowing input sequences are rejected")

local state = Movement.spawn("Blue", "Base")
state.x, state.y = 903.299, 433.824
state.vx, state.vy = -139.341, 17.0398
state.pose, state.poseBlend, state.split = "Split", 7.5, true
state.movementState = "FriendlyJuggle"
state.grounded = false
state.jumpHeld, state.dropHeld = true, true
state.airJumpsRemaining = 0
state.ignoredOneWay = nil
local players: { Packets.PlayerSnapshot } = {}
for i = 1, 13 do
	players[i] = {
		userId = if i == 1 then -2 else 9500000000 + i, kind = "Player", state = state,
		combat = Combat.new("Base"), ack = 121, epoch = 8, falls = 240, aimX = 713, aimY = 128,
		reabsorbTicks = 9, reabsorbSequence = 201, reabsorbDx = -11, reabsorbDy = 23, reabsorbTier = 2,
	}
end
local pages = Codec.encodeSnapshot({ tick = 474, time = 1775000440.2501, players = players, projectiles = {}, effects = {}, goo = {} })
assert(#pages == 2 and buffer.len(pages[1]) < 1000)
local first = Codec.decodeSnapshotPage(pages[1])
local second = Codec.decodeSnapshotPage(pages[2])
assert(first and second and first.tick == second.tick and first.time == 1775000440.2501)
assert(first.page == 1 and second.page == 2 and second.pageCount == 2)
assert(#first.players == 7 and #second.players == 6 and second.players[6].userId == 9500000013)
local row = first.players[1]
assert(row.userId == -2 and row.ack == 121 and row.epoch == 8 and row.falls == 240)
assert(row.aimX == 713 and row.aimY == 128)
assert(row.reabsorbTicks == 9 and row.reabsorbSequence == 201 and row.reabsorbDx == -11 and row.reabsorbDy == 23 and row.reabsorbTier == 2)
local expected = (state :: unknown) :: { [string]: unknown }
local actual = (row.state :: unknown) :: { [string]: unknown }
for key, value in expected do
	assert(actual[key] == value, `snapshot changed {key}`)
end
assert(not Codec.decodeSnapshotPage(buffer.create(15)))
print("PASS paged snapshots preserve player identity and the full prediction state")

local base = Movement.spawn("Red", "Base")
local walking = Movement.step(base, { moveX = 1, jump = false, drop = false, primary = false, alt = false, slot = 1 })
local melting = Movement.step(base, { moveX = 1, jump = false, drop = false, primary = false, alt = true, slot = 1 })
assert(melting.x == walking.x and melting.pose == "Melt" and melting.poseBlend == Rules.PoseRisePerStep)
local falling = Movement.spawn("Blue", "Magma")
falling.x, falling.y, falling.grounded = 1240, 701, false
local landed, reset = Movement.step(falling, Movement.Idle)
assert(reset and landed.team == "Blue" and landed.formId == "Magma" and landed.x == 1516 and landed.grounded)
print("PASS Void's melt keeps full run speed and out-of-bounds falls reset to the correct spawn")
