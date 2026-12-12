--!strict

local Arena = require("../Levels/SandboxArenaLevel")
local Movement = require("../Sim/MovementModel")
local Combat = require("../Sim/CombatTypes")
local Collision = require("../Sim/WorldCollision")
local Packets = require("./PacketTypes")

local INPUT_HEADER = 8
local INPUT_BYTES = 5
local SNAPSHOT_HEADER = 16
local PLAYER_BYTES = 94
local PROJECTILE_BYTES = 14
local EFFECT_BYTES = 18
local MAX_PACKET_BYTES = 872
local PLAYER = 1
local PROJECTILE = 2
local EFFECT = 3
local rowBytes = { PLAYER_BYTES, PROJECTILE_BYTES, EFFECT_BYTES }

local movementStates: { Movement.State } = { "None", "ExplosionRecovery", "RocketJuggle", "Airblast", "FriendlyJuggle" }
local movementCodes: { [Movement.State]: number } = {}
for code, state in movementStates do
	movementCodes[state] = code
end

local actorKinds: { Combat.Kind } = { "Player", "Target", "Turret", "BurningAlly" }
local projectileKinds: { Combat.ProjectileKind } = { "Flame", "Lance", "Orb", "Mote" }
local effectKinds: { Combat.EffectKind } = { "Damage", "Burst", "Devolve", "Reform", "Extinguish", "Reflect", "Mote" }
local function codes<Key>(values: { Key }): { [Key]: number }
	local result: { [Key]: number } = {}
	for index, value in values do
		result[value] = index
	end
	return result
end
local actorCode, projectileCode, effectCode = codes(actorKinds), codes(projectileKinds), codes(effectKinds)

local platformIds: { [number]: string } = {}
local platformCodes: { [string]: number } = {}
for code, collider in Arena.colliders do
	if collider.kind == "OneWay" then
		platformIds[code] = collider.id
		platformCodes[collider.id] = code
	end
end

local BufferCodec = {}

