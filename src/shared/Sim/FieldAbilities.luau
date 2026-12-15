--!strict

-- Server-owned persistent objects and delayed casts. Tests use the same fixed-step
-- implementation without a Roblox scene. Views travel in the existing shot stream.
local Types = require("./CombatTypes")
local Combat = require("./CombatState")
local Movement = require("./ArenaMovement")
local Player = require("./PlayerState")
local Projectile = require("./ProjectileSim")
local World = require("./WorldCollision")
local Arena = require("../Levels/SandboxArenaLevel")
local Query = require("../Levels/ArenaQuery")
local Weapons = require("../Config/WeaponRegistry")
local Forms = require("../Config/RelicRegistry").Forms
local Tempest, Gale, Geode, Bloom = Weapons.Tempest, Weapons.Gale, Weapons.Geode, Weapons.Bloom
local Field = {}
type Actor = Types.Actor
type Team = World.Team
type Node = {
	view: Types.ProjectileView, owner: Actor, kit: Combat.State, age: number,
	lastShot: number?,
	vx: number, vy: number, remaining: number, dead: boolean,
}
type Emit = (Types.EffectKind, Team, number, number, number) -> ()
type Seed = (Actor, number, number, number, number) -> ()
local sqrt, min, max, clamp = math.sqrt, math.min, math.max, math.clamp

local function dist(x: number, y: number, tx: number, ty: number): number
	return sqrt((tx-x)^2 + (ty-y)^2)
end

local function clear(team: Team, x: number, y: number, tx: number, ty: number): boolean
	return not Projectile.worldHit(team, x, y, tx-x, ty-y, 0)
end

local function nearBody(a: Actor, x: number, y: number): number
	local b = Player.bounds(a.state)
	return dist(x, y, clamp(x, b.left, b.right), clamp(y, b.top, b.bottom))
end

-- A spire needs a solid cursor sample. Roots and plants snap to the closest
-- exposed walkable top in the cursor column, within reach of the caster.
function Field.ground(a: Actor, spire: boolean): number?
	local x, y = a.aimX, a.aimY
	if x < 0 or x >= Arena.width then return nil end
	if (Arena.hill or Arena.mode == "TDM") and Arena.spawnRooms.Red.right > Arena.spawnRooms.Red.left then
		if x < Arena.spawnRooms.Red.right + 8 or x >= Arena.spawnRooms.Blue.left - 8 then return nil end
	end
	local reach = if spire then Geode.Reach else Bloom.Reach
	local surface = Query.surfaceY(Arena, x, y, Arena.height, if spire then 3 else Arena.height)
	if not surface or dist(a.state.x, a.state.y, x, surface) > reach then return nil end
	if spire and not (Query.solidAt(Arena, x, y) or math.abs(y - surface) <= 3) then return nil end
	if spire and dist(a.state.x, a.state.y, x, y) > reach then return nil end
	if Query.solidAt(Arena, x, surface - 15) then return nil end
	return surface
end

