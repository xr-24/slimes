--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local LobbyTypes = require("@game/ReplicatedStorage/Shared/Lobby/LobbyTypes")
local QuickJoinSelector = require("@game/ReplicatedStorage/Shared/Lobby/QuickJoinSelector")
local ServerRegistryService = require("./ServerRegistryService")

local RoomTeleportService = {}

function RoomTeleportService.start(registry: ServerRegistryService.Registry)
	local folder = ReplicatedStorage:WaitForChild(Packets.RemoteFolder)
	local remote = Instance.new("RemoteFunction")
	remote.Name = Packets.LobbyRemote
	remote.Parent = folder

	local function teleportToEntry(player: Player, target: LobbyTypes.ServerEntry): { [string]: unknown }
		if target.humanCount >= target.maxPlayers then
			return { action = "Error", message = "Server is full." }
		end
		if target.isCurrentServer or target.serverId == registry.room().serverId or game.JobId == "" then
			return { action = "JoinCurrent", mapId = target.mapId, roomName = target.roomName }
		end
		local ok, err = pcall(function()
			if target.accessCode and target.accessCode ~= "" then
				TeleportService:TeleportToPrivateServer(game.PlaceId, target.accessCode, { player }, nil, {
					autoJoin = true,
					roomName = target.roomName,
					mapId = target.mapId,
				})
			else
				TeleportService:TeleportToPlaceInstance(game.PlaceId, target.serverId, player, nil, {
					autoJoin = true,
					roomName = target.roomName,
					mapId = target.mapId,
				})
			end
		end)
		if ok then
			return { action = "Teleporting", roomName = target.roomName, mapId = target.mapId }
		end
		return { action = "Error", message = tostring(err) }
	end

	remote.OnServerInvoke = function(player: Player, op: unknown, payload: unknown): unknown
		if op == "ListServers" then
			local room = registry.room()
			return {
				entries = registry.listServers(),
				currentServerId = room.serverId,
				currentJoinCode = room.joinCode,
				currentRoomName = room.roomName,
			}
		elseif op == "QuickJoin" then
			local entries = registry.listServers()
			local best = QuickJoinSelector.pickBest(entries, nil)
			if best then
				return teleportToEntry(player, best)
			end
			local current = registry.buildCurrentEntry()
			return { action = "JoinCurrent", mapId = current.mapId, roomName = current.roomName }
		elseif op == "JoinServer" and type(payload) == "string" then
			local entries = registry.listServers()
			for _, e in entries do
				if e.serverId == payload then
					return teleportToEntry(player, e)
				end
			end
			return { action = "Error", message = "Server no longer available." }
		elseif op == "JoinByCode" and type(payload) == "string" then
			local found = registry.findByJoinCode(payload)
			if not found then
				return { action = "Error", message = "Join code not found." }
			end
			return teleportToEntry(player, found)
		elseif op == "HostRoom" then
			local hostName = player.DisplayName or player.Name
			local cfg = QuickJoinSelector.sanitizeHostConfig(payload, hostName)
			local joinCode = QuickJoinSelector.generateJoinCode(os.clock() * 1000 + player.UserId)
			local okReserve, accessCode = pcall(function()
				return TeleportService:ReserveServer(game.PlaceId)
			end)
			if okReserve and type(accessCode) == "string" and accessCode ~= "" and game.JobId ~= "" then
				local def = MapRegistry.require(cfg.mapId)
				local entry: LobbyTypes.ServerEntry = {
					serverId = "reserved-" .. joinCode,
					accessCode = accessCode,
					roomName = cfg.roomName,
					hostName = hostName,
					mapId = cfg.mapId,
					mode = cfg.mode or def.mode,
					humanCount = 0,
					botCount = cfg.autofillBots * 2,
					maxPlayers = cfg.maxPlayers,
					isPrivate = cfg.isPrivate,
					joinCode = joinCode,
					updatedAt = os.time(),
				}
				registry.registerJoinCode(joinCode, entry)
				local okTp, errTp = pcall(function()
					TeleportService:TeleportToPrivateServer(game.PlaceId, accessCode, { player }, nil, {
						autoJoin = true,
						isHostedRoom = true,
						hostConfig = cfg,
						joinCode = joinCode,
						accessCode = accessCode,
						roomName = cfg.roomName,
						mapId = cfg.mapId,
					})
				end)
				if okTp then
					return { action = "Teleporting", roomName = cfg.roomName, mapId = cfg.mapId, joinCode = joinCode }
				end
				return { action = "Error", message = tostring(errTp) }
			end

			-- Studio / local fallback: apply room configuration cleanly in-place!
			local updated = registry.applyLocalHostConfig(cfg, hostName)
			return {
				action = "JoinCurrent",
				roomName = updated.roomName,
				mapId = cfg.mapId,
				joinCode = updated.joinCode,
				studioLocalHost = true,
			}
		end
		return nil
	end

	return remote
end

return RoomTeleportService
