--!strict

local ArenaMovement = require("./ArenaMovement")
local CombatState = require("./CombatState")
local Types = require("./CombatTypes")
local Relics = require("../Config/RelicRegistry")
local Rules = require("../Config/WeaponRegistry").Devolution
local GooChunks = require("../Void/GooChunks")
local VoidRules = require("../Void/VoidRules")

local Devolution = {}
local baseHealth = Relics.Forms.Base.maxHealth

-- Combat damage. A lethal hit forces a crawl at 1 HP and quarter scale instead of a death.
-- Devolved crawlers take 80% reduced damage. Another lethal hit resets to 1 HP and quarter scale.
function Devolution.damage(actor: Types.Actor, amount: number): (number, boolean)
	local damageScale = if actor.state.devolved
		then Rules.DevolvedDamageScale
		elseif actor.state.split then Rules.SplitDamageScale
		else 1
	local damage = amount * damageScale
	actor.combat.hp -= damage
	if actor.combat.hp > 0 then
		return damage, false
	end

	local base = ArenaMovement.resize(actor.state, "Base", Rules.InitialScale)
	if not base then
		base = table.clone(actor.state)
		base.formId = "Base"
		base.scale = Rules.InitialScale
	end
	assert(base, "Failed to construct Base state during devolution")
	base.devolved = true
	base.core = actor.equipped
	base.pose, base.poseBlend, base.split = "Melt", VoidRules.MaxPoseBlend, false
	base.movementState = "None"
	base.knockbackTicks = 0
	base.airJumpsRemaining = Relics.Forms.Base.maxAirJumps
	actor.state = base
	actor.combat = CombatState.new("Base")
	actor.combat.hp = 1
	actor.goo.suppress = true
	return damage, true
end

-- Reabsorbing one of your own goo chunks.
function Devolution.reabsorb(actor: Types.Actor)
	local maxHealth = Relics.Forms[actor.state.formId].maxHealth
	actor.combat.hp = math.min(maxHealth, actor.combat.hp + Rules.GooHeal)
	actor.combat.regenBoost = Rules.ReabsorbRegenTicks
end

function Devolution.step(actor: Types.Actor): boolean
	if not actor.state.devolved then
		return false
	end
	local combat = actor.combat
	combat.hp = math.min(baseHealth, combat.hp + Rules.RegenPerTick)

	if combat.hp >= baseHealth then
		local reformed = ArenaMovement.resize(actor.state, actor.equipped, 1)
		if reformed then
			reformed.devolved, reformed.split = false, false
			reformed.pose, reformed.poseBlend = "Normal", 0
			reformed.core = nil
			reformed.movementScale = 1
			reformed.airJumpsRemaining = Relics.Forms[actor.equipped].maxAirJumps
			actor.state = reformed
			actor.combat = CombatState.new(actor.equipped)
			actor.goo.suppress = true
			return true
		end
	end

	actor.state = ArenaMovement.resize(actor.state, "Base", VoidRules.recoveryScale(combat.hp, baseHealth)) or actor.state
	return false
end

function Devolution.newGoo(actor: Types.Actor)
	actor.goo = GooChunks.new(actor.combat.hp)
end

return Devolution
