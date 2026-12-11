--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Codec = require("@game/ReplicatedStorage/Shared/Net/BufferCodec")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")

type Assembly = {
	time: number,
	pageCount: number,
	received: number,
	pages: { [number]: { Packets.PlayerSnapshot } },
}

local NetworkClient = {}

function NetworkClient.connect(onSnapshot: (Packets.Snapshot) -> ())
	local folder = ReplicatedStorage:WaitForChild(Packets.RemoteFolder)
	local input = folder:WaitForChild(Packets.InputRemote) :: UnreliableRemoteEvent
	local snapshots = folder:WaitForChild(Packets.SnapshotRemote) :: UnreliableRemoteEvent
	local action = folder:WaitForChild(Packets.ActionRemote) :: RemoteEvent

	local newest = 0
	local published = 0
	local inFlight: { [number]: Assembly } = {}

	local function deliver(tick: number, time: number, players: { Packets.PlayerSnapshot })
		published = tick
		for pendingTick in inFlight do
			if pendingTick <= tick then
				inFlight[pendingTick] = nil
			end
		end
		onSnapshot({ tick = tick, time = time, players = players })
	end

	snapshots.OnClientEvent:Connect(function(payload: unknown)
		local page = Codec.decodeSnapshotPage(payload)
		if not page or page.tick <= published or page.tick < newest - 30 then
			return
		end

		if page.pageCount == 1 then
			deliver(page.tick, page.time, page.players)
			return
		end

		newest = math.max(newest, page.tick)
		for tick in inFlight do
			if tick < newest - 30 then
				inFlight[tick] = nil
			end
		end

		local assembly = inFlight[page.tick]
		if not assembly then
			assembly = { time = page.time, pageCount = page.pageCount, received = 0, pages = {} }
			inFlight[page.tick] = assembly
		end
		if assembly.pages[page.page] or assembly.pageCount ~= page.pageCount or assembly.time ~= page.time then
			return
		end
		assembly.pages[page.page] = page.players
		assembly.received += 1
		if assembly.received == assembly.pageCount then
			local players: { Packets.PlayerSnapshot } = {}
			for index = 1, assembly.pageCount do
				for _, player in assembly.pages[index] do
					table.insert(players, player)
				end
			end
			deliver(page.tick, assembly.time, players)
		end
	end)

	return {
		sendInputs = function(epoch: number, commands: { Packets.Input })
			if #commands > 0 then
				input:FireServer(Codec.encodeInputs(epoch, commands))
			end
		end,
		sendAction = function(request: string, epoch: number)
			action:FireServer(request, epoch)
		end,
	}
end

return NetworkClient
