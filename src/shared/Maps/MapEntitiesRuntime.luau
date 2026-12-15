--!strict

local AABB = require("../Math/AABB")
local Config = require("../Config/SimulationConfig")
local Relics = require("../Config/RelicRegistry")
local MapTypes = require("./MapTypes")
local MapLogicRuntime = require("./MapLogicRuntime")
local CombatState = require("../Sim/CombatState")
local CombatTypes = require("../Sim/CombatTypes")
local Collision = require("../Sim/WorldCollision")
local ProjectileSim = require("../Sim/ProjectileSim")
local Arena = require("../Levels/SandboxArenaLevel")

export type EntityCallbacks = {
	onKill: (actor: CombatTypes.Actor, source: string, attackerId: number?) -> (),
	onDamage: (actor: CombatTypes.Actor, amount: number, source: string) -> (),
}

type PlatformState = {
	def: MapTypes.SggEntity,
	collider: Collision.Collider,
	baseBounds: AABB.Bounds,
	dxOffset: number,
	dyOffset: number,
	targetX: number,
	targetY: number,
	forward: boolean,
	lastMoveX: number,
	lastMoveY: number,
}

type HealthPackState = {
	def: MapTypes.SggEntity,
	cooldown: number,
}

type DamageableState = {
	def: MapTypes.SggEntity,
	collider: Collision.Collider?,
	info: MapLogicRuntime.DamageableInfo,
	maxHp: number,
}

type ZiplineRide = {
	entityId: string,
	t: number,
	dir: number,
}

local MapEntitiesRuntime = {}

