--!strict
--!native

-- Shared presentation sim for the elemental slimes. It follows Void's renderer: world-space spring
-- globules, Verlet strands, ballistic particles and settling floor residue, stepped at a fixed 60 Hz.
-- Each element supplies a profile: its anatomy, spring tuning, aim limb and particle behaviour.

local ArenaQuery = require("../Levels/ArenaQuery")
local WorldCollision = require("../Sim/WorldCollision")

export type Element = "Magma" | "Ice" | "Water"

export type Motion = {
	x: number,
	y: number,
	simY: number,
	vx: number,
	vy: number,
	grounded: boolean,
	facingLeft: boolean,
	aimRadians: number,
	scale: number,
	health: number,
	firing: boolean, -- primary held and able to fire
	special: boolean, -- element special: Ice block, Water heal stream
	alive: boolean,
}

export type Globule = { x: number, y: number, vx: number, vy: number, ox: number, oy: number, r: number, phase: number }
export type Node = { x: number, y: number, oldX: number, oldY: number }
export type Particle = {
	x: number, y: number, vx: number, vy: number, life: number, max: number,
	kind: number, size: number, seed: number,
}
export type Residue = { gx: number, gy: number, amount: number, age: number, heat: number }

export type Profile = {
	globules: { { number } }, -- { ox, oy, radius }
	stiffness: number,
	damping: number,
	boil: number, -- high-frequency surface jitter
	slosh: number, -- low-frequency travelling wave
	strands: number, -- Verlet strands rooted on the crown
	strandLength: number,
	strandLift: number, -- upward pull per step (negative gravity for flames)
	limbLength: number,
	limbFiringReach: number,
	limbRadius: number,
	limbTipRadius: number,
	fireInterval: number, -- 60 Hz ticks between recoil kicks, 0 for a continuous stream
	recoil: number,
	landingSquash: number,
	residueLife: number,
}

local Body = {}

Body.Profiles = table.freeze({
	-- Firebug: lumpy boiling mound, flame tongues on the crown, a molten jet for a limb.
	Magma = table.freeze({
		globules = { { -7.5, 18.5, 7.6 }, { 7.5, 18.5, 7.6 }, { 0, 12.5, 8.6 }, { 1, 6.5, 6.6 }, { 2, 2.5, 4.4 } },
		stiffness = 0.24, damping = 0.74, boil = 0.9, slosh = 0.4,
		strands = 4, strandLength = 2.1, strandLift = 0.3,
		limbLength = 11, limbFiringReach = 5, limbRadius = 3.6, limbTipRadius = 2.0,
		fireInterval = 0, recoil = 0, landingSquash = 1.0, residueLife = 150,
	}),
	-- Overweight: heavy faceted mass with slow wobble and back crystals, an icicle cannon arm.
	Ice = table.freeze({
		globules = { { -9.5, 17.5, 8.6 }, { 9.5, 17.5, 8.6 }, { 0, 11, 10.2 }, { 0.5, 3.5, 7.6 }, { 1.5, -1.5, 5.0 } },
		stiffness = 0.13, damping = 0.83, boil = 0, slosh = 0.25,
		strands = 0, strandLength = 0, strandLift = 0,
		limbLength = 12, limbFiringReach = 3, limbRadius = 4.4, limbTipRadius = 2.2,
		fireInterval = 4, recoil = 2.2, landingSquash = 1.35, residueLife = 210,
	}),
	-- Healer: clean translucent dome with a travelling slosh and a smooth stream limb.
	Water = table.freeze({
		globules = { { -7.5, 18.5, 7.3 }, { 7.5, 18.5, 7.3 }, { 0, 12, 9.0 }, { 0.5, 5.5, 6.9 }, { 1, 1.5, 4.4 } },
		stiffness = 0.19, damping = 0.80, boil = 0, slosh = 1.0,
		strands = 0, strandLength = 0, strandLift = 0,
		limbLength = 10, limbFiringReach = 6, limbRadius = 3.1, limbTipRadius = 1.9,
		fireInterval = 6, recoil = 1.2, landingSquash = 1.15, residueLife = 120,
	}),
} :: { [Element]: Profile })

-- Particle kinds.
Body.Ember, Body.Drip, Body.Shard, Body.Droplet, Body.Bubble, Body.Frost = 1, 2, 3, 4, 5, 6

