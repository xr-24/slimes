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

function NetworkServer.start(world: AuthoritativeWorld.World, autoJoinPlayers: boolean?)
	local autoJoin = if autoJoinPlayers ~= nil then autoJoinPlayers else true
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
	local control = Instance.new("RemoteEvent")
	control.Name = Packets.ControlRemote
	control.Parent = folder

	local limits: { [Player]: RateLimit } = {}
	local joined: { [number]: boolean } = {}

	local function joinPlayer(player: Player)
		if joined[player.UserId] then
			return
		end
		joined[player.UserId] = true
		world.addPlayer(player.UserId, player.DisplayName or player.Name)
		control:FireAllClients({ kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
	end

	local function add(player: Player)
		limits[player] = { time = os.clock(), tokens = BURST }
		if autoJoin then
			joinPlayer(player)
		else
			control:FireClient(player, { kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
		end
	end

	Players.PlayerAdded:Connect(add)
	Players.PlayerRemoving:Connect(function(player)
		joined[player.UserId] = nil
		world.removePlayer(player.UserId)
		limits[player] = nil
		control:FireAllClients({ kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
	end)
	for _, player in Players:GetPlayers() do
		add(player)
	end

	world.onEvent(function(ev)
		if ev.kind == "MapChanged" then
			control:FireAllClients({
				kind = "MapChange",
				mapId = ev.mapId,
				displayName = ev.displayName,
				mode = ev.mode,
				revision = ev.revision,
			} :: Packets.ControlMessage)
			control:FireAllClients({ kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
		elseif ev.kind == "KillFeed" then
			control:FireAllClients({
				kind = "KillFeed",
				event = {
					attackerId = ev.attackerId,
					attackerName = ev.attackerName,
					victimId = ev.victimId,
					victimName = ev.victimName,
					source = ev.source,
					team = ev.team,
				},
			} :: Packets.ControlMessage)
			control:FireAllClients({ kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
		elseif ev.kind == "VoteStarted" then
			control:FireAllClients({ kind = "Banner", text = ev.title .. " VOTE STARTED" } :: Packets.ControlMessage)
		elseif ev.kind == "VoteEnded" then
			local text = if ev.passed and ev.winnerLabel
				then ("VOTE PASSED: " .. ev.winnerLabel)
				elseif ev.passed then "VOTE PASSED"
				else "VOTE FAILED"
			control:FireAllClients({ kind = "Banner", text = text } :: Packets.ControlMessage)
		elseif ev.kind == "Banner" then
			control:FireAllClients({ kind = "Banner", text = ev.text } :: Packets.ControlMessage)
		end
	end)

	input.OnServerEvent:Connect(function(player: Player, payload: unknown)
		local limit = limits[player]
		if not limit or not joined[player.UserId] then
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
		if type(request) ~= "string" then
			return
		end
		if request == "JoinMatch" then
			joinPlayer(player)
			return
		elseif request == "LeaveMatch" then
			joined[player.UserId] = nil
			world.removePlayer(player.UserId)
			control:FireAllClients({ kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
			return
		end
		if type(epoch) == "number" and joined[player.UserId] then
			world.action(player.UserId, request, epoch)
		end
	end)

	folder.Parent = ReplicatedStorage

	local rosterTicks = 0
	return function(frame: Packets.Snapshot)
		for _, page in Codec.encodeSnapshot(frame) do
			for _, player in Players:GetPlayers() do
				if joined[player.UserId] then
					snapshot:FireClient(player, page)
				end
			end
		end
		rosterTicks += 1
		if rosterTicks >= 20 then
			rosterTicks = 0
			control:FireAllClients({ kind = "Roster", entries = world.getRoster() } :: Packets.ControlMessage)
		end
	end
end

return NetworkServer
