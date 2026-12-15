--!strict
--!native

-- Port of VoidProceduralModel.EvaluateArtGrid and RaycastPixelHitbox. The server evaluates the
-- primordial silhouette on a 44 × 36 art-cell grid so Split's open channel and Melt's low slug
-- are the real hurtbox, matching what the client draws.

local Field = require("./VoidField")

export type Pose = "Normal" | "Split" | "Melt"
export type Params = {
	time: number,
	vx: number,
	vy: number,
	grounded: boolean,
	facingLeft: boolean,
	pose: Pose,
	poseBlend: number,
	reabsorb: number,
}

local Hitbox = {}

local WIDTH, HEIGHT = 44, 36
local ORIGIN_X, ORIGIN_Y = 44, 44
local FEET = Field.FeetLocalY
local SOURCE_TICKS = 30
local MAX_BLEND = 12

Hitbox.Width = WIDTH
Hitbox.Height = HEIGHT
Hitbox.OriginX = ORIGIN_X
Hitbox.OriginY = ORIGIN_Y

local sin, cos, abs, max, min, clamp, sign = math.sin, math.cos, math.abs, math.max, math.min, math.clamp, math.sign

local function walkWeight(speedPerSourceTick: number): number
	local u = clamp((speedPerSourceTick - 0.36) / 1.85, 0, 1)
	return u * u * (3 - 2 * u)
end
Hitbox.walkWeight = walkWeight

local OX = { -1.5, 1.5, -1.0, 1.6 }
local OY = { 0.0, -5.0, -11.0, -18.0 }
local RADIUS = { 1.40, 1.55, 1.55, 1.40 }
local CRAWL_X = { -12.5, -4.2, 4.2, 11.8 }
local CRAWL_CLEAR = { 2.6, 4.6, 5.2, 4.2 }
local CRAWL_RADIUS = { 0.92, 1.18, 1.26, 1.14 }
local SPLIT_PUSH = { 9.0, 11.0, 12.0, 13.0 }
local LEG_BIAS = { -13.5, -8.5, -3.2, 3.2, 8.5, 13.5 }
local HIP_Y = { -11.5, -5.5, 0.5, 0.5, -5.5, -11.5 }
local HIP_X = { -4.6, -3.8, -2.2, 2.2, 3.8, 4.6 }
local PEEL = { -6.5, -4.5, -2.2, 2.2, 4.5, 6.5 }
local DROP = { 3.5, 2.5, 1.5, 1.5, 2.5, 3.5 }

local function blends(p: Params): (number, number)
	local blend = clamp(p.poseBlend / MAX_BLEND, 0, 1)
	return (if p.pose == "Split" then blend else 0), (if p.pose == "Melt" then blend else 0)
end

local function carveSplitChannel(g: Field.Grid, splitBlend: number)
	local carve = clamp((splitBlend - 0.42) / 0.28, 0, 1)
	local w = g.w
	for gy = 0, g.h - 1 do
		local cellY = gy * 2 + 1 - ORIGIN_Y
		if cellY < 1.5 then
			local taper = clamp((2.5 - cellY) / 7.5, 0.26, 1)
			local halfGap = 7.0 * carve * taper
			local row = gy * w
			for gx = 0, w - 1 do
				local cellX = gx * 2 + 1 - ORIGIN_X
				if abs(cellX) < halfGap then
					Field.setDensity(g, row + gx, 0)
					Field.setKind(g, row + gx, Field.Empty)
				end
			end
		end
	end

	-- Highlight only contiguous inward-facing torn seam walls with raw team ichor.
	for gy = 0, g.h - 1 do
		local cellY = gy * 2 + 1 - ORIGIN_Y
		if cellY < 1.5 then
			local row = gy * w
			for gx = 1, w - 2 do
				local index = row + gx
				local cellX = gx * 2 + 1 - ORIGIN_X
				if Field.isSolid(g, index) and abs(cellX) <= 11 then
					local innerEmpty = if cellX < 0 then not Field.isSolid(g, index + 1) else not Field.isSolid(g, index - 1)
					local outerSolid = if cellX < 0 then Field.isSolid(g, index - 1) else Field.isSolid(g, index + 1)
					if innerEmpty and outerSolid then
						Field.setKind(g, index, Field.ExposedCore)
					end
				end
			end
		end
	end
