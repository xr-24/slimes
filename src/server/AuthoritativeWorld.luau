--!strict

local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Collision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local StepPlayer = require("@game/ReplicatedStorage/Shared/Sim/StepPlayer")

type Entity = {
	userId: number,
	state: PlayerState.State,
	epoch: number,
	ack: number,
	falls: number,
	aimX: number,
	aimY: number,
	queue: { [number]: Packets.Input },
	readyTick: number?,
	lastInputTick: number,
	held: StepPlayer.Input,
	lastActionTick: number,
}

local AuthoritativeWorld = {}

local function resetEntity(entity: Entity, team: Collision.Team, form: Relics.FormId)
	entity.state = ArenaMovement.spawn(team, form)
	entity.epoch += 1
	entity.aimX = entity.state.x + (if team == "Red" then 1 else -1)
	entity.aimY = entity.state.y
	table.clear(entity.queue)
	entity.readyTick = nil
	entity.held = ArenaMovement.Idle
end

local function consumeInput(entity: Entity, tick: number): StepPlayer.Input
	local readyTick = entity.readyTick
	if not readyTick or tick < readyTick then
		return ArenaMovement.Idle
	end

	local seq = entity.ack + 1
	if not entity.queue[seq] then
		-- Redundant batches normally fill gaps. If an older command is still absent, skip to
		-- the first available one instead of applying a delayed jump or holding movement indefinitely.
		seq = math.huge
		for queuedSeq in entity.queue do
			seq = math.min(seq, queuedSeq)
		end
	end
	local input = entity.queue[seq]
	if input then
		entity.queue[input.seq] = nil
		entity.ack = input.seq
		entity.lastInputTick = tick
		entity.aimX = input.aimX
		entity.aimY = input.aimY
		entity.held = input.controls
	elseif tick - entity.lastInputTick > Packets.InputHoldTicks and entity.held.moveX ~= 0 then
		entity.held = { moveX = 0, jump = entity.held.jump, drop = entity.held.drop }
	end
	return entity.held
end

function AuthoritativeWorld.new()
	local entities: { [number]: Entity } = {}
	local tick = 0

	local function addPlayer(userId: number)
		if entities[userId] then
			return
		end

		local balance = 0
		for _, entity in entities do
			balance += if entity.state.team == "Red" then 1 else -1
		end
		local team: Collision.Team = if balance > 0 then "Blue" else "Red"
		local state = ArenaMovement.spawn(team, Relics.DefaultRelic)
		entities[userId] = {
			userId = userId,
			state = state,
			ack = 0,
			epoch = 1,
			falls = 0,
			aimX = state.x + (if team == "Red" then 1 else -1),
			aimY = state.y,
			queue = {},
			readyTick = nil,
			lastInputTick = 0,
			held = ArenaMovement.Idle,
			lastActionTick = -math.huge,
		}
	end

	local function removePlayer(userId: number)
		entities[userId] = nil
	end

	local function receive(userId: number, batch: Packets.InputBatch)
		local entity = entities[userId]
		if not entity or batch.epoch ~= entity.epoch then
			return
		end
		local newest = entity.ack
		for _, input in batch.inputs do
			if input.seq > entity.ack and input.seq <= entity.ack + Packets.HistorySize and not entity.queue[input.seq] then
				entity.queue[input.seq] = input
				entity.readyTick = entity.readyTick or (tick + Packets.InputBufferTicks)
				newest = math.max(newest, input.seq)
			end
		end

		-- A stalled server and a running client can build a lead that never drains at 60 Hz.
		-- Acknowledge discarded commands so prediction drops them from its next replay.
		local discardThrough = newest - Packets.MaxQueuedInputTicks
		if discardThrough > entity.ack then
			for seq in entity.queue do
				if seq <= discardThrough then
					entity.queue[seq] = nil
				end
			end
			entity.ack = discardThrough
		end
	end

	local function action(userId: number, request: string, epoch: number)
		local entity = entities[userId]
		if not entity or epoch ~= entity.epoch or tick - entity.lastActionTick < 12 then
			return
		end

		local team, form = entity.state.team, entity.state.formId
		if request == "Team" then
			team = if team == "Red" then "Blue" else "Red"
		elseif request == "Form" then
			form = if form == "Embers" then "Base" else "Embers"
		elseif request ~= "Reset" then
			return
		end
		entity.lastActionTick = tick
		resetEntity(entity, team, form)
	end

	local function step(): number
		tick += 1
		for _, entity in entities do
			local state, fell = ArenaMovement.step(entity.state, consumeInput(entity, tick))
			if fell then
				entity.falls += 1
				resetEntity(entity, state.team, state.formId)
			else
				entity.state = state
			end
		end
		return tick
	end

	local function snapshot(time: number): Packets.Snapshot
		local players: { Packets.PlayerSnapshot } = {}
		for _, entity in entities do
			table.insert(players, {
				userId = entity.userId,
				state = entity.state,
				epoch = entity.epoch,
				ack = entity.ack,
				falls = entity.falls,
				aimX = entity.aimX,
				aimY = entity.aimY,
			})
		end
		return { tick = tick, time = time, players = players }
	end

	return { addPlayer = addPlayer, removePlayer = removePlayer, receive = receive, action = action, step = step, snapshot = snapshot }
end

export type World = typeof(AuthoritativeWorld.new())

return AuthoritativeWorld
