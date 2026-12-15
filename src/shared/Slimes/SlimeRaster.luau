--!strict
--!native

-- Rasterizes an elemental slime onto the same world-aligned 76 × 60 art-cell canvas Void uses,
-- so every slime shares the compositor, the 2 × 2 grid and the outline rules. The body is a
-- metaball field of spring globules; each element adds its anatomy and its material shader.

local ArenaQuery = require("../Levels/ArenaQuery")
local WorldCollision = require("../Sim/WorldCollision")
local Field = require("../Void/VoidField")
local Compositor = require("../Void/VoidCompositor")
local Body = require("./SlimeBody")
local Palette = require("./SlimePalette")

local Raster = {}

local CELL_W, CELL_H = 76, 60
local ORIGIN_CELL_X, ORIGIN_CELL_Y = 38, 32
local SURFACE = Field.SurfaceThreshold

-- Cell kinds.
local BODY, CORE, LIMB, FLAME, CRYSTAL = 1, 2, 3, 4, 5

export type Canvas = {
	grid: Field.Grid,
	tone: buffer,
	block: buffer,
	colors: buffer,
	baseGx: number,
	baseGy: number,
	drawScale: number,
	anchorCellX: number,
	anchorCellY: number,
	minCx: number?,
	maxCx: number?,
	minCy: number?,
	maxCy: number?,
}

local sin, cos, abs, sqrt, max, min, clamp, floor = math.sin, math.cos, math.abs, math.sqrt, math.max, math.min, math.clamp, math.floor
local readf32, writef32, readu8, writeu8, writeu32 = buffer.readf32, buffer.writef32, buffer.readu8, buffer.writeu8, buffer.writeu32
local lerp = Body.lerp

function Raster.newCanvas(): Canvas
	return {
		grid = Field.newGrid(CELL_W, CELL_H, false, false),
		tone = buffer.create(CELL_W * CELL_H * 4),
		block = buffer.create(CELL_W * CELL_H),
		colors = buffer.create(CELL_W * CELL_H * 4),
		baseGx = 0, baseGy = 0, drawScale = 1, anchorCellX = 0, anchorCellY = 0,
	}
end

-- Metaball: adds (1 - d²)² inside an ellipse whose surface sits at the given radius.
local function blob(c: Canvas, cx: number, cy: number, radius: number, weight: number, kind: number, tone: number?, radiusY: number?)
	local g = c.grid
	local rx = max(0.6, radius) / 0.714
	local ry = max(0.6, radiusY or radius) / 0.714
	local minGx, maxGx = max(0, floor((cx - rx) * 0.5)), min(CELL_W - 1, floor((cx + rx) * 0.5))
	local minGy, maxGy = max(0, floor((cy - ry) * 0.5)), min(CELL_H - 1, floor((cy + ry) * 0.5))
	if maxGx < minGx or maxGy < minGy then
		return
	end
	Field.markDirty(g, minGx, minGy, maxGx, maxGy)
	local density, kinds = g.density, g.kinds
	for gy = minGy, maxGy do
		local dy = (gy * 2 + 1 - cy) / ry
		for gx = minGx, maxGx do
			local dx = (gx * 2 + 1 - cx) / rx
			local d2 = dx * dx + dy * dy
			if d2 < 1 then
				local f = (1 - d2) ^ 2 * weight
				local index = gy * CELL_W + gx
				local value = readf32(density, index * 4) + f
				writef32(density, index * 4, min(3, value))
				if f > 0.18 and kind >= readu8(kinds, index) then
					writeu8(kinds, index, kind)
					if tone then
						writef32(c.tone, index * 4, tone)
					end
				end
			end
		end
	end
end

-- A tapered liquid tube along a cubic curve, stamped as overlapping metaballs.
local function tube(c: Canvas, x0: number, y0: number, c1x: number, c1y: number, c2x: number, c2y: number, x1: number, y1: number,
	r0: number, r1: number, kind: number, swell: ((number) -> number)?)
	local length = sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2) + 1
	local steps = max(4, floor(length / max(0.8, min(r0, r1) * 0.55)))
	for s = 0, steps do
		local u = s / steps
		local iu = 1 - u
		local px = iu * iu * iu * x0 + 3 * iu * iu * u * c1x + 3 * iu * u * u * c2x + u * u * u * x1
		local py = iu * iu * iu * y0 + 3 * iu * iu * u * c1y + 3 * iu * u * u * c2y + u * u * u * y1
		local r = lerp(r0, r1, u) * (if swell then swell(u) else 1)
		blob(c, px, py, r, 0.55, kind, u)
	end