end

local function braidedSplitBundles(g: Field.Grid, t: number, waistX: number, waistY: number, crownY: number, splitBlend: number)
	if splitBlend > 0.10 then
		for side = -1, 1, 2 do
			for k = 0, 2 do
				local u = 0.28 + k * 0.29
				local ax = waistX + side * (u ^ 1.05 * 18.0) * splitBlend
				local ay = waistY + (crownY - waistY) * u + max(0, u - 0.30) * 9.5 * splitBlend
				local wave1 = sin(t * 7.2 + k * 2.0 + side * 1.2)
				local wave2 = cos(t * 9.0 + k * 1.4 - side)
				local tx = ax + side * (13.5 + (k % 2) * 3.2) * splitBlend
				local ty = ay + wave1 * 4.5 - (k - 1) * 2.4
				local mx = (ax + tx) * 0.48 + side * 2.0
				local my = (ay + ty) * 0.45 - wave2 * 3.2
				Field.taperedTendril(g, ORIGIN_X, ORIGIN_Y, ax, ay, mx, my, tx, ty,
					1.48 * splitBlend, 0.72 * splitBlend, 0.35 + k * 0.12, 12)
			end
		end
	end
	-- Viscous ichor strands span the seam until it snaps open at 42%.
	if splitBlend >= 0.08 and splitBlend <= 0.42 then
		local span = 5.5 * splitBlend
		Field.tearBridge(g, ORIGIN_X, ORIGIN_Y, waistX - span, waistY - 14, waistX + span, waistY - 12, 1.20)
		Field.tearBridge(g, ORIGIN_X, ORIGIN_Y, waistX - span * 0.8, waistY - 7, waistX + span * 0.8, waistY - 8, 1.30)
	end
end

function Hitbox.newGrid(): Field.Grid
	return Field.newGrid(WIDTH, HEIGHT, true, false)
end

