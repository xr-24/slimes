--!strict

local MapRegistry = require("../src/shared/Maps/MapRegistry")
local MapRotation = require("../src/shared/Maps/MapRotation")
local VoteCoordinator = require("../src/shared/Maps/VoteCoordinator")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Codec = require("../src/shared/Net/BufferCodec")
local Packets = require("../src/shared/Net/PacketTypes")
local Combat = require("../src/shared/Sim/CombatState")
local Hill = require("../src/shared/Sim/HillMatch")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")

-- 1. All registered maps validate and load cleanly.
local all = MapRegistry.list()
assert(#all >= 4, "Expected at least 4 maps in MapRegistry")
for _, def in all do
	assert(MapRegistry.byCode(def.code) == def)
	assert(MapRegistry.get(def.id) == def)
end
print("PASS MapRegistry loads all maps by id and code")

-- 2. Mirrored traversal check on koth_canopy and koth_citadel + BufferCodec dynamic one-way platform rebuild.
for _, mapId in { "koth_canopy", "koth_citadel" } do
	Arena.load(mapId)
	assert(Arena.id == mapId and Arena.hill == true)
	for _, side in { "Red", "Blue" } do
		local dir = if side == "Red" then 1 else -1
		local b = Movement.spawn(side :: "Red" | "Blue", "Magma")
		for _ = 1, 500 do
			local x = if dir == 1 then b.x else Arena.width - b.x
			if x >= 800 then
				break
			end
			b = Movement.step(b, {
				moveX = dir,
				jump = b.grounded and x > 220 and x < 730,
				drop = false,
				primary = false,
				alt = false,
				slot = 1,
			})
		end
		assert((b.x - 800) * dir >= 0, "Failed center traversal on " .. mapId .. " from " .. side)
	end

	-- Verify BufferCodec encodes/decodes a OneWay platform id specific to this map.
	local oneWayId: string? = nil
	for _, c in Arena.platforms do
		if c.kind == "OneWay" then
			oneWayId = c.id
			break
		end
	end
	assert(oneWayId ~= nil)
	local state = Movement.spawn("Red", "Ice")
	state.groundedOneWay = oneWayId
	local snap: Packets.Snapshot = {
		tick = 10,
		time = 1.5,
		players = {
			{
				userId = 101,
				kind = "Player",
				epoch = 1,
				ack = 1,
				falls = 0,
				state = state,
				combat = Combat.new("Ice"),
				aimX = 400,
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
	local pages = Codec.encodeSnapshot(snap)
	assert(#pages == 1)
	local decoded = Codec.decodeSnapshotPage(pages[1])
	assert(decoded ~= nil and decoded.players[1].state.groundedOneWay == oneWayId, "OneWay id lost across map switch")
end
print("PASS mirrored traversal and dynamic BufferCodec platform mapping on koth_canopy and koth_citadel")

-- 3. MapRotation and VoteCoordinator behavior.
local rot = MapRotation.new("koth_basalt", { "koth_basalt", "koth_canopy", "koth_citadel" }, 1, false, 42)
assert(MapRotation.current(rot) == "koth_basalt")
local cands = MapRotation.peekCandidates(rot, 3)
assert(#cands == 3 and cands[1] == "koth_canopy")
local nextId, changed = MapRotation.advanceRound(rot)
assert(nextId == "koth_canopy" and changed)

local vc = VoteCoordinator.new()
local vote = vc.startMapVote({
	{ id = "koth_canopy", label = "Canopy Arch" },
	{ id = "koth_citadel", label = "Citadel Vault" },
}, 120, 2)
assert(vote.kind == "MapVote")
assert(vc.cast(1, 2))
assert(vc.cast(2, 2))
local res = vc.step(2)
assert(res ~= nil and res.passed and res.winnerId == "koth_citadel")
print("PASS MapRotation and VoteCoordinator map voting")

-- 4. WorldRuntime end-to-end map switching + multi-round victory rotation.
local events: { string } = {}
local world = WorldRuntime.new({
	mode = "KOTH",
	mapId = "koth_basalt",
	rotation = { "koth_basalt", "koth_canopy", "koth_citadel" },
	roundsPerMap = 1,
	enableDummies = false,
	enableMapVote = true,
	seed = 77,
})
world.onEvent(function(ev)
	table.insert(events, ev.kind)
end)
world.addPlayer(1, "Alpha")
world.addPlayer(2, "Beta")
assert(world.getMapId() == "koth_basalt")
local match = world.getMatch()
match.phase = "Live"
match.owner = "Red"
match.red = 1
world.step()
assert(match.phase == "Victory")
-- Cast vote for option 2 (koth_citadel) from both players
assert(world.getActiveVote() ~= nil)
world.action(1, "Vote2", 1)
world.action(2, "Vote2", 1)
for _ = 1, Hill.Victory + 2 do
	world.step()
end
assert(world.getMapId() == "koth_citadel", "Expected voted map koth_citadel, got " .. world.getMapId())
assert(table.find(events, "MapChanged") ~= nil)
print("PASS WorldRuntime victory -> map vote -> automatic map transition")
print("4 Phase 11 checks passed")