end

-- Solid triangle of crystal cells.
local function triangle(c: Canvas, ax: number, ay: number, bx: number, by: number, tx: number, ty: number, kind: number)
	local g = c.grid
	local minX, maxX = min(ax, bx, tx), max(ax, bx, tx)
	local minY, maxY = min(ay, by, ty), max(ay, by, ty)
	local function edge(px: number, py: number, qx: number, qy: number, x: number, y: number): number
		return (qx - px) * (y - py) - (qy - py) * (x - px)
	end
	local area = edge(ax, ay, bx, by, tx, ty)
	if abs(area) < 0.01 then
		return
	end
	local x0, x1 = max(0, floor(minX * 0.5)), min(CELL_W - 1, floor(maxX * 0.5))
	local y0, y1 = max(0, floor(minY * 0.5)), min(CELL_H - 1, floor(maxY * 0.5))
	if x1 < x0 or y1 < y0 then
		return
	end
	Field.markDirty(g, x0, y0, x1, y1)
	for gy = y0, y1 do
		for gx = x0, x1 do
			local x, y = gx * 2 + 1, gy * 2 + 1
			local w0 = edge(bx, by, tx, ty, x, y) / area
			local w1 = edge(tx, ty, ax, ay, x, y) / area
			local w2 = 1 - w0 - w1
			if w0 >= -0.05 and w1 >= -0.05 and w2 >= -0.05 then
				local index = gy * CELL_W + gx
				writef32(g.density, index * 4, max(readf32(g.density, index * 4), 1.0))
				writeu8(g.kinds, index, kind)
				-- Tone marks which half of the crystal faces the light.
				writef32(c.tone, index * 4, if w0 > w1 then 1 else 0)
			end
		end
	end
end

local function rect(c: Canvas, x0: number, y0: number, x1: number, y1: number)
	for gy = max(0, floor(y0 * 0.5)), min(CELL_H - 1, floor(y1 * 0.5)) do
		for gx = max(0, floor(x0 * 0.5)), min(CELL_W - 1, floor(x1 * 0.5)) do
			writeu8(c.block, gy * CELL_W + gx, 1)
		end
	end
end

local function ridge(x: number, y: number, seed: number): number
	return abs(Field.valueNoise2D(x, y, seed) - 0.5) * 2
end

