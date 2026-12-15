--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local WorldRuntime = require("@game/ReplicatedStorage/Shared/Runtime/WorldRuntime")
local NetworkServer = require("./NetworkServer")
local SettingsStore = require("./SettingsStore")
local ServerRegistryService = require("./Lobby/ServerRegistryService")
local RoomTeleportService = require("./Lobby/RoomTeleportService")

Players.CharacterAutoLoads = false

local isPracticePlace = ReplicatedStorage:FindFirstChild("Practice") ~= nil

local world = if isPracticePlace
	then WorldRuntime.new({
		mode = "Practice",
		mapId = MapRegistry.DefaultPracticeId,
		enableDummies = true,
		enableMapVote = false,
		autoBalance = false,
	})
	else WorldRuntime.new({
		mode = "KOTH",
		mapId = MapRegistry.DefaultKothId,
		rotation = MapRegistry.kothRotation(),
		roundsPerMap = 1,
		enableDummies = false,
		enableMapVote = true,
		autoBalance = true,
		autofillTarget = 3,
	})

local publish = NetworkServer.start(world, isPracticePlace)
SettingsStore.start()
if not isPracticePlace then
	local registry = ServerRegistryService.start(world)
	RoomTeleportService.start(registry)
end

local accumulator = 0
local tick = 0
local publishedBucket = 0

RunService.Heartbeat:Connect(function(dt)
	if not isPracticePlace and world.getHumanCount() == 0 and world.getBotCount() == 0 then
		accumulator = 0
		return
	end
	accumulator += math.min(dt, Config.FixedDt * 8)
	while accumulator >= Config.FixedDt do
		accumulator -= Config.FixedDt
		tick = world.step()
	end
	local bucket = math.floor(tick / Packets.SnapshotEveryTicks)
	if bucket > publishedBucket then
		publishedBucket = bucket
		publish(world.snapshot(Workspace:GetServerTimeNow()))
	end
end)
