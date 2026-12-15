--!strict
--!native

-- Port of VoidProceduralPlayerRenderer.RasterizePrimordialCanvas. Builds Void's body on a
-- 76 × 60 world-aligned art-cell canvas and shades it with the two-tone mantle shader.

local ArenaQuery = require("../Levels/ArenaQuery")
local WorldCollision = require("../Sim/WorldCollision")
local Field = require("./VoidField")
local Body = require("./VoidBody")
local Palette = require("./VoidPalette")
local Elements = require("./RigElements")

local Raster = {}

local CELL_W, CELL_H = 76, 60
local ORIGIN_CELL_X, ORIGIN_CELL_Y = 38, 32
local PIXEL_W, PIXEL_H = CELL_W * 2, CELL_H * 2
local FEET = Field.FeetLocalY
local SURFACE = Field.SurfaceThreshold

Raster.CellWidth = CELL_W
Raster.CellHeight = CELL_H
Raster.OriginCellX = ORIGIN_CELL_X
Raster.OriginCellY = ORIGIN_CELL_Y

export type Canvas = {
	grid: Field.Grid,
	colors: buffer, -- one RGBA word per art cell, zero when empty
	teamClass: buffer,
	crawlFloor: { number },
	pourFloor: { number },
	columnSurface: { number },
	baseGx: number,
	baseGy: number,
	tags: buffer, -- elemental features: flame, crystal, limb, tentacle, drip, core
	before: buffer,
	drawScale: number,
	anchorCellX: number,
	anchorCellY: number,
	minCx: number,
	maxCx: number,
	minCy: number,
	maxCy: number,
	prevMinCy: number,
	prevMaxCy: number,
}

local sin, cos, abs, sqrt, max, min, clamp, floor = math.sin, math.cos, math.abs, math.sqrt, math.max, math.min, math.clamp, math.floor
local PI = math.pi
local NAN = 0 / 0
local lerp, smooth = Body.lerp, Body.smooth
local readf32, writef32, readu8, writeu8 = buffer.readf32, buffer.writef32, buffer.readu8, buffer.writeu8
local readu32, writeu32 = buffer.readu32, buffer.writeu32

local HIP_Y = { -11.5, -5.5, 0.5, 0.5, -5.5, -11.5 }
local HIP_X = { -4.6, -3.8, -2.2, 2.2, 3.8, 4.6 }
local PEEL = { -6.5, -4.5, -2.2, 2.2, 4.5, 6.5 }
local DROP = { 3.5, 2.5, 1.5, 1.5, 2.5, 3.5 }
local CRAWL_RADIUS = { 0.92, 1.18, 1.26, 1.14 }

local function finite(x: number): boolean
	return x == x and x ~= math.huge and x ~= -math.huge
end

function Raster.newCanvas(): Canvas
	return {
		grid = Field.newGrid(CELL_W, CELL_H, true, true),
		colors = buffer.create(CELL_W * CELL_H * 4),
		teamClass = buffer.create(CELL_W * CELL_H),
		crawlFloor = table.create(CELL_W, NAN),
		pourFloor = table.create(CELL_W, NAN),
		columnSurface = table.create(CELL_W, 0),
		baseGx = 0,
		baseGy = 0,
		tags = buffer.create(CELL_W * CELL_H),
		before = buffer.create(CELL_W * CELL_H * 4),
		drawScale = 1,
		anchorCellX = 0,
		anchorCellY = 0,
		minCx = CELL_W,
		maxCx = -1,
		minCy = CELL_H,
		maxCy = -1,
		prevMinCy = 0,
		prevMaxCy = CELL_H - 1,
	}
end

-- Cubic flow spine through four control points, with its unit normal.
local function flowSpine(tx: number, ty: number, bx: number, by: number, sx: number, sy: number, cx: number, cy: number,
	u: number): (number, number, number, number)
	local v = 1 - u
	local tanX = v * v * (bx - tx) + 2 * v * u * (sx - bx) + u * u * (cx - sx)
	local tanY = v * v * (by - ty) + 2 * v * u * (sy - by) + u * u * (cy - sy)
	local length = max(sqrt(tanX * tanX + tanY * tanY), 0.01)
	local px = v * v * v * tx + 3 * v * v * u * bx + 3 * v * u * u * sx + u * u * u * cx
	local py = v * v * v * ty + 3 * v * v * u * by + 3 * v * u * u * sy + u * u * u * cy
	return px, py, -tanY / length, tanX / length
end

local function groundContactCell(g: Field.Grid, cx: number, floorY: number, coverage: number)
	local cy = math.ceil((floorY - 1) / 2) - 1
	if cx < 0 or cx >= CELL_W or cy < 0 or cy >= CELL_H then
		return
	end
	local normY = g.normY :: buffer
	local index = cy * CELL_W + cx
	writef32(g.density, index * 4, max(readf32(g.density, index * 4), coverage))
	writef32(normY, index * 4, -0.85)
	if cy > 0 and coverage > 0.58 then
		local above = index - CELL_W
		writef32(g.density, above * 4, max(readf32(g.density, above * 4), coverage * 0.75))
		writef32(normY, above * 4, -0.85)
		Field.markDirty(g, cx, cy - 1, cx, cy)
	else
		Field.markDirty(g, cx, cy, cx, cy)
	end
end

local function landingSplash(world: WorldCollision.World, body: Body.Body, g: Field.Grid, anchorX: number, anchorY: number,
	bodyX: number, bodyY: number, scale: number, geomScale: number)
	local age = body.simTick - body.landingSplashTick
	if #body.contacts == 0 or age >= Body.LandingSplashDuration then
		return
	end
	local toCanvas = geomScale / scale
	local progress = age / Body.LandingSplashDuration
	local fade = 1 - progress
	local strength = body.landingSplashStrength
	local wettingStep = 2 / toCanvas
	for _, contact in body.contacts do
		local surfaceY = ArenaQuery.surfaceY(world, contact.x, contact.y, 2 * scale, 2 * scale)
		if not surfaceY then
			continue
		end
		local startX = bodyX + (contact.x - anchorX) * toCanvas
		local startY = bodyY + (surfaceY - anchorY) * toCanvas
		for side = -1, 1, 2 do
			local bias = if contact.spray == 0 or contact.spray == side then 1 else 0.47
			local spread = (4.5 + (6 + 15 * progress) * strength) * bias * scale
			local lastSurfaceY: number = surfaceY
			-- Follow each exposed column and stop at gaps or steep edges.
			local distance = 0
			while distance <= spread do
				local worldX = contact.x + side * distance
				local found = ArenaQuery.surfaceY(world, worldX, lastSurfaceY, 3.2 * scale, 3.2 * scale)
				if not found then
					break
				end
				lastSurfaceY = found
				local floorY = bodyY + (found - anchorY) * toCanvas
				local cx = floor((startX + side * distance * toCanvas) / 2)
				local column = (1 - 0.64 * distance / spread) * (0.35 + 0.65 * fade)
				groundContactCell(g, cx, floorY, column)
				distance += wettingStep
			end
			local extension = (7 + (7 + 10 * progress) * strength) * bias * geomScale * side
			local lift = (3.5 + 10 * strength) * (0.75 + 0.25 * bias) * fade * geomScale
			Field.cubicTendril(g, 0, 0,
				startX, startY - geomScale,
				startX + 0.20 * extension, startY - 0.33 * lift,
				startX + 0.58 * extension, startY - lift,
				startX + extension, startY - 0.53 * lift,
				(1.8 + strength) * fade * geomScale, 0.65 * fade * geomScale, 0.48, 14, 0.9)
		end
	end