export type Body = {
	element: Element,
	profile: Profile,
	initialized: boolean,
	accumulator: number,
	time: number,
	simTick: number,
	airBlend: number,
	walkBlend: number,
	lean: number,
	landing: number,
	landingStrength: number,
	ascent: number,
	descent: number,
	prevX: number,
	prevY: number,
	prevVx: number,
	prevVy: number,
	prevGrounded: boolean,
	prevHealth: number,
	hurt: number,
	coreLagX: number,
	coreLagY: number,
	aimAngle: number,
	aimFacing: number,
	reach: number,
	recoil: number,
	fireBlend: number,
	specialBlend: number,
	fireTick: number,
	random: number,
	globules: { Globule },
	strands: { { Node } },
	particles: { Particle },
	residue: { [number]: Residue },
	residueCount: number,
	scale: number,
	grounded: boolean,
	floorY: number,
}

local sin, cos, abs, sqrt, max, min, clamp, floor = math.sin, math.cos, math.abs, math.sqrt, math.max, math.min, math.clamp, math.floor
local PI = math.pi
local MAX_PARTICLES = 72
local MAX_RESIDUE = 240

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end
Body.lerp = lerp

local function sign(x: number): number
	return if x > 0 then 1 elseif x < 0 then -1 else 0
end

local function wrapAngle(a: number): number
	return (a + PI) % (2 * PI) - PI
end

function Body.nextUnit(body: Body): number
	local seed = (body.random * 1664525 + 1013904223) % 4294967296
	body.random = seed
	return (seed % 65536) / 65535
end

function Body.new(element: Element): Body
	local profile = Body.Profiles[element]
	local body: Body = {
		element = element, profile = profile, initialized = false, accumulator = 0, time = 0, simTick = 0,
		airBlend = 0, walkBlend = 0, lean = 0, landing = 0, landingStrength = 0, ascent = 0, descent = 0,
		prevX = 0, prevY = 0, prevVx = 0, prevVy = 0, prevGrounded = true, prevHealth = 0, hurt = 0,
		coreLagX = 0, coreLagY = 0, aimAngle = 0, aimFacing = 1, reach = 0, recoil = 0,
		fireBlend = 0, specialBlend = 0, fireTick = 0, random = 4242,
		globules = {}, strands = {}, particles = {}, residue = {}, residueCount = 0,
		scale = 1, grounded = true, floorY = 0,
	}
	for i, spec in profile.globules do
		body.globules[i] = { x = 0, y = 0, vx = 0, vy = 0, ox = spec[1], oy = spec[2], r = spec[3], phase = i * 1.37 }
	end
	for s = 1, profile.strands do
		local nodes: { Node } = {}
		for n = 1, 5 do
			nodes[n] = { x = 0, y = 0, oldX = 0, oldY = 0 }
		end
		body.strands[s] = nodes
	end
	return body
end

function Body.addParticle(body: Body, kind: number, x: number, y: number, vx: number, vy: number, life: number, size: number)
	if #body.particles >= MAX_PARTICLES then
		table.remove(body.particles, 1)
	end
	table.insert(body.particles, {
		x = x, y = y, vx = vx, vy = vy, life = life, max = life, kind = kind, size = size,
		seed = floor(Body.nextUnit(body) * 9999),
	})
end

local function residueKey(gx: number, gy: number): number
	return (gx + 8192) * 16384 + (gy + 8192)
end
Body.residueKey = residueKey

function Body.residueAt(body: Body, gx: number, gy: number): Residue?
	return body.residue[residueKey(gx, gy)]
end

local function deposit(body: Body, worldX: number, surfaceY: number, amount: number, heat: number, spread: number?)
	local width = spread or 2
	local gx0, gy = floor(worldX * 0.5), floor((surfaceY - 1) * 0.5)
	for ox = -width, width do
		local falloff = 1 - (abs(ox) / (width + 0.6)) ^ 2
		local key = residueKey(gx0 + ox, gy)
		local cell = body.residue[key]
		if cell then
			cell.amount = min(1.6, cell.amount + amount * falloff)
			cell.heat = max(cell.heat, heat)
			cell.age = 0
		elseif body.residueCount < MAX_RESIDUE then
			body.residue[key] = { gx = gx0 + ox, gy = gy, amount = max(0.4, amount * falloff), age = 0, heat = heat }
			body.residueCount += 1
		end
	end
