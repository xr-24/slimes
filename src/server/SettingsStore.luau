--!strict

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")

local SettingsStore = {}

function SettingsStore.start()
	local folder = ReplicatedStorage:WaitForChild(Packets.RemoteFolder)
	local remote = Instance.new("RemoteFunction")
	remote.Name = Packets.SettingsRemote
	remote.Parent = folder

	local store: DataStore? = nil
	local okStore, resultStore = pcall(function()
		return DataStoreService:GetDataStore("RelicArenaSettings_v1")
	end)
	if okStore then
		store = resultStore
	end

	local memoryCache: { [number]: Settings.SettingsData } = {}

	remote.OnServerInvoke = function(player: Player, op: unknown, payload: unknown): unknown
		local uid = player.UserId
		local activeStore = store
		if op == "Load" then
			if memoryCache[uid] then
				return memoryCache[uid]
			end
			if activeStore then
				local ok, data = pcall(function()
					return activeStore:GetAsync("u_" .. tostring(uid))
				end)
				if ok and data ~= nil then
					local clean = Settings.sanitize(data)
					memoryCache[uid] = clean
					return clean
				end
			end
			local def = Settings.defaults()
			memoryCache[uid] = def
			return def
		elseif op == "Save" then
			local clean = Settings.sanitize(payload)
			memoryCache[uid] = clean
			if activeStore then
				pcall(function()
					activeStore:SetAsync("u_" .. tostring(uid), clean)
				end)
			end
			return clean
		end
		return nil
	end

	return remote
end

return SettingsStore
