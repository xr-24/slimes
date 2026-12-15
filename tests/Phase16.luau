--!strict

local LobbyTypes = require("../src/shared/Lobby/LobbyTypes")
local QuickJoinSelector = require("../src/shared/Lobby/QuickJoinSelector")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")
local UiState = require("../src/shared/UI/UiState")
local LoadingModel = require("../src/shared/UI/LoadingScreenModel")

-- 1. QuickJoinSelector scoring: prefers active non-private, non-full servers with humans.
local entries: { LobbyTypes.ServerEntry } = {
	{
		serverId = "s1", roomName = "Private Scrim", hostName = "A", mapId = "koth_basalt", mode = "KOTH",
		humanCount = 4, botCount = 0, maxPlayers = 8, isPrivate = true, joinCode = "PRIV01", updatedAt = 100,
	},
	{
		serverId = "s2", roomName = "Full Public", hostName = "B", mapId = "koth_canopy", mode = "KOTH",
		humanCount = 8, botCount = 0, maxPlayers = 8, isPrivate = false, joinCode = "FULL02", updatedAt = 100,
	},
	{
		serverId = "s3", roomName = "Empty Server", hostName = "C", mapId = "koth_citadel", mode = "KOTH",
		humanCount = 0, botCount = 6, maxPlayers = 8, isPrivate = false, joinCode = "EMPT03", updatedAt = 100,
	},
	{
		serverId = "s4", roomName = "Active Public", hostName = "D", mapId = "koth_canopy", mode = "KOTH",
		humanCount = 3, botCount = 3, maxPlayers = 8, isPrivate = false, joinCode = "ACTV04", updatedAt = 95,
	},
}
local best = QuickJoinSelector.pickBest(entries)
assert(best ~= nil and best.serverId == "s4", "QuickJoin should select active public server s4")

local filtered = QuickJoinSelector.filterAndSort(entries, { hidePrivate = true, query = "canopy" })
assert(#filtered == 2 and filtered[1].serverId == "s2" and filtered[2].serverId == "s4")
print("PASS QuickJoinSelector scoring, privacy/full exclusion, and search filtering")

-- 2. Join code normalization & HostRoomConfig sanitization.
assert(QuickJoinSelector.normalizeJoinCode(" ab-12_cd ") == "AB12CD")
local code1 = QuickJoinSelector.generateJoinCode(12345)
local code2 = QuickJoinSelector.generateJoinCode(99999)
assert(#code1 == 6 and #code2 == 6 and code1 ~= code2)

local cfg = QuickJoinSelector.sanitizeHostConfig({
	roomName = "   ",
	mapId = "nonexistent",
	maxPlayers = 999,
	autofillBots = -5,
	roundsPerMap = 10,
	isPrivate = true,
}, "Brandon")
assert(cfg.roomName == "Brandon's Arena" and cfg.mapId == "koth_basalt")
assert(cfg.maxPlayers == 16 and cfg.autofillBots == 0 and cfg.roundsPerMap == 5 and cfg.isPrivate)
print("PASS HostRoomConfig sanitization and join-code generation")

-- 3. End-to-end skeleton lifecycle simulation: Menu -> Practice -> Map Switch -> Online -> Disconnect.
local ui = UiState.new()
local loader = LoadingModel.new()
assert(ui.sessionMode() == "Menu")
loader.show({ mapId = "koth_canopy", roomName = "Practice" })
ui.setSessionMode("Practice")
ui.setLoadingBlocking(loader.isBlocking())
assert(ui.isBlockingGameplayInput())
local practice = WorldRuntime.new({ mode = "KOTH", mapId = "koth_canopy", friendlyBots = 1, enemyBots = 2 })
practice.addPlayer(1, "Tester")
assert(practice.getBotCount() == 3)
loader.completeWithFade()
for _ = 1, 20 do
	loader.step(0.1)
end
ui.setLoadingBlocking(loader.isBlocking())
assert(not ui.isBlockingGameplayInput())
practice.loadMap("koth_citadel")
assert(practice.getMapId() == "koth_citadel" and practice.getBotCount() == 3)
ui.setSessionMode("Menu")
assert(ui.sessionMode() == "Menu" and ui.isBlockingGameplayInput())
print("PASS End-to-end Menu -> Practice -> Map Switch -> Menu lifecycle")
print("3 Phase 16 checks passed")
