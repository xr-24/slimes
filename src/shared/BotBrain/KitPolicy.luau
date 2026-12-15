--!strict

local Relics = require("../Config/RelicRegistry")
local Weapons = require("../Config/WeaponRegistry")
local Types = require("../Sim/CombatTypes")
local ProjectileSim = require("../Sim/ProjectileSim")
local Hill = require("../Sim/HillMatch")
local Rng = require("../Math/Rng")
local Arena = require("../Levels/SandboxArenaLevel")

export type CombatIntent = {
	slot: number,
	primary: boolean,
	alt: boolean,
	aimX: number,
	aimY: number,
	idealDist: number,
	retreat: boolean,
}

local KitPolicy = {}

local function hasLos(actor: Types.Actor, tx: number, ty: number): boolean
	local sx, sy = actor.state.x, actor.state.y
	return ProjectileSim.worldHit(actor.state.team, sx, sy, tx - sx, ty - sy, 0) == nil
end

local function leadAim(sx: number, sy: number, target: Types.Actor, speedPxPerSec: number): (number, number)
	local tx, ty = target.state.x, target.state.y + 4
	local dist = math.sqrt((tx - sx) ^ 2 + (ty - sy) ^ 2)
	local t = math.clamp(dist / math.max(100, speedPxPerSec), 0, 0.65)
	return tx + target.state.vx * t * 0.75, ty + target.state.vy * t * 0.35
end

