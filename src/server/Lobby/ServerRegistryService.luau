--!strict

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")

local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local LobbyTypes = require("@game/ReplicatedStorage/Shared/Lobby/LobbyTypes")
local QuickJoinSelector = require("@game/ReplicatedStorage/Shared/Lobby/QuickJoinSelector")
local WorldRuntime = require("@game/ReplicatedStorage/Shared/Runtime/WorldRuntime")

local SERVER_MAP_NAME = "RelicArena_Servers_v1"
local JOINCODE_MAP_NAME = "RelicArena_JoinCodes_v1"
local HEARTBEAT_TTL = 30
local HEARTBEAT_INTERVAL = 10

local ServerRegistryService = {}

export type RoomMetadata = {
	serverId: string,
	accessCode: string?,
	roomName: string,
	hostName: string,
	maxPlayers: number,
	isPrivate: boolean,
	joinCode: string,
	autofillBots: number,
	useRotation: boolean,
	roundsPerMap: number,
}

function ServerRegistryService.start(world: WorldRuntime.World, initialRoom: RoomMetadata?)
	local serverId = if game.JobId ~= "" then game.JobId else "studio-local"
	local room: RoomMetadata = initialRoom or {
		serverId = serverId,
		accessCode = nil,
		roomName = if game.JobId ~= "" then ("Public Arena " .. string.sub(game.JobId, 1, 4)) else "Local Arena",
		hostName = "Dedicated",
		maxPlayers = 12,
		isPrivate = false,
		joinCode = QuickJoinSelector.generateJoinCode(os.time() + #serverId),
		autofillBots = 3,
		useRotation = true,
		roundsPerMap = 1,
	}

	local serversMap: MemoryStoreSortedMap? = nil
	local codesMap: MemoryStoreSortedMap? = nil
	local okS, sMap = pcall(function()
		return MemoryStoreService:GetSortedMap(SERVER_MAP_NAME)
	end)
	if okS then
		serversMap = sMap
	end
	local okC, cMap = pcall(function()
		return MemoryStoreService:GetSortedMap(JOINCODE_MAP_NAME)
	end)
	if okC then
		codesMap = cMap
	end

	local teleportApplied = false
	local function inspectHostTeleport(player: Player)
		if teleportApplied then
			return
		end
		local joinData = player:GetJoinData()
		local td = joinData.TeleportData
		if type(td) == "table" then
			local tbl = td :: { [string]: unknown }
			if tbl.isHostedRoom == true then
				teleportApplied = true
				local cfg = QuickJoinSelector.sanitizeHostConfig(tbl.hostConfig, player.DisplayName or player.Name)
				room.roomName = cfg.roomName
				room.hostName = player.DisplayName or player.Name
				room.maxPlayers = cfg.maxPlayers
				room.isPrivate = cfg.isPrivate
				room.autofillBots = cfg.autofillBots
				room.useRotation = cfg.useRotation
				room.roundsPerMap = cfg.roundsPerMap
				if type(tbl.joinCode) == "string" and tbl.joinCode ~= "" then
					room.joinCode = QuickJoinSelector.normalizeJoinCode(tbl.joinCode)
				end
				if type(tbl.accessCode) == "string" and tbl.accessCode ~= "" then
					room.accessCode = tbl.accessCode
				end
				local hostMode = cfg.mode or MapRegistry.require(cfg.mapId).mode
				world.configureMatch({
					mode = hostMode,
					mapId = cfg.mapId,
					rotation = if cfg.useRotation then MapRegistry.rotationForMode(hostMode) else { cfg.mapId },
					roundsPerMap = cfg.roundsPerMap,
					autofillTarget = cfg.autofillBots,
				})
			end
		end
	end
	for _, existingPlayer in Players:GetPlayers() do
		inspectHostTeleport(existingPlayer)
	end
	Players.PlayerAdded:Connect(inspectHostTeleport)

	local function buildCurrentEntry(): LobbyTypes.ServerEntry
		local mapId = world.getMapId()
		return {
			serverId = room.serverId,
			accessCode = room.accessCode,
			roomName = room.roomName,
			hostName = room.hostName,
			mapId = mapId,
			mode = world.getMode(),
			humanCount = #Players:GetPlayers(),
			botCount = world.getBotCount(),
			maxPlayers = room.maxPlayers,
			isPrivate = room.isPrivate,
			joinCode = room.joinCode,
			updatedAt = os.time(),
			isCurrentServer = true,
			isStudioMock = game.JobId == "",
		}
	end

	local function publishHeartbeat()
		local entry = buildCurrentEntry()
		local sMapRef = serversMap
		if sMapRef and game.JobId ~= "" then
			pcall(function()
				sMapRef:SetAsync(room.serverId, entry, HEARTBEAT_TTL)
			end)
		end
		local cMapRef = codesMap
		if cMapRef and room.joinCode ~= "" and game.JobId ~= "" then
			pcall(function()
				cMapRef:SetAsync(room.joinCode, entry, HEARTBEAT_TTL)
			end)
		end
	end

	local function applyLocalHostConfig(cfg: LobbyTypes.HostRoomConfig, hostName: string): RoomMetadata
		room.roomName = cfg.roomName
		room.hostName = hostName
		room.maxPlayers = cfg.maxPlayers
		room.isPrivate = cfg.isPrivate
		room.autofillBots = cfg.autofillBots
		room.useRotation = cfg.useRotation
		room.roundsPerMap = cfg.roundsPerMap
		room.joinCode = QuickJoinSelector.generateJoinCode(os.clock() * 1000)
		local hostMode = cfg.mode or MapRegistry.require(cfg.mapId).mode
		world.configureMatch({
			mode = hostMode,
			mapId = cfg.mapId,
			rotation = if cfg.useRotation then MapRegistry.rotationForMode(hostMode) else { cfg.mapId },
			roundsPerMap = cfg.roundsPerMap,
			autofillTarget = cfg.autofillBots,
		})
		publishHeartbeat()
		return room
	end

	local function listServers(): { LobbyTypes.ServerEntry }
		local list: { LobbyTypes.ServerEntry } = {}
		local seenCurrent = false
		local sMapRef = serversMap
		if sMapRef then
			local ok, items = pcall(function()
				return sMapRef:GetRangeAsync(Enum.SortDirection.Descending, 40)
			end)
			if ok and type(items) == "table" then
				for _, item in items do
					local val = (item :: { value: unknown }).value
					if type(val) == "table" then
						local entry = val :: LobbyTypes.ServerEntry
						if entry.serverId == room.serverId then
							entry = buildCurrentEntry()
							seenCurrent = true
						else
							entry.isCurrentServer = false
						end
						table.insert(list, entry)
					end
				end
			end
		end
		if not seenCurrent then
			table.insert(list, buildCurrentEntry())
		end
		return list
	end

	local function findByJoinCode(code: string): LobbyTypes.ServerEntry?
		local clean = QuickJoinSelector.normalizeJoinCode(code)
		if clean == "" then
			return nil
		end
		if clean == room.joinCode then
			return buildCurrentEntry()
		end
		local cMapRef = codesMap
		if cMapRef then
			local ok, entry = pcall(function()
				return cMapRef:GetAsync(clean)
			end)
			if ok and type(entry) == "table" then
				return entry :: LobbyTypes.ServerEntry
			end
		end
		return nil
	end

	local function registerJoinCode(code: string, entry: LobbyTypes.ServerEntry)
		local cMapRef = codesMap
		if cMapRef then
			pcall(function()
				cMapRef:SetAsync(code, entry, 120)
			end)
		end
	end

	local running = true
	task.spawn(function()
		while running do
			publishHeartbeat()
			task.wait(HEARTBEAT_INTERVAL)
		end
	end)

	game:BindToClose(function()
		running = false
		local sMapRef = serversMap
		if sMapRef and game.JobId ~= "" then
			pcall(function()
				sMapRef:RemoveAsync(room.serverId)
			end)
		end
		local cMapRef = codesMap
		if cMapRef and room.joinCode ~= "" and game.JobId ~= "" then
			pcall(function()
				cMapRef:RemoveAsync(room.joinCode)
			end)
		end
	end)

	return {
		room = function(): RoomMetadata return room end,
		listServers = listServers,
		findByJoinCode = findByJoinCode,
		registerJoinCode = registerJoinCode,
		applyLocalHostConfig = applyLocalHostConfig,
		buildCurrentEntry = buildCurrentEntry,
	}
end

export type Registry = typeof(ServerRegistryService.start((nil :: any) :: WorldRuntime.World))

return ServerRegistryService
