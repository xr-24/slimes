--!strict
--!native

-- Port of OpenGarrison's VoidProceduralPlayerRenderer fluid state and StepFluidPhysics60Hz.
-- Four world-space spring globules, five Verlet dorsal feelers, six stepping split roots,
-- ballistic tar squibs and settling floor tar pools. Pure Luau so it can run offline.

local ArenaQuery = require("../Levels/ArenaQuery")
local WorldCollision = require("../Sim/WorldCollision")
local VoidHitbox = require("./VoidHitbox")
local RigProfile = require("./RigProfile")

export type Pose = "Normal" | "Split" | "Melt"

-- Everything the body needs from a player for one presentation step.
export type Motion = {
	x: number, -- rendered anchor
	y: number,
	simY: number, -- settled simulation position for presentation ground contact
	vx: number,
	vy: number,
	grounded: boolean,
	facingLeft: boolean,
	aimRadians: number,
	primordial: boolean,
	pose: Pose,
	poseBlend: number, -- source ticks, 0..12
	scale: number,
	health: number,
	reabsorb: number, -- 0..1, counts down
	alive: boolean,
	lash: number?, -- Bloom shoulder load, from windup (-1) to full reach (1)
	cast: number?,
	firing: boolean?, -- elemental slimes: primary attack held
	special: boolean?, -- elemental slimes: Ice block, Water heal stream
}

export type Globule = { x: number, y: number, vx: number, vy: number, scale: number, k: number, damping: number, maxStretch: number, seed: number }
export type Root = { footX: number, footY: number, startX: number, startY: number, progress: number, bias: number, stepping: boolean }
export type Node = { x: number, y: number, oldX: number, oldY: number }
export type Squib = {
	x: number, y: number, vx: number, vy: number, scale: number, seed: number,
	ticks: number, reforming: boolean, hover: boolean, drift: number,
}
export type TarCell = { gx: number, gy: number, amount: number, age: number, drip: number }
export type Contact = { x: number, y: number, spray: number }

export type Body = {
	initialized: boolean,
	accumulator: number,
	time: number,
	simTick: number,
	splitBlend: number,
	meltBlend: number,
	airBlend: number,
	jumpFoldActive: boolean,
	jumpPourTicks: number,
	jumpStreamTicks: number,
	jumpStreamPhase: number,
	jumpGroundBlend: number,
	jumpArcBend: number,
	jumpFold: number,
	jumpFoldDirection: number,
	crawlFlowDirection: number,
	crawlProbePhase: number,
	walkBlend: number,
	stride: number,
	prevX: number,
	prevY: number,
	prevVx: number,
	prevVy: number,
	prevGrounded: boolean,
	prevHealth: number,
	splitReforming: boolean,
	coreLagX: number,
	coreLagY: number,
	glideBobY: number,
	glideLeanX: number,
	hoverY: number,
	hoverVelocity: number,
	hoverFragmentCooldown: number,
	launchStretchTicks: number,
	launchAnchorX: number,
	launchAnchorY: number,
	landingCompression: number,
	landingSplashStrength: number,
	landingSplashTick: number,
	contacts: { Contact },
	hasTerrain: boolean,
	slope: number,
	terrainX: { number },
	terrainY: { number },
	random: number,
	globules: { Globule },
	whips: { { Node } },
	roots: { Root },
	squibs: { Squib },
	floor: { [number]: TarCell },
	floorCount: number,
	profile: RigProfile.Profile,
	-- aim limb (elemental slimes)
	aimAngle: number,
	reach: number,
	recoil: number,
	cast: number,
	fireBlend: number,
	specialBlend: number,
	fireTick: number,
	hurt: number,
	-- presentation inputs captured on the last step, read by the rasterizer
	facingLeft: boolean,
	scale: number,
	reabsorb: number,
	primordial: boolean,
}

local Body = {}

Body.CoreGlobuleCount = 4
Body.WhipCount = 5
Body.NodesPerWhip = 6
Body.RootCount = 6
Body.CrawlProbeCount = 3
Body.CrawlProbeRelease = 0.74
Body.TerrainProbeCount = 7
Body.LaunchStretchDuration = 11
Body.JumpPourDuration = 16
Body.LandingSplashDuration = 13
Body.HelixContactOffset = 20
Body.FloorTarFadeStartAge = 65
Body.FloorTarMaxAge = 135
Body.FeetLocalY = 24
Body.SourceTicksPerSecond = 30
Body.MinScale = 0.25

local MAX_SQUIBS = 48
local MAX_FLOOR = 280
local SPLIT_PUSH = { 9, 11, 12, 13 }
local CRAWL_X = { -12.5, -4.2, 4.2, 11.8 }
local CRAWL_CLEAR = { 2.6, 4.6, 5.2, 4.2 }

local sin, cos, abs, sqrt, max, min, clamp = math.sin, math.cos, math.abs, math.sqrt, math.max, math.min, math.clamp
local PI = math.pi

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function smooth(a: number, b: number, t: number): number
	local s = clamp(t, 0, 1)
	return a + (b - a) * s * s * (3 - 2 * s)
end

local function sign(x: number): number
	return if x > 0 then 1 elseif x < 0 then -1 else 0
end

Body.lerp = lerp
Body.smooth = smooth

function Body.nextUnit(body: Body): number
	-- Same LCG as the reference: seed * 1664525 + 1013904223 (mod 2^32), low 16 bits.
	local seed = (body.random * 1664525 + 1013904223) % 4294967296
	body.random = seed
	return (seed % 65536) / 65535
end

function Body.terrainY(body: Body, worldX: number, fallback: number): number
	if not body.hasTerrain then
		return fallback
	end
	local xs, ys = body.terrainX, body.terrainY
	if worldX <= xs[1] then
		return ys[1] + (worldX - xs[1]) * body.slope
	end
	local last = Body.TerrainProbeCount
	if worldX >= xs[last] then
		return ys[last] + (worldX - xs[last]) * body.slope
	end
	for i = 1, last - 1 do
		local x0, x1 = xs[i], xs[i + 1]
		if worldX >= x0 and worldX <= x1 then
			local u = (worldX - x0) / max(0.001, x1 - x0)
			return ys[i] + (ys[i + 1] - ys[i]) * u
		end
	end
	return fallback
end

function Body.landingSurface(world: WorldCollision.World, x: number, footY: number, scale: number): number?
	return ArenaQuery.surfaceY(world, x, footY, 9 * scale, 6 * scale)
end