function KitPolicy.pickBestCore(
	member: Hill.Member?,
	allies: { Types.Actor },
	rng: Rng.Generator
): Relics.FormId
	local owned: { Relics.FormId } = {}
	for _, form in Relics.Selectable do
		if form ~= "Base" and (not member or Hill.owns(member.mask, form)) then
			table.insert(owned, form)
		end
	end
	if #owned == 0 then
		return "Magma"
	end
	-- FFA has no missing team roles. Prefer the least represented owned
	-- form in the lobby, breaking ties with this bot's seeded generator.
	if Arena.mode == "FFA" then
		local counts: {[string]: number} = {}
		for _, actor in allies do
			counts[actor.equipped] = (counts[actor.equipped] or 0) + 1
		end
		local best, count, ties = owned[1], math.huge, 0
		for _, f in owned do
			local n = counts[f] or 0
			if n < count then
				best, count, ties = f, n, 1
			elseif n == count then
				ties += 1
				if rng:NextInteger(1,ties)==1 then best=f end
			end
		end
		return best
	end
	local hasSupport, hasOffense, hasDefense = false, false, false
	for _, ally in allies do
		local f = ally.equipped
		if f == "Water" then
			hasSupport = true
		elseif f == "Magma" or f == "Tempest" or f == "Geode" then
			hasOffense = true
		elseif f == "Ice" or f == "Gale" or f == "Bloom" then
			hasDefense = true
		end
	end
	if not hasOffense then
		for _, f in owned do
			if f == "Magma" or f == "Tempest" or f == "Geode" then
				return f
			end
		end
	elseif not hasDefense then
		for _, f in owned do
			if f == "Ice" or f == "Gale" or f == "Bloom" then
				return f
			end
		end
	elseif not hasSupport and table.find(owned, "Water" :: Relics.FormId) and rng:NextNumber() < 0.45 then
		return "Water"
	end
	return owned[rng:NextInteger(1, #owned)]
end

function KitPolicy.evaluate(
	selfActor: Types.Actor,
	enemy: Types.Actor?,
	ally: Types.Actor?,
	hillView: Hill.View?,
	tick: number,
	rng: Rng.Generator
): CombatIntent
	local s = selfActor.state
	local c = selfActor.combat
	local form = s.formId
	local sx, sy = s.x, s.y
	local aimX, aimY = sx + (if s.team == "Red" then 120 else -120), sy
	local slot, primary, alt = 1, false, false
	local idealDist = 140
	local retreat = false

	if s.devolved or form == "Base" then
		return {
			slot = 1,
			primary = false,
			alt = false,
			aimX = aimX,
			aimY = aimY,
			idealDist = 280,
			retreat = true,
		}
	end

	local enemyDist = if enemy then math.sqrt((enemy.state.x - sx) ^ 2 + (enemy.state.y - sy) ^ 2) else math.huge
	local enemyLos = if enemy then hasLos(selfActor, enemy.state.x, enemy.state.y + 4) else false

	if form == "Water" then
		idealDist = 180
		local allyDist = if ally then math.sqrt((ally.state.x - sx) ^ 2 + (ally.state.y - sy) ^ 2) else math.huge
		local allyLos = if ally then hasLos(selfActor, ally.state.x, ally.state.y) else false
		local allyCap = if ally then Relics.Forms[ally.state.formId].maxHealth else 100
		local needHeal = ally ~= nil and allyDist <= 285 and allyLos and (ally.combat.hp < allyCap * 0.96 or c.link == ally.userId)
		if needHeal and ally then
			slot = 1
			primary = true
			aimX, aimY = ally.state.x, ally.state.y + 4
			if c.charge >= Weapons.Water.Charge and (ally.combat.hp < allyCap * 0.7 or enemyDist < 220) then
				alt = true
			end
		elseif enemy and enemyLos and enemyDist < Weapons.Water.Range and not enemy.state.devolved
			and (c.hp<85 or c.clip==0 or c.link==enemy.userId) then
			slot, primary = 1, true
			aimX, aimY = enemy.state.x, enemy.state.y
		elseif enemy and enemyLos and enemyDist < 360 then
			slot = 2
			primary = true
			aimX, aimY = leadAim(sx, sy, enemy, 255)
		elseif ally and allyDist <= 290 and allyLos then
			slot = 1
			primary = true
			aimX, aimY = ally.state.x, ally.state.y + 4
		end
		if c.hp < 45 and not ally then
			retreat = true
		end
	elseif form == "Magma" then
		idealDist = 90
		if c.hp < 35 and c.lance == 0 then
			retreat = true
		end
		if c.motion > 0 then
			slot = 2
			primary = not retreat
			if enemy then
				aimX, aimY = enemy.state.x, enemy.state.y + 6
			end
		elseif enemy then
			aimX, aimY = enemy.state.x, enemy.state.y + 6
			if enemyDist > 210 and enemyDist < 420 and c.lance == 0 and enemyLos and c.hp > 60 then
				slot = 2
				primary = true
			elseif enemyDist <= 200 and enemyLos and not c.empty then
				slot = 1
				primary = true
			end
		end
	elseif form == "Ice" then
		idealDist = 190
		if c.freeze > 0 then
			slot = 1
			if c.hp >= 180 or (enemyDist < 90 and c.hp > 90) then
				alt = true
			end
		elseif c.hp < 85 and c.recovery == 0 and enemyDist > 120 then
			slot = 1
			alt = true
		elseif enemy and enemyLos then
			aimX, aimY = leadAim(sx, sy, enemy, 375)
			if enemyDist < 220 and c.lance == 0 and c.clip > 0 then
				slot = 2
				primary = true
			elseif enemyDist < 420 and c.energy > 12 then
				slot = 1
				primary = true
			end
		end
	elseif form == "Tempest" then
		idealDist = 85
		if enemy then
			aimX, aimY = enemy.state.x, enemy.state.y + 4
			if enemyDist < 105 and enemyLos then
				slot = 1
				primary = true
			elseif c.lance == 0 and enemyDist < 420 and tick % 10 == 0 then
				slot = 2
				primary = true
			elseif enemyLos and enemyDist < 220 and c.clip > 0 then
				slot = 1
				primary = enemyDist < 125
			end
		elseif hillView and hillView.contested and c.lance == 0 and math.abs(Arena.point.left + 80 - sx) < 350 then
			slot = 2
			primary = true
			aimX, aimY = (Arena.point.left + Arena.point.right) * 0.5, Arena.point.bottom - 10
		end
	elseif form == "Gale" then
		idealDist = 165
		if enemy and enemyLos then
			aimX, aimY = leadAim(sx, sy, enemy, Weapons.Gale.Speed)
			if enemyDist < 120 and c.lance == 0 then
				slot = 2
				primary = true
			elseif enemyDist < 300 then
				slot = 1
				primary = true
				if tick % 32 == 0 and enemyDist < 180 then
					alt = true
				end
			end
		elseif tick % 45 == 0 and c.clip > 2 and rng:NextNumber() < 0.35 then
			slot = 1
			primary = true
			aimX, aimY = (Arena.point.left + Arena.point.right) * 0.5, Arena.point.bottom - 20
		end
	elseif form == "Geode" then
		idealDist = 230
		if enemy and enemyLos then
			aimX, aimY = leadAim(sx, sy, enemy, Weapons.Geode.Speed)
			if enemyDist < 200 and c.lance == 0 and enemy.state.grounded then
				slot = 2
				primary = true
				aimX, aimY = enemy.state.x, enemy.state.y + 24
			elseif enemyDist < 620 then
				slot = 1
				primary = true
			end
		elseif hillView and c.lance == 0 and math.abs((Arena.point.left + Arena.point.right) * 0.5 - sx) < 190 then
			slot = 2
			primary = true
			aimX, aimY = (Arena.point.left + Arena.point.right) * 0.5, Arena.point.bottom
		end
	elseif form == "Bloom" then
		idealDist = 115
		if enemy and enemyLos then
			aimX, aimY = enemy.state.x, enemy.state.y + 4
			if enemyDist <= 125 then
				slot = 1
				primary = true
			elseif enemyDist <= 185 and c.lance == 0 and enemy.state.grounded then
				slot = 2
				primary = true
				aimX, aimY = enemy.state.x, enemy.state.y + 24
			end
		end
		if not primary and c.energy >= Weapons.Bloom.ThornCost and tick % 50 == 0 then
			slot = 1
			alt = true
			aimX, aimY = sx + (if s.team == "Red" then 40 else -40), sy + 24
		elseif not primary and c.energy >= Weapons.Bloom.LilyCost and ally and tick % 65 == 0 then
			slot = 2
			alt = true
			aimX, aimY = sx, sy + 24
		end
	end

	return {
		slot = slot,
		primary = primary,
		alt = alt,
		aimX = aimX,
		aimY = aimY,
		idealDist = idealDist,
		retreat = retreat,
	}
end

return KitPolicy