function Hitbox.evaluate(p: Params, g: Field.Grid)
	Field.clear(g)
	local aimFacing = if p.facingLeft then -1 else 1
	local spdPerTick = abs(p.vx) / SOURCE_TICKS
	local moveDir = if spdPerTick > 0.15 then sign(p.vx) else aimFacing
	local speedRatio = clamp(spdPerTick / 6.0, 0, 1.35)
	local vyRatio = clamp(p.vy / 260, -1.2, 1.2)
	local t = p.time
	local splitBlend, meltBlend = blends(p)
	local idleBlend = if p.grounded then (1 - splitBlend) * (1 - meltBlend) else 0
	local hoverFlow = clamp(p.vx / 180, -1.35, 1.35) * 5.05 * idleBlend
	local breatheY = 0.60 * sin(t * 2.8)
	local swayX = 0.55 * sin(t * 2.3) + aimFacing * (1.15 * speedRatio + 1.4 * idleBlend)

	-- Pass A: the slim hovering sheath and the M2 crawl slug.
	local slugDir = if spdPerTick > 0.15 then moveDir else aimFacing
	local coreVis = clamp(1 - splitBlend * 2.8, 0, 1)
	local fluidWeight = max((0.65 + 0.31 * idleBlend) * coreVis, meltBlend)
	local fluidScaleMod = 0.88 + 0.22 * idleBlend + 0.48 * meltBlend + 0.05 * p.reabsorb
	if fluidWeight > 0.02 then
		for i = 1, 4 do
			local side = if i % 2 == 1 then -1 else 1
			local index = i - 1
			local tx = swayX * 0.45 + OX[i] * aimFacing + side * splitBlend * SPLIT_PUSH[i] + hoverFlow * (index * 0.38 - 0.42)
			local ty = OY[i] + breatheY + splitBlend * 3.0 - (if index >= 2 then vyRatio * 2.8 else 0)
			local slosh = t * (6.5 + speedRatio * 5.0) - index * 0.85
			local cx = slugDir * (CRAWL_X[i] + sin(slosh) * 2.0)
			local cy = FEET - CRAWL_CLEAR[i] - max(0, sin(slosh + 0.5)) * (1.8 + speedRatio * 1.4)
			local radiusScale = 1 + (CRAWL_RADIUS[i] - 1) * meltBlend
			local motionX = p.vx * 0.010 + slugDir * 1.9 * meltBlend
			local motionY = (p.vy * 0.008 - 0.35) * (1 - meltBlend)
			Field.squib(g, tx + (cx - tx) * meltBlend, ty + (cy - ty) * meltBlend, ORIGIN_X, ORIGIN_Y,
				RADIUS[i] * fluidScaleMod * fluidWeight * radiusScale, motionX, motionY, 201 + index,
				if meltBlend > 0.25 then 3.2 else 2.5)
		end
	end

	local waistY = 4.0 + meltBlend * 14.0
	if splitBlend > 0.25 and meltBlend < 0.50 then
		Field.squib(g, swayX * 0.2, waistY, ORIGIN_X, ORIGIN_Y, 1.32, 0, 0, 411, 2.0)
	end
	if meltBlend < 0.75 then
		Field.squib(g, swayX * 0.25, waistY + 0.4, ORIGIN_X, ORIGIN_Y,
			1.32 * (1 - splitBlend * 0.15) * (1 - meltBlend * 0.5), 0, 0.15, 412, 1.8)
	end
	if meltBlend > 0.05 then
		local slosh = sin(t * (7.0 + speedRatio * 7.0))
		Field.squib(g, slugDir * (9.5 + 2.4 * slosh) * meltBlend, FEET - 2.6, ORIGIN_X, ORIGIN_Y,
			1.42 * meltBlend, slugDir * 2.4, 0.2, 206, 3.4)
		Field.squib(g, -slugDir * (9.2 + 2.0 * cos(t * 6.5)) * meltBlend, FEET - 2.2, ORIGIN_X, ORIGIN_Y,
			1.24 * meltBlend, -slugDir * 2.0, 0.2, 207, 3.2)
		Field.squib(g, swayX * 0.5, FEET - 4.8, ORIGIN_X, ORIGIN_Y, 1.60 * meltBlend, slugDir * 1.5, 0, 208, 2.8)
	end

	Field.morphologicalClose(g)

	local airBlend = if p.grounded then 0 else 1
	local ascend = airBlend * clamp(-vyRatio, 0, 1)
	local descend = airBlend * clamp(vyRatio, 0, 1)
	local apex = airBlend * (1 - abs(vyRatio))

	-- Pass B: the coiled helical nest of eight cords, split peel and lateral tendrils.
	if meltBlend < 0.78 then
		local cordVis = 1 - clamp((meltBlend - 0.15) / 0.63, 0, 1)
		local crownY = -23.0 - 3.2 * ascend + 1.2 * descend + 1.5 * apex
		local coilWidth = (5.5 + 0.8 * idleBlend) * (1 - 0.28 * ascend + 0.14 * apex)
		local hunch = (1.8 + min(2.4, spdPerTick * 0.4)) * (1 - idleBlend) + 3.6 * idleBlend
		local waistX = swayX * 0.25 - hoverFlow * 0.30
		for c = 0, 7 do
			local dir = if c % 2 == 0 then 1 else -1
			local side = if c < 4 then -1 else 1
			local cNorm = if c < 4 then c / 3 else (c - 4) / 3
			for s = 0, 20 do
				local u = s / 20
				local ph = dir * (u * 9.2 - t * (4.8 + (c % 3) * 0.75)) + c * 1.05
				local torsoWidth: number
				if u < 0.18 then
					torsoWidth = 3.8 + (coilWidth * 0.85 - 3.8) * (u / 0.18)
				elseif u < 0.75 then
					torsoWidth = coilWidth * 0.85 + coilWidth * 0.15 * sin((u - 0.18) / 0.57 * math.pi * 0.5)
				else
					torsoWidth = coilWidth + (3.4 - coilWidth) * ((u - 0.75) / 0.25)
				end
				local amp = torsoWidth * (1 - splitBlend * 0.42) * cordVis
				local peel = splitBlend * side * max(0, u - 0.08) ^ 1.05 * (15.5 + cNorm * 3.5)
				local droop = splitBlend * max(0, u - 0.30) * 9.5
				local squat = meltBlend * 18.0 * u
				local hunchForward = aimFacing * sin(u * math.pi) * hunch * (1 - splitBlend * 0.7)
				local cx = waistX + sin(ph) * amp + peel + hunchForward + hoverFlow * u * 0.92
				local cy = waistY + (crownY - waistY) * u + droop + squat
					- (if u > 0.7 then clamp(-vyRatio * 2.5, 0, 3) else 0)
				Field.cord(g, ORIGIN_X, ORIGIN_Y, cx, cy, cos(ph), 1.48 * cordVis)
			end
		end
		if splitBlend > 0.04 then
			braidedSplitBundles(g, t, waistX, waistY, crownY, splitBlend)
		end
	end

	local walk = walkWeight(spdPerTick)
	if p.grounded then
		Field.restingTendrils(g, ORIGIN_X, ORIGIN_Y, swayX * 0.25 - hoverFlow * 0.30, waistY, 1, t,
			(1 - meltBlend) * (1 - splitBlend), hoverFlow)
	end

	-- Split keeps its supporting base while the upper body opens up.
	local plantWeight = if p.grounded then splitBlend else 1
	if meltBlend < 0.80 and plantWeight > 0.02 then
		local legWeight = plantWeight * (1 - clamp((meltBlend - 0.15) / 0.65, 0, 1))
		local moving = walk > 0.01
		for i = 1, 6 do
			local index = i - 1
			local baseOffset = LEG_BIAS[i]
			local strideReach = if moving then 3.5 + min(7.5, spdPerTick * 1.1) else 0
			local rawPhase = t * (1.25 + speedRatio * 1.95) + index * 0.37
			local u = rawPhase - math.floor(rawPhase)
			local footX: number, footY: number
			local swinging = false
			if p.grounded then
				if not moving then
					footX, footY = baseOffset, FEET - 1
				elseif u < 0.65 then
					footX = baseOffset + moveDir * strideReach * (1 - 2 * (u / 0.65))
					footY = FEET - 1
				else
					swinging = true
					local swing = (u - 0.65) / 0.35
					footX = baseOffset + moveDir * strideReach * (-1 + 2 * swing)
					footY = FEET - 1 - sin(swing * math.pi) * (3.2 + speedRatio * 4.5)
				end
			else
				local comet = (index - 2.5) * (1.5 + 2.5 * descend + 1.2 * apex)
				footX = swayX * 0.25 + comet - moveDir * speedRatio * (4.0 * ascend + 1.8)
					+ sin(t * 8.5 + index * 1.4) * (1.8 + 2.0 * apex)
				footY = FEET - 4 + 5.5 * ascend - 2.5 * apex - descend
			end
			local outward = if index < 3 then -1 else 1
			local hipX = swayX * 0.25 + HIP_X[i] + PEEL[i] * splitBlend
			local hipY = waistY + HIP_Y[i] + DROP[i] * splitBlend
			local dx, dy = footX - hipX, footY - hipY
			local c1x = hipX + dx * 0.26 + airBlend * (index - 2.5) * 1.1
				+ (1 - airBlend) * (if swinging then moveDir * 2.6 else outward * 2.4)
			local c1y = hipY + dy * 0.34 + (if swinging and p.grounded then -1.8 else 1.0)
			local c2x = footX - dx * 0.22 + (1 - airBlend) * (if swinging then -moveDir * 1.6 else outward * 1.5)
			local c2y = footY - dy * 0.22 + 0.8
			Field.cubicTendril(g, ORIGIN_X, ORIGIN_Y, hipX, hipY, c1x, c1y, c2x, c2y, footX, footY,
				2.25 * legWeight, 0.82 * legWeight, if index % 2 == 0 then 0.34 else 0.10, 16, 0.82)
		end
	end

	-- Past 42% the center channel snaps open so shots pass cleanly through.
	if splitBlend > 0.42 then
		carveSplitChannel(g, splitBlend)
	end
