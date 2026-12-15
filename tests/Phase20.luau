--!strict

local AABB = require("../src/shared/Math/AABB")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local MapRegistry = require("../src/shared/Maps/MapRegistry")
local MapTypes = require("../src/shared/Maps/MapTypes")
local MapLogicRuntime = require("../src/shared/Maps/MapLogicRuntime")
local MapEntitiesRuntime = require("../src/shared/Maps/MapEntitiesRuntime")
local WorldCollision = require("../src/shared/Sim/WorldCollision")
local ArenaMovement = require("../src/shared/Sim/ArenaMovement")
local CombatState = require("../src/shared/Sim/CombatState")
local CombatTypes = require("../src/shared/Sim/CombatTypes")
local PlayerState = require("../src/shared/Sim/PlayerState")
local Hill = require("../src/shared/Sim/HillMatch")
local Deathmatch = require("../src/shared/Sim/DeathmatchMatch")
local GooChunks = require("../src/shared/Void/GooChunks")
local Relics = require("../src/shared/Config/RelicRegistry")
local Query = require("../src/shared/Levels/ArenaQuery")
local BufferCodec = require("../src/shared/Net/BufferCodec")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")
local NavGraph = require("../src/shared/BotBrain/NavGraph")
local NavGraphBuilder = require("../src/shared/BotBrain/NavGraphBuilder")
local DevolutionRules = require("../src/shared/Sim/DevolutionRules")
local StepPlayer = require("../src/shared/Sim/StepPlayer")
local ProjectileSim = require("../src/shared/Sim/ProjectileSim")
local Controls = require("../src/shared/Sim/ControlInput")
local VoidCompositor = require("../src/shared/Void/VoidCompositor")
local VoidBody = require("../src/shared/Void/VoidBody")
local VoidRaster = require("../src/shared/Void/VoidRaster")
local RigProfile = require("../src/shared/Void/RigProfile")
local AttackRaster = require("../src/shared/Slimes/AttackRaster")
local HillRaster = require("../src/shared/Slimes/HillRaster")

local function makeActor(id: number, team: WorldCollision.Team, form: Relics.FormId, x: number, y: number): CombatTypes.Actor
	local st = PlayerState.new(x, y, team, form)
	local cb = CombatState.new(form)
	return {
		userId = id,
		kind = "Player",
		state = st,
		equipped = form,
		combat = cb,
		epoch = 1,
		falls = 0,
		aimX = x + 10,
		aimY = y,
		goo = GooChunks.new(cb.hp),
	}
end