function Raster.rasterize(world: WorldCollision.World, body: Body.Body, c: Canvas, _team: WorldCollision.Team,
	anchorX: number, anchorY: number)
	local g = c.grid
	Field.clear(g)
	buffer.fill(c.tone, 0, 0)
	buffer.fill(c.block, 0, 0)
	buffer.fill(c.colors, 0, 0)
	local scale = max(0.25, body.scale)
	local geom = clamp(scale, 0.38, 1.3)
	local anchorCellX, anchorCellY = floor(anchorX * 0.5), floor(anchorY * 0.5)
	local baseGx, baseGy = anchorCellX - ORIGIN_CELL_X, anchorCellY - ORIGIN_CELL_Y
	c.baseGx, c.baseGy, c.anchorCellX, c.anchorCellY = baseGx, baseGy, anchorCellX, anchorCellY
	c.drawScale = scale / geom
	local originX, originY = baseGx * 2, baseGy * 2
	local toCanvas = geom / scale
	local function cx(worldX: number): number
		return (worldX - anchorX) * toCanvas + anchorX - originX
	end
	local function cy(worldY: number): number
		return (worldY - anchorY) * toCanvas + anchorY - originY
	end

	local element = body.element
	local profile = body.profile
	local t = body.time
	local facing = if body.aimFacing < 0 then -1 else 1
	local frozen = if element == "Ice" then body.specialBlend else 0

	-- Body mass.
	for i, globule in body.globules do
		local spec = profile.globules[i]
		local radius = spec[3] * geom * (1 + 0.08 * body.landing + 0.05 * sin(t * 3 + i))
		blob(c, cx(globule.x), cy(globule.y), radius, 1, BODY, 0, radius * (1 - 0.12 * body.landing))
	end

	-- Element anatomy.
	if element == "Magma" then
		for _, strand in body.strands do
			local count = #strand
			for n = 1, count - 1 do
				local a, b = strand[n], strand[n + 1]
				local u = (n - 1) / (count - 1)
				local r0 = lerp(1.9, 0.5, u) * geom
				local r1 = lerp(1.9, 0.5, u + 1 / (count - 1)) * geom
				local ax, ay, bx, by = cx(a.x), cy(a.y), cx(b.x), cy(b.y)
				tube(c, ax, ay, ax, ay, bx, by, bx, by, r0, r1, FLAME)
				-- Tones run from root (0) to tip (1) for the flame gradient.
				local _ = u
			end
		end
	elseif element == "Ice" then
		-- Three crystals jut from the back of the upper body, opposite the aim.
		local upper, crown = body.globules[4], body.globules[5]
		for k = 0, 2 do
			local from = if k == 2 then crown else upper
			local baseX = cx(from.x) - facing * (3 + k * 2.5) * geom
			local baseY = cy(from.y) - (1 + k * 1.5) * geom
			local angle = -math.pi / 2 - facing * (0.18 + k * 0.28)
			local length = (6 + (k % 2) * 3 + frozen * 2) * geom
			local width = (2.3 - k * 0.3) * geom
			local tx, ty = baseX + cos(angle) * length, baseY + sin(angle) * length
			local px, py = -sin(angle) * width, cos(angle) * width
			triangle(c, baseX - px, baseY - py, baseX + px, baseY + py, tx, ty, CRYSTAL)
		end
	end

	-- Aim limb.
	local rootX, rootY = Body.limbRoot(body, scale)
	local tipX, tipY = Body.limbTip(body, anchorX, anchorY, scale)
	local rx, ry, tx, ty = cx(rootX), cy(rootY), cx(tipX), cy(tipY)
	local dirX, dirY = cos(body.aimAngle), sin(body.aimAngle)
	local normalX, normalY = -dirY, dirX
	local reach = sqrt((tx - rx) ^ 2 + (ty - ry) ^ 2)
	local squash = 1 + body.recoil * 0.12
	if element == "Magma" then
		-- A molten jet: bulges travel out along it, faster while firing.
		local speed = 6 + body.fireBlend * 10
		local wave = sin(t * 9) * 1.4 * geom
		tube(c, rx, ry, rx + dirX * reach * 0.35 + normalX * wave, ry + dirY * reach * 0.35 + normalY * wave,
			rx + dirX * reach * 0.7 - normalX * wave, ry + dirY * reach * 0.7 - normalY * wave, tx, ty,
			profile.limbRadius * geom, profile.limbTipRadius * geom * (1 + body.fireBlend * 0.4), LIMB,
			function(u: number): number
				return 1 + 0.22 * sin(u * 9 - t * speed)
			end)
	elseif element == "Ice" then
		-- A heavy arm that hardens into an icicle spike at the tip.
		local sag = 2 * geom * (1 - body.fireBlend)
		tube(c, rx, ry, rx + dirX * reach * 0.4, ry + dirY * reach * 0.4 + sag, tx - dirX * 3, ty - dirY * 3 + sag * 0.5, tx, ty,
			profile.limbRadius * geom, profile.limbTipRadius * geom * squash, LIMB)
		local spike = (5 + body.fireBlend * 2 - body.recoil) * geom
		local w = 2.1 * geom
		triangle(c, tx - normalX * w, ty - normalY * w, tx + normalX * w, ty + normalY * w,
			tx + dirX * spike, ty + dirY * spike, CRYSTAL)
	else
		-- A smooth stream that wobbles like poured water; the tip swells into a drop.
		local wave = sin(t * 7) * 1.8 * geom
		tube(c, rx, ry, rx + dirX * reach * 0.33 + normalX * wave, ry + dirY * reach * 0.33 + normalY * wave + 1.5 * geom,
			rx + dirX * reach * 0.66 - normalX * wave, ry + dirY * reach * 0.66 - normalY * wave + 1 * geom, tx, ty,
			profile.limbRadius * geom, profile.limbTipRadius * geom * squash, LIMB)
		blob(c, tx, ty, (profile.limbTipRadius + 0.6 + 0.4 * sin(t * 11)) * geom, 0.7, LIMB, 1)
	end

	-- Element core: a glowing nucleus inside the body.
	local core = body.globules[3]
	local pulse = 1 + 0.15 * sin(t * 4.2) + body.hurt * 0.3
	local coreX, coreY = cx(core.x) + facing * 1 * geom, cy(core.y) - 1 * geom
	local coreR = (if element == "Ice" then 3.4 else 2.8) * geom * pulse
	for gy = max(0, floor((coreY - coreR) * 0.5)), min(CELL_H - 1, floor((coreY + coreR) * 0.5)) do
		for gx = max(0, floor((coreX - coreR) * 0.5)), min(CELL_W - 1, floor((coreX + coreR) * 0.5)) do
			local d = sqrt((gx * 2 + 1 - coreX) ^ 2 + (gy * 2 + 1 - coreY) ^ 2)
			local index = gy * CELL_W + gx
			if d <= coreR and readf32(g.density, index * 4) >= SURFACE and readu8(g.kinds, index) == BODY then
				writeu8(g.kinds, index, CORE)
				writef32(c.tone, index * 4, d / coreR)
			end
		end
	end

	-- Ice block: the whole body freezes into a faceted block to heal.
	if frozen > 0.05 then
		local bx, by = cx(anchorX), cy(anchorY)
		local half = (12 + 2 * frozen) * geom
		local top = (-14 - 2 * frozen) * geom
		rect(c, bx - half, by + top + (1 - frozen) * 30 * geom, bx + half, by + 24 * geom - 1)
	end

	Field.morphologicalClose(g)

	-- Clip anything below the floor surface so the slime sits on the ground.
	if body.grounded then
		for gx = 0, CELL_W - 1 do
			local worldX = anchorX + ((gx * 2 + 1 + originX) - anchorX) / toCanvas
			for gy = 0, CELL_H - 1 do
				local index = gy * CELL_W + gx
				if readf32(g.density, index * 4) >= SURFACE then
					local worldY = anchorY + ((gy * 2 + 1 + originY) - anchorY) / toCanvas
					if worldY > body.floorY and ArenaQuery.solidAt(world, worldX, worldY) then
						writef32(g.density, index * 4, 0)
					end
				end
			end
		end
	end

	-- Shading. Normals come from a smoothed copy of the field so bands stay clean.
	local pigment = Palette.Elements[body.element]

	local density, kinds, colors = g.density, g.kinds, c.colors
	local smooth = g.scratch
	local topRow, bottomRow = CELL_H, 0
	for gy = 0, CELL_H - 1 do
		local row = gy * CELL_W
		for gx = 0, CELL_W - 1 do
			local sum, count = 0, 0
			for oy = -1, 1 do
				local y = gy + oy
				if y >= 0 and y < CELL_H then
					for ox = -1, 1 do
						local x = gx + ox
						if x >= 0 and x < CELL_W then
							sum += min(2, readf32(density, (y * CELL_W + x) * 4))
							count += 1
						end
					end
				end
			end
			writef32(smooth, (row + gx) * 4, sum / count)
			if readf32(density, (row + gx) * 4) >= SURFACE and readu8(kinds, row + gx) ~= FLAME then
				topRow = min(topRow, gy)
				bottomRow = max(bottomRow, gy)
			end
		end
	end
	local span = max(1, bottomRow - topRow)
	local lightX, lightY = -0.45 * facing, -0.89
	local heatBoost = body.fireBlend * 0.3 + body.hurt * 0.35
	local magma, ice, water = Palette.Magma, Palette.Ice, Palette.Water
	local scroll = t * 0.7
	local centerX, centerY = cx(core.x), cy(core.y) + 2 * geom
	local function d(index: number): number
		return readf32(density, index * 4)
	end
	local function sm(index: number): number
		return readf32(smooth, index * 4)
	end
	local function sector(gx: number, gy: number): number
		local angle = math.atan2(gy * 2 + 1 - centerY, gx * 2 + 1 - centerX)
		return floor((angle + math.pi) / (2 * math.pi) * 7) % 7
	end
	for gy = 0, CELL_H - 1 do
		local row = gy * CELL_W
		local h = clamp((gy - topRow) / span, 0, 1)
		local upper = 1 - h
		for gx = 0, CELL_W - 1 do
			local index = row + gx
			local value = d(index)
			if value < SURFACE then
				continue
			end
			local edge = gx == 0 or gx == CELL_W - 1 or gy == 0 or gy == CELL_H - 1
				or d(index - 1) < SURFACE or d(index + 1) < SURFACE or d(index - CELL_W) < SURFACE or d(index + CELL_W) < SURFACE
			local nearEdge = not edge and (gx < 2 or gx > CELL_W - 3 or gy < 2 or gy > CELL_H - 3
				or d(index - 2) < SURFACE or d(index + 2) < SURFACE or d(index - CELL_W * 2) < SURFACE or d(index + CELL_W * 2) < SURFACE)
			local kind = readu8(kinds, index)
			local worldGx, worldGy = baseGx + gx, baseGy + gy
			local color: number
			local nx, ny = 0, -1
			if not edge then
				nx = sm(index - 1) - sm(index + 1)
				ny = sm(index - CELL_W) - sm(index + CELL_W)
				local length = sqrt(nx * nx + ny * ny)
				if length > 0.0001 then
					nx, ny = nx / length, ny / length
				else
					nx, ny = 0, -1
				end
			end
			local lit = nx * lightX + ny * lightY

			if element == "Magma" then
				if kind == FLAME then
					local u = readf32(c.tone, index * 4)
					color = if edge then pigment.deep elseif u < 0.5 and not nearEdge then pigment.hot else pigment.mid
				elseif edge then
					color = pigment.rim
				elseif kind == CORE and heatBoost > 0.15 then
					color = pigment.hot
				else
					-- Large cooled plates; the seams between them glow, wider deep inside and lower down.
					local heat = clamp((value - 0.9) / 1.2, 0, 1) * 0.55 + h * 0.25 + heatBoost
						+ (if kind == LIMB then 0.08 + body.fireBlend * 0.7 else 0) + (if kind == CORE then 0.4 else 0)
					local crack = ridge(worldGx * 0.21, worldGy * 0.21 + scroll * 0.35, 0x51A6)
					local fine = ridge(worldGx * 0.47 + 7, worldGy * 0.47 - scroll * 0.8, 0x2B7E)
					local width = 0.035 + 0.11 * heat
					local tone = lit * 0.65 + upper * 0.45 - 0.2
					if crack < width * 0.5 and heat > 0.2 then
						color = pigment.hot
					elseif crack < width or (fine < width * 0.35 and heat > 0.45) then
						color = pigment.mid
					elseif crack < width * 1.6 and heat > 0.35 then
						color = pigment.deep
					elseif tone > 0.38 then
						color = magma.crustLight
					elseif tone > -0.02 then
						color = magma.crustMid
					else
						color = magma.crustDark
					end
				end
			elseif element == "Ice" then
				if edge then
					color = pigment.rim
				elseif kind == CRYSTAL then
					color = if readf32(c.tone, index * 4) > 0.5 then ice.light else ice.mid
				elseif kind == CORE then
					color = if readf32(c.tone, index * 4) < 0.5 then pigment.hot else pigment.mid
				else
					-- Seven wedge facets radiate from the core like a cut gem; seams stay crisp.
					local s0 = sector(gx, gy)
					local mid = (s0 + 0.5) / 7 * 2 * math.pi - math.pi
					local facetLit = cos(mid) * lightX + sin(mid) * lightY
					local tone = facetLit * 0.55 + lit * 0.25 + upper * 0.35
					local seam = sector(gx + 1, gy) ~= s0 or sector(gx, gy + 1) ~= s0
					if nearEdge and lit > 0.62 and upper > 0.45 then
						color = ice.glint
					elseif seam and tone > 0.1 then
						color = ice.mid
					elseif tone > 0.42 then
						color = ice.light
					elseif tone > 0.02 then
						color = ice.mid
					else
						color = ice.shadow
					end
				end
			else
				if edge then
					color = pigment.rim
				elseif kind == CORE then
					color = if readf32(c.tone, index * 4) < 0.55 then pigment.hot else pigment.mid
				else
					local tone = lit * 0.7 + upper * 0.3
					local caustic = ridge(worldGx * 0.3 + sin(t * 0.9) * 2, worldGy * 0.3 - t * 1.1, 0x7A11)
					if nearEdge and lit > 0.55 and upper > 0.5 then
						color = water.highlight
					elseif nearEdge and lit > -0.25 then
						color = water.light
					elseif not nearEdge and caustic < 0.06 and h > 0.25 then
						color = water.caustic
					elseif tone > 0.45 then
						color = water.light
					elseif tone > -0.2 then
						color = water.body
					else
						color = water.deep
					end
				end
			end
			writeu32(colors, index * 4, color)
		end
	end

	-- Ice block overlay: translucent ice around and over the frozen body.
	if frozen > 0.05 then
		local block = c.block
		for gy = 0, CELL_H - 1 do
			for gx = 0, CELL_W - 1 do
				local index = gy * CELL_W + gx
				if readu8(block, index) == 1 then
					local blockEdge = gx == 0 or gy == 0 or readu8(block, index - 1) == 0 or readu8(block, index + 1) == 0
						or readu8(block, index - CELL_W) == 0 or (gy < CELL_H - 1 and readu8(block, index + CELL_W) == 0)
					local glint = ((gx + gy + floor(t * 6)) % 11 == 0) or ((gx - gy) % 17 == 0 and gx % 3 == 0)
					if blockEdge then
						writeu32(colors, index * 4, ice.blockEdge)
					elseif glint then
						writeu32(colors, index * 4, ice.glint)
					elseif buffer.readu32(colors, index * 4) == 0 then
						writeu32(colors, index * 4, ice.block)
					end
				end
			end
		end
	end