end
Body.deposit = deposit

local function reset(body: Body, m: Motion, clock: number)
	body.initialized = true
	body.accumulator, body.time, body.simTick = 0, clock, 0
	body.airBlend = if m.grounded then 0 else 1
	body.prevX, body.prevY, body.prevVx, body.prevVy = m.x, m.y, m.vx, m.vy
	body.prevGrounded, body.prevHealth = m.grounded, m.health
	body.aimAngle = m.aimRadians
	body.aimFacing = if m.facingLeft then -1 else 1
	table.clear(body.particles)
	local scale = max(0.25, m.scale)
	for _, g in body.globules do
		g.x, g.y, g.vx, g.vy = m.x + g.ox * body.aimFacing * scale, m.y + g.oy * scale, 0, 0
	end
	for _, strand in body.strands do
		for _, node in strand do
			node.x, node.y, node.oldX, node.oldY = m.x, m.y, m.x, m.y
		end
	end
end

local function presentationGround(world: WorldCollision.World, m: Motion, scale: number): boolean
	local tolerance = max(0.75, 1.5 * scale)
	if m.grounded then
		return m.y >= m.simY - tolerance
	end
	return m.vy > 0 and ArenaQuery.surfaceY(world, m.x, m.y + 24 * scale, tolerance, tolerance) ~= nil
end

-- Profile-specific emitters run every step.
local function emit(world: WorldCollision.World, body: Body, m: Motion, scale: number, tipX: number, tipY: number, dirX: number, dirY: number)
	local element = body.element
	local u = Body.nextUnit(body)
	local tick = body.simTick
	if element == "Magma" then
		-- Embers lift off the crown constantly and pour out of the jet while firing.
		if tick % (if body.fireBlend > 0.3 then 2 else 6) == 0 then
			local crown = body.globules[5]
			Body.addParticle(body, Body.Ember, crown.x + (u - 0.5) * 8 * scale, crown.y - 3 * scale,
				(u - 0.5) * 0.4 - m.vx * 0.002, -0.35 - u * 0.4, 26 + floor(u * 26), 1)
		end
		if body.fireBlend > 0.3 and tick % 3 == 0 then
			Body.addParticle(body, Body.Drip, tipX, tipY, dirX * 0.6 + (u - 0.5) * 0.5, dirY * 0.6 + 0.2, 60, 1)
		end
		if body.grounded and abs(m.vx) > 60 and tick % 10 == 0 then
			deposit(body, m.x - sign(m.vx) * 6 * scale, body.floorY, 0.55, 0.85, 1)
		end
	elseif element == "Ice" then
		-- Frost mist hangs off the spun-up arm; walking scuffs frost onto the floor.
		if body.fireBlend > 0.3 and tick % 3 == 0 then
			Body.addParticle(body, Body.Frost, tipX + (u - 0.5) * 6, tipY + (u - 0.5) * 6, (u - 0.5) * 0.3, -0.12, 22, 1)
		end
		if body.grounded and abs(m.vx) > 40 and tick % 12 == 0 then
			deposit(body, m.x - sign(m.vx) * 9 * scale, body.floorY, 0.6, 0, 2)
		end
	else
		-- Water: bubbles rise inside the body; the stream drips while healing.
		if tick % 14 == 0 then
			local core = body.globules[3]
			Body.addParticle(body, Body.Bubble, core.x + (u - 0.5) * 8 * scale, core.y + 4 * scale, 0, -0.22 - u * 0.12, 40, 1)
		end
		if body.specialBlend > 0.3 and tick % 4 == 0 then
			Body.addParticle(body, Body.Droplet, tipX, tipY, dirX * 0.4 + (u - 0.5) * 0.4, dirY * 0.4, 50, 1)
		end
		if body.grounded and abs(m.vx) > 60 and tick % 11 == 0 then
			deposit(body, m.x - sign(m.vx) * 6 * scale, body.floorY, 0.5, 0, 1)
		end
	end
end