function Body.new(profileArg: RigProfile.Profile?): Body
	local profile = profileArg or RigProfile.Void
	local body: Body = {
		profile = profile, aimAngle = 0, reach = 1, recoil = 0, cast = 0, fireBlend = 0, specialBlend = 0, fireTick = 0, hurt = 0,
		initialized = false, accumulator = 0, time = 0, simTick = 0,
		splitBlend = 0, meltBlend = 0, airBlend = 0,
		jumpFoldActive = false, jumpPourTicks = 0, jumpStreamTicks = 0, jumpStreamPhase = 0,
		jumpGroundBlend = 0, jumpArcBend = 0, jumpFold = 0, jumpFoldDirection = 1,
		crawlFlowDirection = 1, crawlProbePhase = 0, walkBlend = 0, stride = 0,
		prevX = 0, prevY = 0, prevVx = 0, prevVy = 0, prevGrounded = false, prevHealth = 0, splitReforming = false,
		coreLagX = 0, coreLagY = 0, glideBobY = 0, hoverY = 0, glideLeanX = 0, hoverVelocity = 0, hoverFragmentCooldown = 0,
		launchStretchTicks = 0, launchAnchorX = 0, launchAnchorY = 0,
		landingCompression = 0, landingSplashStrength = 0, landingSplashTick = 0,
		contacts = {}, hasTerrain = false, slope = 0,
		terrainX = table.create(Body.TerrainProbeCount, 0), terrainY = table.create(Body.TerrainProbeCount, 0),
		random = 1337, globules = {}, whips = {}, roots = {}, squibs = {}, floor = {}, floorCount = 0,
		facingLeft = false, scale = 1, reabsorb = 0, primordial = true,
	}
	for i = 1, Body.CoreGlobuleCount do
		local spec = profile.core[i]
		body.globules[i] = { x = 0, y = 0, vx = 0, vy = 0, scale = spec[3], k = spec[4],
			damping = spec[5], maxStretch = spec[6], seed = 100 + (i - 1) * 19 }
	end
	for w = 1, profile.feelers.count do
		local whip: { Node } = {}
		for n = 1, profile.feelers.nodes do
			whip[n] = { x = 0, y = 0, oldX = 0, oldY = 0 }
		end
		body.whips[w] = whip
	end
	for i, bias in profile.roots do
		body.roots[i] = { footX = 0, footY = 0, startX = 0, startY = 0, progress = 0, bias = bias, stepping = false }
	end
	return body
end

local function reset(body: Body, m: Motion, time: number)
	body.initialized = true
	body.accumulator = 0
	body.time = time
	body.simTick = 0
	body.splitBlend, body.meltBlend = 0, 0
	body.airBlend = if m.grounded then 0 else 1
	body.jumpFoldActive, body.jumpPourTicks, body.jumpStreamTicks = false, 0, 0
	body.jumpStreamPhase, body.jumpGroundBlend, body.jumpArcBend, body.jumpFold = 0, 0, 0, 0
	body.jumpFoldDirection = 1
	body.crawlFlowDirection = if m.facingLeft then -1 else 1
	body.crawlProbePhase, body.walkBlend, body.stride = 0, 0, 0
	body.prevX, body.prevY = m.x, m.y
	body.prevVx, body.prevVy = m.vx, m.vy
	body.prevGrounded = m.grounded
	body.prevHealth = m.health
	body.splitReforming = false
	body.coreLagX, body.coreLagY, body.glideBobY, body.glideLeanX = 0, 0, 0, 0
	body.hoverVelocity, body.hoverFragmentCooldown = 0, 0
	body.launchStretchTicks = 0
	local scale = max(0.25, m.scale)
	body.launchAnchorX = m.x
	body.launchAnchorY = m.y + Body.FeetLocalY * scale
	body.landingCompression = 0
	table.clear(body.contacts)
	body.hasTerrain, body.slope = false, 0
	table.clear(body.squibs)
	table.clear(body.floor)
	body.floorCount = 0
	local facing = if m.facingLeft then -1 else 1

	local profile = body.profile
	body.aimAngle = m.aimRadians
	for i, g in body.globules do
		g.x = m.x + profile.core[i][1] * facing * scale
		g.y = m.y + (profile.core[i][2] + profile.lift) * scale
		g.vx, g.vy = 0, 0
	end
	for w, whip in body.whips do
		for n, node in whip do
			local wx = m.x - facing * (2.0 + (n - 1) * 2.6) * scale
			local wy = m.y + (-14.0 + (w - 1) * 3.6) * scale
			if profile.name ~= "Void" then
				local flame = profile.name == "Magma"
				local base = body.globules[if flame then 4 else 1]
				wx = base.x + (w - (profile.feelers.count + 1) / 2) * profile.feelers.stepX * scale
				wy = base.y + (if flame then -1 else 1) * (n - 1) * profile.feelers.segmentIdle * scale
			end
			node.x, node.y, node.oldX, node.oldY = wx, wy, wx, wy
		end
	end
	local floorY = m.y + (Body.FeetLocalY - 1) * scale
	for _, root in body.roots do
		local restX = m.x + root.bias * scale
		root.footX, root.footY, root.startX, root.startY = restX, floorY, restX, floorY
		root.progress, root.stepping = 0, false
	end
end

local function addSquib(body: Body, x: number, y: number, vx: number, vy: number, scale: number,
	reforming: boolean?, hoverDrift: number?)
	if body.profile.name == "Bloom" then return end
	if #body.squibs >= MAX_SQUIBS then
		table.remove(body.squibs, 1)
	end
	local drift = hoverDrift or 0
	local isReforming = reforming == true
	table.insert(body.squibs, {
		x = x, y = y, vx = vx, vy = vy, scale = scale,
		seed = math.floor(Body.nextUnit(body) * 99999),
		ticks = if isReforming then 24 else 38 + math.floor(Body.nextUnit(body) * 20),
		reforming = isReforming, hover = drift > 0, drift = drift,
	})
end
Body.addSquib = addSquib

local function squibBurst(body: Body, x: number, y: number, count: number, radialSpeed: number)
	for _ = 1, count do
		local angle = Body.nextUnit(body) * PI * 2
		local speed = (0.45 + Body.nextUnit(body) * 0.75) * radialSpeed
		addSquib(body, x, y, cos(angle) * speed, sin(angle) * speed - 0.75, 0.44 + Body.nextUnit(body) * 0.30)
	end
end

local function floorKey(gx: number, gy: number): number
	return (gx + 8192) * 16384 + (gy + 8192)
end
Body.floorKey = floorKey