function MapEntitiesRuntime.new(sgg: MapTypes.SggMapData?, dynamicCollidersOut: { Collision.Collider })
	local platforms: { PlatformState } = {}
	local healthPacks: { HealthPackState } = {}
	local damageables: { [string]: DamageableState } = {}
	local exitsByTag: { [string]: AABB.Bounds } = {}
	local jumpCooldown: { [number]: number } = {}
	local teleportCooldown: { [number]: number } = {}
	local cabinetCooldown: { [number]: number } = {}
	local zipCooldown: { [number]: number } = {}
	local activeZip: { [number]: ZiplineRide } = {}

	local function rebuildDynamic()
		table.clear(dynamicCollidersOut)
		for _, p in platforms do
			if Arena.activeEntities[p.def.id] ~= false then
				table.insert(dynamicCollidersOut, p.collider)
			end
		end
		for _, dmg in damageables do
			if dmg.collider and not dmg.info.destroyed and Arena.activeEntities[dmg.def.id] ~= false then
				table.insert(dynamicCollidersOut, dmg.collider)
			end
		end
	end

	local function reset()
		table.clear(platforms)
		table.clear(healthPacks)
		table.clear(damageables)
		table.clear(exitsByTag)
		table.clear(jumpCooldown)
		table.clear(teleportCooldown)
		table.clear(cabinetCooldown)
		table.clear(zipCooldown)
		table.clear(activeZip)
		table.clear(dynamicCollidersOut)
		if not sgg then
			return
		end

		for _, e in sgg.entities do
			if e.kind == "MovingPlatform" then
				local col: Collision.ExtendedCollider = {
					id = "dyn-" .. e.id,
					bounds = e.bounds,
					kind = "OneWay",
					entityId = e.id,
					startActive = e.startActive,
				}
				table.insert(platforms, {
					def = e,
					collider = col,
					baseBounds = e.bounds,
					dxOffset = 0,
					dyOffset = 0,
					targetX = e.leftOffset or 0,
					targetY = -(e.topOffset or 60),
					forward = true,
					lastMoveX = 0,
					lastMoveY = 0,
				})
			elseif e.kind == "HealthPack" then
				table.insert(healthPacks, { def = e, cooldown = 0 })
			elseif e.kind == "TeleportExit" then
				local key = string.lower(e.tag or e.id)
				exitsByTag[key] = e.bounds
				exitsByTag[string.lower(e.id)] = e.bounds
			elseif e.kind == "Damageable" then
				local maxHp = e.health or 100
				local col: Collision.ExtendedCollider? = if e.blockPlayers
					then {
						id = "dmg-" .. e.id,
						bounds = e.bounds,
						kind = "Solid",
						entityId = e.id,
						startActive = e.startActive,
					}
					else nil
				damageables[e.id] = {
					def = e,
					collider = col,
					maxHp = maxHp,
					info = {
						hp = maxHp,
						maxHp = maxHp,
						destroyed = false,
						lastDamageTick = -999999,
						lastHealTick = -999999,
						lastDamageTeam = nil,
					},
				}
			end
		end
		rebuildDynamic()
	end

	reset()

	local function isActive(id: string): boolean
		return Arena.activeEntities[id] ~= false
	end

	local function teamMatches(actor: CombatTypes.Actor, filter: string?): boolean
		if Arena.mode == "FFA" then
			return true
		end
		local f = string.lower(filter or "all")
		if f == "" or f == "all" or f == "any" or f == "neutral" then
			return true
		end
		return string.lower(actor.state.team) == f
	end

	-- Advance moving platforms before player step so riders move with them cleanly.
	local function stepPlatforms(actors: { [number]: CombatTypes.Actor })
		if #platforms == 0 and next(damageables) == nil then
			return
		end
		local dt = Config.FixedDt
		for _, p in platforms do
			p.lastMoveX = 0
			p.lastMoveY = 0
			if not isActive(p.def.id) then
				continue
			end
			local speedPerSec = (if p.forward then (p.def.upspeed or 3) else (p.def.downspeed or 3)) * Config.SourceTicksPerSecond
			local goalX = if p.forward then p.targetX else 0
			local goalY = if p.forward then p.targetY else 0
			local dx = goalX - p.dxOffset
			local dy = goalY - p.dyOffset
			local dist = math.sqrt(dx * dx + dy * dy)
			local stepDist = speedPerSec * dt
			local moveX, moveY = 0, 0
			if dist <= stepDist or dist <= 1e-4 then
				moveX, moveY = dx, dy
				p.dxOffset, p.dyOffset = goalX, goalY
				p.forward = not p.forward
			else
				moveX, moveY = dx / dist * stepDist, dy / dist * stepDist
				p.dxOffset += moveX
				p.dyOffset += moveY
			end
			p.lastMoveX, p.lastMoveY = moveX, moveY

			-- Carry riders standing on the platform before updating bounds
			for _, actor in actors do
				local s = actor.state
				if s.grounded and s.groundedOneWay == p.collider.id then
					s.x = math.clamp(s.x + moveX, 8, Arena.width - 8)
					s.y += moveY
				end
			end

			local b = p.baseBounds
			local nextCol: Collision.ExtendedCollider = {
				id = p.collider.id,
				bounds = AABB.fromEdges(b.left + p.dxOffset, b.top + p.dyOffset, b.right + p.dxOffset, b.bottom + p.dyOffset),
				kind = p.collider.kind,
				entityId = p.def.id,
				startActive = p.def.startActive,
			}
			p.collider = nextCol
		end
		rebuildDynamic()
	end

	local function actorBox(actor: CombatTypes.Actor): AABB.Bounds
		local s = actor.state
		local formBounds = Relics.Forms[s.formId].bounds
		return AABB.at(formBounds, s.x, s.y, s.scale)
	end

	local function stepEntities(
		tick: number,
		actors: { [number]: CombatTypes.Actor },
		logic: MapLogicRuntime.Runtime?,
		callbacks: EntityCallbacks
	)
		if not sgg then
			return
		end
		for id, cd in jumpCooldown do
			jumpCooldown[id] = if cd > 1 then cd - 1 else nil
		end
		for id, cd in teleportCooldown do
			teleportCooldown[id] = if cd > 1 then cd - 1 else nil
		end
		for id, cd in cabinetCooldown do
			cabinetCooldown[id] = if cd > 1 then cd - 1 else nil
		end
		for id, cd in zipCooldown do
			zipCooldown[id] = if cd > 1 then cd - 1 else nil
		end
		for _, hpPack in healthPacks do
			if hpPack.cooldown > 0 then
				hpPack.cooldown -= 1
			end
		end

		for _, e in sgg.entities do
			if not isActive(e.id) then
				continue
			end
			local kind = e.kind
			if kind == "Killbox" then
				for _, actor in actors do
					if not actor.state.devolved and AABB.overlaps(actorBox(actor), e.bounds) then
						callbacks.onKill(actor, "Hazard", nil)
					end
				end
			elseif kind == "Firebox" then
				for _, actor in actors do
					if not actor.state.devolved and not CombatState.isFlame(actor.combat, actor.state.formId)
						and actor.combat.shield <= 0 and AABB.overlaps(actorBox(actor), e.bounds)
					then
						CombatState.ignite(actor.combat, 1.5, 180, actor.state.formId == "Magma")
						callbacks.onDamage(actor, 30 * Config.FixedDt, "Firebox")
					end
				end
			elseif kind == "MedCabinet" then
				for id, actor in actors do
					if not actor.state.devolved and not cabinetCooldown[id] and teamMatches(actor, e.team)
						and AABB.overlaps(actorBox(actor), e.bounds)
					then
						local maxHp = Relics.Forms[actor.state.formId].maxHealth
						if actor.combat.hp < maxHp or actor.combat.burn > 0 then
							actor.combat.hp = math.min(maxHp, actor.combat.hp + 25)
							CombatState.extinguish(actor.combat)
							cabinetCooldown[id] = 30
						end
					end
				end
			elseif kind == "HealthPack" then
				for _, hpPack in healthPacks do
					if hpPack.def == e and hpPack.cooldown == 0 then
						for _, actor in actors do
							if not actor.state.devolved and AABB.overlaps(actorBox(actor), e.bounds) then
								local maxHp = Relics.Forms[actor.state.formId].maxHealth
								if actor.combat.hp < maxHp or actor.combat.burn > 0 then
									local amount = math.ceil(maxHp * (e.value or 0.4))
									actor.combat.hp = math.min(maxHp, actor.combat.hp + amount)
									CombatState.extinguish(actor.combat)
									hpPack.cooldown = math.max(60, math.round((e.speed or 10) * Config.TickRate))
									break
								end
							end
						end
					end
				end
			elseif kind == "JumpPad" then
				for id, actor in actors do
					if not actor.state.devolved and not jumpCooldown[id] and AABB.overlaps(actorBox(actor), e.bounds) then
						actor.state.vx = if (e.vx or 0) ~= 0 then (e.vx :: number) else actor.state.vx
						actor.state.vy = e.vy or -440
						actor.state.grounded = false
						actor.state.groundedOneWay = nil
						actor.state.airJumpsRemaining = Relics.Forms[actor.state.formId].maxAirJumps
						jumpCooldown[id] = 15
					end
				end
			elseif kind == "Teleport" then
				local exitBounds = exitsByTag[string.lower(e.targetTag or "")]
				if exitBounds then
					local destX = (exitBounds.left + exitBounds.right) * 0.5
					local destY = exitBounds.bottom - 24
					for id, actor in actors do
						if not actor.state.devolved and not teleportCooldown[id] and teamMatches(actor, e.team)
							and AABB.overlaps(actorBox(actor), e.bounds)
						then
							actor.state.x = destX
							actor.state.y = destY
							actor.state.grounded = false
							actor.state.groundedOneWay = nil
							teleportCooldown[id] = 30
						end
					end
				end
			elseif kind == "Zipline" then
				local sx, sy = e.bounds.left, e.bounds.top
				local ex, ey = e.endX or sx, e.endY or sy
				local zdx, zdy = ex - sx, ey - sy
				local zlen = math.max(1, math.sqrt(zdx * zdx + zdy * zdy))
				for id, actor in actors do
					local ride = activeZip[id]
					if ride and ride.entityId == e.id then
						if actor.state.devolved or actor.state.dropHeld or (actor.state.jumpHeld and ride.t > 0.08) then
							activeZip[id] = nil
							zipCooldown[id] = 20
							if actor.state.jumpHeld then
								actor.state.vy = -260
							end
						else
							local speed = e.speed or 240
							ride.t += (speed * Config.FixedDt / zlen) * ride.dir
							if ride.t <= 0 or ride.t >= 1 then
								ride.t = math.clamp(ride.t, 0, 1)
								actor.state.x = sx + zdx * ride.t
								actor.state.y = sy + zdy * ride.t
								activeZip[id] = nil
								zipCooldown[id] = 20
							else
								actor.state.x = sx + zdx * ride.t
								actor.state.y = sy + zdy * ride.t
								actor.state.vx = (zdx / zlen) * speed * ride.dir
								actor.state.vy = (zdy / zlen) * speed * ride.dir
								actor.state.grounded = false
							end
						end
					elseif not ride and not zipCooldown[id] and not actor.state.devolved and actor.state.jumpHeld then
						local proj = math.clamp(((actor.state.x - sx) * zdx + (actor.state.y - sy) * zdy) / (zlen * zlen), 0, 1)
						local px, py = sx + zdx * proj, sy + zdy * proj
						local distSq = (actor.state.x - px) ^ 2 + (actor.state.y - py) ^ 2
						if distSq <= 24 ^ 2 then
							local dir = if actor.aimX >= actor.state.x then (if zdx >= 0 then 1 else -1) else (if zdx >= 0 then -1 else 1)
							activeZip[id] = { entityId = e.id, t = proj, dir = dir }
						end
					end
				end
			end
		end

		-- Damaging SGG lasers
		for _, l in sgg.lights do
			if l.kind == "laser" and l.damage then
				local lState = if logic then logic.getLightState(l.id) else nil
				local isOn = if lState then lState.on else l.startOn
				if not isOn then
					continue
				end
				local baseAngle = if lState then lState.angle else math.rad(l.direction)
				local beams = math.max(1, math.floor(l.beams))
				local halfFan = math.rad(l.fanSpread) * 0.5
				for bi = 1, beams do
					local offset = if beams == 1 then 0 else (-halfFan + (2 * halfFan) * (bi - 1) / (beams - 1))
					local ang = baseAngle + offset
					local dx = math.cos(ang) * l.radius
					local dy = math.sin(ang) * l.radius
					local wallT = ProjectileSim.worldHit("Red", l.x, l.y, dx, dy, 0) or 1
					local hitT = wallT
					local bdx, bdy = dx * hitT, dy * hitT
					for _, actor in actors do
						if actor.state.devolved or actor.combat.shield > 0 then
							continue
						end
						if not teamMatches(actor, l.damageTeam) then
							continue
						end
						local t = ProjectileSim.hitTime(actorBox(actor), l.x, l.y, bdx, bdy, math.max(1, l.width * 0.5))
						if t then
							callbacks.onDamage(actor, l.damagePerSecond * Config.FixedDt, "Laser")
							if l.burn then
								CombatState.ignite(actor.combat, 1.2, 150, actor.state.formId == "Magma")
							end
						end
					end
				end
			end
		end
	end

	local function interceptShot(
		_team: Collision.Team,
		x: number,
		y: number,
		dx: number,
		dy: number,
		before: number
	): (string?, number)
		local bestId: string? = nil
		local bestT = before
		for id, dmg in damageables do
			if not dmg.info.destroyed and isActive(id) then
				local t = ProjectileSim.hitTime(dmg.def.bounds, x, y, dx, dy, 1)
				if t and t < bestT then
					bestId, bestT = id, t
				end
			end
		end
		return bestId, bestT
	end

	local function hurtDamageable(entityId: string, amount: number, tick: number, attackerTeam: Collision.Team?)
		local dmg = damageables[entityId]
		if not dmg or dmg.info.destroyed then
			return
		end
		dmg.info.hp = math.max(0, dmg.info.hp - amount)
		dmg.info.lastDamageTick = tick
		dmg.info.lastDamageTeam = attackerTeam
		if dmg.info.hp <= 0 then
			dmg.info.destroyed = true
			rebuildDynamic()
		end
	end

	return {
		reset = reset,
		stepPlatforms = stepPlatforms,
		stepEntities = stepEntities,
		interceptShot = interceptShot,
		hurtDamageable = hurtDamageable,
		getDamageable = function(id: string): MapLogicRuntime.DamageableInfo?
			local dmg = damageables[id]
			return if dmg then dmg.info else nil
		end,
	}
end

export type Runtime = typeof(MapEntitiesRuntime.new(nil, {}))

return MapEntitiesRuntime