local function stepParticles(world: WorldCollision.World, body: Body)
	local list = body.particles
	for i = #list, 1, -1 do
		local p = list[i]
		p.life -= 1
		local kind = p.kind
		if kind == Body.Ember then
			p.vx = p.vx * 0.97 + sin(body.time * 9 + p.seed) * 0.03
			p.vy = max(-1.2, p.vy - 0.01)
		elseif kind == Body.Bubble then
			p.vx = sin(body.time * 6 + p.seed) * 0.15
		elseif kind == Body.Frost then
			p.vx *= 0.95
		else
			p.vy = min(6, p.vy + 0.14)
			p.vx *= 0.99
		end
		local prevY = p.y
		p.x += p.vx
		p.y += p.vy
		if kind == Body.Drip or kind == Body.Droplet or kind == Body.Shard then
			local solid = ArenaQuery.firstOverlap(world, p.x - 1, p.y - 1, 2, 2)
			if solid then
				if prevY + 1 <= solid.top + 4 then
					if kind == Body.Shard then
						-- Shards skitter once, then shatter into frost.
						if p.vy > 1.6 then
							p.y, p.vy, p.vx = solid.top - 1, -p.vy * 0.35, p.vx * 0.6
							continue
						end
						deposit(body, p.x, solid.top, 0.45, 0, 0)
					else
						deposit(body, p.x, solid.top, 0.6, if kind == Body.Drip then 1 else 0, 1)
						if kind == Body.Droplet then
							for side = -1, 1, 2 do
								Body.addParticle(body, Body.Bubble, p.x + side, solid.top - 1, side * 0.5, -0.4, 6, 0)
							end
						end
					end
					table.remove(list, i)
					continue
				end
				p.vx *= -0.3
			end
		end
		if p.life <= 0 then
			table.remove(list, i)
		end
	end
end

local stale: { number } = {}
local function stepResidue(body: Body)
	if body.residueCount == 0 then
		return
	end
	table.clear(stale)
	local lifetime = body.profile.residueLife
	local cooling = if body.element == "Magma" then 0.006 else 0
	for key, cell in body.residue do
		cell.age += 1
		cell.heat = max(0, cell.heat - cooling)
		if cell.age > lifetime * 0.55 then
			cell.amount -= 0.012
		end
		if cell.amount <= 0.12 or cell.age >= lifetime then
			table.insert(stale, key)
		end
	end
	for _, key in stale do
		body.residue[key] = nil
		body.residueCount -= 1
	end
end

