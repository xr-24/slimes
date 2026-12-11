--!strict

local Arena = require("../Levels/SandboxArenaLevel")
local Movement = require("../Sim/MovementModel")
local Packets = require("./PacketTypes")

local INPUT_HEADER = 8
local INPUT_BYTES = 5
local SNAPSHOT_HEADER = 16
local PLAYER_BYTES = 77
local MAX_PLAYERS_PER_PAGE = 11
local MAX_PACKET_BYTES = SNAPSHOT_HEADER + PLAYER_BYTES * MAX_PLAYERS_PER_PAGE

local movementStates: { Movement.State } = { "None", "ExplosionRecovery", "RocketJuggle", "Airblast", "FriendlyJuggle" }
local movementCodes: { [Movement.State]: number } = {}
for code, state in movementStates do
	movementCodes[state] = code
end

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
		if buttons > 15 or direction == 3 then
			return nil
		end
		inputs[index] = {
			seq = firstSeq + index - 1,
			controls = {
				moveX = direction - 1,
				jump = bit32.btest(buttons, 4),
				drop = bit32.btest(buttons, 8),
			},
			aimX = buffer.readi16(payload, offset + 1),
			aimY = buffer.readi16(payload, offset + 3),
		}
	end
	return { epoch = epoch, inputs = inputs }
end

local function writePlayer(bytes: buffer, offset: number, player: Packets.PlayerSnapshot)
	local state = player.state
	local flags = (if state.grounded then 1 else 0) + (if state.jumpHeld then 2 else 0) + (if state.dropHeld then 4 else 0)
		+ (if state.team == "Blue" then 8 else 0) + (if state.formId == "Base" then 16 else 0)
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
end

local function readPlayer(bytes: buffer, offset: number): Packets.PlayerSnapshot
	local flags = buffer.readu8(bytes, offset + 72)
	return {
		userId = buffer.readf64(bytes, offset),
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
			movementState = movementStates[buffer.readu8(bytes, offset + 73)],
			airJumpsRemaining = buffer.readu8(bytes, offset + 74),
			groundedOneWay = platformIds[buffer.readu8(bytes, offset + 75)],
			ignoredOneWay = platformIds[buffer.readu8(bytes, offset + 76)],
		},
	}
end

function BufferCodec.encodeSnapshot(snapshot: Packets.Snapshot): { buffer }
	local pages: { buffer } = {}
	local pageCount = math.max(1, math.ceil(#snapshot.players / MAX_PLAYERS_PER_PAGE))
	for page = 1, pageCount do
		local start = (page - 1) * MAX_PLAYERS_PER_PAGE
		local count = math.min(#snapshot.players - start, MAX_PLAYERS_PER_PAGE)
		local bytes = buffer.create(SNAPSHOT_HEADER + count * PLAYER_BYTES)
		buffer.writeu32(bytes, 0, snapshot.tick)
		buffer.writef64(bytes, 4, snapshot.time)
		buffer.writeu16(bytes, 12, page)
		buffer.writeu16(bytes, 14, pageCount)
		for index = 1, count do
			writePlayer(bytes, SNAPSHOT_HEADER + (index - 1) * PLAYER_BYTES, snapshot.players[start + index])
		end
		pages[page] = bytes
	end
	return pages
end

function BufferCodec.decodeSnapshotPage(payload: unknown): Packets.SnapshotPage?
	if typeof(payload) ~= "buffer" then
		return nil
	end
	local length = buffer.len(payload)
	local count = (length - SNAPSHOT_HEADER) / PLAYER_BYTES
	if length < SNAPSHOT_HEADER or length > MAX_PACKET_BYTES or count % 1 ~= 0 then
		return nil
	end
	local page = buffer.readu16(payload, 12)
	local pageCount = buffer.readu16(payload, 14)
	if page < 1 or page > pageCount then
		return nil
	end
	local players: { Packets.PlayerSnapshot } = {}
	for index = 1, count do
		players[index] = readPlayer(payload, SNAPSHOT_HEADER + (index - 1) * PLAYER_BYTES)
	end
	return {
		tick = buffer.readu32(payload, 0),
		time = buffer.readf64(payload, 4),
		page = page,
		pageCount = pageCount,
		players = players,
	}
end

return BufferCodec
