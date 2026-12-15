--!strict

local Weapons = require("../Config/WeaponRegistry")
local Hill = require("../Sim/HillMatch")
local Arena = require("../Levels/SandboxArenaLevel")
local Movement = require("../Sim/MovementModel")
local Combat = require("../Sim/CombatTypes")
local Collision = require("../Sim/WorldCollision")
local Packets = require("./PacketTypes")
local VoidRules = require("../Void/VoidRules")
local Relics = require("../Config/RelicRegistry")
local MapTypes = require("../Maps/MapTypes")

local INPUT_HEADER = 8
local INPUT_BYTES = 5
local SNAPSHOT_HEADER = 16
local PLAYER_BYTES = 126
local PROJECTILE_BYTES = 18
local EFFECT_BYTES = 18
local GOO_BYTES = 22
local MAX_PACKET_BYTES = 940
local PLAYER = 1
local PROJECTILE = 2
local EFFECT = 3
local GOO = 4
local MATCH = 5
local META = 6
local rowBytes = { PLAYER_BYTES, PROJECTILE_BYTES, EFFECT_BYTES, GOO_BYTES, 22, 18 }
local phases: {Hill.Phase} = {"Waiting","Setup","Live","Overtime","Victory"}
local teams: {Collision.Team} = {"Red","Blue"}
local forms: { Relics.FormId } = Relics.Selectable
local formCodes: { [Relics.FormId]: number } = {}
for code, form in forms do
	formCodes[form] = code
end
local gameModes: { MapTypes.GameMode } = { "Practice", "KOTH", "TDM", "FFA" }
local modeCodes: { [MapTypes.GameMode]: number } = { Practice = 1, KOTH = 2, TDM = 3, FFA = 4 }
local poses: { VoidRules.Pose } = { "Normal", "Split", "Melt" }
local poseCodes: { [VoidRules.Pose]: number } = { Normal = 0, Split = 1, Melt = 2 }

local movementStates: { Movement.State } = { "None", "ExplosionRecovery", "RocketJuggle", "Airblast", "FriendlyJuggle" }
local movementCodes: { [Movement.State]: number } = {}
for code, state in movementStates do
	movementCodes[state] = code
end

local actorKinds: { Combat.Kind } = { "Player", "Target", "Turret", "BurningAlly" }
local projectileKinds: { Combat.ProjectileKind } = { "Flame", "Orb", "Shard", "Hail", "Drop", "BoltMark", "Bubble", "Crystal", "Spire", "Fuse", "RootMark", "Roots", "Thorn", "Lily", "Seed" }
local effectKinds: { Combat.EffectKind } = { "Damage", "Burst", "Devolve", "Reform", "Extinguish", "Reflect", "Mote", "Steam", "Shatter", "Splash", "Shock", "Bolt", "Pop", "Fracture", "Wilt", "Fizzle", "Uproot" }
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
local cachedPlatformRevision = -1
local function ensurePlatforms()
	if cachedPlatformRevision == Arena.revision then
		return
	end
	cachedPlatformRevision = Arena.revision
	table.clear(platformIds)
	table.clear(platformCodes)
	for code, collider in Arena.platforms do
		if collider.kind == "OneWay" then
			platformIds[code] = collider.id
			platformCodes[collider.id] = code
		end
	end