end

-- Rasterize the body around the rendered anchor. Cell colors land in canvas.colors.
function Raster.rasterize(world: WorldCollision.World, body: Body.Body, canvas: Canvas, team: WorldCollision.Team,
	anchorX: number, anchorY: number, core: string?)
	local g = canvas.grid
	Field.clear(g)
	local zBuf = g.zBuf :: buffer
	local normX = g.normX :: buffer
	local normY = g.normY :: buffer
	local density = g.density

	local scale = max(Body.MinScale, body.scale)
	local geomScale = clamp(scale, 0.38, 1.30)
	local anchorCellX = floor(anchorX * 0.5)
	local anchorCellY = floor(anchorY * 0.5)
	local baseGx = anchorCellX - ORIGIN_CELL_X
	local baseGy = anchorCellY - ORIGIN_CELL_Y
	canvas.baseGx, canvas.baseGy = baseGx, baseGy
	canvas.anchorCellX, canvas.anchorCellY = anchorCellX, anchorCellY
	canvas.drawScale = scale / geomScale
	local originPxX, originPxY = baseGx * 2, baseGy * 2

	local splitBlend = body.splitBlend
	local crawlBlend = body.meltBlend
	local grounded = body.prevGrounded
	local jumpFold = smooth(0, 1, body.jumpFold) * (1 - crawlBlend) * (1 - splitBlend)
	local landingPour = if grounded and #body.contacts > 0 then 1 - body.jumpPourTicks / Body.JumpPourDuration else 0
	local meltBlend = crawlBlend + jumpFold
	local invScale = 1 / scale
	local invGeom = 1 / max(0.35, geomScale)
	local vxPerTick = body.prevVx / Body.SourceTicksPerSecond * invScale
	local labVx = clamp(vxPerTick / 6.0, -1.35, 1.35) * 2.15
	local labSpd = abs(labVx)
	local aimFacing = if body.facingLeft then -1 else 1
	local moveDir = if labSpd > 0.10 then math.sign(labVx) else aimFacing
	local speedRatio = clamp(labSpd / 2.15, 0, 1.35)
	local vyNorm = clamp(body.prevVy / 240, -1.25, 1.25)
	local t = body.time
	local idleBlend = (1 - body.airBlend) * (1 - splitBlend) * (1 - meltBlend)
	local profile = body.profile
	local isVoid = profile.name == "Void"
	local plantWeight = if profile.alwaysPlant then 1 elseif grounded then splitBlend else 0
	local reabsorb = body.reabsorb
	buffer.fill(canvas.tags, 0, 0)

	local function toCanvasX(worldX: number): number
		return (worldX - anchorX) * invScale * geomScale + (anchorX - originPxX)
	end
	local function toCanvasY(worldY: number): number
		return (worldY - anchorY) * invScale * geomScale + (anchorY - originPxY)
	end

	-- Settled floor tar inside the window welds into the body's liquid.
	for _, cell in body.floor do
		if cell.amount >= 0.14 then
			local cx, cy = cell.gx - baseGx, cell.gy - baseGy
			if cx >= 0 and cx < CELL_W and cy >= 0 and cy < CELL_H then
				local offset = (cy * CELL_W + cx) * 4
				writef32(density, offset, max(readf32(density, offset), cell.amount))
				writef32(normY, offset, -0.6)
				Field.markDirty(g, cx, cy, cx, cy)
			end
		end
	end

	-- Pass A: slim hovering sheath, tentacle roots, crawl slug and free squibs.
	local airBlend = body.airBlend
	local ascend = airBlend * clamp(-vyNorm * 1.32, 0, 1)
	local descend = airBlend * clamp(vyNorm * 1.32, 0, 1)
	local apex = airBlend - ascend - descend
	local slugDir = if labSpd > 0.12 then moveDir else aimFacing
	local bend = body.jumpArcBend
	local reach = if grounded then 1 else smooth(0, 0.87, (vyNorm - 0.44) / 0.55)
	local crawlArc = crawlBlend * airBlend
	local gx, gy = table.create(4, 0), table.create(4, 0)

	local coreVis = clamp(1 - splitBlend * 2.8, 0, 1)
	local fluidWeight = if not isVoid then meltBlend else max(lerp(0.65, 0.96, idleBlend) * coreVis, meltBlend)
	local fluidScale = lerp(0.88, 1.08, idleBlend) + meltBlend * 0.50 + 0.04 * reabsorb
		+ 0.14 * apex - 0.16 * ascend + 0.14 * body.landingCompression
	for i, globule in body.globules do
		local px, py = toCanvasX(globule.x), toCanvasY(globule.y)
		gx[i], gy[i] = px, py
		if fluidWeight > 0.02 then
			local slosh = t * (7.0 + speedRatio * 3.5) - (i - 1) * 0.85
			local meltMotionX = slugDir * (1.85 + 0.65 * cos(slosh))
			local motionX = lerp(globule.vx * invScale * 1.45, meltMotionX, meltBlend)
			local motionY = globule.vy * invScale * 1.45 * (1 - meltBlend * (1 - airBlend) * 0.85)
				- ascend * lerp(2.0, 2.8, meltBlend)
			local radiusScale = 1 + (CRAWL_RADIUS[i] - 1) * meltBlend
			Field.squib(g, px, py, 0, 0,
				max(if meltBlend > 0.3 then 0.58 else 0.35, globule.scale * fluidScale * fluidWeight * radiusScale * geomScale)
					* (1 - jumpFold) * (1 - 0.36 * crawlBlend),
				motionX, motionY, globule.seed, if meltBlend > 0.25 then 3.4 else globule.maxStretch, baseGx, baseGy)
		end
	end

	local baseFootY = anchorY + FEET * scale
	local groundedCenterY = if grounded then Body.terrainY(body, anchorX, baseFootY) else baseFootY
	local centerSlope = if grounded then (groundedCenterY - baseFootY) * invScale * 0.45 else 0
	local flex = 1 - 0.8 * splitBlend
	local waistRelY = (4.0 + body.glideBobY * 0.6 + body.hoverY + centerSlope
		+ (ascend * 3.2 - apex * 5.6 - descend * 2.4) * flex + 8.2 * body.landingCompression) * geomScale
	local waistX = (anchorX - originPxX) + (body.coreLagX * 0.25 - body.glideLeanX * 0.30) * geomScale
	local waistY = (anchorY - originPxY) + waistRelY
	local bodyX = anchorX - originPxX
	local bodyY = anchorY - originPxY
	local jumpTailX, jumpTailY = 0, 0
	local crawlTailX, crawlTailY = 0, 0

	if jumpFold > 0.04 and landingPour > 0.22 then
		local poolSurface = Body.landingSurface(world, anchorX, baseFootY, scale)
		if poolSurface then
			local pooled = smooth(0, 1, (landingPour - 0.22) / 0.78) * jumpFold
			local poolY = bodyY + ((poolSurface - anchorY) * invScale - 2.5 - 10 * (1 - body.jumpFold)) * geomScale
			for i = -1, 1 do
				Field.squib(g, bodyX + i * 4.7 * geomScale, poolY, 0, 0, 1.45 * pooled * geomScale,
					-i * 0.55, 0, 329 + i, 2.4, baseGx, baseGy)
			end
		end
	end

	if isVoid and meltBlend < 0.78 then
		local sheathFade = 1 - clamp((meltBlend - 0.15) / 0.63, 0, 1)
		Field.squib(g, waistX, waistY + 1.2 * geomScale, 0, 0,
			max(0.45, 1.48 * sheathFade * (1 - splitBlend * 0.15) * geomScale) * profile.sheath, 0, 0.2, 412, 1.8, baseGx, baseGy)
		local legVisA = plantWeight * (1 - clamp((meltBlend - 0.15) / 0.65, 0, 1))
		if legVisA > 0.25 and isVoid then
			for i, root in body.roots do
				local hx = waistX + (HIP_X[i] + PEEL[i] * splitBlend) * geomScale
				local hy = waistY + (HIP_Y[i] + DROP[i] * splitBlend) * geomScale
				local fx, fy = toCanvasX(root.footX), toCanvasY(root.footY)
				Field.squib(g, lerp(hx, fx, 0.14), lerp(hy, fy, 0.14), 0, 0, max(0.38, 1.05 * legVisA * geomScale),
					(fx - hx) * 0.14, (fy - hy) * 0.14, 430 + i - 1, 2.1, baseGx, baseGy)
			end
		end
	end

	-- A broad collar spreads from the waist on impact, then gathers back in.
	if isVoid and body.landingCompression > 0.02 and meltBlend < 0.78 then
		local settle = body.landingCompression * (1 - meltBlend)
		local floorY = bodyY + (groundedCenterY - anchorY) * invScale * geomScale
		for i = -1, 1 do
			Field.squib(g, waistX + i * (4 + settle * 8) * geomScale,
				lerp(waistY, floorY - 2 * geomScale, settle * (if profile.hover > 0 then 0.25 else 0.85)),
				0, 0, (0.45 + settle) * geomScale, i * settle * 3, 0, 475 + i, 2.7, baseGx, baseGy)
		end
	end

	if splitBlend > 0.25 and meltBlend < 0.50 then
		Field.squib(g, waistX, waistY, 0, 0, 1.22 * geomScale, 0, 0, 411, 1.8, baseGx, baseGy)
	end

	local crawlFloor = canvas.crawlFloor
	for cx = 1, CELL_W do
		crawlFloor[cx] = NAN
	end
	if grounded and crawlBlend > 0.04 then
		local toWorld = invGeom * scale
		local halfWidth = 20 * geomScale
		for cx = 0, CELL_W - 1 do
			local localX = (cx + 0.5) * 2 - bodyX
			if abs(localX) <= halfWidth then
				local worldX = anchorX + localX * toWorld
				local estimated = Body.terrainY(body, worldX, baseFootY)
				local surfaceY = Body.landingSurface(world, worldX, estimated, scale)
				if surfaceY then
					local canvasY = bodyY + (surfaceY - anchorY) / toWorld
					crawlFloor[cx + 1] = canvasY
					groundContactCell(g, cx, canvasY, (0.82 - 0.46 * abs(localX) / halfWidth) * crawlBlend)
				end
			end
		end
	end

	-- Free squibs weld sticky liquid bridges into the body and the floor pools.
	for _, sq in body.squibs do
		local sx, sy = toCanvasX(sq.x), toCanvasY(sq.y)
		if sx >= -10 and sx < PIXEL_W + 10 and sy >= -10 and sy < PIXEL_H + 10 then
			Field.squib(g, sx, sy, 0, 0, max(0.42, sq.scale * 1.15 * geomScale), sq.vx, sq.vy, sq.seed, 3.8, baseGx, baseGy)
		end
	end

	-- Weld only the liquid. Cords and tentacles are stamped afterwards so they stay crisp.
	Field.morphologicalClose(g)

	local cordVis = 1 - clamp((meltBlend - 0.15) / 0.55, 0, 1)
	local crownOffset = profile.cordCrown + body.glideBobY * 0.45 + body.hoverY
		+ flex * (-7.2 * ascend + 6.6 * apex + 5.2 * descend) + body.landingCompression * 10
	local crownY = (anchorY - originPxY) + crownOffset * geomScale

	if cordVis > 0.04 and profile.cordCount > 0 then
		local cordCount = profile.cordCount
		local half = cordCount // 2
		local coilWidth = profile.cordWidth * lerp(5.5, 6.3, idleBlend)
			* (1 + flex * (-0.34 * ascend + 0.34 * apex + 0.18 * descend) + 0.27 * body.landingCompression) * geomScale
		local hunch = lerp(1.8 + speedRatio * 1.4, 3.6, idleBlend) * geomScale
		for c = 0, cordCount - 1 do
			local dir = if c % 2 == 0 then 1 else -1
			local side = if c < half then -1 else 1
			local cNorm = if c < half then c / max(1, half - 1) else (c - half) / max(1, cordCount - half - 1)
			for s = 0, 22 do
				local u = s / 22
				local ph = dir * (u * 9.2 - t * (4.8 + (c % 3) * 0.75)) + c * 1.05
				local torsoWidth: number
				if u < 0.18 then
					torsoWidth = lerp(3.8 * geomScale, coilWidth * 0.85, u / 0.18)
				elseif u < 0.75 then
					torsoWidth = lerp(coilWidth * 0.85, coilWidth, sin((u - 0.18) / 0.57 * PI * 0.5))
				else
					torsoWidth = lerp(coilWidth, 3.4 * geomScale, (u - 0.75) / 0.25)
				end
				local amp = torsoWidth * (1 - splitBlend * 0.42) * cordVis
				local peel = splitBlend * side * max(0, u - 0.08) ^ 1.05 * (15.5 + cNorm * 3.5) * geomScale
				local droop = splitBlend * max(0, u - 0.30) * 9.5 * geomScale
				local squat = meltBlend * 18.0 * u * geomScale
				local hunchForward = aimFacing * sin(u * PI) * hunch * (1 - splitBlend * 0.7)
				local airBend = flex * moveDir * u * (5.5 * ascend - 6 * descend) + sin(t * 8 - u * 4) * u * 3.4 * apex
				local idleBend = idleBlend * sin(t * 4.3 - u * 4.5) * 4.2 * u
				local cx = waistX + sin(ph) * amp + peel + hunchForward
					+ (body.coreLagX * u * 0.45 + airBend + idleBend + body.glideLeanX * u * 0.92) * geomScale
				local cy = lerp(waistY, crownY, u) + droop + squat
				Field.cord(g, 0, 0, cx, cy, cos(ph), profile.cordRadius * cordVis * geomScale)
			end
		end

		-- Six whipping lateral tendrils open with Split, three per side, with one-cell tips.
		if splitBlend > 0.10 then
			for side = -1, 1, 2 do
				for k = 0, 2 do
					local u = 0.28 + k * 0.29
					local ax = waistX + side * (u ^ 1.05 * 18.0) * splitBlend * geomScale
					local ay = lerp(waistY, crownY, u) + max(0, u - 0.30) * 9.5 * splitBlend * geomScale
					local wave1 = sin(t * 7.2 + k * 2.0 + side * 1.2)
					local wave2 = cos(t * 9.0 + k * 1.4 - side)
					local tx = ax + side * (13.5 + (k % 2) * 3.2) * splitBlend * geomScale
					local ty = ay + (wave1 * 4.5 - (k - 1) * 2.4) * geomScale
					local mx = lerp(ax, tx, 0.48) + side * 2.0 * geomScale
					local my = lerp(ay, ty, 0.45) - wave2 * 3.2 * geomScale
					Field.taperedTendril(g, 0, 0, ax, ay, mx, my, tx, ty,
						1.48 * splitBlend * geomScale, 0.72 * splitBlend * geomScale, 0.35 + k * 0.12, 12)
				end
			end
		end

		-- Sticky ichor tear strands stretch across the center while opening or reforming.
		if (splitBlend >= 0.08 and splitBlend <= 0.45) or (body.splitReforming and splitBlend >= 0.08 and splitBlend <= 0.56) then
			local span = 5.5 * splitBlend * geomScale
			Field.tearBridge(g, 0, 0, waistX - span, waistY - 14 * geomScale, waistX + span, waistY - 12 * geomScale, 1.20 * geomScale)
			Field.tearBridge(g, 0, 0, waistX - span * 0.8, waistY - 7 * geomScale, waistX + span * 0.8, waistY - 8 * geomScale, 1.30 * geomScale)
		end
	end

	if profile.restingTendrils then
		Field.restingTendrils(g, 0, 0, waistX, waistY, geomScale, t, idleBlend, body.glideLeanX)
	end
	if not isVoid then
		Elements.stampBody(body, canvas, toCanvasX, toCanvasY, geomScale)
	end
	if profile.name ~= "Bloom" then
		landingSplash(world, body, g, anchorX, anchorY, bodyX, bodyY, scale, geomScale)
	end

	if crawlBlend > 0.04 then
		local direction = lerp(slugDir, body.crawlFlowDirection, airBlend)
		local flowScale = crawlBlend * geomScale
		crawlTailX = gx[1] - direction * (2.4 + 2.6 * airBlend + 6.3 * ascend) * flowScale
		crawlTailY = gy[1] + 3 * airBlend * flowScale
		local bellyX = gx[2] - direction * 2 * flowScale
		local bellyY = gy[2] - (2.1 + 2.7 * airBlend + 2 * apex) * flowScale
		local shoulderX = gx[3] + direction * 2.6 * flowScale
		local shoulderY = gy[3] + (-2.2 - 5.6 * airBlend + 2 * ascend) * flowScale
		local crestX = gx[4] + direction * (2 + 1.5 * airBlend) * flowScale
		local crestY = gy[4] + (0.35 + 0.65 * airBlend + 4 * descend) * flowScale
		local crestWorldX = anchorX + (crestX - bodyX) * invGeom * scale
		local crestSurface: number? = baseFootY
		if grounded then
			crestSurface = Body.landingSurface(world, crestWorldX, baseFootY, scale)
		end
		if crestSurface then
			local contactY = bodyY + ((crestSurface - anchorY) * invScale - 0.65) * geomScale
			crestY = lerp(crestY, contactY, reach * (if grounded then airBlend else 1))
		end

		-- Thickness and the raised ridge move along the same path as the liquid surface.
		local waveRate = lerp(9 + speedRatio * 4, 15 + speedRatio * 2.4, airBlend)
		for sample = 0, 26 do
			local u = sample / 26
			local ax, ay, nx, ny = flowSpine(crawlTailX, crawlTailY, bellyX, bellyY, shoulderX, shoulderY, crestX, crestY, u)
			local wave = sin(t * waveRate - u * 7.2)
			local swell = sin(u * PI)
			ax += nx * wave * swell * 1.8 * flowScale
			ay += ny * wave * swell * 1.8 * flowScale
			local cx = floor(ax / 2)
			if cx >= 0 and cx < CELL_W and finite(crawlFloor[cx + 1]) then
				-- Keep one connected back above each riser.
				local floorY = crawlFloor[cx + 1]
				if cx > 0 and finite(crawlFloor[cx]) then
					floorY = min(floorY, (floorY + crawlFloor[cx]) * 0.5)
				end
				if cx + 1 < CELL_W and finite(crawlFloor[cx + 2]) then
					floorY = min(floorY, (crawlFloor[cx + 1] + crawlFloor[cx + 2]) * 0.5)
				end
				ay = min(ay, floorY - 2.1 * geomScale)
			end
			local width = (1.1 + 3.6 * sin(u * PI * 0.81) + 0.65 * wave * swell) * flowScale * (0.88 + 0.12 * airBlend)
			Field.cord(g, 0, 0, ax, ay, 0.37 + 0.20 * wave, width)
		end
	end

	if grounded and crawlBlend > 0.46 and airBlend < 0.6 then
		local direction = body.crawlFlowDirection
		local seekVis = clamp((crawlBlend - 0.46) / 0.44, 0, 1) * (1 - airBlend)
		for lane = 0, Body.CrawlProbeCount - 1 do
			local phase = Body.crawlProbePhase(body.crawlProbePhase, lane)
			local pinch = smooth(0, 1, (phase - 0.64) / 0.15)
			local width = seekVis * (1 - pinch) * smooth(0, 1, phase / 0.18) * geomScale
			if width >= 0.05 then
				local tipX, tipY = Body.crawlProbeTip(world, direction, anchorX, groundedCenterY, scale, lane, phase)
				local endX = bodyX + (tipX - anchorX) * invScale * geomScale
				local endY = bodyY + (tipY - anchorY) * invScale * geomScale
				local mix = 0.21 + lane * 0.24
				local rootX, rootY = lerp(gx[3], gx[4], mix), lerp(gy[3], gy[4], mix)
				local wave = sin(t * 14 + lane * 1.7) * 1.6 * geomScale
				Field.cubicTendril(g, 0, 0,
					rootX, rootY, rootX + direction * 5.2 * geomScale, rootY - 3.3 * geomScale + wave,
					endX - direction * (3.2 + lane) * geomScale, endY - 2.0 * geomScale - wave,
					endX, endY, (2.1 + lane * 0.09) * width, 0.92 * width, 0.46 + lane * 0.13, 12, 1.05)
			end
		end
		if speedRatio > 0.25 then
			local phase = Body.crawlProbePhase(body.crawlProbePhase, 1)
			local stretch = clamp(phase / Body.CrawlProbeRelease, 0, 1)
			local neck = seekVis * sin(stretch * PI) * geomScale
			local rootX, rootY = gx[1], gy[1]
			local endX = rootX - direction * (2.5 + 5.4 * stretch) * geomScale
			local queryX = anchorX + (endX - bodyX) * invGeom * scale
			if neck > 0.03 then
				local surfaceY = Body.landingSurface(world, queryX, groundedCenterY, scale)
				if surfaceY then
					local endY = bodyY + ((surfaceY - anchorY) * invScale - 0.9) * geomScale
					Field.taperedTendril(g, 0, 0, rootX, rootY, lerp(rootX, endX, 0.52), endY + 1.4 * geomScale,
						endX, endY, 1.72 * neck, 0.82 * neck, 0.20, 8)
				end
			end
		end
	end

	if jumpFold > 0.04 then
		local direction = body.jumpFoldDirection
		local stretchedTailX, stretchedTailY = bodyX - direction * 10 * geomScale, bodyY + 26 * geomScale
		local stretchedCrestX, stretchedCrestY = bodyX + direction * 9 * geomScale, bodyY - 37 * geomScale
		local foldScale = jumpFold * geomScale
		local pitch = direction * 4 * bend * (1 - bend) * foldScale
		local tailBend = smooth(0, 1, (bend - 0.28) / 0.72)
		local middleBend = smooth(0, 1, bend)
		local crestBend = smooth(0, 1, bend * 1.28)
		local groundY = bodyY + FEET * geomScale
		local offset = Body.HelixContactOffset
		local tailArcX, tailArcY = bodyX - direction * offset * geomScale, groundY - 1.1 * geomScale
		local crestArcX, crestArcY = bodyX + direction * offset * geomScale, groundY - 1.1 * geomScale
		local bellyArcX = lerp(tailArcX, crestArcX, 0.22)
		local bellyArcY = lerp(tailArcY, crestArcY, 0.22) - 24 * geomScale
		local shoulderArcX = lerp(tailArcX, crestArcX, 0.78)
		local shoulderArcY = lerp(tailArcY, crestArcY, 0.78) - 34 * geomScale

		local tailX = lerp(gx[1], lerp(stretchedTailX, tailArcX, tailBend), jumpFold)
		local tailY = lerp(gy[1], lerp(stretchedTailY, tailArcY, tailBend), jumpFold)
		local bellyX = lerp(gx[2], lerp(lerp(stretchedTailX, stretchedCrestX, 1 / 3), bellyArcX, middleBend), jumpFold)
		local bellyY = lerp(gy[2], lerp(lerp(stretchedTailY, stretchedCrestY, 1 / 3), bellyArcY, middleBend), jumpFold)
		local shoulderX = lerp(gx[3], lerp(lerp(stretchedTailX, stretchedCrestX, 2 / 3), shoulderArcX, middleBend), jumpFold)
		local shoulderY = lerp(gy[3], lerp(lerp(stretchedTailY, stretchedCrestY, 2 / 3), shoulderArcY, middleBend), jumpFold)
		local crestX = lerp(gx[4], lerp(stretchedCrestX, crestArcX, crestBend), jumpFold)
		local crestY = lerp(gy[4], lerp(stretchedCrestY, crestArcY, crestBend), jumpFold)
		shoulderX += pitch * 8
		crestX += pitch * 12

		local rise = if grounded then 1 - body.jumpFold else 0
		if rise > 0 then
			local lift = smooth(0, 1, rise)
			tailX = lerp(tailX, waistX, lift)
			tailY = lerp(tailY, bodyY + 10 * geomScale, lift)
			bellyX = lerp(bellyX, waistX - direction * 4 * geomScale, lift)
			bellyY = lerp(bellyY, bodyY + 4 * geomScale, lift)
			shoulderX = lerp(shoulderX, waistX + direction * 4 * geomScale, lift)
			shoulderY = lerp(shoulderY, bodyY - 8 * geomScale, lift)
			crestX = lerp(crestX, waistX + direction * 2 * geomScale, lift)
			crestY = lerp(crestY, bodyY - 23 * geomScale, lift)
		end

		-- Sweep each strand into its own contact and then toward the shared pool.
		local pourFloor = canvas.pourFloor
		for cx = 1, CELL_W do
			pourFloor[cx] = NAN
		end
		local worldPerCanvas = scale * invGeom
		local wick = 1 - smooth(0, 1, rise)
		local flowAge = body.jumpStreamTicks / 60
		local travel = clamp(flowAge * 1.22, 0, 1)
		local extension = smooth(0, 1, body.jumpFold)
		local lineUp = body.jumpGroundBlend
		for strand = 0, 1 do
			local side = if strand == 0 then -direction else direction
			local contact = Body.helixContact(body, side)
			local canPour = grounded and contact ~= nil and landingPour > 0
			-- The trailing edge advances along the guide independently of the spin.
			local drift = sin(flowAge * 6.8 + strand * 1.8) * 0.042 * travel
			local first = 0.015 + 0.42 * travel + drift + 0.055 * strand * extension
			local landingLast = 0.51 + (0.50 - 0.045 * strand) * extension + 0.22 * travel + drift
			local last = lerp(1, landingLast, landingPour)
			for sample = 0, 60 do
				local u = sample / 60
				local track = lerp(first, last, u)
				local onGuide = min(track, 1)
				local ax, ay, nx, ny = flowSpine(tailX, tailY, bellyX, bellyY, shoulderX, shoulderY, crestX, crestY, onGuide)
				local tanX, tanY = ny, -nx
				local overX = lerp(tanX, direction, bend * bend)
				local overY = lerp(tanY, -0.12, bend * bend)
				ax += overX * (track - onGuide) * 51 * geomScale
				ay += overY * (track - onGuide) * 51 * geomScale
				local unfurl = smooth(0, 1, (body.jumpFold - 0.29 * (1 - u) - 0.06 * strand) / 0.70)
				local swell = sin(u * PI)
				local twist = u * PI * lerp(3.52, 3.0, bend) + body.jumpStreamPhase + strand * PI
				twist += 0.28 * swell * sin(track * 12 - t * 6)
				local ripple = sin(track * 18 + 1.23 * body.jumpStreamPhase + strand * 2.7)
				local flutter = sin(track * 11.3 - t * 7) * swell * 2.4 * foldScale
				local swing = sin(twist) * (4.8 + 6.4 * swell + 1.7 * ripple) * direction * foldScale * unfurl
				local knotX = ax + nx * (flutter + swing)
				local knotY = ay + ny * (flutter + swing)
				local depth = cos(twist) * 0.82
				local along = if strand == 0 then u else 1 - u
				local wet = 0
				if lineUp > 0 then
					local aimAtFloor = lineUp * smooth(0, 1, (0.50 - along) / 0.31)
					local inletX: number, inletY: number
					if grounded and contact then
						inletX = bodyX + (contact.x - anchorX) / worldPerCanvas
						inletY = bodyY + (contact.y - anchorY) / worldPerCanvas - (0.8 + 60 * along) * geomScale
					else
						inletX = bodyX + side * offset * geomScale
						inletY = groundY - (0.8 + 60 * along) * geomScale
					end
					knotX = lerp(knotX, inletX, aimAtFloor)
					knotY = lerp(knotY, inletY, aimAtFloor)
				end
				if canPour and contact then
					local contactX = bodyX + (contact.x - anchorX) / worldPerCanvas
					local front = landingPour * 1.17
					local ontoFloor = clamp((front - along) / 0.72, 0, 1)
					local flowX = lerp(contactX, bodyX - side * 3 * geomScale, ontoFloor)
					local cx = floor(flowX / 2)
					if cx >= 0 and cx < CELL_W then
						if pourFloor[cx + 1] ~= pourFloor[cx + 1] then
							local worldX = anchorX + (flowX - bodyX) * worldPerCanvas
							local expected = Body.terrainY(body, worldX, contact.y)
							local surfaceY = Body.landingSurface(world, worldX, expected, scale)
							pourFloor[cx + 1] = if surfaceY then bodyY + (surfaceY - anchorY) / worldPerCanvas else math.huge
						end
						if finite(pourFloor[cx + 1]) then
							-- The section feeding the floor holds its X; only material past the inlet spreads.
							local hanging = max(0, along - front)
							local inletWeight = clamp(1 - hanging / 0.31, 0, 1)
							local wetContact = smooth(0, 1, landingPour * 4)
							wet = smooth(0, 1, inletWeight) * wetContact * wick
							knotX = lerp(knotX, flowX, wet)
							knotY = lerp(knotY, pourFloor[cx + 1] - (0.8 + hanging * 62) * geomScale, wet)
						end
					end
				end
				if strand == 0 and sample == 0 then
					jumpTailX, jumpTailY = knotX, knotY
				end
				local width = (1.05 + 1.32 * swell + 0.39 * ripple * swell) * foldScale
					* (0.74 + 0.26 * unfurl) * (1 + 0.19 * depth + 0.38 * wet)
				Field.cord(g, 0, 0, knotX, knotY, lerp(depth, 0.43, wet), width)

				-- Uneven, tapered feelers peel off at different points on each stream.
				local branch = if strand == 0 then (sample == 10 or sample == 27 or sample == 46)
					else (sample == 16 or sample == 34 or sample == 52)
				if branch and unfurl > 0.32 and wet < 0.68 then
					local length = (4.7 + 3.8 * (0.5 + 0.5 * ripple)) * foldScale * (1 - wet)
					local flip = if sin(twist + 0.65) < 0 then -1 else 1
					local bnx, bny = nx * flip, ny * flip
					local tipX = knotX + bnx * length - tanX * length * 0.64
					local tipY = knotY + bny * length - tanY * length * 0.64
					local bendX = knotX + bnx * length * 0.95 + tanX * length * 0.16
					local bendY = knotY + bny * length * 0.95 + tanY * length * 0.16
					Field.cubicTendril(g, 0, 0, knotX, knotY, knotX + nx, knotY + ny, bendX, bendY, tipX, tipY,
						0.62 * width, 0.56 * foldScale * (1 - wet), depth * 0.48, 8, 0.9)
				end
			end
		end
	end

	-- The dorsal feelers merge into the airborne silhouette as Void takes off.
	local whipVis = clamp(1 - splitBlend * 1.8, 0, 1) * clamp(1 - meltBlend * 1.6, 0, 1) * (1 - airBlend * 0.92)
	if not isVoid then
		Elements.stampFeelers(body, canvas, toCanvasX, toCanvasY, geomScale, meltBlend)
	elseif whipVis > 0.05 then
		for w, whip in body.whips do
			for n = 1, Body.NodesPerWhip - 1 do
				local u = (n - 1) / (Body.NodesPerWhip - 1)
				local a, b = whip[n], whip[n + 1]
				local x0, y0 = toCanvasX(a.x), toCanvasY(a.y)
				local x1, y1 = toCanvasX(b.x), toCanvasY(b.y)
				Field.taperedTendril(g, 0, 0, x0, y0, (x0 + x1) * 0.5, (y0 + y1) * 0.5 - 0.8 * geomScale, x1, y1,
					(1.32 - u * 0.45) * whipVis * geomScale, (1.16 - u * 0.50) * whipVis * geomScale,
					-0.15 + (w - 1) * 0.16, 4)
			end
		end
	end

	-- A traveling bend runs from shoulder to toe while the planted end stays pinned.
	local legVis = plantWeight * (1 - clamp((meltBlend - 0.15) / 0.65, 0, 1))
	if legVis > 0.04 then
		for i, root in body.roots do
			local index = i - 1
			local hx = waistX + (if isVoid then HIP_X[i] + PEEL[i] * splitBlend else root.bias * 0.34) * geomScale
			local hy = waistY + (if isVoid then HIP_Y[i] + DROP[i] * splitBlend else -3 + abs(root.bias) * 0.15) * geomScale
			local endX = bodyX + (root.footX - anchorX) * invScale * geomScale
			local endY = bodyY + (root.footY - anchorY) * invScale * geomScale
			local fx, fy = lerp(hx, endX, legVis), lerp(hy, endY, legVis)
			local dx, dy = fx - hx, fy - hy
			local length = max(1, sqrt(dx * dx + dy * dy))
			local nx, ny = dy / length, -dx / length
			local phase = if profile.name == "Bloom" then body.stride*2*PI + index*2.5 + sin(t*3) else t * (11 + labSpd * 1.4) - index * 1.45
			local sweep = if root.stepping then sin(root.progress * PI) else 0
			local wave = sin(phase)
			local bendScale = if isVoid then 1 else 0.85
			local shoulder = ((4.2 + 2.4 * sweep) * wave * bendScale + moveDir * 1.7) * geomScale
			local tipBend = (3.6 + 2.4 * sweep) * sin(phase - 2.55) * geomScale * bendScale
			local legZ = if index % 2 == 0 then 0.44 else 0.16
			Field.cubicTendril(g, 0, 0,
				hx, hy,
				hx + dx * 0.22 + nx * shoulder, hy + dy * 0.25 + ny * shoulder - 4 * sweep * geomScale,
				fx - dx * 0.22 + nx * tipBend, fy - dy * 0.15 + ny * tipBend,
				fx, fy,
				(profile.legRadius + (if isVoid then 0.42 * wave else 0) + 0.48 * sweep) * legVis * geomScale,
				(if isVoid then 0.86 else profile.legRadius * 0.7) * legVis * geomScale, legZ, 16, 0.91)
			if not root.stepping and legVis > 0.65 then
				Field.cord(g, 0, 0, fx, fy, legZ, 1.08 * legVis * geomScale)
			end
		end
	end

	if not isVoid then
		Elements.stampLimb(body, canvas, toCanvasX, toCanvasY, geomScale, anchorX, anchorY)
	end

	if not grounded and airBlend > 0.02 and isVoid then
		-- Three loose streamers flare on descent and curl back toward the body at the apex.
		local crawlY = bodyY + (FEET - 6 - 5 * apex - 4 * ascend) * geomScale
		local rootX = lerp(waistX, bodyX - slugDir * 4.5 * geomScale, meltBlend)
		local rootY = lerp(waistY, crawlY, meltBlend)
		local ribbonVis = airBlend * (1 - splitBlend * 0.72) * (1 - jumpFold) * (1 - crawlArc)
		for i = -1, 1 do
			local curl = sin(t * 14 - i * 1.85)
			local side = if i == 0 then -moveDir else i
			local curlX = side * (4 + 11 * apex + 8 * descend) + curl * 3.0
			local curlY = 12 + 10 * ascend - 13 * apex + 7 * descend
			local endX = rootX + lerp(curlX - labVx * (2 + 2.3 * ascend),
				slugDir * (-10 - 8 * ascend + i * 4.0) + curl * 3.5, meltBlend) * geomScale
			local endY = rootY + lerp(curlY + i * 3.0, 7 + 6 * ascend - 7 * apex + i * 3, meltBlend) * geomScale
			local startX = rootX + i * 2.8 * geomScale
			local startY = rootY - (3 + i * 1.8) * geomScale
			Field.cubicTendril(g, 0, 0,
				startX, startY,
				lerp(startX, endX, 0.33) + curl * 5 * geomScale, startY + (endY - startY) * 0.64 - curl * 4 * geomScale,
				endX + side * (3 + 6.2 * apex) * geomScale, endY + (2 + 5.5 * apex) * geomScale,
				endX, endY,
				(2.6 + 0.55 * ascend) * ribbonVis * geomScale, 0.82 * ribbonVis * geomScale, 0.40 + i * 0.14, 16, 0.78)
		end

		-- One filament stays on the original ground contact briefly, then snaps upward.
		if body.launchStretchTicks > 0 then
			if jumpFold > 0.04 then
				rootX = lerp(rootX, jumpTailX, jumpFold)
				rootY = lerp(rootY, jumpTailY, jumpFold)
			elseif crawlArc > 0.04 then
				rootX = lerp(rootX, crawlTailX, crawlArc)
				rootY = lerp(rootY, crawlTailY, crawlArc)
			end
			local hold = body.launchStretchTicks / Body.LaunchStretchDuration
			local peel = 1 - hold
			local launchX = bodyX + clamp((body.launchAnchorX - anchorX) * invScale, -30, 30) * geomScale
			local launchY = bodyY + clamp((body.launchAnchorY - anchorY) * invScale, 6, 46) * geomScale
			local endX = lerp(launchX, rootX, peel * peel)
			local endY = lerp(launchY, rootY, peel * peel)
			Field.cubicTendril(g, 0, 0,
				rootX, rootY, rootX - moveDir * 5 * geomScale, lerp(rootY, endY, 0.65),
				endX + moveDir * 4 * geomScale, endY - 6 * geomScale,
				endX, endY, (0.75 + 1.65 * hold) * geomScale, hold * 0.92 * geomScale, 0.42, 18, 0.64)
		end
	end

	-- Two-tone anatomical mantle shader over world-grid tar noise.
	local palette = Palette.dyes[core or ''] or Palette.Void
	local dye = if core and core ~= 'Base' then Palette.elements[core] else nil
	local scrollY = t * 1.8
	local canvasToWorld = scale * invGeom
	local columnSurface = canvas.columnSurface
	local dMinX = max(0, g.minGx)
	local dMaxX = min(CELL_W - 1, g.maxGx)
	local dMinY = max(0, g.minGy)
	local dMaxY = min(CELL_H - 1, g.maxGy)
	for cx = dMinX, dMaxX do
		if grounded then
			local cellX = originPxX + cx * 2 + 1
			local worldX = anchorX + (cellX - anchorX) * canvasToWorld
			local surfaceY = Body.terrainY(body, worldX, baseFootY)
			local crawl = crawlFloor[cx + 1]
			local relY = if finite(crawl) then (crawl - bodyY) * invGeom else (surfaceY - anchorY) * invScale
			columnSurface[cx + 1] = relY
			-- Keep droplets falling over ledges while clipping the splash to solid ground.
			local surfaceCanvasY = bodyY + (relY - 4) * geomScale
			local firstBelow = clamp(math.ceil((surfaceCanvasY - 1) / 2), dMinY, dMaxY + 1)
			for cy = firstBelow, dMaxY do
				local index = cy * CELL_W + cx
				local cellY = originPxY + cy * 2 + 1
				local worldY = anchorY + (cellY - anchorY) * canvasToWorld
				if readf32(density, index * 4) >= SURFACE and ArenaQuery.solidAt(world, worldX, worldY) then
					writef32(density, index * 4, 0)
				end
			end
		else
			columnSurface[cx + 1] = FEET
		end
	end

	if not isVoid then
		Elements.shade(world, body, canvas, team, anchorX, anchorY, originPxX, originPxY, geomScale)
		return
	end

	local colors, teamClass = canvas.colors, canvas.teamClass
	if canvas.prevMaxCy >= canvas.prevMinCy then
		local py0 = max(0, canvas.prevMinCy)
		local py1 = min(CELL_H - 1, canvas.prevMaxCy)
		if py1 >= py0 then
			local startCell = py0 * CELL_W
			local cells = (py1 - py0 + 1) * CELL_W
			buffer.fill(colors, startCell * 4, 0, cells * 4)
			buffer.fill(teamClass, startCell, 0, cells)
		end
	end
	local minCx, maxCx, minCy, maxCy = CELL_W, -1, CELL_H, -1
	local kinds, cordDepth = g.kinds, g.cordDepth
	for cy = dMinY, dMaxY do
		local row = cy * CELL_W
		local worldGy = baseGy + cy
		local relY = (worldGy * 2 + 1 - anchorY) * invGeom
		for cx = dMinX, dMaxX do
			local index = row + cx
			local offset = index * 4
			local amount = readf32(density, offset)
			if amount < SURFACE then
				continue
			end
			if cx < minCx then minCx = cx end
			if cx > maxCx then maxCx = cx end
			if cy < minCy then minCy = cy end
			if cy > maxCy then maxCy = cy end
			local edge = cx == 0 or cx == CELL_W - 1 or cy == 0 or cy == CELL_H - 1
				or readf32(density, offset - 4) < SURFACE or readf32(density, offset + 4) < SURFACE
				or readf32(density, offset - CELL_W * 4) < SURFACE or readf32(density, offset + CELL_W * 4) < SURFACE
			local kind = readu8(kinds, index)
			if kind == Field.ExposedCore then
				local hot = amount > 0.55 or reabsorb > 0.2
				writeu32(colors, offset, if hot then palette.ichorHot else palette.ichorMid)
				writeu8(teamClass, index, if hot then 3 else 2)
				continue
			end
			local isCord = kind == Field.BraidedCord
			if edge or (isCord and readf32(cordDepth, offset) < -0.28) then
				writeu32(colors, offset, Palette.AbyssRim)
				continue
			end

			local n = Field.tarShade(baseGx + cx, worldGy, scrollY)
			local z = if isCord then readf32(zBuf, offset) else 0.10
			local ny = readf32(normY, offset)
			local topLight = clamp(0.45 - ny * 0.42 + readf32(normX, offset) * aimFacing * 0.25 + (if isCord then z * 0.35 else 0.10), 0, 1)
			local s = clamp((relY - 13) / (-8 - 13), 0, 1)
			local upperStand = s * s * (3 - 2 * s)
			local aboveFloor = columnSurface[cx + 1] - relY
			local c = clamp((aboveFloor - 1.5) / (8.5 - 1.5), 0, 1)
			local upperCrawl = c * c * (3 - 2 * c) * 0.80
			local upper = lerp(upperStand, upperCrawl, meltBlend)

			-- Lower cord valleys stay obsidian while upper torso cords and shoulders shade in 3D.
			if not isCord or (z > -0.06 and ny < 0.38) then
				local lit = upper * 0.70 + topLight * 0.42 + (n - 0.5) * 0.14 + reabsorb * 0.12
				if lit >= 0.74 then
					writeu32(colors, offset, palette.mantleCrest)
					writeu8(teamClass, index, 2)
					continue
				elseif lit >= 0.52 then
					writeu32(colors, offset, palette.mantleDark)
					writeu8(teamClass, index, 1)
					continue
				elseif lit >= 0.35 then
					writeu32(colors, offset, palette.mantleShadow)
					writeu8(teamClass, index, 1)
					continue
				end
			end
			writeu32(colors, offset, if dye then (if n < 0.28 then dye.rim elseif n < 0.72 then dye.deep else dye.mid) elseif n < 0.28 then Palette.TarDeep elseif n < 0.58 then Palette.TarBase else Palette.TarSheen)
		end
	end

	-- No single ichor cell may flicker in isolation.
	local icY0, icY1 = max(1, minCy), min(CELL_H - 2, maxCy)
	local icX0, icX1 = max(1, minCx), min(CELL_W - 2, maxCx)
	for cy = icY0, icY1 do
		local row = cy * CELL_W
		for cx = icX0, icX1 do
			local index = row + cx
			local class = readu8(teamClass, index)
			if class ~= 0 and readu8(kinds, index) ~= Field.ExposedCore then
				local neighbor = readu8(teamClass, index - 1) > 0 or readu8(teamClass, index + 1) > 0
					or readu8(teamClass, index - CELL_W) > 0 or readu8(teamClass, index + CELL_W) > 0
				if not neighbor then
					writeu32(colors, index * 4, if class >= 2 then palette.mantleDark else Palette.TarBase)
				end
			end
		end
	end
	canvas.minCx, canvas.maxCx, canvas.minCy, canvas.maxCy = minCx, maxCx, minCy, maxCy
	canvas.prevMinCy, canvas.prevMaxCy = minCy, maxCy
end

function Raster.colorAt(canvas: Canvas, cx: number, cy: number): number
	return readu32(canvas.colors, (cy * CELL_W + cx) * 4)
end

return Raster
