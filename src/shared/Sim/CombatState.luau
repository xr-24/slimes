--!strict

local Config = require("../Config/SimulationConfig")
local Relics = require("../Config/RelicRegistry")
local Weapons = require("../Config/WeaponRegistry")
local Controls = require("./ControlInput")

export type Attack = "Flame" | "Burst" | "Shard" | "Hail" | "Drop" | "Stream" | "Shock" | "Bolt" | "Bubble" | "Pop" | "Crystal" | "Spire" | "Vine" | "Roots" | "Thorn" | "Lily"
export type State = {
	click: boolean,
	rooted: number,
	motion: number,
	hookX: number,
	hookY: number,
	hit: number,
	clip: number,
	refill: number,
	freeze: number,
	recovery: number,
	charge: number,
	surge: number,
	shield: number,
	slow: number,
	regenClock: number,
	unhurt: number,
	link: number,
	draining: boolean?,
	pressed: boolean,
	empty: boolean,
	hp: number,
	energy: number,
	flame: number,
	burst: number,
	lance: number,
	reload: number,
	slot: number,
	burn: number,
	burnTicks: number,
	burnAge: number,
	burnFraction: number,
	-- Ticks left on the 5 HP/s regeneration granted by reabsorbing goo.
	regenBoost: number,
}

local Embers = Weapons.Embers
local Ice, Water = Weapons.Ice, Weapons.Water
local CombatState = {}
local function magazine(form: Relics.FormId)
	return if form == "Tempest" then Weapons.Tempest elseif form == "Gale" then Weapons.Gale
		elseif form == "Geode" then Weapons.Geode else nil
end

function CombatState.new(form: Relics.FormId): State
	local mag = magazine(form)
	return {
		click = false, motion = 0, hookX = 0, hookY = 0, rooted = 0, hit = 0,
		clip = if mag then mag.Clip elseif form == "Ice" then Ice.Clip elseif form == "Water" then Water.Clip else 0,
		refill = 0,
		freeze = 0,
		recovery = 0,
		charge = 0,
		surge = 0,
		shield = 0,
		slow = 0,
		regenClock = 0,
		unhurt = 0,
		link = 0,
		pressed = false,
		empty = false,
		hp = Relics.Forms[form].maxHealth,
		energy = if form == "Bloom" then Weapons.Bloom.Capacity else Embers.Energy,
		flame = 0,
		burst = 0,
		lance = 0,
		reload = 0,
		slot = 1,
		burn = 0,
		burnTicks = 0,
		burnAge = 0,
		burnFraction = 0,
		regenBoost = 0,
	}
end