end

function Hitbox.broadPhase(p: Params, x: number, y: number, scale: number): (number, number, number, number)
	local splitBlend, meltBlend = blends(p)
	local left, top, right, bottom = -18, -25, 18, 24
	if p.pose == "Melt" and meltBlend >= 0.85 then
		left, top, right, bottom = -20, 10, 20, 24
	elseif p.pose == "Split" and splitBlend > 0.1 then
		left, top, right, bottom = -33, -24, 33, 24
	end
	local s = max(0.25, scale)
	return x + left * s, y + top * s, x + right * s, y + bottom * s
end

local function sampleSolid(g: Field.Grid, localX: number, localY: number): boolean
	local gx = math.floor((localX + ORIGIN_X) * 0.5)
	local gy = math.floor((localY + ORIGIN_Y) * 0.5)
	if gx < 0 or gx >= WIDTH or gy < 0 or gy >= HEIGHT then
		return false
	end
	return Field.isSolid(g, gy * WIDTH + gx)
end

function Hitbox.isPointSolid(g: Field.Grid, x: number, y: number, px: number, py: number, scale: number): boolean
	local s = max(0.25, scale)
	return sampleSolid(g, (x - px) / s, (y - py) / s)
end

local function slab(start: number, delta: number, low: number, high: number): (number, number)
	if abs(delta) < 0.0001 then
		if start < low or start > high then
			return math.huge, -math.huge
		end
		return -math.huge, math.huge
	end
	local a, b = (low - start) / delta, (high - start) / delta
	return min(a, b), max(a, b)
