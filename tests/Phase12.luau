--!strict

local ClockSync = require("../src/shared/Net/ClockSync")
local Codec = require("../src/shared/Net/BufferCodec")
local Packets = require("../src/shared/Net/PacketTypes")
local AutoBalancer = require("../src/shared/Runtime/AutoBalancer")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Combat = require("../src/shared/Sim/CombatState")

-- 1. ClockSync filters jitter, avoids sawtooth steps, and resets cleanly on large timeline shifts.
local sync = ClockSync.new()
local baseOffset = 100.0
for i = 1, 40 do
	local localTime = i * 0.05
	local jitter = if i % 2 == 0 then 0.015 else -0.015
	ClockSync.observeSnapshot(sync, localTime, localTime + baseOffset + jitter)
end
assert(math.abs(sync.filteredOffset - baseOffset) < 0.02, "ClockSync offset failed to converge")
assert(sync.remoteBackTime >= ClockSync.MinBackTimeSeconds and sync.remoteBackTime <= ClockSync.MaxBackTimeSeconds)
local r1 = ClockSync.renderTime(sync, 2.01)
local r2 = ClockSync.renderTime(sync, 2.03)
assert(r2 > r1, "Render time should advance monotonically")
-- Timeline reset > 0.1s jumps cleanly
ClockSync.observeSnapshot(sync, 2.05, 502.05)
assert(math.abs(sync.filteredOffset - 500.0) < 0.01, "ClockSync did not snap on >0.1s timeline shift")
print("PASS ClockSync convergence, monotonicity, and timeline reset")

-- 2. BufferCodec MatchMeta + bot/spectator flags round-trip within packet budget.
Arena.load("koth_canopy")
local s1 = Movement.spawn("Red", "Magma")
local s2 = Movement.spawn("Blue", "Ice")
local snap: Packets.Snapshot = {
	meta = {
		mapCode = Arena.code,
		mapRevision = 7,
		mode = "KOTH",
		voteActive = true,
		voteKind = 1,
		voteTimer = 420,
		voteOptions = { 2, 3, 4 },
		voteTallies = { 1, 3, 0 },
	},
	tick = 99,
	time = 12.5,
	players = {
		{
			userId = 1, kind = "Player", bot = true, spectator = false, epoch = 2, ack = 5, falls = 1,
			state = s1, combat = Combat.new("Magma"), aimX = 500, aimY = 400,
			reabsorbTicks = 0, reabsorbSequence = 0, reabsorbDx = 0, reabsorbDy = 0, reabsorbTier = 0,
		},
		{
			userId = 2, kind = "Player", bot = false, spectator = true, epoch = 3, ack = 7, falls = 0,
			state = s2, combat = Combat.new("Ice"), aimX = 900, aimY = 400,
			reabsorbTicks = 0, reabsorbSequence = 0, reabsorbDx = 0, reabsorbDy = 0, reabsorbTier = 0,
		},
	},
	projectiles = {},
	effects = {},
	goo = {},
}
local pages = Codec.encodeSnapshot(snap)
assert(#pages == 1)
local decoded = Codec.decodeSnapshotPage(pages[1])
assert(decoded ~= nil and decoded.meta ~= nil)
local dm = decoded.meta :: Packets.MatchMeta
assert(dm.mapCode == 3 and dm.mapRevision == 7 and dm.voteActive and dm.voteTallies[2] == 3)
assert(decoded.players[1].bot == true and decoded.players[1].spectator == false)
assert(decoded.players[2].bot == false and decoded.players[2].spectator == true)
print("PASS BufferCodec MatchMeta and bot/spectator flag round-trip")

-- 3. AutoBalancer shifts bots first, then newest/devolved humans.
local ab = AutoBalancer.new(10)
local decision = ab.check(1, {
	{ userId = 1, team = "Red", isBot = false, devolved = false, joinedTick = 1 },
	{ userId = 2, team = "Red", isBot = false, devolved = false, joinedTick = 2 },
	{ userId = 3, team = "Red", isBot = true, devolved = false, joinedTick = 3 },
}, false)
assert(decision ~= nil and decision.userId == 3 and decision.toTeam == "Blue", "AutoBalancer should shift bot immediately")

local ab2 = AutoBalancer.new(10)
local humanDecision: AutoBalancer.BalanceDecision? = nil
for t = 1, 15 do
	humanDecision = ab2.check(t, {
		{ userId = 10, team = "Red", isBot = false, devolved = false, joinedTick = 1 },
		{ userId = 11, team = "Red", isBot = false, devolved = true, joinedTick = 2 },
		{ userId = 12, team = "Red", isBot = false, devolved = false, joinedTick = 3 },
	}, false)
	if humanDecision then
		break
	end
end
assert(humanDecision ~= nil and humanDecision.userId == 11 and humanDecision.toTeam == "Blue", "AutoBalancer should prefer devolved human")
print("PASS AutoBalancer prioritizes bots and devolved players")

-- 4. WorldRuntime Spectator exclusion + KillFeed events + Roster.
local killFeeds: { string } = {}
local world = WorldRuntime.new({ mode = "KOTH", mapId = "koth_basalt", enableDummies = false, autoBalance = false })
world.onEvent(function(ev)
	if ev.kind == "KillFeed" then
		table.insert(killFeeds, ev.victimName .. ":" .. ev.source)
	end
end)
world.addPlayer(10, "Alice")
world.addPlayer(20, "Bob")
world.action(20, "Spectate", 1)
local snapWorld = world.snapshot(1.0)
assert(snapWorld.meta ~= nil and snapWorld.meta.mapCode == 2)
local foundBobSpec = false
for _, p in snapWorld.players do
	if p.userId == 20 then
		foundBobSpec = p.spectator == true
	end
end
assert(foundBobSpec, "Spectating player should have spectator=true in snapshot")
local roster = world.getRoster()
assert(#roster == 2)
print("PASS WorldRuntime spectator state, roster, and MatchMeta snapshot")
print("4 Phase 12 checks passed")