-- Both simulation and reconciliation use this state machine. Primary and
-- secondary cooldowns are independent. Only the server chooses a stream target.
function CombatState.stepWeapons(state: State, form: Relics.FormId, input: Controls.Input, aimX: number?, aimY: number?): Attack?
	state.shield = math.max(0, state.shield - 1)
	state.slow = math.max(0, state.slow - 1)
	state.hit = math.max(0, state.hit - 1)
	state.rooted = math.max(0, state.rooted - 1)
	if form == "Base" then return nil end
	local click = input.primary and (not state.click or input.slot ~= state.slot)
	state.click = input.primary
	local alt = input.alt and not state.pressed
	state.pressed = input.alt
	state.slot = input.slot
	local recovering = state.flame > 0
	state.flame = math.max(0, state.flame - 1)
	state.burst = math.max(0, state.burst - 1)
	local cooling = state.lance > 0
	if form ~= "Magma" then state.lance = math.max(0, state.lance - 1) end

	local mag = magazine(form)
	if mag then
		if not recovering and state.clip < mag.Clip then
			state.reload = math.max(0, state.reload - 1)
			if state.reload == 0 then
				state.clip += 1
				if state.clip < mag.Clip then state.reload = mag.Reload end
			end
		end
		if form == "Gale" and alt then return "Pop" end
		if input.slot == 2 and state.lance == 0 and (click or (form == "Gale" and input.primary)) then
			state.lance = mag.Cooldown
			return if form == "Tempest" then "Bolt" elseif form == "Gale" then "Burst" else "Spire"
		end
		if input.slot == 1 and input.primary and state.flame == 0 and state.clip > 0 then
			state.clip -= 1
			state.flame, state.reload = mag.Delay, mag.Reload
			return if form == "Tempest" then "Shock" elseif form == "Gale" then "Bubble" else "Crystal"
		end
		return nil
	elseif form == "Bloom" then
		local rules = Weapons.Bloom
		if state.energy < rules.Capacity then
			state.refill += 1
			if state.refill >= rules.SeedInterval then
				state.refill, state.energy = 0, state.energy + 1
			end
		end
		-- The lash resolves at full extension, even after a tap or slot change.
		if state.flame == rules.Delay - rules.Windup - rules.Extend then
			return "Vine"
		end
		if alt then
			local cost = if input.slot == 1 then rules.ThornCost else rules.LilyCost
			if state.energy < cost then return nil end
			state.energy -= cost
			return if input.slot == 1 then "Thorn" else "Lily"
		elseif input.slot == 2 and click and state.lance == 0 then
			state.lance = rules.Cooldown
			return "Roots"
		elseif input.slot == 1 and input.primary and state.flame == 0 and state.motion == 0 and aimX and aimY then
			state.flame = rules.Delay
			state.hookX, state.hookY = aimX, aimY
		end
		return nil
	end

	if form == "Magma" then
		if not input.primary or input.slot ~= 1 then state.empty = false end
		if state.refill > 0 then
			state.refill -= 1
		else
			state.energy = math.min(Embers.Energy, math.round((state.energy + Embers.Regen) * 10) / 10)
		end
		if input.primary and input.slot == 1 and state.flame == 0 and not state.empty then
			if state.energy < Embers.FlameCost then
				state.energy, state.empty, state.flame = 0, true, Embers.EmptyDelay
				return nil
			end
			state.energy = math.round((state.energy - Embers.FlameCost) * 10) / 10
			state.empty = state.energy == 0
			state.flame = if state.empty then Embers.EmptyDelay else Embers.FlameInterval
			state.refill = Embers.RefillDelay
			return "Flame"
		end
		return nil
	end

	local ice = form == "Ice"
	local secondary = if ice then Ice else Water
	if not cooling and state.clip < secondary.Clip then
		state.reload = math.max(0, state.reload - 1)
		if state.reload == 0 then
			state.clip = if ice then state.clip + 1 else secondary.Clip
			if state.clip < secondary.Clip then state.reload = secondary.Reload end
		end
	end
	if ice then
		state.energy = math.min(Ice.Capacity, state.energy + Ice.Regen)
		local maxHp = Relics.Forms.Ice.maxHealth
		if state.freeze == 0 or state.hp >= maxHp then
			state.recovery = math.max(0, state.recovery - 1)
		end
		if alt and state.freeze > 0 then
			state.freeze, state.recovery = 0, Ice.Recovery * 2
			return nil
		elseif alt and state.slot == 1 and state.recovery == 0 then
			state.freeze = Ice.Freeze
			if state.hp < maxHp then state.recovery = Ice.Recovery end
		end
		if state.freeze > 0 then
			if state.hp < maxHp then state.recovery = Ice.Recovery end
			state.hp = math.min(maxHp, state.hp + Ice.Heal / Ice.Freeze)
			state.freeze -= 1
			return nil
		end
		if input.primary and state.slot == 1 and state.flame == 0 and state.energy >= Ice.Cost then
			state.energy -= Ice.Cost
			state.flame = Ice.Interval
			return "Shard"
		end
	else
		state.regenClock = (state.regenClock + 1) % Water.RegenInterval
		state.unhurt = math.min(10 * Water.RegenInterval, state.unhurt + 1)
		if state.regenClock == 0 then
			local gain = if state.unhurt < 7 * Water.RegenInterval then 3 else 4
			state.hp = math.min(Relics.Forms.Water.maxHealth, state.hp + gain)
		end
		if state.surge > 0 then
			state.surge -= 1
			state.charge = Water.Charge * state.surge / Water.Surge
			state.shield = Water.Grace
		end
		if state.slot == 1 and (input.primary or (input.alt and state.link ~= 0 and (state.charge >= Water.Charge or state.surge > 0))) then
			return "Stream"
		end
		state.link, state.draining = 0, nil
	end
	if input.primary and state.slot == 2 and state.clip > 0 and state.lance == 0 then
		state.clip -= 1
		state.lance, state.reload = secondary.Delay, secondary.Reload
		return if ice then "Hail" else "Drop"
	end
	return nil
