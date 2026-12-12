--!strict

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local Controls = require("@game/ReplicatedStorage/Shared/Sim/ControlInput")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")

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
	local errorOffset = Vector2.zero
	local corrections = 0

	local function accept(snapshot: Packets.PlayerSnapshot)
		local old = state
		if not old or snapshot.epoch ~= epoch then
			epoch, ack, seq = snapshot.epoch, snapshot.ack, snapshot.ack
			table.clear(pending)
			state = snapshot.state
			weapons = table.clone(snapshot.combat)
			previous = Vector2.new(snapshot.state.x, snapshot.state.y)
			errorOffset = Vector2.zero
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

		local corrected = snapshot.state
		local replayWeapons = table.clone(snapshot.combat)
		local replayPrevious = Vector2.new(corrected.x, corrected.y)
		for index = ack + 1, seq do
			local command = pending[slot(index)]
			replayPrevious = Vector2.new(corrected.x, corrected.y)
			local fell
			corrected, fell = ArenaMovement.step(corrected, command.controls)
			if fell then
				replayPrevious = Vector2.new(corrected.x, corrected.y)
				replayWeapons = CombatState.new(corrected.formId)
			else
				CombatState.stepWeapons(replayWeapons, corrected.formId == "Embers" and not corrected.devolved, command.controls)
			end
		end

		local error = Vector2.new(old.x - corrected.x, old.y - corrected.y)
		if error.Magnitude > 0.2 then
			corrections += 1
		end
		errorOffset = if error.Magnitude > 36 or old.formId ~= corrected.formId then Vector2.zero else errorOffset + error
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
		local predicted, fell = ArenaMovement.step(current, controls)
		state = predicted
		previous = if fell then Vector2.new(predicted.x, predicted.y) else Vector2.new(current.x, current.y)
		if fell then
			errorOffset = Vector2.zero
			weapons = CombatState.new(predicted.formId)
		elseif weapons then
			CombatState.stepWeapons(weapons, predicted.formId == "Embers" and not predicted.devolved, controls)
		end
	end

	local function batch(): (number, { Packets.Input })
		local inputs: { Packets.Input } = {}
		for index = math.max(ack + 1, seq - Packets.InputBatchSize + 1), seq do
			table.insert(inputs, pending[slot(index)])
		end
		return epoch, inputs
	end

	local function drawPosition(alpha: number, dt: number): Vector2
		local current = state
		if not current then
			return Vector2.zero
		end
		errorOffset *= math.exp(-22 * dt)
		return previous:Lerp(Vector2.new(current.x, current.y), alpha) + errorOffset
	end

	return {
		accept = accept,
		step = step,
		batch = batch,
		drawPosition = drawPosition,
		state = function() return state end,
		combat = function() return weapons end,
		epoch = function() return epoch end,
		diagnostics = function() return corrections, ack, seq end,
	}
end

return Prediction
