--!strict

local BufferCodec = require("../src/shared/Net/BufferCodec")
local Packets = require("../src/shared/Net/PacketTypes")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")
local FieldAbilities = require("../src/shared/Sim/FieldAbilities")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("../src/shared/Sim/ArenaMovement")
local CombatState = require("../src/shared/Sim/CombatState")
local CombatTypes = require("../src/shared/Sim/CombatTypes")
local GooChunks = require("../src/shared/Void/GooChunks")
local BotBrainController = require("../src/shared/BotBrain/BotBrainController")

-- 1. BufferCodec META round-trip with 3 vote options and non-zero tallies, plus unknown OneWay guard.
Arena.load("koth_basalt")
local dummyState = ArenaMovement.spawn("Red", "Base")
local roguePlatformState = table.clone(dummyState)
roguePlatformState.groundedOneWay = "nonexistent-platform"
local sampleSnap: Packets.Snapshot = {
	tick = 42,
	time = 1.25,
	meta = {
		mapCode = 2,
		mapRevision = 7,
		mode = "KOTH",
		voteActive = true,
		voteKind = 1,
		voteTimer = 420,
		voteOptions = { 2, 3, 4 },
		voteTallies = { 5, 2, 9 },
	},
	players = {
		{
			userId = 10,
			kind = "Player",
			bot = false,
			spectator = false,
			state = roguePlatformState,
			combat = CombatState.new("Base"),
			epoch = 1,
			ack = 3,
			falls = 0,
			aimX = 100,
			aimY = 500,
			reabsorbTicks = 0,
			reabsorbSequence = 0,
			reabsorbDx = 0,
			reabsorbDy = 0,
			reabsorbTier = 0,
		},
	},
	projectiles = {},
	effects = {},
	goo = {},
}
local pages = BufferCodec.encodeSnapshot(sampleSnap)
assert(#pages == 1, "Expected single page")
local decoded = BufferCodec.decodeSnapshotPage(pages[1])
assert(decoded ~= nil and decoded.meta ~= nil, "Expected decoded META packet")
local dm = decoded.meta :: Packets.MatchMeta
assert(dm.voteOptions[1] == 2 and dm.voteOptions[2] == 3 and dm.voteOptions[3] == 4, "Vote options corrupted during encode/decode")
assert(dm.voteTallies[1] == 5 and dm.voteTallies[2] == 2 and dm.voteTallies[3] == 9, "Vote tallies corrupted during encode/decode")
print("PASS BufferCodec META voteOptions[3] / tallies[1] non-overlapping round-trip")

-- 2. WorldRuntime: team switch with spectators present (no nil crash), solo switch with bots, and bot Vote/RTV rejection.
local w2 = WorldRuntime.new({
	mode = "KOTH",
	mapId = "koth_basalt",
	enableDummies = false,
	enableMapVote = true,
	autoBalance = false,
	autofillTarget = 3,
})
w2.addPlayer(1, "PlayerOne")
w2.addPlayer(2, "SpectatorTwo")
w2.action(2, "Spectate", 2) -- becomes spectator; actors[2] == nil
local epoch1 = 1
for _, p in w2.snapshot(0).players do
	if p.userId == 1 then
		epoch1 = p.epoch
	end
end
-- Team switch must NOT crash when another session is spectating and must succeed with 1 active human + autofill bots.
w2.action(1, "Team", epoch1)
local switchedToBlue = false
for _, p in w2.snapshot(0.1).players do
	if p.userId == 1 and p.state.team == "Blue" then
		switchedToBlue = true
	end
end
assert(switchedToBlue, "Solo active human should be able to switch teams even when bots fill teams and another human spectates")
-- Bots must NOT be able to start RTV or cast votes.
for _, p in w2.snapshot(0.2).players do
	if p.bot then
		w2.action(p.userId, "RTV", p.epoch)
		break
	end
end
assert(w2.getActiveVote() == nil, "Bots must not be able to trigger RTV votes")
print("PASS WorldRuntime team-switch with spectators & bot RTV rejection")

-- 3. addPlayer preferredTeam = "Blue" on KOTH map & configureMatch applies useRotation/roundsPerMap.
local w3 = WorldRuntime.new({
	mode = "KOTH",
	mapId = "koth_basalt",
	enableDummies = false,
})
w3.addPlayer(55, "BlueStarter", "Blue")
local team55 = ""
for _, p in w3.snapshot(0).players do
	if p.userId == 55 then
		team55 = p.state.team
	end
end
assert(team55 == "Blue", "preferredTeam Blue must survive KOTH nextRound() epoch bump, got " .. team55)
w3.configureMatch({
	mapId = "koth_canopy",
	rotation = { "koth_canopy" },
	roundsPerMap = 3,
	autofillTarget = 2,
})
assert(w3.getMapId() == "koth_canopy", "configureMatch should load target map")
assert(#w3.getRotation().maps == 1 and w3.getRotation().roundsPerMap == 3, "configureMatch should apply rotation & roundsPerMap")
assert(w3.getBotCount() == 3, "configureMatch should apply autofillTarget 2 (1 human + 3 bots = 2v2)")
print("PASS preferredTeam Blue on KOTH & WorldRuntime.configureMatch")

-- 4. snapshot() purity (does not consume queued spectator inputs) & removePlayer clean bot teardown.
local w4 = WorldRuntime.new({
	mode = "KOTH",
	mapId = "koth_basalt",
	enableDummies = false,
	autofillTarget = 3,
})
w4.addPlayer(7, "SpecTester")
local e7 = 1
for _, p in w4.snapshot(0).players do
	if p.userId == 7 then e7 = p.epoch end
end
w4.action(7, "Spectate", e7)
for _, p in w4.snapshot(0).players do
	if p.userId == 7 then e7 = p.epoch end
end
w4.receive(7, {
	epoch = e7,
	inputs = { { seq = 1, controls = ArenaMovement.Idle, aimX = 100, aimY = 400 } },
})
local beforeSnap = w4.snapshot(0.1)
local ackBefore = -1
for _, p in beforeSnap.players do
	if p.userId == 7 then ackBefore = p.ack end
end
local secondSnap = w4.snapshot(0.2)
local ackAfterSecondSnap = -1
for _, p in secondSnap.players do
	if p.userId == 7 then ackAfterSecondSnap = p.ack end
end
assert(ackBefore == 0 and ackAfterSecondSnap == 0, "snapshot() must not consume queued spectator inputs")
w4.removePlayer(7)
assert(w4.getBotCount() == 0, "removePlayer leaving 0 humans must cleanly clear bots via BotManager")
print("PASS snapshot() purity & removePlayer bot cleanup")

-- 5. Practice sandbox free core/team switching anywhere & BotBrainController Practice core selection.
local w5 = WorldRuntime.new({
	mode = "Practice",
	mapId = "practice_flat",
	enableDummies = false,
	friendlyBots = 0,
	enemyBots = 0,
})
w5.addPlayer(9, "PracticePlayer", "Red")
w5.receive(9, {
	epoch = 1,
	inputs = { { seq = 1, controls = { moveX = 1, jump = false, drop = false, primary = false, alt = false, slot = 1 }, aimX = 800, aimY = 500 } },
})
for _ = 1, 80 do
	w5.step()
end
-- Player moved outside spawn room on flat practice map; switching to Water and Team Blue must succeed!
local e9 = 1
for _, p in w5.snapshot(1.0).players do
	if p.userId == 9 then e9 = p.epoch end
end
w5.action(9, "SelectWater", e9)
local pickedForm, e9Next = "", e9
for _, p in w5.snapshot(1.1).players do
	if p.userId == 9 then
		pickedForm, e9Next = p.state.formId, p.epoch
	end
end
assert(pickedForm == "Water", "Expected free Practice core selection outside spawn, got " .. pickedForm)
for _ = 1, 15 do
	w5.step()
end
w5.action(9, "Team", e9Next)
local newTeam = ""
for _, p in w5.snapshot(1.2).players do
	if p.userId == 9 then newTeam = p.state.team end
end
assert(newTeam == "Blue", "Expected free Practice team switch outside spawn, got " .. newTeam)

-- Verify BotBrainController emits core selection action even on practice_flat (non-hill).
local botCtrl = BotBrainController.new(1, 0)
local baseActor: CombatTypes.Actor = {
	userId = -1,
	kind = "Player",
	state = ArenaMovement.spawn("Blue", "Base"),
	equipped = "Base",
	combat = CombatState.new("Base"),
	epoch = 1,
	falls = 0,
	aimX = 800,
	aimY = 500,
	goo = GooChunks.new(100),
}
local actorsMap: { [number]: CombatTypes.Actor } = { [-1] = baseActor }
local out = botCtrl.think(baseActor, actorsMap, nil, nil, 1)
assert(out.pendingAction ~= nil and string.sub(out.pendingAction, 1, 6) == "Select", "Bot should pick a core on non-hill Practice maps too")
print("PASS Practice free selection & BotBrain Practice core pick")

-- 6. FieldAbilities.ground uses dynamic Arena.spawnRooms bounds.
Arena.load("koth_basalt")
local spawnActor: CombatTypes.Actor = {
	userId = 1,
	kind = "Player",
	state = ArenaMovement.spawn("Red", "Geode"),
	equipped = "Geode",
	combat = CombatState.new("Geode"),
	epoch = 1,
	falls = 0,
	aimX = Arena.spawnRooms.Red.right + 4,
	aimY = 560,
	goo = GooChunks.new(100),
}
assert(FieldAbilities.ground(spawnActor, false) == nil, "Spawn exclusion zone right outside Red gate should disallow plants")
spawnActor.state.x = 240
spawnActor.aimX = 240
assert(FieldAbilities.ground(spawnActor, false) ~= nil, "Playable ground outside spawn exclusion zone should allow plants")
print("PASS FieldAbilities.ground dynamic spawn room bounds")
print("6 Phase 17 regression checks passed")
