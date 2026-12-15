--!strict

-- Pure-Luau port of SGG's BrowserQuickJoinSelector.cs + LobbyServer validation:
-- Scores servers for Quick Join, filters/sorts the Server Browser list,
-- normalizes join codes, and sanitizes HostRoomConfig payloads.

local MapRegistry = require("../Maps/MapRegistry")
local MapTypes = require("../Maps/MapTypes")
local LobbyTypes = require("./LobbyTypes")

type ServerEntry = LobbyTypes.ServerEntry
type HostRoomConfig = LobbyTypes.HostRoomConfig
type BrowserFilter = LobbyTypes.BrowserFilter

local QuickJoinSelector = {}

local CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

function QuickJoinSelector.normalizeJoinCode(raw: string): string
	local upper = string.upper(raw)
	local cleaned = string.gsub(upper, "[^A-Z0-9]", "")
	return string.sub(cleaned, 1, 8)
end

function QuickJoinSelector.generateJoinCode(seed: number): string
	local state = math.abs(math.floor(seed)) % 2147483647
	if state == 0 then
		state = 48271
	end
	local chars: { string } = {}
	local n = #CODE_ALPHABET
	for _ = 1, 6 do
		state = (state * 48271) % 2147483647
		local idx = (state % n) + 1
		table.insert(chars, string.sub(CODE_ALPHABET, idx, idx))
	end
	return table.concat(chars)
end

function QuickJoinSelector.sanitizeHostConfig(raw: unknown, defaultHostName: string?): HostRoomConfig
	local tbl: { [string]: unknown } = if type(raw) == "table" then raw :: { [string]: unknown } else {}
	local nameRaw = if type(tbl.roomName) == "string" then tbl.roomName else ""
	nameRaw = string.gsub(nameRaw, "^%s+", "")
	nameRaw = string.gsub(nameRaw, "%s+$", "")
	if nameRaw == "" then
		nameRaw = (defaultHostName or "Player") .. "'s Arena"
	end
	nameRaw = string.sub(nameRaw, 1, 32)

	local mapId = if type(tbl.mapId) == "string" and MapRegistry.get(tbl.mapId)
		then tbl.mapId
		else MapRegistry.DefaultKothId
	local rawMode = tbl.mode
	local mode: MapTypes.GameMode = if rawMode == "TDM" or rawMode == "FFA" or rawMode == "KOTH" or rawMode == "Practice"
		then rawMode
		else MapRegistry.require(mapId).mode
	local useRotation = if type(tbl.useRotation) == "boolean" then tbl.useRotation else true
	local maxPlayers = if type(tbl.maxPlayers) == "number"
		then math.clamp(math.floor(tbl.maxPlayers), 2, 16)
		else 8
	local autofillBots = if type(tbl.autofillBots) == "number"
		then math.clamp(math.floor(tbl.autofillBots), 0, 5)
		else 3
	local isPrivate = tbl.isPrivate == true
	local roundsPerMap = if type(tbl.roundsPerMap) == "number"
		then math.clamp(math.floor(tbl.roundsPerMap), 1, 5)
		else 1

	return {
		roomName = nameRaw,
		mapId = mapId,
		mode = mode,
		useRotation = useRotation,
		maxPlayers = maxPlayers,
		autofillBots = autofillBots,
		isPrivate = isPrivate,
		roundsPerMap = roundsPerMap,
	}
end

function QuickJoinSelector.filterAndSort(entries: { ServerEntry }, filter: BrowserFilter?): { ServerEntry }
	local f: BrowserFilter = filter or {}
	local query = if f.query and f.query ~= "" then string.lower(f.query) else nil
	local out: { ServerEntry } = {}

	for _, entry in entries do
		if f.hidePrivate and entry.isPrivate then
			continue
		end
		if f.hideFull and entry.humanCount >= entry.maxPlayers then
			continue
		end
		if f.hideEmpty and entry.humanCount <= 0 then
			continue
		end
		if f.mode and entry.mode ~= f.mode then
			continue
		end
		if query then
			local hay = string.lower(entry.roomName .. " " .. entry.hostName .. " " .. entry.mapId .. " " .. MapRegistry.formatDisplayName(entry.mapId))
			if not string.find(hay, query, 1, true) then
				continue
			end
		end
		table.insert(out, entry)
	end

	table.sort(out, function(a: ServerEntry, b: ServerEntry): boolean
		if a.humanCount ~= b.humanCount then
			return a.humanCount > b.humanCount
		end
		if (a.isCurrentServer == true) ~= (b.isCurrentServer == true) then
			return a.isCurrentServer == true
		end
		if a.updatedAt ~= b.updatedAt then
			return a.updatedAt > b.updatedAt
		end
		return a.roomName < b.roomName
	end)
	return out
end

function QuickJoinSelector.pickBest(entries: { ServerEntry }, filter: BrowserFilter?): ServerEntry?
	local f: BrowserFilter = filter or {}
	local best: ServerEntry? = nil
	local bestScore = -math.huge

	for _, entry in entries do
		if entry.isPrivate or entry.humanCount >= entry.maxPlayers then
			continue
		end
		if f.mode and entry.mode ~= f.mode then
			continue
		end
		local slotsLeft = entry.maxPlayers - entry.humanCount
		-- SGG heuristic: prefer active servers with human players and room to spare.
		local score = 0
		if entry.humanCount > 0 then
			score += 1000 + math.min(entry.humanCount, 8) * 40
		end
		if slotsLeft >= 2 then
			score += 80
		end
		if entry.isCurrentServer then
			score += 25
		end
		score += math.clamp(entry.updatedAt, 0, 1e12) * 1e-9
		if score > bestScore then
			bestScore = score
			best = entry
		end
	end

	return best
end

return QuickJoinSelector
