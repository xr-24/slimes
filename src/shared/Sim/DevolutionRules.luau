--!strict

local ArenaMovement = require("./ArenaMovement")
local CombatState = require("./CombatState")
local Types = require("./CombatTypes")
local Relics = require("../Config/RelicRegistry")
local Rules = require("../Config/WeaponRegistry").Devolution

local Devolution = {}
local baseHealth = Relics.Forms.Base.maxHealth

function Devolution.damage(actor: Types.Actor, amount: number): (number, boolean)
	local damage = amount * (if actor.state.split then Rules.SplitDamageScale else 1)
	actor.combat.hp -= damage
	if actor.combat.hp > 0 then
		return damage, false
	end

	local base = ArenaMovement.resize(actor.state, "Base", Rules.InitialScale)
	assert(base, "A smaller Base Elemental must fit inside the previous body")
	base.devolved = true
	base.split = false
	base.movementState = "None"
	base.knockbackTicks = 0
	base.airJumpsRemaining = Relics.Forms.Base.maxAirJumps
	actor.state = base
	actor.combat = CombatState.new("Base")
	actor.combat.hp = 1
	return damage, true
end

function Devolution.pickUpMote(actor: Types.Actor)
	actor.combat.hp = math.min(baseHealth, actor.combat.hp + Rules.MoteHeal)
	actor.combat.regenBoost = Rules.MoteBoostTicks
end

function Devolution.step(actor: Types.Actor): boolean
	if not actor.state.devolved then
		return false
	end
	local combat = actor.combat
	local rate = if combat.regenBoost > 0 then 2 else 1
	combat.regenBoost = math.max(0, combat.regenBoost - 1)
	combat.hp = math.min(baseHealth, combat.hp + Rules.RegenPerTick * rate)

	if combat.hp >= baseHealth then
		local reformed = ArenaMovement.resize(actor.state, actor.equipped, 1)
		if reformed then
			reformed.devolved, reformed.split = false, false
			reformed.movementScale = 1
			reformed.airJumpsRemaining = Relics.Forms[actor.equipped].maxAirJumps
			actor.state = reformed
			actor.combat = CombatState.new(actor.equipped)
			return true
		end
	end

	local frac = math.clamp((combat.hp - 1) / (baseHealth - 1), 0, 1)
	local scale = Rules.InitialScale + (1 - Rules.InitialScale) * frac ^ 0.82
	actor.state = ArenaMovement.resize(actor.state, "Base", scale) or actor.state
	return false
end

return Devolution