local function depositTar(body: Body, worldX: number, worldY: number, amount: number)
	if body.profile.name == "Bloom" then return end
	if body.floorCount >= MAX_FLOOR then
		return
	end
	local centerGx = math.floor(worldX * 0.5)
	local centerGy = math.floor(worldY * 0.5)
	for ox = -2, 2 do
		local distNorm = abs(ox) / 2.6
		local add = amount * (1 - distNorm * distNorm)
		local gx = centerGx + ox
		local key = floorKey(gx, centerGy)
		local cell = body.floor[key]
		if cell then
			cell.amount = min(2.0, cell.amount + add)
			cell.age = 0
		elseif body.floorCount < MAX_FLOOR then
			body.floor[key] = { gx = gx, gy = centerGy, amount = max(0.45, add), age = 0, drip = 0 }
			body.floorCount += 1
		end
	end
end

local function addLandingContact(world: WorldCollision.World, body: Body, x: number, footY: number, scale: number, spray: number)
	local y = Body.landingSurface(world, x, footY, scale)
	if not y or #body.contacts >= 2 then
		return
	end
	table.insert(body.contacts, { x = x, y = y, spray = spray })
	local strength = body.landingSplashStrength
	local sprayScale = scale * (0.63 + 0.46 * strength)
	for i = 0, 8 do
		local side = if spray == 0 then (if i < 4 then -1 else 1) else (if i < 7 then spray else -spray)
		local arc = i / 8
		local vx = side * (1.1 + 3.0 * arc + 0.55 * Body.nextUnit(body)) * sprayScale
		local vy = -(0.85 + 2.6 * (1 - arc) + 0.55 * Body.nextUnit(body)) * sprayScale
		addSquib(body, x, y - 1.2 * scale, vx, vy, 0.49 + 0.37 * Body.nextUnit(body))
	end
end

local function addHelixLandingContact(world: WorldCollision.World, body: Body, x: number, footY: number, scale: number, side: number)
	local initial = #body.contacts
	local offset = Body.HelixContactOffset
	while offset > 0 do
		addLandingContact(world, body, x + side * offset * scale, footY, scale, side)
		if #body.contacts > initial then
			return
		end
		offset -= 6
	end
	addLandingContact(world, body, x, footY, scale, side)
end

function Body.crawlProbePhase(phase: number, lane: number): number
	return (phase + lane / Body.CrawlProbeCount) % 1
end

function Body.crawlProbeTip(world: WorldCollision.World, direction: number, anchorX: number, floorY: number,
	scale: number, lane: number, phase: number): (number, number)
	local release = Body.CrawlProbeRelease
	local seek = smooth(0, 1, phase / 0.54)
	local recoil = smooth(0, 1, (phase - release) / (1 - release))
	local reach = lerp(10 + lane, 20 + lane * 4.7, seek) - recoil * 13
	local x = anchorX + direction * reach * scale
	local surface = Body.landingSurface(world, x, floorY, scale)
	local arch = sin(seek * PI) * (4.3 + lane * 1.1)
	local climb = if surface then 0.9 + arch + recoil * 4 else 3.9 + arch + recoil * 4
	return x, (surface or floorY) - climb * scale
end

function Body.helixContact(body: Body, side: number): Contact?
	for _, contact in body.contacts do
		if contact.spray == side or contact.spray == 0 then
			return contact
		end
	end
	return nil
end

-- Interpolated bodies can still be above a snapshot that has already landed.
local function presentationGround(world: WorldCollision.World, m: Motion, scale: number): boolean
	local tolerance = max(0.75, 1.5 * scale)
	if m.grounded then
		return m.y >= m.simY - tolerance
	end
	return m.vy > 0 and ArenaQuery.surfaceY(world, m.x, m.y + Body.FeetLocalY * scale, tolerance, tolerance) ~= nil
end

local function advanceSquibs(world: WorldCollision.World, body: Body, anchorX: number, anchorY: number, scale: number)
	local half = 1
	local coreX = anchorX
	local coreY = anchorY - 4 * scale
	local squibs = body.squibs
	for i = #squibs, 1, -1 do
		local sq = squibs[i]
		sq.ticks -= 1
		local prevX, prevY = sq.x, sq.y
		if sq.drift > 0 then
			sq.drift -= 1
			sq.vx *= 0.95
			sq.vy = sq.vy * 0.89 + sin(body.time * 11 + sq.seed) * 0.077 * scale
			sq.x += sq.vx
			sq.y += sq.vy
			continue
		end
		if sq.reforming then
			local core = body.globules[2]
			local toX = (if sq.hover then core.x else coreX) - sq.x
			local toY = (if sq.hover then core.y else coreY) - sq.y
			local dist = sqrt(toX * toX + toY * toY)
			if dist < (if sq.hover then 2.7 else 3.2) * scale or sq.ticks <= -15 then
				table.remove(squibs, i)
				continue
			end
			if sq.hover then
				sq.vx = sq.vx * 0.80 + toX * 0.095 + body.hoverVelocity * 0.25 * scale
				sq.vy = sq.vy * 0.80 + toY * 0.11
			else
				sq.vx = sq.vx * 0.78 + toX * 0.14
				sq.vy = sq.vy * 0.78 + toY * 0.14
			end
			sq.x += sq.vx
			sq.y += sq.vy
			continue
		end

		sq.vy = clamp(sq.vy + 0.13, -6, 6)
		sq.vx *= 0.992
		sq.x += sq.vx
		sq.y += sq.vy
		local solid = ArenaQuery.firstOverlap(world, sq.x - half, sq.y - half, 2, 2)
		if solid then
			local overlapX = min(sq.x + half, solid.right) - max(sq.x - half, solid.left)
			local overlapY = min(sq.y + half, solid.bottom) - max(sq.y - half, solid.top)
			if overlapX > 0 and overlapY > 0 then
				if overlapX < overlapY then
					sq.x = if prevX <= solid.left then solid.left - half else solid.right + half
					sq.vx *= -0.15
					continue
				end
				if prevY + half <= solid.top + 4 then
					depositTar(body, sq.x, solid.top - half, 0.95 * sq.scale)
					table.remove(squibs, i)
					continue
				end
				sq.y = solid.bottom + half
				sq.vy = abs(sq.vy) * 0.15
			end
		end
		if sq.ticks <= -65 then
			table.remove(squibs, i)
		end
	end
end

local staleKeys: { number } = {}
local seepTransfers: { TarCell } = {}

local function floorHas(body: Body, gx: number, gy: number): boolean
	return body.floor[floorKey(gx, gy)] ~= nil
end
Body.floorHas = floorHas