end

function CombatState.isFlame(kit: State, form: Relics.FormId): boolean
	return form == "Magma" and kit.motion > 0
end

-- Drive the rig from accepted attack timers, including the shot between snapshots.
-- Follow the replicated cooldowns, including repeated releases under held input.
function CombatState.castPulse(kit: State, form: Relics.FormId): number
	local mag = magazine(form)
	if mag then
		local elapsed = math.min(mag.Delay-kit.flame, mag.Cooldown-kit.lance)
		return math.clamp(1-elapsed/11,0,1)
	elseif form == "Ice" and kit.freeze == 0 then
		return math.max(kit.flame/Ice.Interval, 1-(Ice.Delay-kit.lance)/10)
	elseif form == "Water" then
		return kit.lance/Water.Delay
	elseif form == "Bloom" then
		local rules = Weapons.Bloom
		local age = rules.Delay-kit.flame
		return math.max(0, 1-math.abs(age-rules.Windup)/rules.Extend, 1-(rules.Cooldown-kit.lance)/12)
	elseif form == "Magma" and not kit.empty and kit.motion == 0 then
		return if kit.flame > 0 then 1 else 0
	end
	return 0
end

function CombatState.firing(kit: State, form: Relics.FormId): boolean
	local mag = magazine(form)
	if mag then return kit.flame > mag.Delay - 10 or kit.lance > mag.Cooldown - 10 end
	if form == "Bloom" then
		local rules = Weapons.Bloom
		return kit.motion > 0 or kit.flame > rules.Delay - rules.Windup - rules.Extend - rules.Retract
	end
	if form == "Magma" then
		return (kit.flame > 0 and kit.flame <= Embers.FlameInterval and kit.refill > 0
			and kit.refill <= Embers.RefillDelay and not kit.empty) or kit.motion > 0
	elseif form == "Water" then
		return kit.lance > 0
	elseif form == "Ice" then
		return kit.freeze == 0 and (kit.flame > 0 or kit.lance > Ice.Delay - 8)
	end
	return false
end

-- Burn intensity is HP per second. Duration stacks separately and Magma
-- sheds fire much faster. Fractional damage is accumulated only on the server.
function CombatState.ignite(state: State, intensity: number, duration: number?, magma: boolean?)
	if state.shield > 0 then return end
	state.burnAge = 0
	state.burn = math.min(Embers.BurnLimit, state.burn + intensity)
	state.burnTicks = math.min(if magma then Embers.MagmaDuration else Embers.BurnDuration,
		state.burnTicks + (duration or Embers.FlameBurn))
end

function CombatState.extinguish(state: State)
	state.burn, state.burnTicks, state.burnAge, state.burnFraction = 0, 0, 0, 0
end

function CombatState.stepAfterburn(state: State): number
	if state.burn == 0 then return 0 end
	state.burnFraction += state.burn / Config.TickRate
	local damage = math.floor(state.burnFraction + 1e-8)
	state.burnFraction -= damage
	state.burnTicks -= 1
	if state.burnAge >= Embers.BurnDelay then
		local remaining = Embers.BurnDelay + Embers.BurnDecay - state.burnAge
		state.burn *= (remaining - 1) / remaining
	end
	state.burnAge += 1
	if state.burnTicks <= 0 or state.burn <= 0 then CombatState.extinguish(state) end
	return damage
end

local Devolution = Weapons.Devolution

-- Reabsorbed goo heals at 5 HP/s for three seconds in any form.
function CombatState.stepRegen(state: State, maxHealth: number)
	if state.regenBoost > 0 then
		state.regenBoost -= 1
		state.hp = math.min(maxHealth, state.hp + Devolution.ReabsorbRegenPerTick)
	end
end

return CombatState