function Field.new(actors: {[number]: Actor}, damage: (Actor, number, number?, string?) -> (), emit: Emit, seed: Seed, nextId: () -> number)
	local nodes: {Node} = {}

	local function add(a: Actor, kind: Types.ProjectileKind, x: number, y: number, hp: number?): Node
		local n: Node = {
			owner = a, kit = a.combat, age = 0, lastShot = nil, dead = false, remaining = 0, vx = 0, vy = 0,
			view = { id = nextId(), kind = kind, team = a.state.team, x = x, y = y, hp = hp },
		}
		table.insert(nodes, n)
		return n
	end

	local function active(n: Node): boolean
		return not n.dead and actors[n.owner.userId] == n.owner and n.owner.combat == n.kit
	end

	local function hurt(n: Node, amount: number)
		local v = n.view
		if not v.hp or not active(n) then return end
		v.hp = max(0, v.hp - amount)
		if v.hp <= 0 then
			n.dead = true
			-- Hostile destruction safely deflates a bubble.
			local effect = if v.kind == "Bubble" then "Fizzle" elseif v.kind == "Thorn" or v.kind == "Lily" then "Uproot" else "Wilt"
			emit(effect, v.team, v.x, v.y, if v.kind == "Thorn" then 1 else 0)
		end
	end

	local function intercept(team: Team, x: number, y: number, dx: number, dy: number, before: number, ownerId: number?): (Node?, number)
		local found: Node? = nil
		for _, n in nodes do
			local v = n.view
			if active(n) and v.hp and World.isHostile(Arena.mode, ownerId or 0, team, n.owner.userId, v.team) then
				local r = if v.kind == "Bubble" then 9 else 11
				local t = Projectile.hitTime({left=v.x-r, right=v.x+r, top=v.y-r, bottom=v.y+r}, x, y, dx, dy, 1)
				if t and t < before then found, before = n, t end
			end
		end
		return found, before
	end

	local function intangible(a: Actor): boolean
		return Combat.isFlame(a.combat,a.state.formId)
	end

	-- Both players have moved before contact is checked. Resolve a single
	-- opponent even when several slimes overlap on the hill.
	local function flightImpact(a: Actor)
		local victim: Actor? = nil
		local nearest = math.huge
		for _,target in actors do
			if Movement.flameContact(a.state, target.state, a.userId, target.userId) then
				local d = dist(a.state.x,a.state.y,target.state.x,target.state.y)
				if d < nearest or (d==nearest and victim and target.userId<victim.userId) then
					victim,nearest = target,d
				end
			end
		end
		if not victim then return end
		Movement.endFlight(a.state,a.combat)
		if intangible(victim) then
			Movement.endFlight(victim.state,victim.combat)
			return
		end
		if victim.combat.shield > 0 then return end
		local rules = Weapons.Embers
		damage(victim,rules.ImpactDamage,a.userId,"Wildfire")
		if not victim.state.devolved then
			Combat.ignite(victim.combat,rules.ImpactHeat,rules.ImpactBurn,victim.state.formId=="Magma")
		end
	end

	local function explode(team: Team, owner: number, x: number, y: number, kind: Types.EffectKind, direct: Actor?, force: number?, formation: boolean?)
		local crystal, bolt = kind == "Fracture", kind == "Bolt"
		local radius = if crystal then Geode.Radius elseif bolt then Tempest.BoltRadius else Gale.Radius
		local function amount(distance: number, contact: boolean): number
			if bolt then return Tempest.BoltDamage end
			local falloff = 1 - distance / radius
			if formation then return (Geode.Direct + Geode.Splash) * falloff end
			if crystal then return Geode.Splash * falloff + (if contact then Geode.Direct else 0) end
			return Gale.Damage * (0.4 + 0.6 * falloff)
		end
		emit(kind, team, x, y, radius)
		for id, a in actors do
			local b = a.state
			if intangible(a) then continue end
			local hostile = World.isHostile(Arena.mode, owner, team, id, b.team)
			if not hostile and not (crystal and owner == id) then continue end
			local d = if a == direct then 0 else nearBody(a, x, y)
			if d >= radius or (not bolt and a ~= direct and not clear(team, x, y, b.x, b.y + 6)) then continue end
			if not bolt and a.kind ~= "Turret" then
				local dx, dy = b.x - x, b.y + 6 - y
				local speed = (force or 240) * (1 - d / radius) / max(1, sqrt(dx*dx + dy*dy))
				b.vx += dx * speed
				b.vy += dy * speed
				if b.vy < 0 then b.grounded, b.groundedOneWay = false, nil end
				b.movementState, b.knockbackTicks = "ExplosionRecovery", 14
			end
			damage(a, amount(d, a == direct),owner,if formation then "Spire" elseif crystal then "Crystal" else kind)
		end
		for _, n in nodes do
			local v = n.view
			if v.hp and World.isHostile(Arena.mode, owner, team, n.owner.userId, v.team) then
				local d = dist(x,y,v.x,v.y)
				if d < radius and (bolt or clear(team,x,y,v.x,v.y)) then hurt(n, amount(d, false)) end
			end
		end
	end

	local function pop(n: Node)
		n.dead = true
		local v = n.view
		explode(v.team, n.owner.userId, v.x, v.y, "Pop", nil)
	end

	local function cast(a: Actor, action: Combat.Attack, x: number, y: number, nx: number, ny: number)
		local team, kit = a.state.team, a.combat
		if action == "Bubble" then
			local count = 0
			for _, n in nodes do
				if active(n) and n.owner == a and n.view.kind == "Bubble" then count += 1 end
			end
			if count >= Gale.Limit then
				kit.clip += 1
				kit.flame = 0
				return
			end
			local n = add(a, "Bubble", x, y, Gale.Health)
			n.remaining = min(Gale.Reach, dist(x,y,a.aimX,a.aimY))
			n.vx, n.vy = nx * Gale.Speed, ny * Gale.Speed
		elseif action == "Pop" then
			for _, n in nodes do
				if active(n) and n.owner == a and n.view.kind == "Bubble" then pop(n) end
			end
		elseif action == "Burst" then
			for _, n in nodes do
				local v = n.view
				if not active(n) then continue end
				local dx, dy = v.x-x, v.y-y
				local along, across = dx*nx + dy*ny, dy*nx - dx*ny
				if along >= -5 and along <= 130 and math.abs(across) <= 23 and clear(team,x,y,v.x,v.y) then
					if n.owner == a and v.kind == "Bubble" then
						n.vx, n.vy, n.remaining = nx*Gale.Launch, ny*Gale.Launch, Gale.Reach * 2
					elseif World.isHostile(Arena.mode, a.userId, team, n.owner.userId, v.team) then hurt(n, Gale.BurstDamage) end
				end
			end
		elseif action == "Bolt" then
			add(a, "BoltMark", clamp(a.aimX, 0, Arena.width), clamp(a.aimY, 0, Arena.height))
		elseif action == "Vine" or action == "Shock" then
			local vine = action == "Vine"
			if vine then
				Movement.vine(a.state, kit, kit.hookX, kit.hookY)
				x, y = a.state.x, a.state.y + 6
			end
			local function reaches(tx: number, ty: number): boolean
				if vine then return Movement.vineHits(a.state, kit, tx, ty) end
				if not clear(team, x, y, tx, ty) then return false end
				local d = dist(x,y,tx,ty)
				return d <= Tempest.Reach and (tx-x)*nx + (ty-y)*ny >= d * math.cos(Tempest.HalfAngle)
			end
			local power = if vine then Bloom.Damage else Tempest.Damage
			if not vine then emit("Shock",team,x,y,math.atan2(ny,nx)) end
			for _, b in actors do
				if not intangible(b) and World.isHostile(Arena.mode, a.userId, team, b.userId, b.state.team) and reaches(b.state.x,b.state.y+6) then
					if vine then kit.motion = 0 end
					damage(b,power,a.userId,if vine then "Vine" else "Shock")
				end
			end
			for _, n in nodes do
				if World.isHostile(Arena.mode, a.userId, team, n.owner.userId, n.view.team) and n.view.hp and reaches(n.view.x,n.view.y) then hurt(n,power) end
			end
		elseif action == "Spire" or action == "Roots" or action == "Thorn" or action == "Lily" then
			local ground = Field.ground(a, action == "Spire")
			local plant = action == "Thorn" or action == "Lily"
			if not ground then
				if plant then kit.energy += if action == "Thorn" then Bloom.ThornCost else Bloom.LilyCost
				else kit.lance = 0 end
				return
			end
			for _, n in nodes do
				if n.owner == a and n.view.kind == action then n.dead = true end
			end
			if plant then
				add(a, if action == "Thorn" then "Thorn" else "Lily", a.aimX, ground - 10, Bloom.Health)
			elseif action == "Spire" then
				add(a, "Spire", a.aimX, ground - 8)
			else
				-- Check the two planting points once. A later transplant or
				-- destruction cannot change a warning already in progress.
				local mark = add(a, "RootMark", a.aimX, ground - 1)
				mark.remaining = 2 * Bloom.RootDelay
				for _, n in nodes do
					local v = n.view
					if v.kind == "Lily" and v.team == team and active(n)
						and dist(v.x, v.y + 10, a.aimX, ground) <= Bloom.HealRadius then
						mark.remaining = Bloom.RootDelay
						break
					end
				end
			end
		end
	end

	local function advance(n: Node)
		local v, a = n.view, n.owner
		local k = v.kind
		n.age += 1
		if k == "Bubble" then
			local speed = sqrt(n.vx*n.vx + n.vy*n.vy)
			local step = min(n.remaining, speed / 60)
			local dx, dy = n.vx * step / speed, n.vy * step / speed
			local wall = Projectile.worldHit(v.team,v.x,v.y,dx,dy,6)
			local fraction = wall or 1
			for _, b in actors do
				if not intangible(b) and World.isHostile(Arena.mode, a.userId, v.team, b.userId, b.state.team) then
					local hit = Projectile.hitTime(Player.bounds(b.state),v.x,v.y,dx,dy,8)
					if hit and hit <= fraction and clear(v.team, v.x,v.y,b.state.x,b.state.y+6) then
						pop(n)
						return
					end
				end
			end
			v.x, v.y = v.x + dx * fraction, v.y + dy * fraction
			n.remaining = if wall then 0 else n.remaining - step
		elseif k == "BoltMark" and n.age >= Tempest.BoltDelay then
			n.dead = true
			explode(v.team,a.userId,v.x,v.y,"Bolt",nil)
		elseif k == "Spire" then
			for _, b in actors do
				if not intangible(b) and World.isHostile(Arena.mode, a.userId, v.team, b.userId, b.state.team) and nearBody(b,v.x,v.y) <= Geode.Trigger
					and clear(v.team,v.x,v.y,b.state.x,b.state.y+6) then
					v.kind, n.age = "Fuse", 0
					break
				end
			end
		elseif k == "Fuse" and n.age >= Geode.Fuse then
			n.dead = true
			explode(v.team,a.userId,v.x,v.y,"Fracture",nil,nil,true)
		elseif k == "RootMark" then
			if n.age < n.remaining then
				-- Both durations use the same replicated warning animation.
				v.age = math.floor(n.age * Bloom.RootDelay / n.remaining)
				return
			end
			v.kind, n.age = "Roots", 0
		elseif k == "Roots" then
			if n.age > Bloom.RootLife then
				n.dead = true
				return
			end
			for _, b in actors do
				local feet = Player.bounds(b.state).bottom
				if not intangible(b) and World.isHostile(Arena.mode, a.userId, v.team, b.userId, b.state.team) and b.state.grounded and math.abs(feet-v.y) < 8
					and math.abs(b.state.x-v.x) <= Bloom.RootRadius then
					b.combat.rooted = 2
				end
			end
		elseif k == "Thorn" or k == "Lily" then
			local best: Actor? = nil
			local reach = if k == "Thorn" then Bloom.Sight else Bloom.HealRadius
			for _, b in actors do
				local ally = if Arena.mode == "FFA" then (b == a) else (b.state.team == v.team)
				if (not ally and intangible(b)) or b.state.devolved or ally ~= (k == "Lily") or (ally and b.kind == "Turret") then continue end
				local d = dist(v.x,v.y,b.state.x,b.state.y+6)
				if d > reach or not clear(v.team,v.x,v.y,b.state.x,b.state.y+6) then continue end
				if ally then
					b.combat.hp = min(Forms[b.state.formId].maxHealth, b.combat.hp + Bloom.HealRate/60)
				elseif d < reach or not best or b.userId < best.userId then
					best, reach = b, d
				end
			end
			if best then
				local angle = math.atan2(best.state.y+6-v.y,best.state.x-v.x)
				v.angle = angle
				if n.age % Bloom.Interval == 0 then
					n.lastShot = n.age
					seed(a,v.x,v.y,math.cos(angle)*Bloom.SeedSpeed,math.sin(angle)*Bloom.SeedSpeed)
				end
			end
		end
		-- Thorn uses the replicated animation clock for growth, then for
		-- recoil only after a real shot. Its firing cadence uses n.age.
		if k == "Thorn" then
			v.age = if n.lastShot then Bloom.Interval + n.age - n.lastShot else min(n.age, 15)
		else
			v.age = n.age
		end
	end

	local function step()
		for _,a in actors do
			if intangible(a) then flightImpact(a) end
		end
		for i = #nodes, 1, -1 do
			local n = nodes[i]
			if active(n) then advance(n) end
			if not active(n) then table.remove(nodes, i) end
		end
	end

	local function snapshot(shots: {Types.ProjectileView})
		for _, n in nodes do
			if active(n) then table.insert(shots, n.view) end
		end
	end
	return { clear = function() table.clear(nodes) end, cast = cast, step = step, intercept = intercept, hurt = hurt, explode = explode, snapshot = snapshot }
end

return Field