local function step60(world: WorldCollision.World, body: Body, m: Motion)
	body.simTick += 1
	local profile = body.profile
	local t = body.time
	local scale = max(0.25, m.scale)
	local grounded = presentationGround(world, m, scale)
	body.grounded = grounded
	body.scale = scale
	local vy = if not grounded and m.grounded then max(body.prevVy, (m.y - body.prevY) * 60) else m.vy
	local vyNorm = clamp(vy / 240, -1.25, 1.25)
	local feet = m.y + 24 * scale
	body.floorY = if grounded then (ArenaQuery.surfaceY(world, m.x, feet, 8 * scale, 8 * scale) or feet) else feet

	body.airBlend = lerp(body.airBlend, if grounded then 0 else 1, if grounded then 0.3 else 0.35)
	local air = body.airBlend
	body.ascent = air * clamp(-vyNorm * 1.3, 0, 1)
	body.descent = air * clamp(vyNorm * 1.3, 0, 1)
	local speed = clamp(abs(m.vx) / 165, 0, 1.3)
	body.walkBlend = lerp(body.walkBlend, if grounded then speed else 0, 0.2)
	body.lean = lerp(body.lean, clamp(m.vx / 165, -1.3, 1.3), 0.14)
	body.coreLagX = lerp(body.coreLagX, clamp(-m.vx * 0.012, -3, 3), 0.15)
	body.coreLagY = lerp(body.coreLagY, clamp(-vy * 0.012, -3, 3), 0.15)
	body.fireBlend = lerp(body.fireBlend, if m.firing then 1 else 0, if m.firing then 0.3 else 0.12)
	body.specialBlend = lerp(body.specialBlend, if m.special then 1 else 0, if m.special then 0.18 else 0.1)
	body.recoil *= 0.72
	body.hurt *= 0.88

	-- Landing: squash, spray and residue.
	if grounded and not body.prevGrounded and body.prevVy > 55 then
		local strength = clamp(body.prevVy / 245, 0.3, 1.15)
		body.landing = max(body.landing, strength * profile.landingSquash)
		body.landingStrength = strength
		for i = 0, 7 do
			local side = if i < 4 then -1 else 1
			local arc = (i % 4) / 3
			local u = Body.nextUnit(body)
			local kind = if body.element == "Magma" then Body.Drip elseif body.element == "Ice" then Body.Shard else Body.Droplet
			Body.addParticle(body, kind, m.x + side * 6 * scale, body.floorY - 2,
				side * (0.8 + 2.2 * arc + 0.4 * u) * strength, -(0.9 + 2.0 * (1 - arc) + 0.4 * u) * strength, 50, 1)
		end
		deposit(body, m.x, body.floorY, 0.9 * strength, if body.element == "Magma" then 1 else 0, 4)
	end
	body.landing *= 0.86

	if m.health < body.prevHealth - 0.5 then
		body.hurt = 1
		local kind = if body.element == "Magma" then Body.Drip elseif body.element == "Ice" then Body.Shard else Body.Droplet
		for _ = 1, 5 do
			local angle = Body.nextUnit(body) * PI * 2
			local power = 1 + Body.nextUnit(body) * 1.6
			Body.addParticle(body, kind, m.x, m.y + 8 * scale, cos(angle) * power, sin(angle) * power - 1, 50, 1)
		end
	end

	-- Aim limb: the angle springs toward the cursor; firing extends it and kicks recoil.
	local targetFacing = if m.facingLeft then -1 else 1
	body.aimFacing = lerp(body.aimFacing, targetFacing, 0.25)
	body.aimAngle += wrapAngle(m.aimRadians - body.aimAngle) * 0.32
	body.reach = lerp(body.reach, 1 + (body.fireBlend + body.specialBlend * 0.8) * 0.5, 0.25)
	if m.firing and profile.fireInterval > 0 then
		body.fireTick += 1
		if body.fireTick >= profile.fireInterval then
			body.fireTick = 0
			body.recoil = profile.recoil
			if body.element == "Ice" then
				local dirX, dirY = cos(body.aimAngle), sin(body.aimAngle)
				local tipX, tipY = Body.limbTip(body, m.x, m.y, scale)
				Body.addParticle(body, Body.Shard, tipX - dirX * 3, tipY - dirY * 3, -dirX * 0.6 + (Body.nextUnit(body) - 0.5),
					-1.2 - Body.nextUnit(body), 40, 0)
			end
		end
	else
		body.fireTick = profile.fireInterval
	end

	-- Squash and stretch about the feet; lean pushes the crown over in the direction of travel.
	local stretchY = 1 + 0.16 * body.ascent - 0.05 * (air - body.ascent - body.descent) + 0.06 * body.descent - 0.3 * body.landing
		- 0.18 * body.specialBlend * (if body.element == "Ice" then 1 else 0)
	local stretchX = 1 - 0.12 * body.ascent + 0.06 * (air - body.ascent - body.descent) + 0.28 * body.landing
	local breathe = sin(t * 2.6) * 0.6
	local frozen = if body.element == "Ice" then body.specialBlend else 0
	for i, g in body.globules do
		local height = 24 - g.oy
		local localX = g.ox * body.aimFacing * stretchX + body.lean * height * 0.13 + body.coreLagX * (height / 30)
		local localY = 24 - height * stretchY + breathe * (height / 24) + body.coreLagY * (height / 30) * 0.5
		-- Travelling slosh runs from the trailing side to the leading side.
		local wave = sin(t * (5.5 + speed * 4) - i * 0.9) * profile.slosh * (0.6 + speed)
		localX += wave * 0.8 * (1 - frozen)
		localY += cos(t * (5.5 + speed * 4) - i * 0.9) * profile.slosh * 0.5 * (1 - frozen)
		-- Boiling surface: fast, uneven jitter per globule.
		if profile.boil > 0 then
			localX += sin(t * (11 + i * 1.7) + g.phase) * profile.boil
			localY += sin(t * (13 + i * 2.3) + g.phase * 1.9) * profile.boil
		end
		local targetX = m.x + localX * scale
		local targetY = m.y + localY * scale
		local k = profile.stiffness * (1 + frozen * 2)
		g.vx = (g.vx + (targetX - g.x) * k) * profile.damping
		g.vy = (g.vy + (targetY - g.y) * k) * profile.damping
		if body.landing > 0.02 and i <= 2 then
			g.vx += (if i == 1 then -1 else 1) * body.landing * 0.6 * scale
		end
		g.x += g.vx
		g.y += g.vy
	end

	-- Flame tongues: Verlet strands rooted on the crown that lift, flicker and lash with motion.
	local crown = body.globules[#body.globules]
	local upper = body.globules[#body.globules - 1]
	local segment = profile.strandLength * scale * (1 + body.fireBlend * 0.35)
	for s, strand in body.strands do
		local spread = (s - (#body.strands + 1) / 2) * 2.6
		local root = strand[1]
		local rootX = lerp(upper.x, crown.x, 0.6) + spread * scale
		local rootY = lerp(upper.y, crown.y, 0.6) - 1.5 * scale + abs(spread) * 0.4 * scale
		root.x, root.y, root.oldX, root.oldY = rootX, rootY, rootX, rootY
		for n = 2, #strand do
			local node = strand[n]
			local nvx, nvy = (node.x - node.oldX) * 0.86, (node.y - node.oldY) * 0.86
			node.oldX, node.oldY = node.x, node.y
			local flicker = sin(t * (17 + s * 3.1) + n * 1.3 + s) * 0.32
			node.x += nvx + (flicker - m.vx * 0.004 + spread * 0.02) * scale
			node.y += nvy - profile.strandLift * (1 + body.fireBlend * 0.6) * scale
		end
		for _ = 1, 3 do
			for n = 2, #strand do
				local a, b = strand[n - 1], strand[n]
				local dx, dy = b.x - a.x, b.y - a.y
				local dist = max(0.001, sqrt(dx * dx + dy * dy))
				local diff = (dist - segment) / dist
				if n == 2 then
					b.x -= dx * diff
					b.y -= dy * diff
				else
					a.x += dx * diff * 0.5
					a.y += dy * diff * 0.5
					b.x -= dx * diff * 0.5
					b.y -= dy * diff * 0.5
				end
			end
		end
	end

	local tipX, tipY = Body.limbTip(body, m.x, m.y, scale)
	emit(world, body, m, scale, tipX, tipY, cos(body.aimAngle), sin(body.aimAngle))

	body.prevX, body.prevY, body.prevVx, body.prevVy = m.x, m.y, m.vx, vy
	body.prevGrounded, body.prevHealth = grounded, m.health
	stepParticles(world, body)
	if body.simTick % 2 == 0 then
		stepResidue(body)
	end
end

-- The limb grows from the upper body toward the cursor; shots leave from its tip.
function Body.limbRoot(body: Body, scale: number): (number, number)
	local g = body.globules[#body.globules - 1]
	return g.x + cos(body.aimAngle) * 2 * scale, g.y + 1.5 * scale
end

function Body.limbTip(body: Body, _x: number, _y: number, scale: number): (number, number)
	local rootX, rootY = Body.limbRoot(body, scale)
	local profile = body.profile
	local length = (profile.limbLength + profile.limbFiringReach * (body.reach - 1) * 2 - body.recoil) * scale
	return rootX + cos(body.aimAngle) * length, rootY + sin(body.aimAngle) * length
end

function Body.advance(world: WorldCollision.World, body: Body, m: Motion, dt: number, clock: number): boolean
	if not m.alive then
		body.initialized = false
		return false
	end
	if not body.initialized or abs(m.x - body.prevX) > 96 or abs(m.y - body.prevY) > 96 then
		reset(body, m, clock)
		step60(world, body, m)
		return true
	end
	local elapsed = clamp(dt, 0, 0.08)
	if elapsed < 0.002 then
		return false
	end
	body.accumulator += elapsed
	body.time += elapsed
	local steps = 0
	while body.accumulator >= 1 / 60 and steps < 5 do
		body.accumulator -= 1 / 60
		step60(world, body, m)
		steps += 1
	end
	if steps == 5 and body.accumulator > 1 / 60 then
		body.accumulator = 0
	end
	return steps > 0
end

return Body
