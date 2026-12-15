--!strict

local AABB = require("../Math/AABB")
local Rng = require("../Math/Rng")
local Arena = require("../Levels/SandboxArenaLevel")
local Config = require("../Config/SimulationConfig")
local Weapons = require("../Config/WeaponRegistry")
local Types = require("../Sim/CombatTypes")
local State = require("../Sim/CombatState")
local Devolution = require("../Sim/DevolutionRules")
local PlayerState = require("../Sim/PlayerState")
local ProjectileSim = require("../Sim/ProjectileSim")
local Collision = require("../Sim/WorldCollision")
local Controls = require("../Sim/ControlInput")
local Relics = require("../Config/RelicRegistry")
local GooChunks = require("../Void/GooChunks")
local VoidHitbox = require("../Void/VoidHitbox")
local VoidField = require("../Void/VoidField")
local Stream = require("../Sim/WaterStream")
local Fields = require("../Sim/FieldAbilities")

local Embers, Gale, Geode = Weapons.Embers, Weapons.Gale, Weapons.Geode
local dt = Config.FixedDt
local Combat = {}

export type CombatEvent = {
	kind: "Devolve" | "Reform",
	victimId: number,
	attackerId: number?,
	source: string,
}

export type WorldBridge = {
	intercept: ((Collision.Team, number, number, number, number, number) -> (string?, number))?,
	hurt: ((string, number, Collision.Team?) -> ())?,
}

type Projectile = {
	view: Types.ProjectileView,
	owner: number,
	vx: number,
	vy: number,
	age: number,
	life: number,
	damageScale: number,
	distance: number,
}

type Silhouette = { tick: number, grid: VoidField.Grid, params: VoidHitbox.Params }

local function center(actor: Types.Actor): (number, number)
	local bounds = PlayerState.bounds(actor.state)
	return (bounds.left + bounds.right) * 0.5, (bounds.top + bounds.bottom) * 0.5
end

local function direction(actor: Types.Actor, x: number, y: number): (number, number)
	local dx, dy = actor.aimX - x, actor.aimY - y
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 0.01 then
		return (if actor.state.team == "Red" then 1 else -1), 0
	end
	return dx / length, dy / length
end

local function inBlast(
	actor: Types.Actor, x: number, y: number, nx: number, ny: number,
	tx: number, ty: number, projectile: boolean
): boolean
	local dx, dy = tx - x, ty - y
	local along = dx * nx + dy * ny - Gale.BurstOrigin
	local across = dy * nx - dx * ny
	local ax = along - math.clamp(along, if projectile then -25 else 8, Gale.BurstRight)
	local ay = across - math.clamp(across, -13, Gale.BurstBottom)
	local radius = if projectile then 5 else 25
	return ax * ax + ay * ay <= radius * radius and ProjectileSim.worldHit(actor.state.team, x, y, dx, dy, 0) == nil
end