end
ensurePlatforms()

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
		+ (if state.team == "Blue" then 8 else 0) + (if state.primaryHeld then 16 else 0) + (if state.altHeld then 128 else 0)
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
	buffer.writeu8(bytes, offset + 75, if state.groundedOneWay then (platformCodes[state.groundedOneWay] or 0) else 0)
	buffer.writeu8(bytes, offset + 76, if state.ignoredOneWay then (platformCodes[state.ignoredOneWay] or 0) else 0)
	buffer.writeu8(bytes, offset + 77, state.knockbackTicks)
	local kindByte = actorCode[player.kind] + (if player.bot then 16 else 0) + (if player.spectator then 32 else 0)
	buffer.writeu8(bytes, offset + 78, kindByte + (if state.splashSwap then 64 else 0) + (if combat.draining then 128 else 0))
	buffer.writef32(bytes, offset + 79, combat.hp)
	-- Water uses a clip, leaving the energy word free for the bounce origin.
	local origin = state.bounceY
	buffer.writeu16(bytes, offset + 83, if state.formId=="Water" and origin then 32768+origin else math.round(combat.energy * 10))
	buffer.writeu8(bytes, offset + 85, combat.flame)
	buffer.writeu8(bytes, offset + 86, combat.burst)
	buffer.writeu8(bytes, offset + 87, combat.lance)
	buffer.writeu8(bytes, offset + 88, combat.reload)
	buffer.writeu8(bytes, offset + 89, combat.slot)
	buffer.writeu8(bytes, offset + 90, math.round(combat.burn * 10))
	buffer.writeu16(bytes, offset + 91, combat.burnTicks)
	buffer.writeu8(bytes, offset + 93, combat.regenBoost)
	buffer.writeu8(bytes, offset + 94, poseCodes[state.pose])
	buffer.writeu8(bytes, offset + 95, math.round(state.poseBlend * 2))
	buffer.writeu8(bytes, offset + 96, player.reabsorbTicks)
	buffer.writeu8(bytes, offset + 97, player.reabsorbSequence)
	buffer.writei8(bytes, offset + 98, math.clamp(math.round(player.reabsorbDx), -128, 127))
	buffer.writei8(bytes, offset + 99, math.clamp(math.round(player.reabsorbDy), -128, 127))
	buffer.writeu8(bytes, offset + 100, player.reabsorbTier)
	buffer.writeu8(bytes, offset + 101, formCodes[state.formId] + (if state.core then 16 * formCodes[state.core] else 0))
	-- Seven players per page. Bytes 106 through 120 are a union keyed by form.
	buffer.writeu8(bytes, offset + 102, combat.clip)
	buffer.writeu8(bytes, offset + 103, combat.shield)
	buffer.writeu8(bytes, offset + 104, combat.slow + combat.rooted * 16)
	buffer.writeu8(bytes, offset + 105, (if combat.pressed then 1 else 0) + (if combat.empty then 2 else 0) + (if combat.click then 4 else 0) + combat.hit * 8)
	buffer.fill(bytes, offset + 106, 0, 20)
	local member = player.member
	if member then
		buffer.writeu8(bytes,offset+121,member.mask)
		buffer.writeu16(bytes,offset+122,member.prime)
		buffer.writeu16(bytes,offset+124,member.presence)
	end
	if state.formId == "Water" then
		buffer.writef64(bytes, offset + 106, combat.link)
		buffer.writeu16(bytes, offset + 114, math.round(combat.charge * 8))
		buffer.writeu16(bytes, offset + 116, combat.surge)
		buffer.writeu8(bytes, offset + 118, combat.regenClock)
		buffer.writeu16(bytes, offset + 119, combat.unhurt)
	else
		buffer.writeu8(bytes, offset + 106, combat.refill)
		buffer.writeu8(bytes, offset + 107, combat.freeze)
		buffer.writeu16(bytes, offset + 108, combat.recovery)
		buffer.writeu8(bytes, offset + 110, combat.motion)
		buffer.writef32(bytes, offset + 111, combat.hookX)
		buffer.writef32(bytes, offset + 115, combat.hookY)
	end
end