end

-- Fraction along the segment (x, y) → (x + dx, y + dy) where a shot of the given radius first
-- touches an already evaluated silhouette, sampled once per world pixel.
function Hitbox.segmentHit(p: Params, g: Field.Grid, px: number, py: number, scale: number,
	x: number, y: number, dx: number, dy: number, radius: number): number?
	local length = math.sqrt(dx * dx + dy * dy)
	if length <= 0.0001 then
		return if Hitbox.isPointSolid(g, x, y, px, py, scale) then 0 else nil
	end
	local left, top, right, bottom = Hitbox.broadPhase(p, px, py, scale)
	local pad = max(0, radius)
	local dirX, dirY = dx / length, dy / length
	local x0, x1 = slab(x, dirX, left - pad, right + pad)
	local y0, y1 = slab(y, dirY, top - pad, bottom + pad)
	local enter, leave = max(x0, y0, 0), min(x1, y1, length)
	if enter > leave then
		return nil
	end
	local thick = pad > 0.25
	local distance = enter
	while distance <= leave + 0.001 do
		local at = min(distance, leave)
		local sx, sy = x + dirX * at, y + dirY * at
		if Hitbox.isPointSolid(g, sx, sy, px, py, scale)
			or (thick and (Hitbox.isPointSolid(g, sx + pad, sy, px, py, scale)
				or Hitbox.isPointSolid(g, sx - pad, sy, px, py, scale)
				or Hitbox.isPointSolid(g, sx, sy + pad, px, py, scale)
				or Hitbox.isPointSolid(g, sx, sy - pad, px, py, scale)))
		then
			return at / length
		end
		distance += 1
	end
	return nil
end

return table.freeze(Hitbox)
