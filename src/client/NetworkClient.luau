--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Codec = require("@game/ReplicatedStorage/Shared/Net/BufferCodec")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")

type Assembly = {
	time: number,
	pageCount: number,
	received: number,
	pages: { [number]: Packets.SnapshotPage },
}

local NetworkClient = {}

function NetworkClient.connect(
	onSnapshot: (Packets.Snapshot) -> (),
	onControl: ((Packets.ControlMessage) -> ())?
)
	local folder = ReplicatedStorage:WaitForChild(Packets.RemoteFolder)
	local input = folder:WaitForChild(Packets.InputRemote) :: UnreliableRemoteEvent
	local snapshots = folder:WaitForChild(Packets.SnapshotRemote) :: UnreliableRemoteEvent
	local action = folder:WaitForChild(Packets.ActionRemote) :: RemoteEvent
	local control = folder:WaitForChild(Packets.ControlRemote) :: RemoteEvent?

	local newest = 0
	local published = 0
	local inFlight: { [number]: Assembly } = {}

	local function deliver(frame: Packets.Snapshot)
		published = frame.tick
		for pendingTick in inFlight do
			if pendingTick <= published then
				inFlight[pendingTick] = nil
			end
		end
		onSnapshot(frame)
	end

	snapshots.OnClientEvent:Connect(function(payload: unknown)
		local page = Codec.decodeSnapshotPage(payload)
		if not page or page.tick <= published or page.tick < newest - 30 then
			return
		end

		if page.pageCount == 1 then
			deliver(page)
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
		assembly.pages[page.page] = page
		assembly.received += 1
		if assembly.received == assembly.pageCount then
			local frame: Packets.Snapshot = {
				tick = page.tick, time = assembly.time, players = {}, projectiles = {}, effects = {}, goo = {},
			}
			for index = 1, assembly.pageCount do
				local part = assembly.pages[index]
				if part.meta then frame.meta = part.meta end
				if part.hill then frame.hill = part.hill end
				for _, player in part.players do
					table.insert(frame.players, player)
				end
				for _, projectile in part.projectiles do
					table.insert(frame.projectiles, projectile)
				end
				for _, effect in part.effects do
					table.insert(frame.effects, effect)
				end
				for _, chunk in part.goo do
					table.insert(frame.goo, chunk)
				end
			end
			deliver(frame)
		end
	end)

	if control and onControl then
		control.OnClientEvent:Connect(function(message: unknown)
			if type(message) == "table" then
				onControl(message :: Packets.ControlMessage)
			end
		end)
	end

	local function resetOrdering()
		newest = 0
		published = 0
		table.clear(inFlight)
	end

	return {
		sendInputs = function(epoch: number, commands: { Packets.Input })
			if #commands > 0 then
				input:FireServer(Codec.encodeInputs(epoch, commands))
			end
		end,
		sendAction = function(request: string, epoch: number)
			action:FireServer(request, epoch)
		end,
		resetOrdering = resetOrdering,
	}
end

return NetworkClient