function Combat.new(
	actors: { [number]: Types.Actor },
	onCombatEvent: ((CombatEvent) -> ())?,
	seed: number?,
	worldBridge: WorldBridge?
)
	local projectiles: { Projectile } = {}
	local effects: { { expires: number, view: Types.Effect } } = {}
	local lastPulse: {[number]: {[number]: number}} = {}
	local lastHitBy: { [number]: { attackerId: number?, source: string, tick: number } } = {}
	local nextId = 0
	local tick = 0
	local random = Rng.new(seed or 4099)
	local silhouettes: { [number]: Silhouette } = {}

	local function emit(kind: Types.EffectKind, team: Collision.Team, x: number, y: number, value: number)
		nextId += 1
		table.insert(effects, {
			expires = tick + 9,
			view = {
				id = nextId,
				kind = kind,
				team = team,
				x = x,
				y = y,
				value = value,
			},
		})
	end

	local function launch(
		actor: Types.Actor, kind: Types.ProjectileKind, x: number, y: number, vx: number, vy: number, life: number
	)
		nextId += 1
		table.insert(projectiles, {
			view = { id = nextId, kind = kind, team = actor.state.team, x = x, y = y },
			owner = actor.userId,
			vx = vx,
			vy = vy,
			age = 0,
			life = life,
			damageScale = 1,
			distance = 0,
		})
	end

	local function damageWithCredit(actor: Types.Actor, amount: number, attackerId: number?, source: string?): number
		if Arena.hill and AABB.contains(Arena.spawnRooms[actor.state.team], actor.state.x, actor.state.y) then
			return 0
		end
		if State.isFlame(actor.combat, actor.state.formId) or actor.combat.shield > 0 then
			return 0
		end
		if attackerId then
			lastHitBy[actor.userId] = { attackerId = attackerId, source = source or "Attack", tick = tick }
		end
		actor.combat.unhurt, actor.combat.hit = 0, 9
		local x, y = center(actor)
		local deathX, deathY = actor.state.x, actor.state.y
		local previousBase = actor.state.devolved
		local before = actor.combat.hp
		local dealt, reset = Devolution.damage(actor, amount)
		local code = table.find(Types.Hits,source or "")
		if code and amount > 0 then
			-- Group simultaneous pellets and sustained jets into readable pulses.
			local pulses = lastPulse[actor.userId] or {}
			lastPulse[actor.userId] = pulses
			if reset or tick >= (pulses[code] or 0) then
				emit("Damage",actor.state.team,x,y,code)
				pulses[code] = tick+7
			end
		end
		if reset then
			emit("Devolve", actor.state.team, x, y, 0)
			if not previousBase then
				actor.goo.core = actor.equipped
				GooChunks.spawnDevolution(actor.goo, deathX, deathY)
			end
			if onCombatEvent then
				local credit = lastHitBy[actor.userId]
				local killer = if attackerId then attackerId elseif credit and tick - credit.tick <= 300 then credit.attackerId else nil
				local cause = source or (if credit and tick - credit.tick <= 300 then credit.source else "Combat")
				onCombatEvent({
					kind = "Devolve",
					victimId = actor.userId,
					attackerId = killer,
					source = cause,
				})
			end
		end
		return math.min(before,dealt)
	end

	local function damage(actor: Types.Actor, amount: number, owner: number?, source: string?)
		damageWithCredit(actor, amount, owner, source)
	end

	local field = Fields.new(actors, damage, emit, function(a, x, y, vx, vy)
		launch(a, "Seed", x, y, vx, vy, 60)
	end, function()
		nextId += 1
		return nextId
	end)

	local function silhouette(actor: Types.Actor): Silhouette
		local cached = silhouettes[actor.userId]
		if cached and cached.tick == tick then
			return cached
		end
		local state = actor.state
		local params: VoidHitbox.Params = {
			time = tick / Config.TickRate,
			vx = state.vx,
			vy = state.vy,
			grounded = state.grounded,
			facingLeft = actor.aimX < state.x,
			pose = state.pose,
			poseBlend = state.poseBlend,
			reabsorb = math.clamp(actor.goo.reabsorbTicks / GooChunks.ReabsorbTicks, 0, 1),
		}
		local entry = cached or { tick = -1, grid = VoidHitbox.newGrid(), params = params }
		entry.tick, entry.params = tick, params
		VoidHitbox.evaluate(params, entry.grid)
		silhouettes[actor.userId] = entry
		return entry
	end

	local function hitTime(actor: Types.Actor, x: number, y: number, dx: number, dy: number, radius: number): number?
		local state = actor.state
		if state.formId ~= "Base" then
			return ProjectileSim.hitTime(PlayerState.bounds(state), x, y, dx, dy, radius)
		end
		local left, top, right, bottom = VoidHitbox.broadPhase(
			{
				time = 0,
				vx = 0,
				vy = 0,
				grounded = state.grounded,
				facingLeft = false,
				pose = state.pose,
				poseBlend = state.poseBlend,
				reabsorb = 0,
			},
			state.x,
			state.y,
			state.scale
		)
		if not ProjectileSim.hitTime({ left = left, top = top, right = right, bottom = bottom }, x, y, dx, dy, radius) then
			return nil
		end
		local body = silhouette(actor)
		return VoidHitbox.segmentHit(body.params, body.grid, state.x, state.y, state.scale, x, y, dx, dy, radius)
	end

	local function burst(actor: Types.Actor, x: number, y: number, nx: number, ny: number)
		emit("Burst", actor.state.team, x, y, math.atan2(ny, nx))
		field.cast(actor, "Burst", x, y, nx, ny)
		for _, target in actors do
			if target ~= actor and not State.isFlame(target.combat, target.state.formId) then
				local tx, ty = center(target)
				if inBlast(actor, x, y, nx, ny, tx, ty, false) then
					if not Collision.isHostile(Arena.mode, actor.userId, actor.state.team, target.userId, target.state.team) then
						if target.combat.burn > 0 then
							State.extinguish(target.combat)
							emit("Extinguish", target.state.team, tx, ty, 0)
						end
					else
						damageWithCredit(target, Gale.BurstDamage, actor.userId, "Burst")
						if target.kind == "Turret" or target.state.devolved then
							continue
						end
						local body = table.clone(target.state)
						local impulse = Gale.BurstImpulse * math.max(0, 1 - math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2) / Gale.BurstRange)
						body.vx += nx * impulse
						body.vy += ny * impulse - Gale.BurstLift
						body.grounded, body.groundedOneWay = false, nil
						body.movementState, body.knockbackTicks = "Airblast", Gale.BurstLockTicks
						target.state = body
					end
				end
			end
		end
		for _, projectile in projectiles do
			local view = projectile.view
			if Collision.isHostile(Arena.mode, actor.userId, actor.state.team, projectile.owner, view.team)
				and (view.kind == "Orb" or view.kind == "Crystal")
				and inBlast(actor, x, y, nx, ny, view.x, view.y, true)
			then
				local speed = math.sqrt(projectile.vx ^ 2 + projectile.vy ^ 2)
				projectile.vx, projectile.vy = nx * speed, ny * speed
				projectile.owner, view.team = actor.userId, actor.state.team
				projectile.damageScale = Gale.ReflectionDamageScale
				if view.kind == "Orb" then
					projectile.life = math.max(projectile.life, projectile.age + 170)
				end
				emit("Reflect", view.team, view.x, view.y, 0)
			end
		end
	end

	local function fire(actor: Types.Actor, attack: State.Attack)
		local x, y = center(actor)
		local nx, ny = direction(actor, x, y)
		if attack == "Burst" then
			burst(actor, x, y, nx, ny)
		elseif attack == "Crystal" then
			launch(actor, "Crystal", x, y, nx * Geode.Speed, ny * Geode.Speed, 400)
		elseif attack == "Flame" then
			local vx, vy = actor.state.vx, actor.state.vy
			local run = Relics.Forms.Magma.runPower * Config.BaseControlFactor / (Config.BaseFrictionFactor - 1) * Config.SourceTicksPerSecond
			local baseline = math.sqrt(run ^ 2 + (Relics.Forms.Magma.jumpStrength * Config.SourceTicksPerSecond) ^ 2)
			local reach = if actor.state.grounded then 1 else math.clamp(1 + (math.sqrt(vx ^ 2 + vy ^ 2) / baseline - 1) * 0.5, 1, 1.5)
			local spread = random:NextNumber(0, Embers.FlameSpreadBase) ^ 1.8 * (1 - vx / run)
			local angle = math.atan2(ny, nx) + math.rad(if random:NextNumber() < 0.5 then spread else -spread)
			local speed = random:NextNumber(Embers.FlameMinSpeed, Embers.FlameMaxSpeed) * reach
			local sx = math.cos(angle) * speed
			launch(actor, "Flame", x, y, sx + (if sx * vx > 0 then vx else 0), math.sin(angle) * speed, Embers.FlameLife)
		elseif attack == "Shard" or attack == "Hail" or attack == "Drop" then
			local spec = if attack == "Shard" then Weapons.Shots.Shard elseif attack == "Hail" then Weapons.Shots.Hail else Weapons.Shots.Drop
			for _ = 1, spec.Count do
				local angle = math.atan2(ny, nx) + math.rad(random:NextNumber(-spec.Spread, spec.Spread))
				local speed = random:NextNumber(spec.Min, spec.Max)
				local vx = math.cos(angle) * speed
				if vx * actor.state.vx > 0 then
					vx += actor.state.vx
				end
				launch(actor, attack :: Types.ProjectileKind, x, y, vx, math.sin(angle) * speed, spec.Life)
			end
		else
			field.cast(actor, attack, x, y, nx, ny)
		end
	end

	local function moveAttack(projectile: Projectile): boolean
		local view = projectile.view
		local kind = view.kind
		local spec = if kind == "Shard" then Weapons.Shots.Shard elseif kind == "Hail" then Weapons.Shots.Hail
			elseif kind == "Drop" then Weapons.Shots.Drop else nil
		local x, y, dx, dy = view.x, view.y, projectile.vx * dt, projectile.vy * dt
		if projectile.age == 1 and (kind == "Flame" or kind == "Shard") then
			local reach = if kind == "Flame" then 35 else 14
			local factor = 1 + reach / math.max(0.001, math.sqrt(dx * dx + dy * dy))
			dx, dy = dx * factor, dy * factor
		end
		view.angle, view.age = math.atan2(dy, dx), projectile.age
		local gravity = if spec then spec.Gravity elseif kind == "Flame" then Embers.FlameGravity else 0
		if projectile.age % 2 == 0 then
			projectile.vy += gravity * dt * 2
		end
		if kind == "Crystal" then
			local travel = math.sqrt(dx * dx + dy * dy)
			local remaining = Geode.Range - projectile.distance
			if remaining <= 0 then
				return false
			end
			local fraction = math.min(1, remaining / travel)
			dx, dy = dx * fraction, dy * fraction
			projectile.distance += travel * fraction
		end
		local radius = if view.kind == "Orb" then 4 else 2
		local wall = ProjectileSim.worldHit(view.team, x, y, dx, dy, radius)
		local earliest = wall or math.huge
		local victim: Types.Actor? = nil
		for _, actor in actors do
			local isTrainingOrb = view.kind == "Orb" and projectile.damageScale == 1
			if Collision.isHostile(Arena.mode, projectile.owner, view.team, actor.userId, actor.state.team)
				and not State.isFlame(actor.combat, actor.state.formId)
				and (kind ~= "Seed" or not actor.state.devolved)
				and (not isTrainingOrb or actor.kind == "Player")
			then
				local hit = hitTime(actor, x, y, dx, dy, radius)
				if hit and (hit < earliest or (hit == earliest and victim ~= nil and actor.userId < victim.userId)) then
					victim, earliest = actor, hit
				end
			end
		end
		local object, contact = field.intercept(view.team, x, y, dx, dy, earliest, projectile.owner)
		if object then
			earliest, victim = contact, nil
		end
		local worldObjId: string? = nil
		if worldBridge and worldBridge.intercept then
			local wid, wt = worldBridge.intercept(view.team, x, y, dx, dy, earliest)
			if wid then
				worldObjId, earliest, victim, object = wid, wt, nil, nil
			end
		end
		local amount = if spec then spec.Damage elseif kind == "Flame" then Embers.FlameDamage
			elseif kind == "Seed" then Weapons.Bloom.SeedDamage
			elseif kind == "Crystal" then Geode.Direct else Weapons.Turret.Damage
		if victim or wall or object or worldObjId then
			local px, py = x + dx * earliest, y + dy * earliest
			if worldObjId then
				if worldBridge and worldBridge.hurt then
					worldBridge.hurt(worldObjId, amount * projectile.damageScale, view.team)
				end
			elseif object then
				field.hurt(object, amount * projectile.damageScale)
			end
			if kind == "Crystal" then
				local force = if projectile.age < 40 then 240 elseif projectile.age < 60 then 150 else 0
				field.explode(view.team, projectile.owner, px, py, "Fracture", victim, force)
				return false
			elseif kind ~= "Orb" then
				emit(
					if kind == "Drop" then "Splash" elseif kind == "Seed" then "Wilt" elseif spec then "Shatter" else "Steam",
					view.team,
					px,
					py,
					math.atan2(dy, dx)
				)
			end
			if object or worldObjId then
				return false
			end
		end
		if victim then
			if victim.combat.shield > 0 then
				return false
			end
			damageWithCredit(victim, amount * projectile.damageScale, projectile.owner, kind)
			if spec and not victim.state.devolved and victim.kind ~= "Turret" then
				if kind == "Shard" then
					victim.combat.slow = 12
				end
				local len = math.max(0.001, math.sqrt(dx * dx + dy * dy))
				victim.state.vx += spec.Push * dx / len
				victim.state.vy += spec.Push * dy / len * 0.5
			elseif kind == "Flame" and not victim.state.devolved then
				local falloff = 0.35 + 0.65 * math.clamp(projectile.age / Embers.FlameLife, 0, 1)
				local intensity = 1.35 * falloff * (if victim.combat.burn > 7 then 0.5 else 1)
				State.ignite(victim.combat, intensity, Embers.FlameBurn, victim.state.formId == "Magma")
				lastHitBy[victim.userId] = { attackerId = projectile.owner, source = "Afterburn", tick = tick }
			end
			return false
		end
		if wall then
			return false
		end
		view.x, view.y = x + dx, y + dy
		return view.y < Arena.height
	end

	local function stepGoo(actor: Types.Actor)
		local state = actor.state
		actor.goo.core = actor.equipped
		local pickups = GooChunks.sourceTick(
			actor.goo,
			Arena,
			state.x,
			state.y,
			true,
			actor.combat.hp,
			state.devolved,
			actor.aimX < state.x,
			Arena.height + 32
		)
		for _ = 1, pickups do
			Devolution.reabsorb(actor)
		end
	end

	local function step(now: number, inputs: { [number]: Controls.Input })
		tick = now
		for _, actor in actors do
			State.stepRegen(actor.combat, Relics.Forms[actor.state.formId].maxHealth)
			if actor.state.devolved then
				if Devolution.step(actor) then
					local x, y = center(actor)
					emit("Reform", actor.state.team, x, y, 0)
					local cb = onCombatEvent
					if cb then
						cb({ kind = "Reform", victimId = actor.userId, attackerId = nil, source = "Reform" })
					end
				end
			else
				local burn = State.stepAfterburn(actor.combat)
				if burn > 0 then
					damageWithCredit(actor, burn, nil, "Afterburn")
				end
			end
		end
		field.step()
		for _, actor in actors do
			local input = inputs[actor.userId]
			if input then
				local attack = State.stepWeapons(actor.combat, actor.state.formId, input, actor.aimX, actor.aimY)
				if attack == "Stream" then
					Stream.step(actor, actors, input.primary, input.alt, damageWithCredit)
				elseif attack then
					fire(actor, attack)
				end
			end
			if not input then
				actor.combat.shield = math.max(0, actor.combat.shield - 1)
				actor.combat.hit = math.max(0, actor.combat.hit - 1)
				actor.combat.rooted = math.max(0, actor.combat.rooted - 1)
				actor.combat.slow = math.max(0, actor.combat.slow - 1)
			end
		end

		local count = #projectiles
		local write = 1
		for read = 1, count do
			local projectile = projectiles[read]
			projectile.age += 1
			if moveAttack(projectile) and projectile.age < projectile.life then
				projectiles[write] = projectile
				write += 1
			end
		end
		local total = #projectiles
		for read = count + 1, total do
			projectiles[write] = projectiles[read]
			write += 1
		end
		for index = total, write, -1 do
			projectiles[index] = nil
		end
		if tick % 2 == 0 then
			for _, actor in actors do
				stepGoo(actor)
			end
		end
		for id in silhouettes do
			if not actors[id] then
				silhouettes[id] = nil
			end
		end
		for id in lastPulse do
			if not actors[id] then lastPulse[id] = nil end
		end
		for id in lastHitBy do
			if not actors[id] then
				lastHitBy[id] = nil
			end
		end
		while effects[1] and effects[1].expires <= tick do
			table.remove(effects, 1)
		end
	end

	local function snapshot(): ({ Types.ProjectileView }, { Types.Effect }, { Types.GooView })
		local shots: { Types.ProjectileView } = {}
		local feedback: { Types.Effect } = {}
		local goo: { Types.GooView } = {}
		for index, projectile in projectiles do
			shots[index] = projectile.view
		end
		field.snapshot(shots)
		for index, effect in effects do
			feedback[index] = effect.view
		end
		for id, actor in actors do
			for _, chunk in actor.goo.chunks do
				table.insert(goo, {
					owner = id,
					team = actor.state.team,
					x = chunk.x,
					y = chunk.y,
					vx = chunk.vx,
					vy = chunk.vy,
					tier = chunk.tier,
					grounded = chunk.grounded,
					seek = if chunk.seeking then chunk.facing else 0,
					sequence = chunk.sequence, core = chunk.core,
				})
			end
		end
		return shots, feedback, goo
	end

	local function dropRemains(actor: Types.Actor, x: number, y: number)
		actor.goo.core = actor.equipped
		GooChunks.spawnDevolution(actor.goo, x, y)
	end

	local function clear()
		table.clear(projectiles)
		table.clear(effects)
		table.clear(silhouettes)
		table.clear(lastHitBy)
		table.clear(lastPulse)
		field.clear()
	end

	local function damageExternal(actor: Types.Actor, amount: number, source: string, attackerId: number?)
		damageWithCredit(actor, amount, attackerId, source)
	end

	return {
		step = step,
		snapshot = snapshot,
		dropRemains = dropRemains,
		damageExternal = damageExternal,
		clear = clear,
	}
end

return Combat