local function advanceFloor(world: WorldCollision.World, body: Body)
	if body.floorCount == 0 then
		return
	end
	table.clear(staleKeys)
	table.clear(seepTransfers)
	local fadeStart, maxAge = Body.FloorTarFadeStartAge, Body.FloorTarMaxAge
	for key, cell in body.floor do
		cell.age += 1
		if cell.amount > 0.72 and cell.age % 12 == 0 and body.floorCount < MAX_FLOOR then
			cell.drip += 0.35
			if cell.drip >= 1 then
				cell.drip = 0
				local belowGy = cell.gy + 1
				local belowX, belowY = cell.gx * 2 + 1, belowGy * 2 + 1
				if not floorHas(body, cell.gx, belowGy) and ArenaQuery.firstOverlap(world, belowX - 0.5, belowY - 0.5, 1, 1) then
					local transfer = min(cell.amount * 0.25, 0.42)
					cell.amount -= transfer
					table.insert(seepTransfers, { gx = cell.gx, gy = belowGy, amount = transfer, age = fadeStart - 20, drip = 0 })
				end
			end
		end
		if cell.age >= maxAge or cell.amount <= 0.14 then
			table.insert(staleKeys, key)
			continue
		end
		if cell.age >= fadeStart and (cell.age - fadeStart) % 4 == 0 then
			local edge = not floorHas(body, cell.gx - 1, cell.gy) or not floorHas(body, cell.gx + 1, cell.gy)
				or not floorHas(body, cell.gx, cell.gy - 1) or not floorHas(body, cell.gx, cell.gy + 1)
			if edge then
				cell.amount *= 0.86
				if cell.amount <= 0.14 then
					table.insert(staleKeys, key)
				end
			end
		end
	end
	for _, key in staleKeys do
		if body.floor[key] then
			body.floor[key] = nil
			body.floorCount -= 1
		end
	end
	for _, transfer in seepTransfers do
		local key = floorKey(transfer.gx, transfer.gy)
		if not body.floor[key] and body.floorCount < MAX_FLOOR then
			body.floor[key] = transfer
			body.floorCount += 1
		end
	end
end