local function readPlayer(bytes: buffer, offset: number): Packets.PlayerSnapshot
	local flags = buffer.readu8(bytes, offset + 72)
	local formByte = buffer.readu8(bytes, offset + 101)
	local water = forms[formByte % 16] == "Water"
	local energy = buffer.readu16(bytes, offset + 83)
	local bounceY = if water and energy>=32768 then energy-32768 else nil
	local buttons = buffer.readu8(bytes, offset + 105)
	local kindByte = buffer.readu8(bytes, offset + 78)
	return {
		member = if buffer.readu8(bytes,offset+121)==0 then nil else {
			mask=buffer.readu8(bytes,offset+121), prime=buffer.readu16(bytes,offset+122),
			presence=buffer.readu16(bytes,offset+124),
		},
		userId = buffer.readf64(bytes, offset),
		kind = actorKinds[bit32.band(kindByte, 15)],
		bot = bit32.btest(kindByte, 16),
		spectator = bit32.btest(kindByte, 32),
		ack = buffer.readu32(bytes, offset + 8),
		epoch = buffer.readu32(bytes, offset + 12),
		falls = buffer.readu32(bytes, offset + 16),
		aimX = buffer.readi16(bytes, offset + 20),
		aimY = buffer.readi16(bytes, offset + 22),
		reabsorbTicks = buffer.readu8(bytes, offset + 96),
		reabsorbSequence = buffer.readu8(bytes, offset + 97),
		reabsorbDx = buffer.readi8(bytes, offset + 98),
		reabsorbDy = buffer.readi8(bytes, offset + 99),
		reabsorbTier = buffer.readu8(bytes, offset + 100),
		state = {
			x = buffer.readf64(bytes, offset + 24),
			y = buffer.readf64(bytes, offset + 32),
			vx = buffer.readf64(bytes, offset + 40),
			vy = buffer.readf64(bytes, offset + 48),
			scale = buffer.readf64(bytes, offset + 56),
			movementScale = buffer.readf64(bytes, offset + 64),
			grounded = bit32.btest(flags, 1),
			jumpHeld = bit32.btest(flags, 2),
			bounceY = bounceY,
			dropHeld = bit32.btest(flags, 4),
			splashSwap = if bit32.btest(kindByte,64) then true else nil,
			team = if bit32.btest(flags, 8) then "Blue" else "Red",
			formId = forms[formByte % 16] or "Base",
			core = forms[formByte // 16],
			devolved = bit32.btest(flags, 32),
			split = bit32.btest(flags, 64),
			primaryHeld = bit32.btest(flags, 16),
			altHeld = bit32.btest(flags, 128),
			pose = poses[buffer.readu8(bytes, offset + 94) + 1] or "Normal",
			poseBlend = buffer.readu8(bytes, offset + 95) * 0.5,
			knockbackTicks = buffer.readu8(bytes, offset + 77),
			movementState = movementStates[buffer.readu8(bytes, offset + 73)],
			airJumpsRemaining = buffer.readu8(bytes, offset + 74),
			groundedOneWay = platformIds[buffer.readu8(bytes, offset + 75)],
			ignoredOneWay = platformIds[buffer.readu8(bytes, offset + 76)],
		},
		combat = {
			clip = buffer.readu8(bytes, offset + 102),
			shield = buffer.readu8(bytes, offset + 103),
			slow = buffer.readu8(bytes, offset + 104) % 16,
			rooted = buffer.readu8(bytes, offset + 104) // 16,
			click = bit32.btest(buttons, 4), hit = buttons // 8,
			motion = if water then 0 else buffer.readu8(bytes, offset + 110),
			hookX = if water then 0 else buffer.readf32(bytes, offset + 111),
			hookY = if water then 0 else buffer.readf32(bytes, offset + 115),
			pressed = bit32.btest(buttons, 1),
			empty = bit32.btest(buttons, 2),
			refill = if water then 0 else buffer.readu8(bytes, offset + 106),
			freeze = if water then 0 else buffer.readu8(bytes, offset + 107),
			recovery = if water then 0 else buffer.readu16(bytes, offset + 108),
			link = if water then buffer.readf64(bytes, offset + 106) else 0,
			charge = if water then buffer.readu16(bytes, offset + 114) / 8 else 0,
			surge = if water then buffer.readu16(bytes, offset + 116) else 0,
			regenClock = if water then buffer.readu8(bytes, offset + 118) else 0,
			unhurt = if water then buffer.readu16(bytes, offset + 119) else 0,
			hp = buffer.readf32(bytes, offset + 79),
			energy = if bounceY then Weapons.Embers.Energy else energy / 10,
			draining = if water and bit32.btest(kindByte,128) then true else nil,
			flame = buffer.readu8(bytes, offset + 85),
			burst = buffer.readu8(bytes, offset + 86),
			lance = buffer.readu8(bytes, offset + 87),
			reload = buffer.readu8(bytes, offset + 88),
			slot = buffer.readu8(bytes, offset + 89),
			burn = buffer.readu8(bytes, offset + 90) / 10,
			burnTicks = buffer.readu16(bytes, offset + 91),
			-- Damage and decay are server-only. Clients display intensity and duration.
			burnAge = 0, burnFraction = 0,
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
	ensurePlatforms()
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
	local meta = snapshot.meta
	if meta then
		local o = append(META)
		buffer.writeu8(scratch, o, meta.mapCode)
		buffer.writeu32(scratch, o + 1, meta.mapRevision)
		local modeAndVote = (if meta.mode == "KOTH" then 1 else 0) + (if meta.voteActive then 2 else 0) + (meta.voteKind * 4)
		buffer.writeu8(scratch, o + 5, modeAndVote)
		buffer.writeu16(scratch, o + 6, math.clamp(math.round(meta.voteTimer), 0, 65535))
		for i = 1, 3 do
			buffer.writeu8(scratch, o + 7 + i, meta.voteOptions[i] or 0)
			buffer.writeu16(scratch, o + 11 + (i - 1) * 2, math.clamp(meta.voteTallies[i] or 0, 0, 65535))
		end
		buffer.writeu8(scratch, o + 17, modeCodes[meta.mode] or 1)
	end
	local hill = snapshot.hill
	if hill then
		local o = append(MATCH)
		buffer.writeu8(scratch,o,table.find(phases,hill.phase) or 1)
		buffer.writeu16(scratch,o+1,hill.round)
		buffer.writeu16(scratch,o+3,hill.timer)
		buffer.writeu16(scratch,o+5,hill.red)
		buffer.writeu16(scratch,o+7,hill.blue)
		buffer.writeu8(scratch,o+9,if hill.owner then table.find(teams,hill.owner) or 0 else 0)
		buffer.writeu8(scratch,o+10,if hill.taking then table.find(teams,hill.taking) or 0 else 0)
		buffer.writeu8(scratch,o+11,hill.progress)
		buffer.writeu8(scratch,o+12,if hill.contested then 1 else 0)
		for i = 1, 3 do
			local drop = hill.drops[i]
			local at = o + 13 + (i - 1) * 3
			local formCode = if drop then (formCodes[drop.form] or 1) else 1
			local waitTicks = if drop then math.clamp(drop.wait, 0, 65535) else 0
			buffer.writeu8(scratch, at, formCode)
			buffer.writeu16(scratch, at + 1, waitTicks)
		end
	end
	for _, player in snapshot.players do
		writePlayer(scratch, append(PLAYER), player)
	end
	for _, shot in snapshot.projectiles do
		local offset = append(PROJECTILE)
		writeVisual(scratch, offset, shot.id, projectileCode[shot.kind], shot.team, shot.x, shot.y)
		buffer.writei8(scratch, offset + 14, math.round((shot.angle or 0) * 127 / math.pi))
		buffer.writeu16(scratch, offset + 15, math.min(65535, shot.age or 0))
		buffer.writeu8(scratch, offset + 17, math.ceil(shot.hp or 0))
	end
	for _, effect in snapshot.effects do
		local offset = append(EFFECT)
		writeVisual(scratch, offset, effect.id, effectCode[effect.kind], effect.team, effect.x, effect.y)
		buffer.writef32(scratch, offset + 14, effect.value)
	end
	for _, chunk in snapshot.goo do
		local offset = append(GOO)
		buffer.writef64(scratch, offset, chunk.owner)
		buffer.writef32(scratch, offset + 8, chunk.x)
		buffer.writef32(scratch, offset + 12, chunk.y)
		buffer.writei8(scratch, offset + 16, math.clamp(math.round(chunk.vx * 8), -128, 127))
		buffer.writei8(scratch, offset + 17, math.clamp(math.round(chunk.vy * 8), -128, 127))
		buffer.writeu8(scratch, offset + 18, chunk.tier)
		buffer.writeu8(scratch, offset + 19, (if chunk.grounded then 1 else 0) + (if chunk.seek > 0 then 2 elseif chunk.seek < 0 then 4 else 0)
			+ (if chunk.team == "Blue" then 8 else 0) + 16 * (if chunk.core then formCodes[chunk.core] or 0 else 0))
		buffer.writeu8(scratch, offset + 20, chunk.sequence)
		buffer.writeu8(scratch, offset + 21, 0)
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
	ensurePlatforms()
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
		page = page, pageCount = pageCount, players = {}, projectiles = {}, effects = {}, goo = {},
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
		elseif tag == META then
			local modeAndVote = buffer.readu8(payload, offset + 5)
			local options: { number } = {}
			local tallies: { number } = {}
			for i = 1, 3 do
				options[i] = buffer.readu8(payload, offset + 7 + i)
				tallies[i] = buffer.readu16(payload, offset + 11 + (i - 1) * 2)
			end
			local modeByte = buffer.readu8(payload, offset + 17)
			result.meta = {
				mapCode = buffer.readu8(payload, offset),
				mapRevision = buffer.readu32(payload, offset + 1),
				mode = gameModes[modeByte] or (if bit32.btest(modeAndVote, 1) then "KOTH" else "Practice"),
				voteActive = bit32.btest(modeAndVote, 2),
				voteKind = bit32.rshift(modeAndVote, 2),
				voteTimer = buffer.readu16(payload, offset + 6),
				voteOptions = options,
				voteTallies = tallies,
			}
		elseif tag == MATCH then
			local drops: {Hill.Pickup} = {}
			for i=0,2 do
				local at = offset+13+i*3
				local form = forms[buffer.readu8(payload,at)]
				if not form then return nil end
				table.insert(drops,{form=form,wait=buffer.readu16(payload,at+1)})
			end
			local phase = phases[buffer.readu8(payload,offset)]
			if not phase then return nil end
			result.hill = {
				phase=phase,round=buffer.readu16(payload,offset+1),timer=buffer.readu16(payload,offset+3),
				red=buffer.readu16(payload,offset+5),blue=buffer.readu16(payload,offset+7),
				owner=teams[buffer.readu8(payload,offset+9)],taking=teams[buffer.readu8(payload,offset+10)],
				progress=buffer.readu8(payload,offset+11),contested=buffer.readu8(payload,offset+12)==1,drops=drops,
			}
		elseif tag == GOO then
			local flags = buffer.readu8(payload, offset + 19)
			local team: Collision.Team = if bit32.btest(flags, 8) then "Blue" else "Red"
			table.insert(result.goo, {
				owner = buffer.readf64(payload, offset),
				x = buffer.readf32(payload, offset + 8),
				y = buffer.readf32(payload, offset + 12),
				vx = buffer.readi8(payload, offset + 16) / 8,
				vy = buffer.readi8(payload, offset + 17) / 8,
				tier = buffer.readu8(payload, offset + 18),
				grounded = bit32.btest(flags, 1),
				seek = if bit32.btest(flags, 2) then 1 elseif bit32.btest(flags, 4) then -1 else 0,
				team = team,
				sequence = buffer.readu8(payload, offset + 20), core = forms[flags // 16],
			})
		else
			local id = buffer.readu32(payload, offset)
			local kind = buffer.readu8(payload, offset + 4)
			local team: Collision.Team = if buffer.readu8(payload, offset + 5) == 1 then "Blue" else "Red"
			local x, y = buffer.readf32(payload, offset + 6), buffer.readf32(payload, offset + 10)
			if tag == PROJECTILE then
				table.insert(result.projectiles, { id = id, kind = projectileKinds[kind], team = team, x = x, y = y,
					angle = buffer.readi8(payload, offset + 14) * math.pi / 127, age = buffer.readu16(payload, offset + 15), hp = buffer.readu8(payload, offset + 17) })
			else
				table.insert(result.effects, { id = id, kind = effectKinds[kind], team = team, x = x, y = y, value = buffer.readf32(payload, offset + 14) })
			end
		end
		cursor = offset + size
	end
	return result
end

return BufferCodec