end

-- Residue on the floor, drawn behind every body.
function Raster.drawResidue(comp: Compositor.Compositor, body: Body.Body, _team: WorldCollision.Team)
	local pigment = Palette.Elements[body.element]
	local t = body.time
	for _, cell in body.residue do
		local fade = clamp(cell.amount, 0, 1)
		local color: number
		local edge = not Body.residueAt(body, cell.gx - 1, cell.gy) or not Body.residueAt(body, cell.gx + 1, cell.gy)
		if body.element == "Magma" then
			color = if cell.heat > 0.65 then pigment.hot elseif cell.heat > 0.42 then pigment.mid
				elseif cell.heat > 0.2 then pigment.deep elseif edge then Palette.Magma.crustDark else Palette.Magma.crustMid
		elseif body.element == "Ice" then
			local sparkle = Field.edgeNoise(cell.gx, floor(t * 3), 91) > 0.93
			color = if sparkle then Palette.Ice.glint elseif edge then Palette.Ice.mid else Palette.Ice.frost
		else
			local ripple = (cell.gx + floor(t * 8)) % 7 == 0
			color = if ripple then Palette.Water.light else Palette.Water.puddle
		end
		Compositor.cell(comp, cell.gx, cell.gy, color, fade)
	end
end

-- Free particles, drawn in front of the bodies.
function Raster.drawParticles(comp: Compositor.Compositor, body: Body.Body, _team: WorldCollision.Team)
	local pigment = Palette.Elements[body.element]
	for _, p in body.particles do
		local gx, gy = floor(p.x * 0.5), floor(p.y * 0.5)
		local life = p.life / p.max
		local kind = p.kind
		if kind == Body.Ember then
			if (p.seed + body.simTick) % 5 ~= 0 then
				Compositor.cell(comp, gx, gy, if life > 0.6 then pigment.hot elseif life > 0.3 then pigment.mid else pigment.deep)
			end
		elseif kind == Body.Drip then
			Compositor.cell(comp, gx, gy, pigment.mid)
			Compositor.cell(comp, floor((p.x - p.vx * 1.5) * 0.5), floor((p.y - p.vy * 1.5) * 0.5), pigment.deep)
		elseif kind == Body.Shard then
			Compositor.cell(comp, gx, gy, Palette.Ice.glint)
			Compositor.cell(comp, floor((p.x - p.vx * 1.5) * 0.5), floor((p.y - p.vy * 1.5) * 0.5), Palette.Ice.mid)
		elseif kind == Body.Frost then
			Compositor.cell(comp, gx, gy, Palette.Ice.frost, life)
		elseif kind == Body.Droplet then
			Compositor.cell(comp, gx, gy, Palette.Water.body)
			Compositor.cell(comp, gx, gy - 1, Palette.Water.highlight, 0.8)
		elseif kind == Body.Bubble then
			Compositor.cell(comp, gx, gy, Palette.Water.highlight, 0.55 * life + 0.25)
		end
	end
end

return Raster