local function step60(world: WorldCollision.World, body: Body, m: Motion)
	body.simTick += 1
	local t = body.time
	local scale = max(Body.MinScale, m.scale)
	local anchorX, anchorY = m.x, m.y
	local grounded = presentationGround(world, m, scale)
	local horizontalSpeed = m.vx
	local verticalSpeed = if not grounded and m.grounded then max(body.prevVy, (anchorY - body.prevY) * 60) else m.vy
	local vxPerTick = horizontalSpeed / Body.SourceTicksPerSecond / scale
	local labVx = clamp(vxPerTick / 6.0, -1.35, 1.35) * 2.15
	local labSpd = abs(labVx)
	local aimFacing = if m.facingLeft then -1 else 1
	local moveDir = if labSpd > 0.10 then sign(labVx) else aimFacing
	local speedRatio = clamp(labSpd / 2.15, 0, 1.35)
	local vyNorm = clamp(verticalSpeed / 240, -1.25, 1.25)
	local primordial = m.primordial
	local blend = clamp(m.poseBlend / 12, 0, 1)

	local nextAir = lerp(body.airBlend, if grounded then 0 else 1, if grounded then 0.28 else 0.35)
	if nextAir < 0.005 and grounded then
		nextAir = 0
	end
	body.cast = clamp(m.cast or 0, 0, 1)
	body.airBlend = nextAir
	local airBlend = nextAir
	local ascent = airBlend * clamp(-vyNorm * 1.32, 0, 1)
	local descent = airBlend * clamp(vyNorm * 1.32, 0, 1)
	local tuck = airBlend - ascent - descent

	local targetSplit = if primordial and m.pose == "Split" then blend else 0
	local targetMelt = if primordial and m.pose == "Melt" then blend else 0
	local nextSplit = lerp(body.splitBlend, targetSplit, 0.16)
	if nextSplit < 0.005 and targetSplit == 0 then
		nextSplit = 0
	end
	body.splitReforming = nextSplit < body.splitBlend - 0.004
		or (body.splitReforming and nextSplit > 0.05 and nextSplit <= body.splitBlend + 0.003)
	local prevSplit = body.splitBlend
	body.splitBlend = nextSplit
	local splitBlend = nextSplit

	local nextMelt = lerp(body.meltBlend, targetMelt, 0.18)
	if nextMelt < 0.005 and targetMelt == 0 then
		nextMelt = 0
	end
	body.meltBlend = nextMelt
	local meltBlend = nextMelt

	local canFold = primordial and m.pose == "Normal" and body.profile.name == "Void"
	if not canFold then
		body.jumpFoldActive = false
		body.jumpPourTicks = 0
	elseif grounded then
		if body.jumpFoldActive then
			body.jumpPourTicks = Body.JumpPourDuration
		end
		body.jumpFoldActive = false
	else
		body.jumpPourTicks = 0
		if not body.jumpFoldActive and verticalSpeed < -35 then
			body.jumpFoldActive = true
			body.jumpFoldDirection = moveDir
			body.jumpStreamTicks = 0
			body.jumpStreamPhase = -13 * t
			body.jumpGroundBlend = 0
			body.jumpArcBend = 0
		end
	end
	if body.jumpFoldActive then
		body.jumpFold = min(1, body.jumpFold + 0.10)
	elseif body.jumpPourTicks > 0 then
		body.jumpPourTicks -= 1
		body.jumpFold = max(0, body.jumpFold - 0.009)
	else
		body.jumpFold = max(0, body.jumpFold - (if canFold then 0.052 else 0.24))
	end

	local jumpFold = smooth(0, 1, body.jumpFold) * (1 - meltBlend) * (1 - splitBlend)
	local motion = VoidHitbox.walkWeight(abs(vxPerTick))
	local walkTarget = if grounded then motion else 0
	if grounded and body.profile.name == "Bloom" then
		-- Travel, rather than elapsed time, drives the five alternating roots.
		body.stride = (body.stride + vxPerTick/80) % 1
	end
	body.walkBlend = lerp(body.walkBlend, walkTarget, if walkTarget > body.walkBlend then 0.24 else 0.30)
	local idleBlend = (1 - airBlend) * (1 - splitBlend) * (1 - meltBlend)
	local baseFootY = anchorY + Body.FeetLocalY * scale
	local previousSupportY = Body.terrainY(body, body.prevX, body.prevY + Body.FeetLocalY * scale)

	if jumpFold > 0 then
		body.jumpStreamTicks += 1
		local groundBlend = if grounded then 1 else 0
		if not grounded and verticalSpeed > 0 then
			local reach = 20
			local projectedX = anchorX + clamp(vxPerTick * 1.5, -8, 8) * scale
			local surfaceY = ArenaQuery.surfaceY(world, projectedX, baseFootY, 0, reach * scale)
			if surfaceY then
				local clearance = (surfaceY - baseFootY) / (reach * scale)
				groundBlend = 0.55 * smooth(0, 1, 1 - clearance)
			end
		end
		body.jumpGroundBlend = lerp(body.jumpGroundBlend, groundBlend, 0.32)
		local arc = if grounded then 1 else clamp((vyNorm + 0.37) / 1.26, 0, 1)
		body.jumpArcBend = lerp(body.jumpArcBend, arc, 0.26)
		local spin = if grounded then lerp(13, 3.5, body.jumpGroundBlend) else 13
		body.jumpStreamPhase -= spin / 60
	end

	body.coreLagX = lerp(body.coreLagX, clamp(-labVx * 1.8, -3.8, 3.8), 0.15)
	body.coreLagY = lerp(body.coreLagY, clamp(-verticalSpeed * 0.014, -3.2, 3.2), 0.15)

	-- Sample the terrain profile (-27..+27 px) so legs and crawl conform to steps.
	if grounded then
		local anyHit = false
		for i = 1, Body.TerrainProbeCount do
			local probeX = anchorX + (i - 4) * 9 * scale
			body.terrainX[i] = probeX
			local hitY = ArenaQuery.surfaceY(world, probeX, baseFootY, 16 * scale, 20 * scale)
			if hitY then
				body.terrainY[i] = hitY
				anyHit = true
			else
				body.terrainY[i] = baseFootY
			end
		end
		body.hasTerrain = anyHit
		body.slope = if anyHit
			then clamp((body.terrainY[Body.TerrainProbeCount] - body.terrainY[1]) / (54 * scale), -0.85, 0.85)
			else 0
	else
		body.hasTerrain, body.slope = false, 0
	end

	local isJumpLaunch = body.prevGrounded and not grounded and verticalSpeed < -35
	local landed = not body.prevGrounded and grounded
	if (body.prevGrounded and grounded and airBlend < 0.10) or isJumpLaunch then
		body.crawlFlowDirection = moveDir
	end

	if primordial and isJumpLaunch then
		body.launchStretchTicks = Body.LaunchStretchDuration
		body.launchAnchorX = body.prevX - moveDir * (1 + 6 * meltBlend + 8 * jumpFold) * scale
		body.launchAnchorY = previousSupportY
		-- The front of the mass pulls away as the trailing end peels off the floor.
		for i, g in body.globules do
			local index = i - 1
			g.vy += (1.6 - index * (1.35 + 0.35 * meltBlend)) * scale
			g.vx += moveDir * (index - 1) * 0.60 * scale
		end
		for i = 0, 3 do
			local spread = (i - 1.5) * 0.6 + (Body.nextUnit(body) - 0.5) * 0.35
			addSquib(body, body.launchAnchorX + spread * 3, body.launchAnchorY - 1.5,
				-moveDir * 0.35 + spread, 0.35 + Body.nextUnit(body) * 0.65, 0.42 + Body.nextUnit(body) * 0.16)
		end
		depositTar(body, body.launchAnchorX, body.launchAnchorY - 1, 0.78)
	end

	if not body.prevGrounded and grounded then
		table.clear(body.contacts)
	end

	if primordial and landed and (body.prevVy > 55 or jumpFold > 0.10) then
		local splashStrength = clamp(body.prevVy / 245, 0.30, 1.15)
		local impact = splashStrength * (1 - jumpFold) * (1 - 0.72 * meltBlend)
		body.landingCompression = max(body.landingCompression, impact * (if body.profile.hover > 0 then 0.35 else 1))
		local g = body.globules
		g[1].vx -= 2.2 * impact * scale
		g[2].vx += 2.2 * impact * scale
		g[3].vy += 1.8 * impact * scale
		g[4].vy += 2.6 * impact * scale
		body.landingSplashStrength = splashStrength
		body.landingSplashTick = body.simTick
		if jumpFold > 0.25 then
			addHelixLandingContact(world, body, anchorX, baseFootY, scale, -1)
			addHelixLandingContact(world, body, anchorX, baseFootY, scale, 1)
		elseif meltBlend > 0.55 then
			local direction = body.crawlFlowDirection
			addLandingContact(world, body, g[4].x + direction * 3.5 * scale, baseFootY, scale, direction)
		end
		if #body.contacts == 0 then
			addLandingContact(world, body, anchorX, baseFootY, scale, 0)
		end
	end

	body.launchStretchTicks = if grounded then 0 else max(0, body.launchStretchTicks - 1)
	if body.profile.name == "Water" and not grounded and body.prevVy > 50 and verticalSpeed < -100 then
		body.landingCompression = 1
	end
	body.landingCompression *= 0.85
	if body.landingCompression < 0.01 then
		body.landingCompression = 0
	end

	local steppingCount = 0
	for _, root in body.roots do
		if root.stepping then
			steppingCount += 1
		end
	end

	local hoverWeight = if primordial then (1 - airBlend) * (1 - meltBlend) * (1 - splitBlend) * (1 - jumpFold) else 0
	local glide = hoverWeight * body.walkBlend
	local previousHover = body.hoverVelocity
	body.hoverVelocity = labVx * hoverWeight
	local velocityChange = body.hoverVelocity - previousHover
	body.glideBobY = glide * sin(t * 3.3) * 0.58
	body.glideLeanX = lerp(body.glideLeanX, clamp(2.35 * body.hoverVelocity + 1.7 * velocityChange, -7.2, 7.2), 0.20)

	body.hoverFragmentCooldown = max(0, body.hoverFragmentCooldown - 1)
	local activeHover = max(abs(body.hoverVelocity), abs(previousHover))
	local tug = abs(velocityChange)
	if grounded and hoverWeight > 0.55 and body.hoverFragmentCooldown == 0
		and (abs(body.hoverVelocity) > 1.38 or (activeHover > 0.75 and tug > 0.25))
	then
		-- Torn pieces keep some of the old body velocity when Void brakes or turns.
		local release = lerp(previousHover, body.hoverVelocity, 0.39)
		local side = sign(if abs(previousHover) > abs(body.hoverVelocity) then previousHover else body.hoverVelocity)
		local fragments = if tug > 0.35 then 2 else 1
		for piece = 0, fragments - 1 do
			local sway = Body.nextUnit(body) - 0.5
			addSquib(body,
				anchorX - side * (10.2 + piece * 3.1) * scale,
				anchorY + (2.6 + 4.2 * sway + piece * 3.2) * scale,
				(release * 0.86 - side * 0.62) * scale, (-0.14 + 0.37 * sway) * scale,
				0.57 + 0.20 * Body.nextUnit(body), true, 9 + math.floor(Body.nextUnit(body) * 6))
		end
		body.hoverFragmentCooldown = 16
	end

	-- 1. Spring globules: the chest and crown, or the crawl slug.
	local groundedCenterY = if grounded then Body.terrainY(body, anchorX, baseFootY) else baseFootY
	if primordial then
		local profile = body.profile
		body.hoverY = -(profile.hover + sin(t * profile.bobRate) * profile.bob) * (1 - meltBlend)
		local aimX = cos(m.aimRadians) * 1.4
		local aimY = sin(m.aimRadians) * 0.9
		local slugDir = if labSpd > 0.12 then moveDir else aimFacing
		for i, g in body.globules do
			local index = i - 1
			local localX = (body.profile.core[i][1] + 1.0 * idleBlend) * aimFacing + body.coreLagX * 0.35
				+ body.glideLeanX * (index * 0.38 - 0.42) + (if index == 3 then aimX * 0.6 else 0)
			local localY = body.profile.core[i][2] + body.profile.lift + body.hoverY + sin(t * 2.8 + index * 0.7) * 0.7 + body.glideBobY
				+ body.landingCompression * 5.2 + (if index == 3 then aimY * 0.5 else 0)
			if splitBlend > 0.04 then
				local side = if index % 2 == 0 then -1 else 1
				localX += side * splitBlend * SPLIT_PUSH[i]
				localY += splitBlend * 3.0
			end

			-- Leading tip and trailing mass follow different arcs through the jump.
			local strand = index / (Body.CoreGlobuleCount - 1)
			local flex = 1 - splitBlend * 0.8
			if profile.name ~= "Void" then
				flex *= if profile.name == "Ice" or profile.name == "Geode" then 0.32 else 0.54
				if profile.name ~= "Bloom" then
					localX -= cos(body.aimAngle) * strand * (body.recoil + 2 * body.fireBlend)
				end
				if profile.name == "Bloom" then
					local beat = body.stride*2*PI - strand*1.2
					local lash = m.lash or 0
					localY += 1.7*sin(beat)*body.walkBlend + strand*(sin(m.aimRadians)*lash*4 - lash*2)
					localX += cos(beat)*body.walkBlend + strand*cos(m.aimRadians)*lash*6
				elseif profile.name == "Gale" then
					local swirl = t*5.4 - strand*3.8
					localX += sin(swirl)*(1.8+body.fireBlend) - (1-strand)*body.glideLeanX*0.65
					localY += cos(swirl)*1.25 - strand*body.fireBlend*3
				elseif profile.name == "Tempest" then
					localX += (strand-0.5)*body.glideLeanX*0.85
					localY += sin(t*9+strand*3)*1.1 + body.walkBlend*2 - body.fireBlend*strand*4
				elseif profile.name == "Geode" then
					localY += sin(t*3-strand*3)*1.5 - strand*body.fireBlend*3
					localX -= strand*body.glideLeanX*0.65
				elseif profile.name == "Water" then
					localY += sin(t * profile.bobRate - strand * 2) * 1.6
					localX += sin(t * 3 - strand * 2) * 1.5
				elseif profile.name == "Ice" then
					local heave = sin(t * 11 - strand * 2.6) * body.walkBlend
					localY += strand * (body.fireBlend * 3 + body.specialBlend * 5 + heave * 1.9)
					localX += heave * 1.25
					localX -= body.glideLeanX * strand * 0.48
				else
					localX += strand * sin(t * 6 - strand * 3) * 1.6
					localY -= strand * body.fireBlend * 2
				end
			end
			if body.cast > 0 then
				local kick = if profile.name == "Geode" then 8 elseif profile.name == "Bloom" then -5 else 3
				local pull = kick * body.cast * strand
				localX -= cos(m.aimRadians) * pull
				localY -= sin(m.aimRadians) * pull
			end
			localX += flex * moveDir * ((strand - 0.46) * (9 * ascent - 7 * descent) + sin(t * 9 - strand * 3) * 3.2 * tuck)
			localY += flex * ((5 - 13 * strand) * ascent + (9 * strand - 4) * tuck + (1 - 6 * strand) * descent)

			if meltBlend > 0.02 then
				local slosh = t * (7.0 + speedRatio * 3.5) - index * 0.85
				local sloshX = slugDir * (CRAWL_X[i] + sin(slosh) * 2.2)
				local surfaceAtX = if grounded then Body.terrainY(body, anchorX + sloshX * scale, groundedCenterY) else baseFootY
				local bump = max(0, sin(slosh + 0.5)) * (1.8 + speedRatio * 1.4)
				local crawlY = (surfaceAtX - anchorY) / scale - CRAWL_CLEAR[i] - bump
				-- The crest draws liquid out of the footprint, then the leading edge pours back down.
				local swell = sin(strand * PI)
				local ripple = sin(t * (14 + speedRatio * 2) - strand * 6.5)
				local arcX = body.crawlFlowDirection * ((strand - 0.48) * (28 + 3.5 * descent) + swell * 2 * ripple)
				local arcY = (surfaceAtX - anchorY) / scale - CRAWL_CLEAR[i] - 3.4 * swell
				arcY -= clamp(-vyNorm * 1.32, 0, 1) * (2 + strand * strand * 17)
				arcY -= (1 - clamp(abs(vyNorm) * 1.32, 0, 1)) * (4 + 6 * swell)
				arcY -= clamp(vyNorm * 1.32, 0, 1) * (12 - 11.4 * strand)
				arcY += 2.5 * swell * ripple
				if grounded then
					arcY = lerp(arcY, crawlY, strand * strand)
				end
				sloshX = lerp(sloshX, arcX, airBlend)
				crawlY = lerp(crawlY, arcY, airBlend)
				sloshX *= 1 + body.landingCompression * 0.32
				crawlY += body.landingCompression * 3
				localX = lerp(localX, sloshX, meltBlend)
				localY = lerp(localY, crawlY, meltBlend)
			end

			if jumpFold > 0 then
				-- Each part of the fold lands at a different height, rolling the crest over the front.
				local streamWidth = 30 - 7 * tuck + 9 * body.landingCompression
				local foldX = body.jumpFoldDirection * ((strand - 0.47) * streamWidth + 2 * tuck)
				local surfaceY = if grounded then Body.terrainY(body, anchorX + foldX * scale, groundedCenterY) else baseFootY
				local foldY = (surfaceY - anchorY) / scale - 4.4 - airBlend * 6.2 - ascent * (2.5 + 19 * strand)
					- tuck * (5.2 + 6.8 * sin(strand * PI)) - descent * (12.5 - 10.4 * strand)
					+ 1.5 * body.landingCompression
				localX = lerp(localX, foldX, jumpFold)
				localY = lerp(localY, foldY, jumpFold)
			end

			local targetX = anchorX + localX * scale
			local targetY = anchorY + localY * scale
			local foldStiffness = jumpFold * 0.20
			local ax = (targetX - g.x) * (g.k + foldStiffness)
			local liftFollow = ascent * (0.13 + strand * 0.18)
			local ay = (targetY - g.y) * (g.k + liftFollow + foldStiffness)
			g.vx = (g.vx + ax) * g.damping
			g.vy = (g.vy + ay) * g.damping
			g.x += g.vx
			g.y += g.vy
		end
	end

	-- 2. Verlet feelers: Void's dorsal whips, Magma's flame tongues, Water's tentacles.
	local feelers = body.profile.feelers
	local segLen = lerp(feelers.segment, feelers.segmentIdle, idleBlend) * scale
	local spread = (feelers.count - 1) * 0.5
	for w, whip in body.whips do
		local index = w - 1
		local head = whip[1]
		local headX = anchorX + (-aimFacing * feelers.anchorX + (index - spread) * feelers.stepX + body.coreLagX * 0.25) * scale
		local headY = anchorY + (feelers.anchorY + body.profile.lift + body.hoverY + index * feelers.stepY + meltBlend * feelers.meltDrop
			+ abs(index - spread) * (if feelers.stepX > 0 then 0.6 else 0)) * scale
		local length = segLen
		local flame = body.profile.name == "Magma"
		local jelly = body.profile.name == "Water"
		if body.profile.name == "Bloom" then
			local base = body.globules[4]
			headX, headY = base.x + (index-spread)*4*scale, base.y + 2*scale
			length *= (1-0.7*meltBlend)*(1-0.18*body.walkBlend)
		elseif flame or jelly then
			local base = body.globules[if flame then 4 else 1]
			local stroke = sin(t * body.profile.bobRate)
			local width = if flame then 1 else 1 - 0.19 * stroke
			headX = base.x + (index - spread) * feelers.stepX * width * scale
			headY = base.y + (if flame then abs(index - spread)
				else -2 + (index - spread) * body.glideLeanX * 0.37) * scale
			length *= (if flame then 1 - 0.32 * abs(index - spread) + 0.28 * body.fireBlend
				else 1 - 0.15 * abs(index - spread) + 0.12 * (index % 2))
				* (1 - meltBlend * 0.85)
		end
		head.x, head.y, head.oldX, head.oldY = headX, headY, headX, headY
		local wave = sin(t * (5.6 + index * 1.1) + index * 1.8)
		for n = 2, #whip do
			local node = whip[n]
			local nIndex = n - 1
			local vx = (node.x - node.oldX) * 0.85
			local vy = (node.y - node.oldY) * 0.85
			node.oldX, node.oldY = node.x, node.y
			local idleArcY = idleBlend * ((index - 2) * 0.043 + sin(t * 4.2 - index * 1.33 - nIndex * 0.67) * 0.28)
			local pull = feelers.pull - feelers.pullIdle * idleBlend
			local flick = wave * (feelers.flick + 0.11 * idleBlend)
			if jelly or flame then
				idleArcY *= 0.24
				if jelly then
					idleArcY += labSpd * (0.09 * (index - spread) + 0.09 * sin(t * 6 - nIndex * 0.5 + index))
				end
				flick = sin(t * (if flame then 11 else 4.2) - nIndex * 0.85 + index * 1.6) * feelers.flick
					+ (index - spread) * (if flame then 0.24 else 0.042)
			end
			node.x += vx + (-aimFacing * pull - labVx * (if flame then 0.06 else 0.14) + flick) * scale
			node.y += vy + (feelers.gravity + idleArcY + cos(t * 7 + index + nIndex) * 0.14) * scale
		end
		for _ = 1, 4 do
			for n = 2, #whip do
				local a, b = whip[n - 1], whip[n]
				local dx, dy = b.x - a.x, b.y - a.y
				local dist = max(0.001, sqrt(dx * dx + dy * dy))
				local diff = (dist - length) / dist
				if n == 2 then
					b.x -= dx * diff
					b.y -= dy * diff
				else
					a.x += dx * diff * 0.4
					a.y += dy * diff * 0.4
					b.x -= dx * diff * 0.6
					b.y -= dy * diff * 0.6
				end
			end
		end
	end

	-- 3. Split roots ripple through successive ground contacts.
	local canPlant = grounded and primordial and (splitBlend > 0.04 or body.profile.alwaysPlant) and meltBlend < 0.80
	local activeSteps = steppingCount
	local rootCount = #body.roots
	local firstRoot = if rootCount > 0 then (body.simTick // 4) % rootCount else 0
	for order = 0, rootCount - 1 do
		local root = body.roots[(firstRoot + order) % rootCount + 1]
		local restX = anchorX + root.bias * scale
		if body.profile.name == "Bloom" and canPlant then
			-- The stance moves backward one pixel per pixel travelled. During
			-- the shorter swing each foot curls under, then reaches forward.
			local phase = (body.stride + (order + firstRoot)%rootCount * 0.4) % 1
			local u = clamp((phase-0.6)/0.4,0,1)
			local strideX = if phase < 0.6 then 12-40*phase else 24*u*u*(3-2*u)-12
			local lift = sin(u*PI)*body.walkBlend
			local px = restX + strideX*body.walkBlend*scale
			local py = Body.terrainY(body,px,groundedCenterY) - (1+lift*7)*scale
			root.stepping, root.progress = lift > 0.04, u
			root.footX, root.footY = lerp(root.footX,px,0.7), lerp(root.footY,py,0.6)
			continue
		end
		if not canPlant or motion <= 0.01 then
			root.stepping = false
			local restY = if canPlant then Body.terrainY(body, restX, groundedCenterY) - scale else baseFootY - scale
			root.footX = lerp(root.footX, restX, 0.30)
			root.footY = lerp(root.footY, restY, 0.30)
			continue
		end
		if root.stepping then
			root.progress = min(1, root.progress + 0.061 + 0.015 * labSpd)
			local u = root.progress
			local sweep = u * u * (3 - 2 * u)
			local lead = 14 + 2.9 * labSpd
			local targetX = anchorX + (moveDir * lead + root.bias * 0.45) * scale
			local targetY = Body.terrainY(body, targetX, groundedCenterY) - scale
			local lift = sin(u * PI) * (5.6 + 1.1 * labSpd) * scale
			root.footX = lerp(root.startX, targetX, sweep) - moveDir * lift * (1 - u) * 0.85
			root.footY = lerp(root.startY, targetY, sweep) - lift
			if u >= 1 then
				root.stepping = false
				activeSteps -= 1
				addSquib(body, targetX, targetY - 1.5, -moveDir * 0.72, -0.64, 0.37)
				depositTar(body, targetX, targetY, 0.53)
			end
			continue
		end
		root.footY = Body.terrainY(body, root.footX, groundedCenterY) - scale
		local rearLag = (anchorX - root.footX) * moveDir / scale
		local fromStance = abs(root.footX - restX) / scale
		local releaseAt = 12.7 - root.bias * moveDir * 0.22
		if (rearLag > releaseAt and activeSteps < 3) or fromStance > 26 then
			root.stepping = true
			root.progress = 0
			root.startX, root.startY = root.footX, root.footY
			activeSteps += 1
		end
	end

	if primordial and grounded and meltBlend > 0.46 and airBlend < 0.6 then
		local previous = body.crawlProbePhase
		local advance = 0.018 + 0.028 * speedRatio
		body.crawlProbePhase = (previous + advance) % 1
		for lane = 0, Body.CrawlProbeCount - 1 do
			local phase = Body.crawlProbePhase(previous, lane)
			if phase < Body.CrawlProbeRelease and phase + advance >= Body.CrawlProbeRelease then
				local tipX, tipY = Body.crawlProbeTip(world, body.crawlFlowDirection, anchorX, groundedCenterY, scale, lane, Body.CrawlProbeRelease)
				addSquib(body, tipX, tipY, -body.crawlFlowDirection * (0.46 + speedRatio * 0.62), -0.7 - 0.5 * Body.nextUnit(body), 0.45)
				if lane == 1 and speedRatio > 0.25 then
					local trailingX = body.globules[1].x - body.crawlFlowDirection * 6.3 * scale
					local trailingY = Body.landingSurface(world, trailingX, groundedCenterY, scale)
					if trailingY then
						addSquib(body, trailingX, trailingY - 1.4 * scale, -body.crawlFlowDirection * 0.80, -0.55, 0.62)
					end
				end
			end
		end
	end

	-- 4. Squibs from impacts, split snaps, fast motion and damage.
	if primordial then
		if prevSplit <= 0.40 and splitBlend > 0.40 then
			squibBurst(body, anchorX, anchorY - 6 * scale, 7, 2.2)
		elseif body.splitReforming and splitBlend > 0.08 and splitBlend < 0.88 and body.simTick % 3 == 0 then
			-- Reforming from Split sheds droplets that streak back into the torso.
			for side = -1, 1, 2 do
				addSquib(body,
					anchorX + side * (8 + splitBlend * 15) * scale,
					anchorY + (-4 + (Body.nextUnit(body) - 0.5) * 11) * scale,
					-side * (1.2 + Body.nextUnit(body) * 0.7),
					(Body.nextUnit(body) - 0.5) * 0.7 - 0.25,
					0.46, true)
			end
		end
		if grounded and ((splitBlend > 0.18 and speedRatio > 0.85) or (meltBlend > 0.65 and labSpd > 0.1))
			and body.simTick % 9 == 0
		then
			addSquib(body,
				anchorX - moveDir * 4 * scale,
				anchorY + (if meltBlend > 0.5 then 18 else 10) * scale,
				-moveDir * (0.55 + speedRatio * 0.75),
				-0.55 - Body.nextUnit(body) * 0.60,
				0.44)
		end
	end
	if m.health < body.prevHealth and body.prevHealth - m.health >= 4 then
		squibBurst(body, anchorX, anchorY - 2 * scale, 6, 2.3)
	end

	-- Aim limb: springs toward the cursor; firing extends it and kicks recoil on each shot.
	local limb = body.profile.limb
	if limb then
		local firing = m.firing == true
		body.fireBlend = lerp(body.fireBlend, if firing then 1 else 0, if firing then 0.3 else 0.12)
		body.specialBlend = lerp(body.specialBlend, if m.special then 1 else 0, if m.special then 0.18 else 0.1)
		body.aimAngle += ((m.aimRadians - body.aimAngle + PI) % (2 * PI) - PI) * 0.32
		body.reach = lerp(body.reach, 1 + (body.fireBlend + body.specialBlend * 0.8) * 0.5, 0.25)
		if body.profile.name == "Bloom" then
			body.reach = 1 + (m.lash or 0)*0.5
		end
		body.recoil *= 0.72
		if firing and limb.interval > 0 then
			body.fireTick += 1
			if body.fireTick >= limb.interval then
				body.fireTick = 0
				body.recoil = limb.recoil
			end
		else
			body.fireTick = limb.interval
		end
	end
	body.hurt *= 0.88
	if m.health < body.prevHealth - 0.5 then
		body.hurt = 1
	end

	body.prevX, body.prevY = anchorX, anchorY
	body.prevVx, body.prevVy = horizontalSpeed, verticalSpeed
	body.prevGrounded = grounded
	body.prevHealth = m.health

	advanceSquibs(world, body, anchorX, anchorY, scale)
	if body.simTick % 2 == 0 then
		advanceFloor(world, body)
	end
end

-- Advance the visual simulation by real elapsed time in fixed 60 Hz steps (at most five).
-- Returns true when at least one step ran and the body needs rasterizing again.
function Body.advance(world: WorldCollision.World, body: Body, m: Motion, dt: number, clockSeconds: number): boolean
	body.facingLeft, body.scale, body.reabsorb, body.primordial = m.facingLeft, m.scale, m.reabsorb, m.primordial
	if not m.alive then
		body.initialized = false
		table.clear(body.squibs)
		return false
	end
	if not body.initialized or abs(m.x - body.prevX) > 96 or abs(m.y - body.prevY) > 96 then
		reset(body, m, clockSeconds)
		step60(world, body, m)
		return true
	end
	local elapsed = clamp(dt, 0, 0.08)
	if elapsed < 0.002 then
		return false
	end
	body.accumulator += elapsed
	body.time += elapsed
	local fixed = 1 / 60
	local steps = 0
	while body.accumulator >= fixed and steps < 5 do
		body.accumulator -= fixed
		step60(world, body, m)
		steps += 1
	end
	if steps == 5 and body.accumulator > fixed then
		body.accumulator = 0
	end
	return steps > 0
end

return Body
