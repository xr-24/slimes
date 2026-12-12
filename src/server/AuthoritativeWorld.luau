--!strict

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Collision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Types = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local Controls = require("@game/ReplicatedStorage/Shared/Sim/ControlInput")
local CombatResolver = require("./CombatResolver")
local DummyController = require("./TestDummyController")

type Session = {
	ack: number,
	queue: { [number]: Packets.Input },
	readyTick: number?,
	lastInputTick: number,
	held: Controls.Input,
	lastActionTick: number,
}

local AuthoritativeWorld = {}

local function reset(actor: Types.Actor, team: Collision.Team, session: Session?)
	actor.epoch += 1
	if session then
		actor.state = ArenaMovement.spawn(team, actor.equipped)
		actor.combat = CombatState.new(actor.equipped)
		actor.aimX = actor.state.x + (if team == "Red" then 1 else -1)
		actor.aimY = actor.state.y + 9
		table.clear(session.queue)
		session.readyTick = nil
		session.held = ArenaMovement.Idle
	else
		DummyController.reset(actor)
	end
end

local function consumeInput(actor: Types.Actor, session: Session, tick: number): Controls.Input
	local readyTick = session.readyTick
	if not readyTick or tick < readyTick then
		return ArenaMovement.Idle
	end
	local seq = session.ack + 1
	if not session.queue[seq] then
		seq = math.huge
		for queuedSeq in session.queue do
			seq = math.min(seq, queuedSeq)
		end
	end
	local input = session.queue[seq]
	if input then
		session.queue[input.seq] = nil
		session.ack = input.seq
		session.lastInputTick = tick
		actor.aimX = input.aimX
		actor.aimY = input.aimY
		session.held = input.controls
	elseif tick - session.lastInputTick > Packets.InputHoldTicks then
		local held = session.held
		return { moveX = 0, jump = held.jump, drop = held.drop, primary = false, alt = false, slot = held.slot }
	end
	return session.held
end

function AuthoritativeWorld.new()
	local actors: { [number]: Types.Actor } = {}
	local sessions: { [number]: Session } = {}
	local inputs: { [number]: Controls.Input } = {}
	local tick = 0
	DummyController.addTo(actors)
	local combat = CombatResolver.new(actors)

	local function addPlayer(userId: number)
		if sessions[userId] then
			return
		end
		local balance = 0
		for id in sessions do
			balance += if actors[id].state.team == "Red" then 1 else -1
		end
		local team: Collision.Team = if balance > 0 then "Blue" else "Red"
		local equipped = Relics.DefaultRelic
		local state = ArenaMovement.spawn(team, equipped)
		actors[userId] = {
			userId = userId, kind = "Player", state = state, equipped = equipped,
			combat = CombatState.new(equipped), epoch = 1, falls = 0,
			aimX = state.x + (if team == "Red" then 1 else -1), aimY = state.y + 9,
		}
		sessions[userId] = {
			ack = 0, queue = {}, readyTick = nil, lastInputTick = 0,
			held = ArenaMovement.Idle, lastActionTick = -math.huge,
		}
	end

	local function removePlayer(userId: number)
		actors[userId], sessions[userId] = nil, nil
	end

	local function receive(userId: number, batch: Packets.InputBatch)
		local session, actor = sessions[userId], actors[userId]
		if not session or not actor or batch.epoch ~= actor.epoch then
			return
		end
		local newest = session.ack
		for _, input in batch.inputs do
			if input.seq > session.ack and input.seq <= session.ack + Packets.HistorySize and not session.queue[input.seq] then
				session.queue[input.seq] = input
				session.readyTick = session.readyTick or (tick + Packets.InputBufferTicks)
				newest = math.max(newest, input.seq)
			end
		end

		-- Acknowledge discarded commands so prediction drops them from replay after a stall.
		local discardThrough = newest - Packets.MaxQueuedInputTicks
		if discardThrough > session.ack then
			for seq in session.queue do
				if seq <= discardThrough then
					session.queue[seq] = nil
				end
			end
			session.ack = discardThrough
		end
	end

	local function action(userId: number, request: string, epoch: number)
		local session, actor = sessions[userId], actors[userId]
		if not session or not actor or epoch ~= actor.epoch or tick - session.lastActionTick < 12 then
			return
		end
		local state = actor.state
		if state.devolved or not AABB.contains(Arena.spawnRooms[state.team], state.x, state.y) then
			return
		end
		local team = state.team
		if request == "Team" then
			team = if team == "Red" then "Blue" else "Red"
		elseif request == "SelectEmbers" then
			actor.equipped = "Embers"
		else
			return
		end
		session.lastActionTick = tick
		reset(actor, team, session)
	end

	local function step(): number
		tick += 1
		table.clear(inputs)
		for id, actor in actors do
			local session = sessions[id]
			local input = if session then consumeInput(actor, session, tick) else ArenaMovement.Idle
			local state, fell = ArenaMovement.step(actor.state, input)
			if fell then
				actor.falls += 1
				reset(actor, state.team, session)
			else
				actor.state = state
				if session then
					inputs[id] = input
				end
			end
		end
		combat.step(tick, inputs)
		return tick
	end

	local function snapshot(time: number): Packets.Snapshot
		local players: { Packets.PlayerSnapshot } = {}
		for id, actor in actors do
			local session = sessions[id]
			table.insert(players, {
				userId = id, kind = actor.kind, state = actor.state, combat = actor.combat,
				epoch = actor.epoch, ack = if session then session.ack else 0, falls = actor.falls,
				aimX = actor.aimX, aimY = actor.aimY,
			})
		end
		local projectiles, effects = combat.snapshot()
		return { tick = tick, time = time, players = players, projectiles = projectiles, effects = effects }
	end

	return { addPlayer = addPlayer, removePlayer = removePlayer, receive = receive, action = action, step = step, snapshot = snapshot }
end

export type World = typeof(AuthoritativeWorld.new())

return AuthoritativeWorld
