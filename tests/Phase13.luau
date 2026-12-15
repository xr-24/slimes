--!strict

local MapRegistry = require("../src/shared/Maps/MapRegistry")
local NavGraph = require("../src/shared/BotBrain/NavGraph")
local NavGraphBuilder = require("../src/shared/BotBrain/NavGraphBuilder")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")
local Hill = require("../src/shared/Sim/HillMatch")

-- 1. NavGraphBuilder builds valid spawn-to-hill paths on all three KOTH maps.
NavGraphBuilder.clearCache()
for _, mapId in { "koth_basalt", "koth_canopy", "koth_citadel" } do
	local def = MapRegistry.require(mapId)
	local g = NavGraphBuilder.getOrBuild(def)
	assert(#g.nodes > 20, "Too few nav nodes on " .. mapId)
	assert(#g.pointNodes > 0, "No point nodes on " .. mapId)
	for _, team in { "Red", "Blue" } :: { "Red" | "Blue" } do
		local startNode = g.spawnNodes[team]
		assert(startNode ~= nil, "Missing spawn node for " .. team .. " on " .. mapId)
		local goalNode = g.pointNodes[1]
		local path = NavGraph.findPath(g, startNode :: number, goalNode, team, false)
		assert(path ~= nil and #path.nodes >= 3, "Missing spawn->hill path for " .. team .. " on " .. mapId)
	end
end
print("PASS NavGraphBuilder connects Red and Blue spawns to Hill on all KOTH maps")

-- 2. Headless 3v3 BotBrain match: bots draft cores, leave spawn, combat, and capture/contest the hill.
local world = WorldRuntime.new({
	mode = "KOTH",
	mapId = "koth_basalt",
	enableDummies = false,
	enableMapVote = false,
	autoBalance = false,
	friendlyBots = 2,
	enemyBots = 3,
	seed = 123,
})
world.addPlayer(1, "SpectatingHuman")
assert(world.getBotCount() == 5, "Expected 5 bots (2 friendly + 3 enemy)")
local match = world.getMatch()
assert(match.phase == "Setup")
for _ = 1, Hill.Setup + 900 do
	world.step()
end
assert(match.phase == "Live", "Expected match to reach Live phase")
local snap = world.snapshot(15.0)
local nonBaseBots = 0
local movedFromSpawn = 0
for _, p in snap.players do
	if p.bot then
		if p.state.formId ~= "Base" or p.state.devolved then
			nonBaseBots += 1
		end
		if p.state.x > 220 and p.state.x < 1380 then
			movedFromSpawn += 1
		end
	end
end
assert(nonBaseBots == 5, "Expected all 5 bots to draft and equip a core, got " .. tostring(nonBaseBots))
assert(movedFromSpawn >= 4, "Expected bots to leave spawn and advance toward mid, got " .. tostring(movedFromSpawn))
assert(match.owner ~= nil or match.progress > 0 or match.contested, "Expected bots to capture or contest the hill")
print("PASS 3v3 BotBrain match drafts cores, navigates out of spawn, and plays KOTH")

-- 3. Online Autofill: 1 human fills to 3v3 (5 bots), 6 humans yield all bots, removing humans backfills.
local online = WorldRuntime.new({
	mode = "KOTH",
	mapId = "koth_canopy",
	enableDummies = false,
	autofillTarget = 3,
	autoBalance = false,
	seed = 456,
})
online.addPlayer(101, "Human1")
assert(online.getHumanCount() == 1 and online.getBotCount() == 5, "1 human should autofill 5 bots for 3v3")
online.addPlayer(102, "Human2")
online.addPlayer(103, "Human3")
online.addPlayer(104, "Human4")
online.addPlayer(105, "Human5")
online.addPlayer(106, "Human6")
assert(online.getHumanCount() == 6 and online.getBotCount() == 0, "6 humans should yield all autofill bots")
online.removePlayer(105)
online.removePlayer(106)
assert(online.getHumanCount() == 4 and online.getBotCount() == 2, "Removing 2 humans should backfill 2 bots")
print("PASS Online Autofill scales bots dynamically as humans join and leave")

-- 4. Practice bot reconfiguration and team swap alignment.
local practice = WorldRuntime.new({
	mode = "Practice",
	mapId = "practice_flat",
	enableDummies = true,
	friendlyBots = 0,
	enemyBots = 0,
})
practice.addPlayer(1, "Solo")
assert(practice.getBotCount() == 0)
practice.setPracticeBots(2, 3)
assert(practice.getBotCount() == 5)
practice.setPracticeBots(1, 1)
assert(practice.getBotCount() == 2)
print("PASS Practice bot reconfiguration (0v0 -> 2v3 -> 1v1)")
print("4 Phase 13 checks passed")