-- 1. Imported SGG Builder map (koth_bloodmoon_reborn) integrity
local bm = Arena.load("koth_bloodmoon_reborn") :: MapTypes.SggMapDefinition
assert(bm.id == "koth_bloodmoon_reborn" and bm.code == 6)
assert(bm.width == 5184 and bm.height == 1242 and bm.hill)
assert(table.find(MapRegistry.kothRotation(), "koth_bloodmoon_reborn") ~= nil)
assert(table.find(MapRegistry.rotationForMode("TDM"), "koth_bloodmoon_reborn") ~= nil)
assert(table.find(MapRegistry.rotationForMode("FFA"), "koth_bloodmoon_reborn") ~= nil)
assert(bm.sgg ~= nil and bm.sgg.artId == "koth_bloodmoon_reborn")
assert(bm.sgg and #bm.sgg.lights == 85 and #bm.sgg.indoorRegions == 2)
assert(bm.sgg and bm.sgg.lighting ~= nil and bm.sgg.lighting.preset == "bloodmoon")
assert(bm.sgg and bm.sgg.weather ~= nil and bm.sgg.weather.kind == "rain")
assert(#bm.sites == 3 and bm.sites[3].kind == "Prime")
for _, team in { "Red", "Blue" } do
	local t: WorldCollision.Team = if team == "Red" then "Red" else "Blue"
	for _, form in Relics.Selectable do
		local spawned = ArenaMovement.spawn(t, form)
		local b = PlayerState.bounds(spawned)
		assert(spawned.grounded, "Spawn should be grounded on koth_bloodmoon_reborn for " .. form)
		assert(not Query.firstOverlap(Arena, b.left, b.top, b.right - b.left, b.bottom - b.top), "Spawn overlaps solid")
	end
end
print("PASS imported SGG koth_bloodmoon_reborn geometry, spawns, lighting, weather, and core fallback sites")

-- 2. modePickupSpawn pinned forms & Primordial site generation
local customSites: { MapTypes.ExtendedSite } = {
	{ x = 400, y = 400, kind = "Side", form = "Magma" },
	{ x = 1200, y = 400, kind = "Side" },
	{ x = 800, y = 300, kind = "Prime", form = "Base" },
}
Arena.sites = customSites :: any
local pinnedDrops = Hill.buildDrops(600)
assert(#pinnedDrops == 3 and pinnedDrops[1].form == "Magma" and pinnedDrops[3].form == "Base" and pinnedDrops[3].wait == 600)
assert(pinnedDrops[2].form ~= "Base")
print("PASS modePickupSpawn pinned Side/Prime Core drops")

-- 3. WorldCollision DirectionalWall + Barrier + Active Toggle + SGG Entities + Laser
local dirBarrier: WorldCollision.ExtendedCollider = {
	id = "dw1",
	kind = "DirectionalWall",
	bounds = AABB.fromEdges(200, 100, 210, 300),
	passDir = "Right",
	blocksPlayers = true,
	blocksShots = true,
}
local shotWall: WorldCollision.ExtendedCollider = {
	id = "sw1",
	kind = "Barrier",
	bounds = AABB.fromEdges(300, 100, 310, 300),
	blocksPlayers = false,
	blocksShots = true,
	entityId = "toggle_barrier",
	startActive = true,
}
local testFloor: WorldCollision.Collider = {
	id = "floor",
	kind = "Solid",
	bounds = AABB.fromEdges(0, 300, 800, 340),
}
local testWorld: WorldCollision.World = { colliders = { testFloor, dirBarrier, shotWall } }
local testWorldExt = testWorld :: any
testWorldExt.activeEntities = { toggle_barrier = true }

local rightMove = WorldCollision.move(testWorld, "Red", AABB.fromEdges(185, 250, 199, 290), 30, 0, false)
assert(rightMove.dx == 30 and not rightMove.hitWall, "Should pass DirectionalWall moving Right")
local leftMove = WorldCollision.move(testWorld, "Red", AABB.fromEdges(212, 250, 226, 290), -30, 0, false)
assert(not leftMove.hitWall or leftMove.dx > -30, "Should block DirectionalWall moving Left")
assert(leftMove.hitWall, "DirectionalWall must block opposite direction")
local walkThroughShot = WorldCollision.move(testWorld, "Red", AABB.fromEdges(285, 250, 299, 290), 30, 0, false)
assert(walkThroughShot.dx == 30 and not walkThroughShot.hitWall, "Bullet-only Barrier must let players pass")
testWorldExt.activeEntities.toggle_barrier = false
assert(not WorldCollision.isActive(testWorld, shotWall), "Active toggle should deactivate barrier")

local sggFixture: MapTypes.SggMapData = {
	entities = {
		{ id = "jp1", kind = "JumpPad", bounds = AABB.fromEdges(100, 280, 130, 300), vx = 50, vy = -450 },
		{ id = "tp1", kind = "Teleport", bounds = AABB.fromEdges(150, 260, 180, 300), targetTag = "exit_a", team = "all" },
		{ id = "exit_a", kind = "TeleportExit", bounds = AABB.fromEdges(500, 260, 520, 300), tag = "exit_a" },
		{ id = "med1", kind = "MedCabinet", bounds = AABB.fromEdges(550, 250, 580, 300), team = "Red" },
		{ id = "hp1", kind = "HealthPack", bounds = AABB.fromEdges(600, 270, 620, 300), value = 0.5, speed = 5 },
		{ id = "fire1", kind = "Firebox", bounds = AABB.fromEdges(640, 260, 680, 300) },
		{ id = "kill1", kind = "Killbox", bounds = AABB.fromEdges(700, 260, 740, 300) },
		{ id = "mp1", kind = "MovingPlatform", bounds = AABB.fromEdges(340, 240, 420, 250), topOffset = 0, leftOffset = 60, upspeed = 4, downspeed = 4 },
		{ id = "dmg1", kind = "Damageable", bounds = AABB.fromEdges(440, 240, 470, 300), health = 50, blockPlayers = true },
	},
	lights = {
		{
			id = "las1", x = 350, y = 200, color = 0xFF0000, altColor = 0xFF0000, altColor2 = 0xFF0000,
			radius = 200, intensity = 100, kind = "laser", flicker = "steady", falloff = "smooth",
			direction = 0, spread = 1, width = 6, haze = 100, motion = "none", arc = 0, speed = 0, phase = 0,
			beams = 1, fanSpread = 0, startOn = true, onInput = "", offInput = "", toggleInput = "", followInput = "", colorInput = "",
			fadeTime = 0, damage = true, damagePerSecond = 120, burn = false, damageTeam = "all", stopsAtPlayers = false,
		},
	},
	indoorRegions = {},
	lighting = nil,
	weather = nil,
	logicNodes = {
		{ id = "trig1", logicKey = "p_in", kind = "PlayerTrigger", bounds = AABB.fromEdges(80, 250, 120, 300), team = "any", signalMode = "latch" },
		{ id = "not1", logicKey = "n_out", kind = "Not", inputKey = "p_in" },
		{ id = "gate1", logicKey = "g_and", kind = "Gate", gateType = "and", inputKey1 = "p_in", inputKey2 = "true" },
		{ id = "edge1", logicKey = "r_edge", kind = "RisingEdge", inputKey = "p_in" },
		{ id = "latch1", logicKey = "lat_out", kind = "Latch", inputKey = "r_edge", resetKey = "" },
		{ id = "timer1", logicKey = "tm_out", kind = "Timer", inputKey = "latch1", countdownSeconds = 0.05, delayedTrue = true, delayedFalse = false },
		{ id = "osc1", logicKey = "osc_out", kind = "Oscillator", trueTime = 0.05, falseTime = 0.05, initialValue = true, autostart = true },
		{ id = "dtrig1", logicKey = "dmg_dead", kind = "DamageTrigger", damageableEntity = "dmg1", triggerWhenDestroyed = true },
	},
	logicActivators = {
		{ id = "act1", behavior = "disable", targetId = "shotWallEnt", inputKey = "tm_out", activateOnStart = false },
		{ id = "act2", behavior = "disable", targetId = "las1", inputKey = "dmg_dead", activateOnStart = false },
	},
}

Arena.load("practice_flat", "KOTH")
table.clear(Arena.activeEntities)
table.clear(Arena.dynamicColliders)
Arena.activeEntities.shotWallEnt = true
local logicRt = MapLogicRuntime.new(sggFixture, Arena.activeEntities, nil)
local entRt = MapEntitiesRuntime.new(sggFixture, Arena.dynamicColliders)

local rider = makeActor(1, "Red", "Magma", 360, 216)
rider.state.grounded = true
rider.state.groundedOneWay = "dyn-mp1"
entRt.stepPlatforms({ [1] = rider })
assert(rider.state.x > 360, "MovingPlatform must carry grounded rider")

-- JumpPad & Teleport & Damageable & Laser & Killbox
local jpActor = makeActor(2, "Red", "Magma", 110, 276)
local tpActor = makeActor(3, "Blue", "Ice", 160, 270)
local healActor = makeActor(4, "Red", "Magma", 560, 260)
healActor.combat.hp = 50
local fireActor = makeActor(5, "Blue", "Ice", 650, 270)
local killActor = makeActor(6, "Red", "Magma", 710, 270)
local lasActor = makeActor(7, "Blue", "Magma", 400, 196)
local testActors: { [number]: CombatTypes.Actor } = {
	[1] = rider, [2] = jpActor, [3] = tpActor, [4] = healActor, [5] = fireActor, [6] = killActor, [7] = lasActor,
}

-- Trigger player trigger + verify RisingEdge/Latch/Timer/Activator
jpActor.state.x = 100
jpActor.state.y = 276
local gotKill = false
local gotLaserDmg = false
for tk = 1, 8 do
	entRt.stepEntities(tk, testActors, logicRt, {
		onKill = function(victim, source)
			if victim.userId == 6 and source == "Hazard" then
				gotKill = true
			end
		end,
		onDamage = function(victim, amount, source)
			if victim.userId == 7 and source == "Laser" and amount > 0 then
				gotLaserDmg = true
			end
		end,
	})
	logicRt.step({ tick = tk, mode = "KOTH", pointOwner = nil, actors = testActors, getDamageable = entRt.getDamageable })
end
assert(jpActor.state.vy == -450, "JumpPad must launch player")
assert(tpActor.state.x == 510, "Teleport must move player to exit_a")
assert(healActor.combat.hp > 50, "MedCabinet must heal friendly player")
assert(fireActor.combat.burn > 0, "Firebox must ignite player")
assert(gotKill, "Killbox must trigger hazard kill callback")
assert(gotLaserDmg, "Damaging laser must hurt player in beam")
assert(logicRt.getNodeValue("g_and") and not logicRt.getNodeValue("n_out") and logicRt.getNodeValue("latch1"))
assert(logicRt.getNodeValue("tm_out"), "Timer should complete after 0.05s")
assert(Arena.activeEntities.shotWallEnt == false, "Activator must disable target entity once timer fires")

local hitId = entRt.interceptShot("Red", 420, 260, 40, 0, 1)
assert(hitId == "dmg1", "Projectile intercept must hit Damageable entity")
entRt.hurtDamageable("dmg1", 60, 10, "Red")
logicRt.step({ tick = 10, mode = "KOTH", pointOwner = nil, actors = testActors, getDamageable = entRt.getDamageable })
assert(logicRt.getNodeValue("dmg_dead"), "DamageTrigger must fire when Damageable is destroyed")
print("PASS SGG entities, DirectionalWall, Laser, and MapLogicRuntime graph")

-- 4. DeathmatchMatch + WorldRuntime TDM mode & BufferCodec round-trip
local tdmWorld = WorldRuntime.new({
	mode = "TDM",
	mapId = "koth_bloodmoon_reborn",
	enableDummies = false,
	enableMapVote = false,
	autoBalance = false,
	seed = 777,
})
tdmWorld.addPlayer(1, "Alpha", "Red")
tdmWorld.addPlayer(2, "Beta", "Blue")
local tdmSnap0 = tdmWorld.snapshot(0)
assert(tdmSnap0.meta ~= nil and tdmSnap0.meta.mode == "TDM")
local tdmPages = BufferCodec.encodeSnapshot(tdmSnap0)
local tdmDecoded = BufferCodec.decodeSnapshotPage(tdmPages[1])
assert(tdmDecoded ~= nil and tdmDecoded.meta ~= nil and tdmDecoded.meta.mode == "TDM", "BufferCodec must preserve TDM mode")

local tdmMatch = tdmWorld.getMatch()
tdmMatch.phase = "Live"
tdmMatch.red = Deathmatch.TdmLimit - 1
Deathmatch.recordKill(tdmMatch, false, "Red", 1, false)
assert(tdmMatch.phase == "Victory" and tdmMatch.owner == "Red", "TDM must win at kill limit")
print("PASS TDM match scoring, victory, and BufferCodec mode round-trip")

-- 5. FFA hostility, TeamGate bypass, Core pickup, Bot combat & BufferCodec round-trip
local ffaWorld = WorldRuntime.new({
	mode = "FFA",
	mapId = "koth_basalt",
	enableDummies = false,
	enableMapVote = false,
	autoBalance = false,
	friendlyBots = 0,
	enemyBots = 2,
	seed = 888,
})
ffaWorld.addPlayer(10, "Solo1", "Red")
ffaWorld.addPlayer(11, "Solo2", "Red")
local ffaSnap = ffaWorld.snapshot(0)
assert(ffaSnap.meta ~= nil and ffaSnap.meta.mode == "FFA")
assert(not Arena.hill, "Arena.hill must be false in FFA")
assert(WorldCollision.isHostile("FFA", 10, "Red", 11, "Red"), "Same team tag must be hostile in FFA")
assert(not WorldCollision.isHostile("FFA", 10, "Red", 10, "Red"), "Self must never be hostile in FFA")

local ffaPages = BufferCodec.encodeSnapshot(ffaSnap)
local ffaDecoded = BufferCodec.decodeSnapshotPage(ffaPages[1])
assert(ffaDecoded ~= nil and ffaDecoded.meta ~= nil and ffaDecoded.meta.mode == "FFA", "BufferCodec must preserve FFA mode")

-- Players in FFA can pick a drafted Core immediately even outside team spawnRoom
ffaWorld.action(10, "SelectWater", 2)
local foundWater = false
for _, p in ffaWorld.snapshot(0.1).players do
	if p.userId == 10 and p.state.formId == "Water" then
		foundWater = true
	end
end
assert(foundWater, "FFA players should be able to select initial Core cleanly")
local ffaGateMove = WorldCollision.move(Arena, "Red", AABB.fromEdges(164, 480, 178, 520), 20, 0, false)
assert(ffaGateMove.dx == 20 and not ffaGateMove.hitWall, "TeamGates must be passable in FFA")

-- Advance FFA into Live and verify bots pick cores cleanly
for _ = 1, Deathmatch.Setup + 15 do
	ffaWorld.step()
end
assert(ffaWorld.getMatch().phase == "Live", "FFA match must advance from Setup to Live")
print("PASS FFA hostility, TeamGate pass-through, Core selection, bots, and BufferCodec round-trip")

do
	local arena = WorldRuntime.new({mode="FFA",mapId="ctf_vesper",autoBalance=false})
	arena.addPlayer(401,"Pilot")
	local function pilot()
		return arena.snapshot(0).players[1]
	end
	local initial = pilot()
	local draft = assert(initial.member)
	local other: Relics.FormId = "Base"
	for _, form in Relics.Selectable do
		if form ~= "Water" and form ~= "Base" then
			if Hill.owns(draft.mask,form) then
				other = form
			else
				arena.action(401,"Select"..form,initial.epoch)
			end
		end
	end
	assert(other ~= "Base" and pilot().epoch == initial.epoch)
	arena.action(401,"SelectWater",initial.epoch)
	for _=1,Deathmatch.Setup do arena.step() end
	local a = pilot()
	assert(a.state.formId == "Water")
	a.combat.hp = Relics.Forms.Water.maxHealth/2
	a.combat.burn, a.combat.burnTicks, a.combat.slow = 6,120,35
	a.combat.clip, a.combat.lance = 9,5
	local x,y = a.state.x,a.state.y
	local slots: {Relics.FormId} = {}
	local Slots=require("../src/shared/Sim/CoreSlots")
	Slots.update(slots,draft)
	assert(#slots==3 and Slots.next(slots,slots[3])==slots[1])
	local first=slots[1]
	draft.prime=10
	Slots.update(slots,draft)
	assert(#slots==7 and first==slots[1] and not table.find(slots,"Base" :: Relics.FormId))
	draft.prime=0
	Slots.update(slots,draft)
	assert(#slots==3 and Slots.next(slots,slots[1])==slots[2])
	arena.action(401,"Cycle"..other,a.epoch)
	local b = pilot()
	local page = assert(BufferCodec.decodeSnapshotPage(BufferCodec.encodeSnapshot(arena.snapshot(0))[1]))
	assert(b.state.splashSwap and page.players[1].state.splashSwap)
	assert(b.state.formId == other and b.state.x==x and b.state.y==y)
	assert(b.combat.hp == Relics.Forms[b.state.formId :: Relics.FormId].maxHealth/2 and b.combat.burn==6 and b.combat.slow==35)
	arena.action(401,"SelectBase",b.epoch)
	assert(pilot().epoch == b.epoch)
	arena.step()
	arena.action(401,"SelectWater",b.epoch)
	local c = pilot()
	assert(not c.state.splashSwap)
	assert(c.state.formId=="Water" and c.combat.clip==9 and c.combat.lance==4)
	c.state.devolved = true
	arena.action(401,"Select"..other,c.epoch)
	assert(pilot().epoch==c.epoch)
	print("PASS Vesper FFA restricts the draft, preserves health and kit timers, and blocks devolved swaps")
end

-- 6. Conflict, Kulay, Docking import + NavGraph FFA gate bypass + FFA 4-bot match simulation
local importedMaps = {
	{ id = "ctf_conflict", code = 7 },
	{ id = "dkoth_kulay", code = 8 },
	{ id = "cp_docking_v2", code = 9 },
}
local ffaRot = MapRegistry.rotationForMode("FFA")
for _, spec in importedMaps do
	local m = Arena.load(spec.id) :: MapTypes.SggMapDefinition
	assert(m.id == spec.id and m.code == spec.code, "Missing map code for " .. spec.id)
	assert(MapRegistry.byCode(spec.code) == m, "byCode mismatch for " .. spec.id)
	assert(table.find(ffaRot, spec.id) ~= nil, spec.id .. " must appear in FFA rotation")
	assert(m.sgg ~= nil and m.sgg.artId == spec.id, spec.id .. " must carry artId")
	local spawns = assert(m.spawns, spec.id .. " must define spawns")
	for _, team in { "Red", "Blue" } do
		local t: WorldCollision.Team = if team == "Red" then "Red" else "Blue"
		local list = if t == "Red" then spawns.Red else spawns.Blue
		for _, pt in list do
			for _, form in Relics.Selectable do
				local spawned = ArenaMovement.spawn(t, form, pt)
				local b = PlayerState.bounds(spawned)
				assert(spawned.grounded, "Spawn not grounded on " .. spec.id .. " for " .. form)
				assert(not Query.firstOverlap(Arena, b.left, b.top, b.right - b.left, b.bottom - b.top), "Spawn overlap on " .. spec.id)
			end
		end
	end
	assert(#spawns.Free > 0, spec.id .. " should provide Free FFA spawns")
	for _, pt in spawns.Free do
		for _, form in Relics.Selectable do
			local spawned = ArenaMovement.spawn("Red", form, pt)
			local b = PlayerState.bounds(spawned)
			assert(spawned.grounded, "Free spawn not grounded on " .. spec.id .. " for " .. form)
			assert(not Query.firstOverlap(Arena, b.left, b.top, b.right - b.left, b.bottom - b.top), "Free spawn overlap on " .. spec.id)
		end
	end
	local nav = NavGraphBuilder.getOrBuild(Arena.definition)
	assert(#nav.nodes > 20, "NavGraph should contain nodes for " .. spec.id)
end

-- NavGraph supportsEdge allows opposing TeamGate in FFA mode
local gateEdge: NavGraph.NavEdge = { fromNode = 1, toNode = 2, kind = "Walk", cost = 20, passTeam = "Blue" }
assert(not NavGraph.supportsEdge(gateEdge, "Red", false, false), "TeamGate must block in team mode")
assert(NavGraph.supportsEdge(gateEdge, "Red", false, true), "TeamGate must pass in FFA mode")

-- Run multi-bot FFA simulation on ctf_conflict
local conflictFfa = WorldRuntime.new({
	mode = "FFA",
	mapId = "ctf_conflict",
	enableDummies = false,
	enableMapVote = false,
	autoBalance = false,
	friendlyBots = 0,
	enemyBots = 4,
	seed = 42,
})
conflictFfa.addPlayer(99, "Tester", "Red")
local snapInit = conflictFfa.snapshot(0)
assert(#snapInit.players == 5, "Expected 1 human + 4 FFA bots on ctf_conflict, got " .. tostring(#snapInit.players))
local testerEpoch = 1
for _, p in snapInit.players do
	if p.userId == 99 then
		testerEpoch = p.epoch
	end
end
conflictFfa.action(99, "SelectWater", testerEpoch)

for _ = 1, Deathmatch.Setup + 10 do
	conflictFfa.step()
end
local snapMid = conflictFfa.snapshot(0)
local pickedBots = 0
for _, p in snapMid.players do
	if p.userId < 0 and p.state.formId ~= "Base" then
		pickedBots += 1
	end
end
assert(pickedBots == 4, "All 4 FFA bots on ctf_conflict should pick combat Cores after Setup, got " .. tostring(pickedBots))

for _ = 1, 500 do
	conflictFfa.step()
end

local snapLater = conflictFfa.snapshot(0)
local validBots = 0
for _, p in snapLater.players do
	assert(p.state.x == p.state.x and p.state.y == p.state.y, "NaN coordinates in Conflict FFA")
	if p.userId < 0 and (p.state.formId ~= "Base" or p.state.devolved) then
		validBots += 1
	end
end
assert(validBots == 4, "All 4 FFA bots on ctf_conflict should stay active or devolved in combat, got " .. tostring(validBots))
print("PASS Conflict, Kulay, Docking imports, NavGraph FFA pathing, and 4-bot Conflict FFA sim")

-- 7. Stair climb + walk-down, devolved movement + 80% resistance, FFA resize, and long-ray perf
local stairCols: { WorldCollision.Collider } = {
	{ id = "floor", kind = "Solid", bounds = AABB.fromEdges(0, 300, 500, 340) },
}
for stepIdx = 1, 8 do
	local leftX = 120 + (stepIdx - 1) * 6
	local topY = 300 - stepIdx * 6
	local stepCol: WorldCollision.Collider = {
		id = "step6_" .. tostring(stepIdx),
		kind = "Solid",
		bounds = AABB.fromEdges(leftX, topY, 260, 300),
	}
	table.insert(stairCols, stepCol)
end
local stairWorld: WorldCollision.World = { colliders = table.freeze(stairCols) }
local runner = PlayerState.new(90, 276, "Red", "Magma")
runner = StepPlayer(stairWorld, runner, { moveX = 0, jump = false, drop = false })
assert(runner.grounded, "Runner should start grounded on stair approach")
for _ = 1, 45 do
	runner = StepPlayer(stairWorld, runner, { moveX = 1, jump = false, drop = false })
end
assert(runner.x > 180 and runner.y <= 228.1, "Player must smoothly walk up 6x6 staircase without getting stuck")
assert(runner.grounded, "Player should stay grounded atop staircase")
for _ = 1, 65 do
	runner = StepPlayer(stairWorld, runner, { moveX = -1, jump = false, drop = false })
end
assert(runner.x < 100 and runner.y >= 275.9 and runner.grounded, "Player must walk smoothly down staircase")

-- Scale-2 (2x2 px) staircase like Kulay
local fineCols: { WorldCollision.Collider } = {
	{ id = "floor", kind = "Solid", bounds = AABB.fromEdges(0, 300, 400, 340) },
}
for stepIdx = 1, 12 do
	local leftX = 100 + (stepIdx - 1) * 2
	local topY = 300 - stepIdx * 2
	local stepCol: WorldCollision.Collider = {
		id = "step2_" .. tostring(stepIdx),
		kind = "Solid",
		bounds = AABB.fromEdges(leftX, topY, 220, 300),
	}
	table.insert(fineCols, stepCol)
end
local fineWorld: WorldCollision.World = { colliders = table.freeze(fineCols) }
local fineRunner = PlayerState.new(80, 276, "Red", "Magma")
fineRunner = StepPlayer(fineWorld, fineRunner, { moveX = 0, jump = false, drop = false })
for _ = 1, 35 do
	fineRunner = StepPlayer(fineWorld, fineRunner, { moveX = 1, jump = false, drop = false })
end
assert(fineRunner.x > 135 and fineRunner.y <= 252.1 and fineRunner.grounded, "Player must smoothly climb 2x2 scale-2 stairs")

-- Sheer >MaxStepHeight wall composed of two stacked 6px colliders must still block
local sheerWall: WorldCollision.World = {
	colliders = {
		{ id = "floor", kind = "Solid", bounds = AABB.fromEdges(0, 300, 300, 340) },
		{ id = "bot6", kind = "Solid", bounds = AABB.fromEdges(100, 294, 120, 300) },
		{ id = "top6", kind = "Solid", bounds = AABB.fromEdges(100, 288, 120, 294) },
	},
}
local blockedMotion = WorldCollision.move(sheerWall, "Red", AABB.fromEdges(85, 252, 99, 300), 12, 0, true)
assert(blockedMotion.hitWall and math.abs(blockedMotion.dx - 1) < 1e-4 and blockedMotion.dy == 0, "Sheer 12px wall must block")

-- Devolved free movement & 80% damage resistance on ctf_conflict FFA
Arena.load("ctf_conflict", "FFA")
local devState = ArenaMovement.spawn("Red", "Magma")
local devActor = makeActor(77, "Red", "Magma", devState.x, devState.y)
devActor.state = devState
DevolutionRules.damage(devActor, 250)
assert(devActor.state.devolved and devActor.state.formId == "Base", "Actor should be devolved")
local startX = devActor.state.x
local moveRight: Controls.Input = { moveX = 1, jump = false, drop = false, primary = false, alt = false, slot = 1 }
for _ = 1, 20 do
	devActor.state = ArenaMovement.step(devActor.state, moveRight, devActor.combat, startX + 20, devActor.state.y)
end
assert(math.abs(devActor.state.x - startX) > 20, "Devolved player must move freely in FFA")
local dealt, resetDevolved = DevolutionRules.damage(devActor, 4.0)
assert(not resetDevolved and math.abs(dealt - 0.8) < 1e-6, "Devolved state must grant 80% damage resistance")

-- Long-ray ProjectileSim.worldHit column traversal parity & speed on ctf_conflict (1,426 colliders)
local rayT = ProjectileSim.worldHit("Red", 1400, 900, 800, 0, 2)
local tRay = os.clock()
for r = 1, 500 do
	local _ = ProjectileSim.worldHit("Red", 1200 + (r % 200), 500 + (r % 300), 700, 40, 2)
end
local rayMs = (os.clock() - tRay) * 1000
assert(rayT == nil or (rayT >= 0 and rayT <= 1))
assert(rayMs < 35, string.format("500 long rays on ctf_conflict too slow: %.2f ms", rayMs))
print(string.format("PASS stair climb/down, devolved move + 80%% resistance, and ctf_conflict ray perf (%.2f ms / 500 rays)", rayMs))
-- NavGraph.nearestNode bucket index parity against linear scan on cp_docking_v2 & ctf_conflict
for _, navMapId in { "cp_docking_v2", "ctf_conflict" } do
	local mapDef = Arena.load(navMapId, "FFA")
	local g = NavGraphBuilder.build(mapDef)
	local unbucketed: NavGraph.Graph = {
		mapId = g.mapId,
		nodes = g.nodes,
		adjacency = g.adjacency,
		pointNodes = g.pointNodes,
		spawnNodes = g.spawnNodes,
		pathCache = g.pathCache,
		failedCache = g.failedCache,
	}
	for i = 1, 25 do
		local qx = Arena.width * ((i - 1) / 24)
		local qy = Arena.height * (((i * 7) % 10) / 10)
		local maxDy: number? = if i % 2 == 0 then 140 else 30
		local fastId = NavGraph.nearestNode(g, qx, qy, maxDy)
		local linearId = NavGraph.nearestNode(unbucketed, qx, qy, maxDy)
		assert(fastId == linearId, string.format("NavGraph bucket parity mismatch on %s sample %d: %s vs %s", navMapId, i, tostring(fastId), tostring(linearId)))
	end
end
print("PASS NavGraph.nearestNode X-bucket parity on cp_docking_v2 and ctf_conflict")

-- VoidCompositor & HillRaster integer-rect invariant on fractional SGG maps + aborted-frame clear
for _, hillMapId in { "cp_docking_v2", "dkoth_kulay", "koth_bloodmoon_reborn", "ctf_conflict" } do
	Arena.load(hillMapId, "KOTH")
	local comp = VoidCompositor.new(1024, 732)
	local drops = {
		{ form = "Magma" :: Relics.FormId, wait = 0 },
		{ form = "Ice" :: Relics.FormId, wait = 0 },
		{ form = "Base" :: Relics.FormId, wait = 0 },
	}
	local view: Hill.View = {
		phase = "Live",
		round = 1,
		timer = 5400,
		owner = nil,
		taking = nil,
		progress = 0,
		contested = false,
		red = 0,
		blue = 0,
		drops = drops,
	}
	local site = Arena.sites[1]
	VoidCompositor.begin(comp, math.floor(site.x - 300), math.floor(site.y - 200))
	HillRaster.draw(comp, view, 1.0)
	local rect = VoidCompositor.finish(comp)
	assert(rect ~= nil, "Expected non-empty dirty rect for HillRaster on " .. hillMapId)
	local r = rect :: VoidCompositor.Rect
	assert(
		math.floor(r.x0) == r.x0 and math.floor(r.y0) == r.y0 and math.floor(r.x1) == r.x1 and math.floor(r.y1) == r.y1,
		string.format("Fractional dirty rect on %s: (%s, %s, %s, %s)", hillMapId, tostring(r.x0), tostring(r.y0), tostring(r.x1), tostring(r.y1))
	)
	local extracted = VoidCompositor.extractReusable(comp, r)
	local expectedBytes = (r.x1 - r.x0 + 1) * (r.y1 - r.y0 + 1) * 4
	assert(buffer.len(extracted) == expectedBytes, string.format("Byte size mismatch on %s: got %d expected %d", hillMapId, buffer.len(extracted), expectedBytes))
end

-- Aborted frame (begin without finish) must still wipe curTiles on the subsequent begin()
do
	local comp = VoidCompositor.new(256, 256)
	VoidCompositor.begin(comp, 0, 0)
	VoidCompositor.cell(comp, 30, 30, 0xFF00FF00, 1)
	-- Deliberately skip finish() to simulate an interrupted frame
	VoidCompositor.begin(comp, 0, 0)
	local leaked = buffer.readu32(comp.pixels, (60 * comp.width + 60) * 4)
	assert(leaked == 0, "Aborted frame pixels must be cleared on next VoidCompositor.begin()")
end
print("PASS VoidCompositor & HillRaster integer-rect invariants and aborted-frame clear")

-- cellScale = 1 (art-cell resolution WorldCanvas) with HillRaster, AttackRaster.wildfire, and scaled/unscaled VoidCompositor.body
do
	Arena.load("cp_docking_v2", "KOTH")
	local comp = VoidCompositor.new(512, 366, 1)
	local drops = {
		{ form = "Magma" :: Relics.FormId, wait = 0 },
		{ form = "Ice" :: Relics.FormId, wait = 0 },
		{ form = "Base" :: Relics.FormId, wait = 0 },
	}
	local view: Hill.View = {
		phase = "Live",
		round = 1,
		timer = 5400,
		owner = nil,
		taking = nil,
		progress = 0,
		contested = false,
		red = 0,
		blue = 0,
		drops = drops,
	}
	local bx, by = Arena.sites[1].x, Arena.sites[1].y
	local bodyObj = VoidBody.new(RigProfile.ByName.Magma)
	local bodyCanvas = VoidRaster.newCanvas()
	for k = 1, 3 do
		VoidBody.advance(Arena, bodyObj, {
			x = bx, y = by, simY = by, vx = 60, vy = 0, grounded = true, facingLeft = false,
			aimRadians = 0, primordial = true, pose = "Normal", poseBlend = 0, scale = 1,
			health = 100, reabsorb = 0, alive = true, firing = true, special = false,
		}, 1 / 60, k / 60)
	end
	VoidRaster.rasterize(Arena, bodyObj, bodyCanvas, "Red", bx, by, "Magma")

	VoidCompositor.begin(comp, math.floor(bx - 300), math.floor(by - 200))
	HillRaster.draw(comp, view, 1.0)
	AttackRaster.wildfire(comp, "Red", bx + 20, by, 140, -20, 0.5, 1)
	bodyCanvas.drawScale = 1
	VoidCompositor.body(comp, bodyCanvas, 1)
	bodyCanvas.drawScale = 0.55
	VoidCompositor.body(comp, bodyCanvas, 0.85)

	local rect = VoidCompositor.finish(comp)
	assert(rect ~= nil, "Expected non-empty dirty rect in cellScale=1 mode")
	local r = rect :: VoidCompositor.Rect
	assert(r.x0 >= 0 and r.y0 >= 0 and r.x1 < 512 and r.y1 < 366, "cellScale=1 dirty rect out of bounds")
	assert(math.floor(r.x0) == r.x0 and math.floor(r.y0) == r.y0 and math.floor(r.x1) == r.x1 and math.floor(r.y1) == r.y1, "cellScale=1 rect must be integer")
	local extracted = VoidCompositor.extractReusable(comp, r)
	local expectedBytes = (r.x1 - r.x0 + 1) * (r.y1 - r.y0 + 1) * 4
	assert(buffer.len(extracted) == expectedBytes, "cellScale=1 extracted byte size mismatch")

	VoidCompositor.begin(comp, math.floor(bx - 300), math.floor(by - 200))
	local afterClear = buffer.readu32(comp.pixels, (r.y0 * comp.width + r.x0) * 4)
	assert(afterClear == 0, "cellScale=1 pixels must clear cleanly on subsequent begin()")
end
print("PASS cellScale=1 art-cell VoidCompositor rendering, extraction, and clean clear")
print("11 Phase 20 checks passed")
