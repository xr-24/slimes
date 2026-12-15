--!strict
--!native

-- Port of VoidProceduralPlayerRenderer.RasterizeGooFluid. One 30 × 30 art-cell patch per goo
-- chunk or reabsorb stream: settled puddle, inching crawler, tumbling drop or merging stream.

local ArenaQuery = require("../Levels/ArenaQuery")
local WorldCollision = require("../Sim/WorldCollision")
local Field = require("./VoidField")
local Body = require("./VoidBody")
local Palette = require("./VoidPalette")

local Goo = {}

local SIZE = 30
Goo.Size = SIZE

export type Patch = {
	grid: Field.Grid,
	colors: buffer,
	baseGx: number,
	baseGy: number,
	minCx: number,
	maxCx: number,
	minCy: number,
	maxCy: number,
	prevMinCy: number,
	prevMaxCy: number,
}

local max, sin, sqrt, clamp, floor = math.max, math.sin, math.sqrt, math.clamp, math.floor
local min = math.min
local lerp, smooth = Body.lerp, Body.smooth
local readf32, writeu32 = buffer.readf32, buffer.writeu32

function Goo.newPatch(): Patch
	return {
		grid = Field.newGrid(SIZE, SIZE, false, false),
		colors = buffer.create(SIZE * SIZE * 4),
		baseGx = 0,
		baseGy = 0,
		minCx = SIZE,
		maxCx = -1,
		minCy = SIZE,
		maxCy = -1,
		prevMinCy = 0,
		prevMaxCy = SIZE - 1,
	}
end

