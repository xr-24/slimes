--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local AuthoritativeWorld = require("./AuthoritativeWorld")
local NetworkServer = require("./NetworkServer")

Players.CharacterAutoLoads = false

local world = AuthoritativeWorld.new()
local publish = NetworkServer.start(world)
local accumulator = 0
local tick = 0
local publishedBucket = 0

RunService.Heartbeat:Connect(function(dt)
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