function BufferCodec.encodeInputs(epoch: number, inputs: { Packets.Input }): buffer
	local bytes = buffer.create(INPUT_HEADER + #inputs * INPUT_BYTES)
	buffer.writeu32(bytes, 0, epoch)
	buffer.writeu32(bytes, 4, inputs[1].seq)
	for index, input in inputs do
		local offset = INPUT_HEADER + (index - 1) * INPUT_BYTES
		local controls = input.controls
		local buttons = controls.moveX + 1 + (if controls.jump then 4 else 0) + (if controls.drop then 8 else 0)
			+ (if controls.primary then 16 else 0) + (if controls.alt then 32 else 0) + (if controls.slot == 2 then 64 else 0)
		buffer.writeu8(bytes, offset, buttons)
		buffer.writei16(bytes, offset + 1, math.round(math.clamp(input.aimX, -32768, 32767)))
		buffer.writei16(bytes, offset + 3, math.round(math.clamp(input.aimY, -32768, 32767)))
	end
	return bytes
end

function BufferCodec.decodeInputs(payload: unknown): Packets.InputBatch?
	if typeof(payload) ~= "buffer" then
		return nil
	end
	local count = (buffer.len(payload) - INPUT_HEADER) / INPUT_BYTES
	if count < 1 or count > Packets.InputBatchSize or count % 1 ~= 0 then
		return nil
	end

	local epoch = buffer.readu32(payload, 0)
	local firstSeq = buffer.readu32(payload, 4)
	if epoch == 0 or firstSeq == 0 or firstSeq + count - 1 > 0xFFFFFFFF then
		return nil
	end

	local inputs: { Packets.Input } = {}
	for index = 1, count do
		local offset = INPUT_HEADER + (index - 1) * INPUT_BYTES
		local buttons = buffer.readu8(payload, offset)
		local direction = bit32.band(buttons, 3)
		if buttons > 127 or direction == 3 then
			return nil
		end
		inputs[index] = {
			seq = firstSeq + index - 1,
			controls = {
				moveX = direction - 1,
				jump = bit32.btest(buttons, 4),
				drop = bit32.btest(buttons, 8),
				primary = bit32.btest(buttons, 16),
				alt = bit32.btest(buttons, 32),
				slot = if bit32.btest(buttons, 64) then 2 else 1,
			},
			aimX = buffer.readi16(payload, offset + 1),
			aimY = buffer.readi16(payload, offset + 3),
		}
	end
	return { epoch = epoch, inputs = inputs }
end

local function writePlayer(bytes: buffer, offset: number, player: Packets.PlayerSnapshot)
	local state = player.state
	local combat = player.combat
	local flags = (if state.grounded then 1 else 0) + (if state.jumpHeld then 2 else 0) + (if state.dropHeld then 4 else 0)
		+ (if state.team == "Blue" then 8 else 0) + (if state.formId == "Base" then 16 else 0)
		+ (if state.devolved then 32 else 0) + (if state.split then 64 else 0)
	buffer.writef64(bytes, offset, player.userId)
	buffer.writeu32(bytes, offset + 8, player.ack)
	buffer.writeu32(bytes, offset + 12, player.epoch)
	buffer.writeu32(bytes, offset + 16, player.falls)
	buffer.writei16(bytes, offset + 20, player.aimX)
	buffer.writei16(bytes, offset + 22, player.aimY)
	buffer.writef64(bytes, offset + 24, state.x)
	buffer.writef64(bytes, offset + 32, state.y)
	buffer.writef64(bytes, offset + 40, state.vx)
	buffer.writef64(bytes, offset + 48, state.vy)
	buffer.writef64(bytes, offset + 56, state.scale)
	buffer.writef64(bytes, offset + 64, state.movementScale)
	buffer.writeu8(bytes, offset + 72, flags)
	buffer.writeu8(bytes, offset + 73, movementCodes[state.movementState])
	buffer.writeu8(bytes, offset + 74, state.airJumpsRemaining)
	buffer.writeu8(bytes, offset + 75, if state.groundedOneWay then platformCodes[state.groundedOneWay] else 0)
	buffer.writeu8(bytes, offset + 76, if state.ignoredOneWay then platformCodes[state.ignoredOneWay] else 0)
	buffer.writeu8(bytes, offset + 77, state.knockbackTicks)
	buffer.writeu8(bytes, offset + 78, actorCode[player.kind])
	buffer.writef32(bytes, offset + 79, combat.hp)
	buffer.writeu16(bytes, offset + 83, combat.energy * 2)
	buffer.writeu8(bytes, offset + 85, combat.flame)
	buffer.writeu8(bytes, offset + 86, combat.burst)
	buffer.writeu8(bytes, offset + 87, combat.lance)
	buffer.writeu8(bytes, offset + 88, combat.reload)
	buffer.writeu8(bytes, offset + 89, combat.slot)
	buffer.writeu8(bytes, offset + 90, combat.burn)
	buffer.writeu8(bytes, offset + 91, combat.burnTicks)
	buffer.writeu8(bytes, offset + 92, combat.burnPulse)
	buffer.writeu8(bytes, offset + 93, combat.regenBoost)
end

local function readPlayer(bytes: buffer, offset: number): Packets.PlayerSnapshot
	local flags = buffer.readu8(bytes, offset + 72)
	return {
		userId = buffer.readf64(bytes, offset),
		kind = actorKinds[buffer.readu8(bytes, offset + 78)],
		ack = buffer.readu32(bytes, offset + 8),
		epoch = buffer.readu32(bytes, offset + 12),
		falls = buffer.readu32(bytes, offset + 16),
		aimX = buffer.readi16(bytes, offset + 20),
		aimY = buffer.readi16(bytes, offset + 22),
		state = {
			x = buffer.readf64(bytes, offset + 24),
			y = buffer.readf64(bytes, offset + 32),
			vx = buffer.readf64(bytes, offset + 40),
			vy = buffer.readf64(bytes, offset + 48),
			scale = buffer.readf64(bytes, offset + 56),
			movementScale = buffer.readf64(bytes, offset + 64),
			grounded = bit32.btest(flags, 1),
			jumpHeld = bit32.btest(flags, 2),
			dropHeld = bit32.btest(flags, 4),
			team = if bit32.btest(flags, 8) then "Blue" else "Red",
			formId = if bit32.btest(flags, 16) then "Base" else "Embers",
			devolved = bit32.btest(flags, 32),
			split = bit32.btest(flags, 64),
			knockbackTicks = buffer.readu8(bytes, offset + 77),
			movementState = movementStates[buffer.readu8(bytes, offset + 73)],
			airJumpsRemaining = buffer.readu8(bytes, offset + 74),
			groundedOneWay = platformIds[buffer.readu8(bytes, offset + 75)],
			ignoredOneWay = platformIds[buffer.readu8(bytes, offset + 76)],
		},
		combat = {
			hp = buffer.readf32(bytes, offset + 79),
			energy = buffer.readu16(bytes, offset + 83) * 0.5,
			flame = buffer.readu8(bytes, offset + 85),
			burst = buffer.readu8(bytes, offset + 86),
			lance = buffer.readu8(bytes, offset + 87),
			reload = buffer.readu8(bytes, offset + 88),
			slot = buffer.readu8(bytes, offset + 89),
			burn = buffer.readu8(bytes, offset + 90),
			burnTicks = buffer.readu8(bytes, offset + 91),
			burnPulse = buffer.readu8(bytes, offset + 92),
			regenBoost = buffer.readu8(bytes, offset + 93),
		},
	}
end

local function writeVisual(bytes: buffer, offset: number, id: number, kind: number, team: Collision.Team, x: number, y: number)
	buffer.writeu32(bytes, offset, id)
	buffer.writeu8(bytes, offset + 4, kind)
	buffer.writeu8(bytes, offset + 5, if team == "Blue" then 1 else 0)
	buffer.writef32(bytes, offset + 6, x)
	buffer.writef32(bytes, offset + 10, y)
end

function BufferCodec.encodeSnapshot(snapshot: Packets.Snapshot): { buffer }
	local pages: { buffer } = {}
	local scratch = buffer.create(MAX_PACKET_BYTES)
	local cursor = SNAPSHOT_HEADER
	local function finishPage()
		local bytes = buffer.create(cursor)
		buffer.copy(bytes, 0, scratch, 0, cursor)
		table.insert(pages, bytes)
		cursor = SNAPSHOT_HEADER
	end
	local function append(tag: number): number
		local size = rowBytes[tag] + 1
		if cursor + size > MAX_PACKET_BYTES then
			finishPage()
		end
		local offset = cursor
		buffer.writeu8(scratch, offset, tag)
		cursor += size
		return offset + 1
	end
	for _, player in snapshot.players do
		writePlayer(scratch, append(PLAYER), player)
	end
	for _, shot in snapshot.projectiles do
		writeVisual(scratch, append(PROJECTILE), shot.id, projectileCode[shot.kind], shot.team, shot.x, shot.y)
	end
	for _, effect in snapshot.effects do
		local offset = append(EFFECT)
		writeVisual(scratch, offset, effect.id, effectCode[effect.kind], effect.team, effect.x, effect.y)
		buffer.writef32(scratch, offset + 14, effect.value)
	end
	finishPage()
	for page, bytes in pages do
		buffer.writeu32(bytes, 0, snapshot.tick)
		buffer.writef64(bytes, 4, snapshot.time)
		buffer.writeu16(bytes, 12, page)
		buffer.writeu16(bytes, 14, #pages)
	end
	return pages
end

function BufferCodec.decodeSnapshotPage(payload: unknown): Packets.SnapshotPage?
	if typeof(payload) ~= "buffer" then
		return nil
	end
	local length = buffer.len(payload)
	if length < SNAPSHOT_HEADER or length > MAX_PACKET_BYTES then
		return nil
	end
	local page, pageCount = buffer.readu16(payload, 12), buffer.readu16(payload, 14)
	if page < 1 or page > pageCount then
		return nil
	end
	local result: Packets.SnapshotPage = {
		tick = buffer.readu32(payload, 0), time = buffer.readf64(payload, 4),
		page = page, pageCount = pageCount, players = {}, projectiles = {}, effects = {},
	}
	local cursor = SNAPSHOT_HEADER
	while cursor < length do
		local tag = buffer.readu8(payload, cursor)
		local size = rowBytes[tag]
		local offset = cursor + 1
		if not size or offset + size > length then
			return nil
		end
		if tag == PLAYER then
			table.insert(result.players, readPlayer(payload, offset))
		else
			local id = buffer.readu32(payload, offset)
			local kind = buffer.readu8(payload, offset + 4)
			local team: Collision.Team = if buffer.readu8(payload, offset + 5) == 1 then "Blue" else "Red"
			local x, y = buffer.readf32(payload, offset + 6), buffer.readf32(payload, offset + 10)
			if tag == PROJECTILE then
				table.insert(result.projectiles, { id = id, kind = projectileKinds[kind], team = team, x = x, y = y })
			else
				table.insert(result.effects, { id = id, kind = effectKinds[kind], team = team, x = x, y = y, value = buffer.readf32(payload, offset + 14) })
			end
		end
		cursor = offset + size
	end
	return result
end

return BufferCodec
