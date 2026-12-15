--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local MapTypes = require("@game/ReplicatedStorage/Shared/Maps/MapTypes")
local WorldRuntime = require("@game/ReplicatedStorage/Shared/Runtime/WorldRuntime")
local NetworkClient = require("./NetworkClient")

export type SessionKind = "None" | "Online" | "Practice"

export type PracticeOptions = {
	mapId: string,
	mode: MapTypes.GameMode?,
	friendlyBots: number?,
	enemyBots: number?,
	enableDummies: boolean?,
	team: ("Red" | "Blue")?,
}

export type SessionCallbacks = {
	onSnapshot: (Packets.Snapshot) -> (),
	onControl: (Packets.ControlMessage) -> (),
}

local ClientSessionController = {}

function ClientSessionController.new(callbacks: SessionCallbacks)
	local kind: SessionKind = "None"
	local localWorld: WorldRuntime.World? = nil
	local localAccumulator = 0
	local localPublishedBucket = 0
	local localTick = 0
	local onlineJoined = false

	local online = NetworkClient.connect(function(frame)
		if kind == "Online" then
			callbacks.onSnapshot(frame)
		end
	end, function(msg)
		if kind == "Online" then
			callbacks.onControl(msg)
		end
	end)

	local function stopPractice()
		localWorld = nil
		localAccumulator = 0
		localPublishedBucket = 0
		localTick = 0
	end

	local function disconnect()
		if kind == "Online" and onlineJoined then
			online.sendAction("LeaveMatch", 0)
			onlineJoined = false
		elseif kind == "Practice" then
			stopPractice()
		end
		kind = "None"
		online.resetOrdering()
	end

	local function joinOnline()
		stopPractice()
		online.resetOrdering()
		kind = "Online"
		onlineJoined = true
		online.sendAction("JoinMatch", 0)
	end

	local function startPractice(opts: PracticeOptions)
		if kind == "Online" and onlineJoined then
			online.sendAction("LeaveMatch", 0)
			onlineJoined = false
		end
		stopPractice()
		kind = "Practice"

		local mapDef = MapRegistry.require(opts.mapId)
		local chosenMode: MapTypes.GameMode = opts.mode or mapDef.mode
		local world = WorldRuntime.new({
			mode = chosenMode,
			mapId = mapDef.id,
			enableDummies = opts.enableDummies ~= false and chosenMode == "Practice",
			enableMapVote = false,
			autoBalance = false,
			friendlyBots = opts.friendlyBots or 0,
			enemyBots = opts.enemyBots or 0,
		})
		local localUserId = Players.LocalPlayer.UserId
		local localName = Players.LocalPlayer.DisplayName or Players.LocalPlayer.Name
		world.addPlayer(localUserId, localName, opts.team)
		world.onEvent(function(ev)
			if kind ~= "Practice" then
				return
			end
			if ev.kind == "MapChanged" then
				callbacks.onControl({
					kind = "MapChange",
					mapId = ev.mapId,
					displayName = ev.displayName,
					mode = ev.mode,
					revision = ev.revision,
				})
			elseif ev.kind == "KillFeed" then
				callbacks.onControl({
					kind = "KillFeed",
					event = {
						attackerId = ev.attackerId,
						attackerName = ev.attackerName,
						victimId = ev.victimId,
						victimName = ev.victimName,
						source = ev.source,
						team = ev.team,
					},
				})
			elseif ev.kind == "Banner" then
				callbacks.onControl({ kind = "Banner", text = ev.text })
			end
		end)
		localWorld = world
		callbacks.onControl({ kind = "Roster", entries = world.getRoster() })
		callbacks.onSnapshot(world.snapshot(Workspace:GetServerTimeNow()))
	end

	local function stepPractice(dt: number)
		local world = localWorld
		if kind ~= "Practice" or not world then
			return
		end
		localAccumulator += math.min(dt, Config.FixedDt * 4)
		while localAccumulator >= Config.FixedDt do
			localAccumulator -= Config.FixedDt
			localTick = world.step()
		end
		local bucket = math.floor(localTick / Packets.SnapshotEveryTicks)
		if bucket > localPublishedBucket then
			localPublishedBucket = bucket
			if bucket % 20 == 0 then
				callbacks.onControl({ kind = "Roster", entries = world.getRoster() })
			end
			callbacks.onSnapshot(world.snapshot(Workspace:GetServerTimeNow()))
		end
	end

	local function sendInputs(epoch: number, commands: { Packets.Input })
		if #commands == 0 then
			return
		end
		if kind == "Practice" and localWorld then
			localWorld.receive(Players.LocalPlayer.UserId, { epoch = epoch, inputs = commands })
		elseif kind == "Online" then
			online.sendInputs(epoch, commands)
		end
	end

	local function sendAction(request: string, epoch: number)
		if kind == "Practice" and localWorld then
			localWorld.action(Players.LocalPlayer.UserId, request, epoch)
		elseif kind == "Online" then
			online.sendAction(request, epoch)
		end
	end

	return {
		kind = function(): SessionKind return kind end,
		localWorld = function(): WorldRuntime.World? return localWorld end,
		joinOnline = joinOnline,
		startPractice = startPractice,
		disconnect = disconnect,
		stepPractice = stepPractice,
		sendInputs = sendInputs,
		sendAction = sendAction,
	}
end

return ClientSessionController
