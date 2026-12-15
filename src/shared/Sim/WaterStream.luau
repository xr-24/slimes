--!strict

-- Server-authoritative target lock. Only the selected actor ID travels over the wire.
local Types = require("./CombatTypes")
local Player = require("./PlayerState")
local Projectile = require("./ProjectileSim")
local Relics = require("../Config/RelicRegistry")
local Rules = require("../Config/WeaponRegistry").Water
local Combat = require("./CombatState")
local Arena = require("../Levels/SandboxArenaLevel")
local Collision = require("./WorldCollision")
local Movement = require("./ArenaMovement")
local Stream = {}

local function hostile(source: Types.Actor, target: Types.Actor): boolean
	return Collision.isHostile(Arena.mode,source.userId,source.state.team,target.userId,target.state.team)
end

local function focus(actor: Types.Actor): number
	local bounds = Player.bounds(actor.state)
	return actor.state.y - math.min(8, (bounds.bottom - bounds.top) * 0.25)
end

local function valid(source: Types.Actor, target: Types.Actor): boolean
	local a,b = source.state,target.state
	if source == target or b.devolved or target.kind=="Turret" then return false end
	if hostile(source,target) and (Movement.sheltered(b) or Combat.isFlame(target.combat,b.formId)
		or target.combat.shield>0) then return false end
	local dx, dy = b.x - a.x, b.y - a.y
	if dx * dx + dy * dy > Rules.Range ^ 2 then return false end
	local function clear(y: number, ty: number): boolean
		return Projectile.worldHit(a.team, a.x, y, dx, ty - y, 0) == nil
	end
	local ay, by = focus(source), focus(target)
	return clear(a.y, b.y) or clear(ay, by) or clear(ay, b.y) or clear(a.y, by)
end

local function acquire(source: Types.Actor, actors: { [number]: Types.Actor }): Types.Actor?
	local x, y = source.state.x, focus(source)
	local dx, dy = source.aimX - x, source.aimY - y
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 0.001 then return nil end
	dx, dy = dx * Rules.Range / length, dy * Rules.Range / length
	local best: Types.Actor? = nil
	local score = -1
	for _, target in actors do
		local b = target.state
		if target == source then continue end
		local bounds = Player.bounds(b)
		if not Projectile.hitTime(bounds, x, y, dx, dy, Rules.AimRadius)
			and not Projectile.hitTime(bounds, x, source.state.y, dx, y + dy - source.state.y, Rules.AimRadius) then
			continue
		end
		local cursor = math.sqrt((b.x - source.aimX)^2 + (b.y - source.aimY)^2)
		local rank = if cursor <= Rules.CursorRange then 3 - cursor / Rules.CursorRange
			else 1 - math.sqrt((b.x - x)^2 + (b.y - source.state.y)^2) / Rules.Range
		if (rank > score or (rank == score and best and target.userId < best.userId)) and valid(source, target) then
			score, best = rank, target
		end
	end
	return best
end

function Stream.step(source: Types.Actor, actors: { [number]: Types.Actor }, primary: boolean, alt: boolean,
	damage: (Types.Actor, number, number?, string?) -> number)
	local kit = source.combat
	kit.draining = nil
	local target: Types.Actor? = if kit.link ~= 0 then actors[kit.link] else nil
	if not target or not valid(source, target) then
		target = if primary then acquire(source, actors) else nil
	end
	if not target then
		kit.link = 0
		return
	end
	kit.link = target.userId
	if hostile(source,target) then
		if not primary then
			kit.link=0
			return
		end
		kit.draining = true
		local dealt = damage(target, Rules.Drain, source.userId, "Stream")
		kit.hp = math.min(Relics.Forms.Water.maxHealth,kit.hp+dealt*Rules.LifeSteal)
		return
	end
	local patient = target.combat
	local cap = Relics.Forms[target.state.formId].maxHealth
	patient.hp = math.min(cap, patient.hp + Rules.Heal * (if patient.hp < cap / 2 then 1 else 0.5))
	if patient.burn > 0 then
		patient.burnTicks -= 1
		if patient.burnTicks <= 0 then Combat.extinguish(patient) end
	end
	if kit.surge == 0 then
		kit.charge = math.min(Rules.Charge, kit.charge + (if patient.hp < cap then Rules.HurtGain else Rules.HealthyGain))
		if alt and kit.charge >= Rules.Charge then kit.surge = Rules.Surge end
	end
	if kit.surge > 0 then
		kit.shield, patient.shield = Rules.Grace, Rules.Grace
		Combat.extinguish(kit)
		Combat.extinguish(patient)
	end
end

return Stream