-- reabsorb < 0 draws a chunk; 0..1 draws the stream flowing from start into target.
function Goo.rasterize(world: WorldCollision.World, patch: Patch, startX: number, startY: number, targetX: number, targetY: number,
	vx: number, vy: number, tier: number, seek: number, grounded: boolean, reabsorb: number, time: number,
	_team: WorldCollision.Team, core: string?)
	local g = patch.grid
	Field.clear(g)
	local merging = reabsorb >= 0
	local settled = grounded and not merging and seek == 0
	local centerX = if merging then lerp(startX, targetX, reabsorb * 0.75) else startX
	local centerY = if merging then lerp(startY, targetY, reabsorb * 0.75) else startY
	local baseGx = floor(centerX / 2) - SIZE // 2
	local baseGy = floor(centerY / 2) - SIZE // 2
	patch.baseGx, patch.baseGy = baseGx, baseGy
	local originX, originY = baseGx * 2, baseGy * 2
	local sx, sy = startX - originX, startY - originY
	local tx, ty = targetX - originX, targetY - originY

	local radius = 1.9 + 0.62 * tier
	local pulse = if settled then 0 else sin(time * 13)
	local tailX: number, tailY: number, bellyX: number, bellyY: number, headX: number, headY: number, depth: number
	if merging then
		local collect = smooth(0, 1, (reabsorb - 0.20) / 0.80)
		local reach = smooth(0, 1, reabsorb * 3.9)
		local side = if sx - tx < 0 then -1 else 1
		local curl = reach * (1 - collect) * (4.5 + radius * 0.42)
		tailX = lerp(sx, tx, collect)
		tailY = lerp(sy - radius * 0.50, ty, collect)
		headX = lerp(sx, tx, reach)
		headY = lerp(sy - radius, ty, reach)
		bellyX = lerp(tailX, headX, 0.48) + side * curl + pulse * radius * 0.36
		bellyY = lerp(tailY, headY, 0.48) - radius * (0.90 - collect * 0.74)
		radius *= 1 - collect * 0.80
		depth = 0.65
	elseif settled then
		tailX, tailY = sx - 1.30 * radius, sy
		bellyX, bellyY = sx - 0.10 * radius, sy - 0.46 * radius
		headX, headY = sx + 1.02 * radius, sy
		depth = 0.33
	elseif grounded then
		local reach = 1.92 + 0.43 * pulse
		tailX = sx - seek * radius * (1.4 - pulse * 0.27)
		tailY = sy - 0.8
		bellyX = sx - seek * radius * pulse * 0.53
		bellyY = sy - radius * (0.82 - 0.42 * pulse)
		headX = sx + seek * radius * reach
		headY = sy - radius * (0.29 + (1 + pulse) * 0.22)
		local floorY = Body.landingSurface(world, headX + originX, sy + originY + 2, 1)
		if floorY then
			headY = floorY - originY - (2.2 + radius * (0.33 + pulse * 0.19))
		end
		depth = 0.43
	else
		local speed = sqrt(vx * vx + vy * vy)
		local dirX = if speed > 0.1 then vx / speed else 0
		local dirY = if speed > 0.1 then vy / speed else 1
		local stretch = clamp(speed * 0.27, 0.7, 2.05)
		tailX, tailY = sx - dirX * radius * stretch, sy - dirY * radius * stretch
		bellyX, bellyY = sx - dirY * radius * 0.40 * pulse, sy + dirX * radius * 0.40 * pulse
		headX, headY = sx + dirX * radius * 0.62, sy + dirY * radius * 0.62
		depth = 0.49
	end

	Field.cubicTendril(g, 0, 0, tailX, tailY, bellyX, bellyY, bellyX, bellyY, headX, headY,
		radius * (if merging then 0.96 else 0.54), radius * (if merging then 0.39 elseif settled then 0.44 else 0.73), depth, 18)
	Field.squib(g, bellyX, bellyY, 0, 0, radius * (if merging then 0.15 else 0.23),
		if settled then 0 else vx * 0.22, if settled then 0 else vy * 0.22, tier, 3.1)
	if merging or seek ~= 0 then
		local curlX = lerp(bellyX, headX, 0.50) - radius * 0.65 * pulse
		local curlY = lerp(bellyY, headY, 0.50) - radius * 1.15
		Field.taperedTendril(g, 0, 0, bellyX, bellyY, curlX, curlY, headX, headY, radius * 0.40, 0.61, 0.50, 11)
	end

	local palette = Palette.dyes[core or ''] or Palette.Void
	local dye = if core and core ~= 'Base' then Palette.elements[core] else nil
	local colors = patch.colors
	if patch.prevMaxCy >= patch.prevMinCy then
		local py0 = max(0, patch.prevMinCy)
		local py1 = min(SIZE - 1, patch.prevMaxCy)
		if py1 >= py0 then
			buffer.fill(colors, py0 * SIZE * 4, 0, (py1 - py0 + 1) * SIZE * 4)
		end
	end
	local density, cordDepth = g.density, g.cordDepth
	local threshold = Field.SurfaceThreshold
	local scroll = if settled then 0 else time * 1.8
	local minCx, maxCx, minCy, maxCy = SIZE, -1, SIZE, -1
	local dMinX, dMaxX = max(0, g.minGx), min(SIZE - 1, g.maxGx)
	local dMinY, dMaxY = max(0, g.minGy), min(SIZE - 1, g.maxGy)
	for y = dMinY, dMaxY do
		for x = dMinX, dMaxX do
			local index = y * SIZE + x
			local offset = index * 4
			if readf32(density, offset) < threshold or ArenaQuery.solidAt(world, originX + x * 2 + 1, originY + y * 2 + 1) then
				continue
			end
			if x < minCx then minCx = x end
			if x > maxCx then maxCx = x end
			if y < minCy then minCy = y end
			if y > maxCy then maxCy = y end
			local edge = x == 0 or x == SIZE - 1 or y == 0 or y == SIZE - 1
				or readf32(density, offset - 4) < threshold or readf32(density, offset + 4) < threshold
				or readf32(density, offset - SIZE * 4) < threshold or readf32(density, offset + SIZE * 4) < threshold
			local shade = Field.tarShade(baseGx + x, baseGy + y, scroll)
			local d = readf32(cordDepth, offset)
			local color = if d > 0.52 and (not edge or shade > 0.57) then palette.mantleCrest
				elseif d > 0.20 then palette.mantleDark
				elseif edge then Palette.AbyssRim
				elseif dye then dye.deep else Palette.TarBase
			writeu32(colors, offset, color)
		end
	end
	patch.minCx, patch.maxCx, patch.minCy, patch.maxCy = minCx, maxCx, minCy, maxCy
	patch.prevMinCy, patch.prevMaxCy = minCy, maxCy
end

return Goo
