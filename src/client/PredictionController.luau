--!strict

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local Controls = require("@game/ReplicatedStorage/Shared/Sim/ControlInput")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Collision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")

local Prediction = {}
local HISTORY = Packets.HistorySize

local function slot(seq: number): number
	return (seq - 1) % HISTORY + 1
end

function Prediction.new()
	local pending: { [number]: Packets.Input } = {}
	local state: PlayerState.State? = nil
	local weapons: CombatState.State? = nil
	local epoch, ack, seq = 0, 0, 0
	local previous = Vector2.zero
	local authPrev = Vector2.zero
	local authCurr = Vector2.zero
	local authTime = 0
	local authStep = 0.05
	local errorOffset = Vector2.zero
	local corrections = 0
	local lastCorrectionMagnitude = 0
	local enabled = true
	local lastMapRevision = 0
	local lastPredictedAttack: CombatState.Attack? = nil
	local players: { Packets.PlayerSnapshot } = {}
	local selfUserId: number? = nil

	local function reset()
		table.clear(pending)
		state = nil
		weapons = nil
		epoch, ack, seq = 0, 0, 0
		previous = Vector2.zero
		authPrev = Vector2.zero
		authCurr = Vector2.zero
		authTime = 0
		authStep = 0.05
		errorOffset = Vector2.zero
		lastCorrectionMagnitude = 0
		lastPredictedAttack = nil
		selfUserId = nil
		table.clear(players)
	end

	local function predictContact(player: PlayerState.State, kit: CombatState.State)
		if not CombatState.isFlame(kit, player.formId) then
			return
		end
		for _, row in players do
			if row.userId ~= selfUserId and not row.spectator and ArenaMovement.flameContact(player, row.state, selfUserId, row.userId) then
				ArenaMovement.endFlight(player, kit)
				return
			end
		end
	end

	local function predictVine(player: PlayerState.State, kit: CombatState.State)
		ArenaMovement.vine(player, kit, kit.hookX, kit.hookY)
		if kit.motion == 0 then
			return
		end
		for _, row in players do
			local target = row.state
			if row.userId ~= selfUserId and not row.spectator
				and Collision.isHostile(Arena.mode, selfUserId or 1, player.team, row.userId, target.team)
				and not CombatState.isFlame(row.combat, target.formId)
				and ArenaMovement.vineHits(player, kit, target.x, target.y + 6)
			then
				kit.motion = 0
				return
			end
		end
	end

	local function accept(
		snapshot: Packets.PlayerSnapshot,
		roster: { Packets.PlayerSnapshot },
		frozen: boolean?,
		mapRevision: number?
	)
		selfUserId = snapshot.userId
		players = roster
		local rev = mapRevision or lastMapRevision
		local mapChanged = mapRevision ~= nil and mapRevision ~= lastMapRevision
		if mapChanged then
			lastMapRevision = rev
		end
		local old = state
		if frozen or mapChanged or snapshot.spectator or not old or snapshot.epoch ~= epoch then
			epoch, ack, seq = snapshot.epoch, snapshot.ack, snapshot.ack
			table.clear(pending)
			state = snapshot.state
			weapons = table.clone(snapshot.combat)
			previous = Vector2.new(snapshot.state.x, snapshot.state.y)
			authPrev, authCurr = previous, previous
			authTime = os.clock()
			authStep = 0.05
			errorOffset = Vector2.zero
			lastCorrectionMagnitude = 0
			return
		end
		if snapshot.ack < ack then
			return
		end
		for index = ack + 1, snapshot.ack do
			pending[slot(index)] = nil
		end
		ack = snapshot.ack
		seq = math.max(seq, ack)

		if not enabled then
			local now = os.clock()
			local pos = Vector2.new(snapshot.state.x, snapshot.state.y)
			authStep = if authTime > 0 then math.clamp(now - authTime, 1 / 60, 0.12) else 0.05
			authTime = now
			authPrev = if (pos - authCurr).Magnitude > 140 then pos else authCurr
			authCurr = pos
			previous = pos
			state = snapshot.state
			weapons = table.clone(snapshot.combat)
			errorOffset = Vector2.zero
			lastCorrectionMagnitude = 0
			return
		end

		authPrev = Vector2.new(snapshot.state.x, snapshot.state.y)
		authCurr = authPrev
		authTime = os.clock()

		local corrected = snapshot.state
		local replayWeapons = table.clone(snapshot.combat)
		local replayPrevious = Vector2.new(corrected.x, corrected.y)
		for index = ack + 1, seq do
			local command = pending[slot(index)]
			if not command then
				continue
			end
			replayPrevious = Vector2.new(corrected.x, corrected.y)
			local fell
			corrected, fell = ArenaMovement.step(corrected, command.controls, replayWeapons, command.aimX, command.aimY)
			if fell then
				replayPrevious = Vector2.new(corrected.x, corrected.y)
				replayWeapons = CombatState.new(corrected.formId)
			else
				predictContact(corrected, replayWeapons)
				if CombatState.stepWeapons(replayWeapons, corrected.formId, ArenaMovement.combatInput(corrected, command.controls), command.aimX, command.aimY) == "Vine" then
					predictVine(corrected, replayWeapons)
				end
			end
		end

		local error = Vector2.new(old.x - corrected.x, old.y - corrected.y)
		lastCorrectionMagnitude = error.Magnitude
		if lastCorrectionMagnitude > 0.2 then
			corrections += 1
		end
		errorOffset = if lastCorrectionMagnitude > 36 or old.formId ~= corrected.formId
			then Vector2.zero
			else errorOffset + error
		previous = replayPrevious
		state = corrected
		weapons = replayWeapons
	end

	local function step(controls: Controls.Input, aim: Vector2)
		local current = state
		if not current or seq >= ack + HISTORY then
			return
		end

		seq += 1
		pending[slot(seq)] = { seq = seq, controls = controls, aimX = aim.X, aimY = aim.Y }
		if not enabled then
			lastPredictedAttack = nil
			return
		end

		local predicted, fell = ArenaMovement.step(current, controls, weapons, aim.X, aim.Y)
		state = predicted
		previous = if fell then Vector2.new(predicted.x, predicted.y) else Vector2.new(current.x, current.y)
		if fell then
			errorOffset = Vector2.zero
			weapons = CombatState.new(predicted.formId)
			lastPredictedAttack = nil
		elseif weapons then
			predictContact(predicted, weapons)
			local attack = CombatState.stepWeapons(weapons, predicted.formId, ArenaMovement.combatInput(predicted, controls), aim.X, aim.Y)
			if attack == "Vine" then
				predictVine(predicted, weapons)
			end
			lastPredictedAttack = attack
		end
	end

	local function batch(): (number, { Packets.Input })
		local inputs: { Packets.Input } = {}
		for index = math.max(ack + 1, seq - Packets.InputBatchSize + 1), seq do
			local cmd = pending[slot(index)]
			if cmd then
				table.insert(inputs, cmd)
			end
		end
		return epoch, inputs
	end

	local function drawPosition(alpha: number, dt: number): Vector2
		local current = state
		if not current then
			return Vector2.zero
		end
		if not enabled then
			local t = if authStep > 0 then math.clamp((os.clock() - authTime) / authStep, 0, 1) else 1
			return authPrev:Lerp(authCurr, t)
		end
		errorOffset *= math.exp(-22 * dt)
		return previous:Lerp(Vector2.new(current.x, current.y), alpha) + errorOffset
	end

	local function consumePredictedAttack(): CombatState.Attack?
		local a = lastPredictedAttack
		lastPredictedAttack = nil
		return a
	end

	return {
		accept = accept,
		step = step,
		batch = batch,
		drawPosition = drawPosition,
		reset = reset,
		setEnabled = function(value: boolean)
			enabled = value
		end,
		isEnabled = function(): boolean
			return enabled
		end,
		consumePredictedAttack = consumePredictedAttack,
		state = function() return state end,
		combat = function() return weapons end,
		epoch = function() return epoch end,
		diagnostics = function() return corrections, ack, seq, lastCorrectionMagnitude end,
	}
end

return Prediction
