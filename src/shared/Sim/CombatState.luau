--!strict

local Relics = require("../Config/RelicRegistry")
local Weapons = require("../Config/WeaponRegistry")
local Controls = require("./ControlInput")

export type Attack = "Flame" | "Burst" | "Lance"
export type State = {
	hp: number,
	energy: number,
	flame: number,
	burst: number,
	lance: number,
	reload: number,
	slot: number,
	burn: number,
	burnTicks: number,
	burnPulse: number,
	regenBoost: number,
}

local Embers = Weapons.Embers
local CombatState = {}

function CombatState.new(form: Relics.FormId): State
	return {
		hp = Relics.Forms[form].maxHealth,
		energy = Embers.Energy,
		flame = 0,
		burst = 0,
		lance = 0,
		reload = 0,
		slot = 1,
		burn = 0,
		burnTicks = 0,
		burnPulse = 0,
		regenBoost = 0,
	}
end

-- Predict resources and cadence from the same tick input the server uses to issue attacks.
function CombatState.stepWeapons(state: State, enabled: boolean, input: Controls.Input): Attack?
	if not enabled then
		return nil
	end
	state.slot = input.slot
	state.flame = math.max(0, state.flame - 1)
	state.burst = math.max(0, state.burst - 1)
	state.lance = math.max(0, state.lance - 1)
	state.reload = math.max(0, state.reload - 1)

	if input.alt and state.burst == 0 and state.energy >= Embers.BurstCost then
		state.burst = Embers.BurstCooldown
		state.energy -= Embers.BurstCost
		return "Burst"
	end
	if input.primary and state.slot == 1 then
		if state.flame == 0 and state.energy >= Embers.FlameCost then
			state.flame = Embers.FlameInterval
			state.energy -= Embers.FlameCost
			return "Flame"
		end
		return nil
	end
	state.energy = math.min(Embers.Energy, state.energy + Embers.Regen)
	if input.primary and state.slot == 2 and state.lance == 0 and state.reload == 0 then
		state.lance = Embers.LanceCooldown
		state.reload = Embers.LanceReload
		return "Lance"
	end
	return nil
end

function CombatState.ignite(state: State, stacks: number)
	if state.burn == 0 then
		state.burnPulse = Embers.BurnPulse
	end
	state.burn = math.min(Embers.BurnStackLimit, state.burn + stacks)
	state.burnTicks = Embers.BurnDuration
end

function CombatState.extinguish(state: State)
	state.burn, state.burnTicks, state.burnPulse = 0, 0, 0
end

function CombatState.stepAfterburn(state: State): number
	if state.burn == 0 then
		return 0
	end
	state.burnTicks -= 1
	state.burnPulse -= 1
	if state.burnTicks <= 0 then
		CombatState.extinguish(state)
	elseif state.burnPulse == 0 then
		local damage = state.burn * 1.5
		state.burnPulse = Embers.BurnPulse
		if state.burnTicks <= 60 then
			state.burn = math.max(1, state.burn - 1)
		end
		return damage
	end
	return 0
end

return CombatState
