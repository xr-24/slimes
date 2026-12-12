--!strict

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Weapons = require("@game/ReplicatedStorage/Shared/Config/WeaponRegistry")
local Types = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local State = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Devolution = require("@game/ReplicatedStorage/Shared/Sim/DevolutionRules")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local ProjectileSim = require("@game/ReplicatedStorage/Shared/Sim/ProjectileSim")
local Collision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")
local Controls = require("@game/ReplicatedStorage/Shared/Sim/ControlInput")
local DummyController = require("./TestDummyController")

local Embers = Weapons.Embers
local dt = Config.FixedDt
local Combat = {}

type Projectile = {
	view: Types.ProjectileView,
	owner: number,
	vx: number,
	vy: number,
	age: number,
	life: number,
	damageScale: number,
	grounded: boolean,
}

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

local function inCone(actor: Types.Actor, x: number, y: number, nx: number, ny: number, tx: number, ty: number): boolean
	local dx, dy = tx - x, ty - y
	local distance = math.sqrt(dx * dx + dy * dy)
	return distance <= Embers.BurstRange
		and dx * nx + dy * ny >= distance * Embers.BurstConeDot
		and ProjectileSim.worldHit(actor.state.team, x, y, dx, dy, 0) == nil
end

function Combat.new(actors: { [number]: Types.Actor })
	local projectiles: { Projectile } = {}
	local effects: { { expires: number, view: Types.Effect } } = {}
	local nextId = 0
	local tick = 0
	local random = Random.new(4099)

	local function emit(kind: Types.EffectKind, team: Collision.Team, x: number, y: number, value: number)
		nextId += 1
		table.insert(effects, { expires = tick + 9, view = {
			id = nextId, kind = kind, team = team, x = x, y = y, value = value,
		} })
	end

	local function launch(
		actor: Types.Actor, kind: Types.ProjectileKind, x: number, y: number, vx: number, vy: number, life: number
	)
		nextId += 1
		table.insert(projectiles, {
			view = { id = nextId, kind = kind, team = actor.state.team, x = x, y = y },
			owner = actor.userId, vx = vx, vy = vy, age = 0, life = life, damageScale = 1, grounded = false,
		})
	end

	local function damage(actor: Types.Actor, amount: number)
		local x, y = center(actor)
		local previousBase = actor.state.devolved
		local dealt, reset = Devolution.damage(actor, amount)
		emit("Damage", actor.state.team, x, y, dealt)
		if reset then
			emit("Devolve", actor.state.team, x, y, 0)
			if not previousBase then
				local mx, my = center(actor)
				launch(actor, "Mote", mx, my, -105, -143, 460)
				launch(actor, "Mote", mx, my, 32, -168, 460)
				launch(actor, "Mote", mx, my, 126, -117, 460)
			end
		end
	end

	local function burst(actor: Types.Actor, x: number, y: number, nx: number, ny: number)
		emit("Burst", actor.state.team, x, y, math.atan2(ny, nx))
		for _, target in actors do
			if target ~= actor then
				local tx, ty = center(target)
				if inCone(actor, x, y, nx, ny, tx, ty) then
					if target.state.team == actor.state.team then
						if target.combat.burn > 0 then
							State.extinguish(target.combat)
							emit("Extinguish", target.state.team, tx, ty, 0)
						end
					elseif target.kind ~= "Turret" then
						local body = table.clone(target.state)
						body.vx = nx * Embers.BurstImpulse
						body.vy = ny * Embers.BurstImpulse - Embers.BurstLift
						body.grounded, body.groundedOneWay = false, nil
						body.movementState, body.knockbackTicks = "Airblast", Embers.BurstLockTicks
						target.state = body
					end
				end
			end
		end
		for _, projectile in projectiles do
			local view = projectile.view
			if view.kind ~= "Mote" and view.team ~= actor.state.team and inCone(actor, x, y, nx, ny, view.x, view.y) then
				local speed = math.sqrt(projectile.vx ^ 2 + projectile.vy ^ 2)
				projectile.vx, projectile.vy = nx * speed, ny * speed
				projectile.owner, view.team = actor.userId, actor.state.team
				projectile.damageScale = Embers.ReflectionDamageScale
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
		elseif attack == "Lance" then
			launch(actor, "Lance", x, y, nx * Embers.LanceSpeed, ny * Embers.LanceSpeed, 116)
		else
			local spread = math.rad(Embers.FlameSpreadDegrees) * random:NextNumber(-0.5, 0.5)
			local angle = math.atan2(ny, nx) + spread
			local speed = random:NextNumber(Embers.FlameMinSpeed, Embers.FlameMaxSpeed)
			local movementSpeed = math.sqrt(actor.state.vx ^ 2 + actor.state.vy ^ 2)
			local reach = if actor.state.grounded then 1 else math.clamp(1 + (movementSpeed - 115) / 280, 1, 1.5)
			launch(actor, "Flame", x, y, math.cos(angle) * speed * reach, math.sin(angle) * speed * reach, Embers.FlameLife)
		end
	end

	local function moveMote(projectile: Projectile): boolean
		local view = projectile.view
		local owner = actors[projectile.owner]
		if not owner or not owner.state.devolved then
			return false
		end
		if not projectile.grounded then
			projectile.vy += 470 * dt
			local box = AABB.fromEdges(view.x - 2, view.y - 2, view.x + 2, view.y + 2)
			local move = Collision.move(Arena, view.team, box, projectile.vx * dt, projectile.vy * dt, false, nil)
			view.x += move.dx
			view.y += move.dy
			if move.hitWall then
				projectile.vx *= -0.6
			end
			if move.ground or move.hitCeiling then
				projectile.grounded = move.ground ~= nil and math.abs(projectile.vy) < 47
				projectile.vy *= -0.43
				projectile.vx *= 0.62
			end
		end
		if view.y >= Arena.height then
			return false
		end
		if projectile.grounded and projectile.age >= Weapons.Devolution.MotePickupTicks
			and AABB.overlaps(PlayerState.bounds(owner.state), AABB.fromEdges(view.x - 5, view.y - 5, view.x + 5, view.y + 5))
		then
			Devolution.pickUpMote(owner)
			emit("Mote", view.team, view.x, view.y, Weapons.Devolution.MoteHeal)
			return false
		end
		return true
	end

	local function moveAttack(projectile: Projectile): boolean
		local view = projectile.view
		if view.kind == "Flame" then
			projectile.vx *= Embers.FlameDrag
			projectile.vy *= Embers.FlameDrag
		elseif view.kind == "Lance" then
			projectile.vy += Embers.LanceGravity * dt
		end
		local x, y, dx, dy = view.x, view.y, projectile.vx * dt, projectile.vy * dt
		local radius = if view.kind == "Orb" then 4 else 2
		local wall = ProjectileSim.worldHit(view.team, x, y, dx, dy, radius)
		local earliest = wall or math.huge
		local victim: Types.Actor? = nil
		for _, actor in actors do
			local isTrainingOrb = view.kind == "Orb" and projectile.damageScale == 1
			if actor.userId ~= projectile.owner and actor.state.team ~= view.team
				and (not isTrainingOrb or actor.kind == "Player")
			then
				local hit = ProjectileSim.hitTime(PlayerState.bounds(actor.state), x, y, dx, dy, radius)
				if hit and (hit < earliest or (hit == earliest and victim ~= nil and actor.userId < victim.userId)) then
					victim, earliest = actor, hit
				end
			end
		end
		if victim then
			local burning = victim.combat.burn > 0
			local amount = if view.kind == "Flame" then Embers.FlameDamage
				elseif view.kind == "Lance" then (if burning then Embers.LanceBurningDamage else Embers.LanceDamage)
				else Weapons.Turret.Damage
			damage(victim, amount * projectile.damageScale)
			if view.kind ~= "Orb" and not victim.state.devolved then
				State.ignite(victim.combat, if view.kind == "Flame" then 1 else 2)
			end
			return false
		end
		if wall then
			return false
		end
		view.x, view.y = x + dx, y + dy
		return view.y < Arena.height
	end

	local function step(now: number, inputs: { [number]: Controls.Input })
		tick = now
		for _, actor in actors do
			if actor.state.devolved then
				if Devolution.step(actor) then
					local x, y = center(actor)
					emit("Reform", actor.state.team, x, y, 0)
				end
			else
				local burn = State.stepAfterburn(actor.combat)
				if burn > 0 and actor.kind ~= "BurningAlly" then
					damage(actor, burn)
				end
			end
		end
		for _, actor in actors do
			local input = inputs[actor.userId]
			if input then
				local attack = State.stepWeapons(actor.combat, actor.state.formId == "Embers" and not actor.state.devolved, input)
				if attack then
					fire(actor, attack)
				end
			end
			local dummyAction = DummyController.action(actor, tick)
			if dummyAction == "Fire" then
				local x, y = center(actor)
				launch(actor, "Orb", x, y, -Weapons.Turret.Speed, 0, 280)
			elseif dummyAction == "Ignite" then
				State.ignite(actor.combat, 2)
			end
		end

		-- Process in launch order. Damage can add motes during this pass.
		local count = #projectiles
		local write = 1
		for read = 1, count do
			local projectile = projectiles[read]
			projectile.age += 1
			if projectile.age < projectile.life
				and (if projectile.view.kind == "Mote" then moveMote(projectile) else moveAttack(projectile))
			then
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
		while effects[1] and effects[1].expires <= tick do
			table.remove(effects, 1)
		end
	end

	local function snapshot(): ({ Types.ProjectileView }, { Types.Effect })
		local shots, feedback = {}, {}
		for index, projectile in projectiles do
			shots[index] = projectile.view
		end
		for index, effect in effects do
			feedback[index] = effect.view
		end
		return shots, feedback
	end

	return { step = step, snapshot = snapshot }
end

return Combat
