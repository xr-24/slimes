--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Codec = require("@game/ReplicatedStorage/Shared/Net/BufferCodec")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local AuthoritativeWorld = require("./AuthoritativeWorld")

local RATE = 90
local BURST = 18

type RateLimit = { time: number, tokens: number }

local NetworkServer = {}

function NetworkServer.start(world: AuthoritativeWorld.World)
	local folder = Instance.new("Folder")
	folder.Name = Packets.RemoteFolder
	local input = Instance.new("UnreliableRemoteEvent")
	input.Name = Packets.InputRemote
	input.Parent = folder
	local snapshot = Instance.new("UnreliableRemoteEvent")
	snapshot.Name = Packets.SnapshotRemote
	snapshot.Parent = folder
	local action = Instance.new("RemoteEvent")
	action.Name = Packets.ActionRemote
	action.Parent = folder

	local limits: { [Player]: RateLimit } = {}
	local function add(player: Player)
		world.addPlayer(player.UserId)
		limits[player] = { time = os.clock(), tokens = BURST }
	end
	Players.PlayerAdded:Connect(add)
	Players.PlayerRemoving:Connect(function(player)
		world.removePlayer(player.UserId)
		limits[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		add(player)
	end

	input.OnServerEvent:Connect(function(player: Player, payload: unknown)
		local limit = limits[player]
		if not limit then
			return
		end
		local now = os.clock()
		limit.tokens = math.min(BURST, limit.tokens + (now - limit.time) * RATE)
		limit.time = now
		if limit.tokens < 1 then
			return
		end
		limit.tokens -= 1
		local batch = Codec.decodeInputs(payload)
		if batch then
			world.receive(player.UserId, batch)
		end
	end)

	action.OnServerEvent:Connect(function(player: Player, request: unknown, epoch: unknown)
		if type(request) == "string" and type(epoch) == "number" then
			world.action(player.UserId, request, epoch)
		end
	end)

	folder.Parent = ReplicatedStorage

	return function(frame: Packets.Snapshot)
		for _, page in Codec.encodeSnapshot(frame) do
			snapshot:FireAllClients(page)
		end
	end
end

return NetworkServer
