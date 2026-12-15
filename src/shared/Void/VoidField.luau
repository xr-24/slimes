--!strict
--!native

-- Port of OpenGarrison's VoidProceduralModel field kernel. Every stamp writes into a grid of
-- 2 × 2 world-pixel art cells. Local coordinates are in world pixels relative to an origin in
-- the grid; a cell's sample point is its center: gx * 2 + 1 - originX.

export type Grid = {
	w: number,
	h: number,
	density: buffer,
	cordDepth: buffer,
	kinds: buffer,
	zBuf: buffer?,
	normX: buffer?,
	normY: buffer?,
	scratch: buffer,
	minGx: number,
	maxGx: number,
	minGy: number,
	maxGy: number,
	prevMinGy: number,
	prevMaxGy: number,
	stampMinGx: number,
	stampMaxGx: number,
	stampMinGy: number,
	stampMaxGy: number,
}

local Field = {}

Field.CellSize = 2
Field.SurfaceThreshold = 0.24
Field.FeetLocalY = 24

Field.Empty = 0
Field.TarBody = 1
Field.StrainedBridge = 2
Field.BraidedCord = 3
Field.ExposedCore = 4

local SURFACE = 0.24
local BRAIDED = 3
local EXPOSED = 4
local TAR = 1

local readf32, writef32 = buffer.readf32, buffer.writef32
local readu8, writeu8 = buffer.readu8, buffer.writeu8
local floor, sqrt, max, min, clamp = math.floor, math.sqrt, math.max, math.min, math.clamp

local cordTemplates: { [number]: buffer } = {}
local zBufTemplates: { [number]: buffer } = {}

local function getTemplate(cache: { [number]: buffer }, count: number, value: number): buffer
	local tpl = cache[count]
	if not tpl then
		tpl = buffer.create(count * 4)
		for i = 0, count - 1 do
			writef32(tpl, i * 4, value)
		end
		cache[count] = tpl
	end
	return tpl
end

local function markDirty(g: Grid, x0: number, y0: number, x1: number, y1: number)
	local cx0 = if x0 < 0 then 0 else x0
	local cy0 = if y0 < 0 then 0 else y0
	local cx1 = if x1 >= g.w then g.w - 1 else x1
	local cy1 = if y1 >= g.h then g.h - 1 else y1
	if cx1 < cx0 or cy1 < cy0 then
		return
	end
	if cx0 < g.minGx then g.minGx = cx0 end
	if cy0 < g.minGy then g.minGy = cy0 end
	if cx1 > g.maxGx then g.maxGx = cx1 end
	if cy1 > g.maxGy then g.maxGy = cy1 end
	if cy0 < g.prevMinGy then g.prevMinGy = cy0 end
	if cy1 > g.prevMaxGy then g.prevMaxGy = cy1 end
	if cx0 < g.stampMinGx then g.stampMinGx = cx0 end
	if cy0 < g.stampMinGy then g.stampMinGy = cy0 end
	if cx1 > g.stampMaxGx then g.stampMaxGx = cx1 end
	if cy1 > g.stampMaxGy then g.stampMaxGy = cy1 end
end
Field.markDirty = markDirty

function Field.resetStampBounds(g: Grid)
	g.stampMinGx, g.stampMinGy = g.w, g.h
	g.stampMaxGx, g.stampMaxGy = -1, -1
end

function Field.newGrid(w: number, h: number, withDepth: boolean, withNormals: boolean): Grid
	local count = w * h
	return {
		w = w,
		h = h,
		density = buffer.create(count * 4),
		cordDepth = buffer.create(count * 4),
		kinds = buffer.create(count),
		zBuf = if withDepth then buffer.create(count * 4) else nil,
		normX = if withNormals then buffer.create(count * 4) else nil,
		normY = if withNormals then buffer.create(count * 4) else nil,
		scratch = buffer.create(count * 4),
		minGx = w,
		maxGx = -1,
		minGy = h,
		maxGy = -1,
		prevMinGy = 0,
		prevMaxGy = h - 1,
		stampMinGx = w,
		stampMaxGx = -1,
		stampMinGy = h,
		stampMaxGy = -1,
	}
end

function Field.clear(g: Grid)
	local w, h = g.w, g.h
	if g.prevMaxGy >= g.prevMinGy then
		local y0 = max(0, g.prevMinGy)
		local y1 = min(h - 1, g.prevMaxGy)
		if y1 >= y0 then
			local startCell = y0 * w
			local cells = (y1 - y0 + 1) * w
			local bytes = cells * 4
			local byteOffset = startCell * 4
			local count = w * h
			buffer.fill(g.density, byteOffset, 0, bytes)
			buffer.fill(g.kinds, startCell, 0, cells)
			buffer.copy(g.cordDepth, byteOffset, getTemplate(cordTemplates, count, -2), 0, bytes)
			local zBuf = g.zBuf
			if zBuf then
				buffer.copy(zBuf, byteOffset, getTemplate(zBufTemplates, count, -99), 0, bytes)
			end
			local normX, normY = g.normX, g.normY
			if normX and normY then
				buffer.fill(normX, byteOffset, 0, bytes)
				buffer.fill(normY, byteOffset, 0, bytes)
			end
		end
	end
	g.minGx, g.minGy, g.maxGx, g.maxGy = w, h, -1, -1
	g.prevMinGy, g.prevMaxGy = h, -1
	g.stampMinGx, g.stampMinGy, g.stampMaxGx, g.stampMaxGy = w, h, -1, -1
end

function Field.density(g: Grid, index: number): number
	return readf32(g.density, index * 4)
end

function Field.setDensity(g: Grid, index: number, value: number)
	writef32(g.density, index * 4, value)
	local gx = index % g.w
	local gy = index // g.w
	markDirty(g, gx, gy, gx, gy)
end

-- Hash noise -----------------------------------------------------------------------------

local TWO32 = 4294967296
local bxor, rshift, band = bit32.bxor, bit32.rshift, bit32.band

local C1_LOW = 374761393 % 65536
local C1_HIGH = (374761393 - C1_LOW) / 65536
local C2_LOW = 668265263 % 65536
local C2_HIGH = (668265263 - C2_LOW) / 65536
local C3_LOW = 1274126177 % 65536
local C3_HIGH = (1274126177 - C3_LOW) / 65536

local function edgeNoise(gx: number, gy: number, seed: number): number
	local hash = seed % TWO32
	local gx32 = gx % TWO32
	local gy32 = gy % TWO32
	hash = bxor(hash, ((gx32 * C1_HIGH) % 65536 * 65536 + gx32 * C1_LOW) % TWO32)
	hash = bxor(hash, ((gy32 * C2_HIGH) % 65536 * 65536 + gy32 * C2_LOW) % TWO32)
	local mix = bxor(hash, rshift(hash, 13))
	hash = ((mix * C3_HIGH) % 65536 * 65536 + mix * C3_LOW) % TWO32
	hash = bxor(hash, rshift(hash, 16))
	return band(hash, 1023) / 1023
end
Field.edgeNoise = edgeNoise

-- Lattice samples are reused heavily by the shade field, so keep a bounded cache per seed.
local SEED_LARGE, SEED_MEDIUM, SEED_SMALL = 0xA11CE, 0xB100D, 0xC0FFEE
local cacheLarge: { [number]: number } = {}
local cacheMedium: { [number]: number } = {}
local cacheSmall: { [number]: number } = {}
local latticeCache: { [number]: { [number]: number } } = {
	[SEED_LARGE] = cacheLarge,
	[SEED_MEDIUM] = cacheMedium,
	[SEED_SMALL] = cacheSmall,
}
local latticeCount = 0

local function resetLatticeCaches()
	table.clear(cacheLarge)
	table.clear(cacheMedium)
	table.clear(cacheSmall)
	table.clear(latticeCache)
	latticeCache[SEED_LARGE] = cacheLarge
	latticeCache[SEED_MEDIUM] = cacheMedium
	latticeCache[SEED_SMALL] = cacheSmall
	latticeCount = 0
end

local function latticeIn(x: number, y: number, seed: number, cache: { [number]: number }): number
	local key = x * 1048576 + y
	local value = cache[key]
	if value == nil then
		if latticeCount > 400000 then
			resetLatticeCaches()
		end
		value = edgeNoise(x, y, seed)
		cache[key] = value
		latticeCount += 1
	end
	return value
end

local function valueNoise2DCached(x: number, y: number, seed: number, cache: { [number]: number }): number
	local x0 = floor(x)
	local y0 = floor(y)
	local tx = x - x0
	local ty = y - y0
	tx = tx * tx * (3 - 2 * tx)
	ty = ty * ty * (3 - 2 * ty)
	local n00 = latticeIn(x0, y0, seed, cache)
	local n10 = latticeIn(x0 + 1, y0, seed, cache)
	local n01 = latticeIn(x0, y0 + 1, seed, cache)
	local n11 = latticeIn(x0 + 1, y0 + 1, seed, cache)
	local nx0 = n00 + (n10 - n00) * tx
	local nx1 = n01 + (n11 - n01) * tx
	return nx0 + (nx1 - nx0) * ty
end

local function valueNoise2D(x: number, y: number, seed: number): number
	local cache = latticeCache[seed]
	if not cache then
		cache = {}
		latticeCache[seed] = cache
	end
	return valueNoise2DCached(x, y, seed, cache)
end
Field.valueNoise2D = valueNoise2D

function Field.tarShade(gx: number, gy: number, scrollY: number, scrollX: number?): number
	local sx = gx + (scrollX or 0)
	local sy = gy + scrollY
	local large = valueNoise2DCached(sx * 0.17, sy * 0.19, SEED_LARGE, cacheLarge)
	local medium = valueNoise2DCached(sx * 0.33, sy * 0.31, SEED_MEDIUM, cacheMedium)
	local small = valueNoise2DCached(sx * 0.55, sy * 0.52, SEED_SMALL, cacheSmall)
	local mixed = large * 0.52 + medium * 0.32 + small * 0.16
	return clamp((mixed - 0.5) * 1.15 + 0.5, 0, 1)
end

-- Stamps ---------------------------------------------------------------------------------

local function stretchedCircleSdf(px: number, py: number, cx: number, cy: number, radius: number,
	dirX: number, dirY: number, stretch: number): number
	local dx = px - cx
	local dy = py - cy
	local along = dx * dirX + dy * dirY
	local perpX = dx - along * dirX
	local perpY = dy - along * dirY
	local scaledAlong = along / max(0.25, stretch)
	return sqrt(scaledAlong * scaledAlong + perpX * perpX + perpY * perpY) - radius
end
Field.stretchedCircleSdf = stretchedCircleSdf

-- A comet-shaped liquid drop: head, mid and tip circles stretched along its motion.
function Field.squib(g: Grid, localCx: number, localCy: number, originX: number, originY: number, scale: number,
	motionX: number, motionY: number, seed: number, maxStretch: number?, worldCellX: number?, worldCellY: number?)
	local w, h = g.w, g.h
	local density = g.density
	local normX, normY = g.normX, g.normY
	local offsetX, offsetY = worldCellX or 0, worldCellY or 0
	local speed = sqrt(motionX * motionX + motionY * motionY)
	local dirX = if speed > 0.05 then motionX / speed else 0
	local dirY = if speed > 0.05 then motionY / speed else 1
	local stretch = clamp(1.30 + speed * 0.72, 1.30, max(1.30, maxStretch or 3))

	local rHead = 1.55 * scale
	local rMid = 1.12 * scale
	local rTip = 0.68 * scale
	local midX = localCx - dirX * (1.65 * scale)
	local midY = localCy - dirY * (1.65 * scale)
	local tipX = localCx - dirX * (3.25 * scale)
	local tipY = localCy - dirY * (3.25 * scale)

	local pad = rHead + 2.5
	local minGx = max(0, floor((min(localCx, tipX) - pad + originX) * 0.5))
	local maxGx = min(w - 1, floor((max(localCx, tipX) + pad + originX) * 0.5))
	local minGy = max(0, floor((min(localCy, tipY) - pad + originY) * 0.5))
	local maxGy = min(h - 1, floor((max(localCy, tipY) + pad + originY) * 0.5))
	local noiseR = 0.85 * max(0.55, scale)
	local noiseR2 = noiseR * 2
	if maxGx < minGx or maxGy < minGy then
		return
	end
	markDirty(g, minGx, minGy, maxGx, maxGy)
	local s1 = max(0.25, stretch)
	local s2 = max(0.25, stretch * 1.15)
	local s3 = max(0.25, stretch * 1.3)

	for gy = minGy, maxGy do
		local cellY = gy * 2 + 1 - originY
		local row = gy * w
		for gx = minGx, maxGx do
			local cellX = gx * 2 + 1 - originX
			local dx1, dy1 = cellX - localCx, cellY - localCy
			local a1 = dx1 * dirX + dy1 * dirY
			local p1x, p1y = dx1 - a1 * dirX, dy1 - a1 * dirY
			local sa1 = a1 / s1
			local d1 = sqrt(sa1 * sa1 + p1x * p1x + p1y * p1y) - rHead

			local dx2, dy2 = cellX - midX, cellY - midY
			local a2 = dx2 * dirX + dy2 * dirY
			local p2x, p2y = dx2 - a2 * dirX, dy2 - a2 * dirY
			local sa2 = a2 / s2
			local d2 = sqrt(sa2 * sa2 + p2x * p2x + p2y * p2y) - rMid

			local dx3, dy3 = cellX - tipX, cellY - tipY
			local a3 = dx3 * dirX + dy3 * dirY
			local p3x, p3y = dx3 - a3 * dirX, dy3 - a3 * dirY
			local sa3 = a3 / s3
			local d3 = sqrt(sa3 * sa3 + p3x * p3x + p3y * p3y) - rTip

			local sdf = min(d1, d2, d3)
			if sdf <= noiseR then
				local raw = 0.62 - sdf / noiseR2
				local noise = edgeNoise(gx + offsetX, gy + offsetY, seed)
				local noised = raw + (noise - 0.5) * (1 - clamp(raw, 0, 1)) * 0.30
				if noised >= 0.36 then
					local offset = (row + gx) * 4
					writef32(density, offset, min(2.4, readf32(density, offset) + clamp(raw, 0.38, 1)))
					if normX and normY then
						local length = max(0.5, sqrt(dx1 * dx1 + dy1 * dy1))
						writef32(normX, offset, dx1 / length)
						writef32(normY, offset, dy1 / length)
					end
				end
			end
		end
	end
end

-- One sample of a braided cord. Front cords take the cell's depth and normal through the z-buffer.
local function cordNode(g: Grid, originX: number, originY: number, localCx: number, localCy: number,
	depthZ: number, radius: number)
	if radius <= 0.15 then
		return
	end
	local w, h = g.w, g.h
	local density, cordDepth, kinds = g.density, g.cordDepth, g.kinds
	local zBuf, normX, normY = g.zBuf, g.normX, g.normY
	local minGx = max(0, floor((localCx - radius - 1 + originX) * 0.5))
	local maxGx = min(w - 1, floor((localCx + radius + 1 + originX) * 0.5))
	local minGy = max(0, floor((localCy - radius - 1 + originY) * 0.5))
	local maxGy = min(h - 1, floor((localCy + radius + 1 + originY) * 0.5))
	local reach = radius + 0.55
	local reachSq = reach * reach
	local invReach = 1 / max(0.5, reach)
	if maxGx < minGx or maxGy < minGy then
		return
	end
	markDirty(g, minGx, minGy, maxGx, maxGy)
	local hasZ = zBuf ~= nil
	local hasNorm = normX ~= nil and normY ~= nil

	for gy = minGy, maxGy do
		local cellY = gy * 2 + 1 - originY
		local dy = cellY - localCy
		local dy2 = dy * dy
		local row = gy * w
		for gx = minGx, maxGx do
			local cellX = gx * 2 + 1 - originX
			local dx = cellX - localCx
			local d2 = dx * dx + dy2
			if d2 <= reachSq then
				local dist = sqrt(d2)
				local radialFrac = dist / reach
				local add = clamp(1.12 - radialFrac, 0.32, 1)
				local index = row + gx
				local offset = index * 4
				local current = readf32(density, offset)
				local kind = readu8(kinds, index)
				local hadFluidCore = current >= SURFACE and kind ~= BRAIDED and kind ~= EXPOSED
				writef32(density, offset, min(2.4, current + add))

				-- Let the inner core show through gaps behind front cords.
				if not (hadFluidCore and depthZ < -0.10) then
					local zSort = depthZ + (1 - radialFrac) * 0.26
					local shadeZ = if radialFrac > 0.65 or depthZ < -0.32 then -0.45 else depthZ
					if hasZ then
						if zSort > readf32(zBuf :: buffer, offset) then
							writef32(zBuf :: buffer, offset, zSort)
							writef32(cordDepth, offset, shadeZ)
							if hasNorm then
								writef32(normX :: buffer, offset, dx * invReach)
								writef32(normY :: buffer, offset, dy * invReach)
							end
							if kind ~= EXPOSED then
								writeu8(kinds, index, BRAIDED)
							end
						end
					else
						if zSort > readf32(cordDepth, offset) then
							writef32(cordDepth, offset, shadeZ)
						end
						if kind ~= EXPOSED then
							writeu8(kinds, index, BRAIDED)
						end
					end
				end
			end
		end
	end
end
Field.cord = cordNode

function Field.cubicTendril(g: Grid, originX: number, originY: number,
	x0: number, y0: number, c1x: number, c1y: number, c2x: number, c2y: number, x1: number, y1: number,
	radiusStart: number, radiusEnd: number, depthZ: number, steps: number?, taperPower: number?)
	if radiusStart <= 0.15 and radiusEnd <= 0.15 then
		return
	end
	local count = max(4, steps or 16)
	local taper = taperPower or 0.82
	for s = 0, count do
		local u = s / count
		local iu = 1 - u
		local iu2 = iu * iu
		local u2 = u * u
		local px = iu2 * iu * x0 + 3 * iu2 * u * c1x + 3 * iu * u2 * c2x + u2 * u * x1
		local py = iu2 * iu * y0 + 3 * iu2 * u * c1y + 3 * iu * u2 * c2y + u2 * u * y1
		local r = radiusStart + (radiusEnd - radiusStart) * u ^ taper
		if r > 0.15 then
			cordNode(g, originX, originY, px, py, depthZ, r)
		end
	end
end

function Field.taperedTendril(g: Grid, originX: number, originY: number,
	x0: number, y0: number, mx: number, my: number, x1: number, y1: number,
	radiusStart: number, radiusEnd: number, depthZ: number, steps: number?)
	if radiusStart <= 0.15 and radiusEnd <= 0.15 then
		return
	end
	local count = max(4, steps or 12)
	for s = 0, count do
		local u = s / count
		local iu = 1 - u
		local px = iu * iu * x0 + 2 * iu * u * mx + u * u * x1
		local py = iu * iu * y0 + 2 * iu * u * my + u * u * y1
		local r = radiusStart + (radiusEnd - radiusStart) * u
		if r > 0.15 then
			cordNode(g, originX, originY, px, py, depthZ, r)
		end
	end
end

function Field.tearBridge(g: Grid, originX: number, originY: number,
	ax: number, ay: number, bx: number, by: number, radius: number)
	local w, h = g.w, g.h
	local density, kinds = g.density, g.kinds
	local minGx = max(0, floor((min(ax, bx) - radius - 1 + originX) * 0.5))
	local maxGx = min(w - 1, floor((max(ax, bx) + radius + 1 + originX) * 0.5))
	local minGy = max(0, floor((min(ay, by) - radius - 1 + originY) * 0.5))
	local maxGy = min(h - 1, floor((max(ay, by) + radius + 1 + originY) * 0.5))
	local abx, aby = bx - ax, by - ay
	local abLenSq = abx * abx + aby * aby
	if maxGx < minGx or maxGy < minGy then
		return
	end
	markDirty(g, minGx, minGy, maxGx, maxGy)
	for gy = minGy, maxGy do
		local cellY = gy * 2 + 1 - originY
		local row = gy * w
		for gx = minGx, maxGx do
			local cellX = gx * 2 + 1 - originX
			local proj = if abLenSq <= 0.0001 then 0 else clamp(((cellX - ax) * abx + (cellY - ay) * aby) / abLenSq, 0, 1)
			local px, py = ax + abx * proj, ay + aby * proj
			local dist = sqrt((cellX - px) ^ 2 + (cellY - py) ^ 2)
			if dist <= radius then
				local index = row + gx
				writef32(density, index * 4, max(readf32(density, index * 4), 0.42))
				writeu8(kinds, index, EXPOSED)
			end
		end
	end
end

-- Weld gaps in the liquid only. Cords and legs are stamped afterwards so they stay crisp.
function Field.morphologicalClose(g: Grid)
	if g.maxGx < g.minGx or g.maxGy < g.minGy then
		return
	end
	local w, h = g.w, g.h
	local x0 = max(1, g.minGx - 1)
	local x1 = min(w - 2, g.maxGx + 1)
	local y0 = max(1, g.minGy - 1)
	local y1 = min(h - 2, g.maxGy + 1)
	if x1 < x0 or y1 < y0 then
		return
	end

	local density, kinds, bridges = g.density, g.kinds, g.scratch
	local normX, normY = g.normX, g.normY
	local hasNorm = normX ~= nil and normY ~= nil
	buffer.fill(bridges, y0 * w * 4, 0, (y1 - y0 + 1) * w * 4)

	for gy = y0, y1 do
		local row = gy * w
		local rowAbove = row - w
		local rowBelow = row + w
		local rowOff = row * 4
		local rowAboveOff = rowAbove * 4
		local rowBelowOff = rowBelow * 4
		for gx = x0, x1 do
			local gxOff = gx * 4
			local off = rowOff + gxOff
			if readf32(density, off) < SURFACE then
				local aboveOff = rowAboveOff + gxOff
				local belowOff = rowBelowOff + gxOff
				local vT = readf32(density, aboveOff)
				local vL = readf32(density, off - 4)
				local vR = readf32(density, off + 4)
				local vB = readf32(density, belowOff)
				local horizontal = vL >= 0.26 and vR >= 0.26
				local vertical = vT >= 0.26 and vB >= 0.26
				local vTL = readf32(density, aboveOff - 4)
				if not horizontal and not vertical and vT < 0.26 and vL < 0.26 and vR < 0.26 and vB < 0.26 and vTL < 0.26 then
					continue
				end
				local occupied = 0
				local sum = 0
				local nxAcc, nyAcc = 0, 0

				if vTL >= 0.26 then
					occupied += 1; sum += vTL
					if hasNorm then local o = aboveOff - 4; nxAcc += readf32(normX :: buffer, o); nyAcc += readf32(normY :: buffer, o) end
				end
				if vT >= 0.26 then
					occupied += 1; sum += vT
					if hasNorm then nxAcc += readf32(normX :: buffer, aboveOff); nyAcc += readf32(normY :: buffer, aboveOff) end
				end
				local vTR = readf32(density, aboveOff + 4)
				if vTR >= 0.26 then
					occupied += 1; sum += vTR
					if hasNorm then local o = aboveOff + 4; nxAcc += readf32(normX :: buffer, o); nyAcc += readf32(normY :: buffer, o) end
				end
				if vL >= 0.26 then
					occupied += 1; sum += vL
					if hasNorm then local o = off - 4; nxAcc += readf32(normX :: buffer, o); nyAcc += readf32(normY :: buffer, o) end
				end
				if vR >= 0.26 then
					occupied += 1; sum += vR
					if hasNorm then local o = off + 4; nxAcc += readf32(normX :: buffer, o); nyAcc += readf32(normY :: buffer, o) end
				end
				local vBL = readf32(density, belowOff - 4)
				if vBL >= 0.26 then
					occupied += 1; sum += vBL
					if hasNorm then local o = belowOff - 4; nxAcc += readf32(normX :: buffer, o); nyAcc += readf32(normY :: buffer, o) end
				end
				if vB >= 0.26 then
					occupied += 1; sum += vB
					if hasNorm then nxAcc += readf32(normX :: buffer, belowOff); nyAcc += readf32(normY :: buffer, belowOff) end
				end
				local vBR = readf32(density, belowOff + 4)
				if vBR >= 0.26 then
					occupied += 1; sum += vBR
					if hasNorm then local o = belowOff + 4; nxAcc += readf32(normX :: buffer, o); nyAcc += readf32(normY :: buffer, o) end
				end

				if occupied >= 4 or horizontal or vertical then
					writef32(bridges, off, min(1.2, sum / max(2, occupied) * 0.72))
					if hasNorm and occupied > 0 then
						writef32(normX :: buffer, off, nxAcc / occupied)
						writef32(normY :: buffer, off, nyAcc / occupied)
					end
				end
			end
		end
	end

	-- Two-cell horizontal bridge: stretches across two art cells and snaps past three.
	local bx0 = max(2, g.minGx - 2)
	local bx1 = min(w - 3, g.maxGx + 1)
	local by0 = max(1, g.minGy)
	local by1 = min(h - 2, g.maxGy)
	for gy = by0, by1 do
		local row = gy * w
		for gx = bx0, bx1 do
			local index = row + gx
			if readf32(density, index * 4) < SURFACE and readf32(density, (index - 1) * 4) >= 0.32
				and readf32(density, (index + 2) * 4) >= 0.32
			then
				writef32(bridges, index * 4, max(readf32(bridges, index * 4), 0.30))
				writef32(bridges, (index + 1) * 4, max(readf32(bridges, (index + 1) * 4), 0.30))
			end
		end
	end

	local ax0 = max(1, min(x0, bx0))
	local ax1 = min(w - 2, max(x1, bx1 + 1))
	local wroteAny = false
	for gy = y0, y1 do
		local row = gy * w
		for gx = ax0, ax1 do
			local index = row + gx
			local bridge = readf32(bridges, index * 4)
			if bridge > 0 then
				wroteAny = true
				local value = min(2.4, readf32(density, index * 4) + bridge)
				writef32(density, index * 4, value)
				if value >= SURFACE and readu8(kinds, index) == 0 then
					writeu8(kinds, index, TAR)
				end
			end
		end
	end
	if wroteAny then
		markDirty(g, ax0, y0, ax1, y1)
	end
end

-- Three thick cords breathe at the waist while six lower strands sweep out and curl back.
function Field.restingTendrils(g: Grid, originX: number, originY: number, waistX: number, waistY: number,
	scale: number, time: number, weight: number, horizontalFlow: number?)
	if weight <= 0.04 then
		return
	end
	local flow = horizontalFlow or 0
	local pulse = math.sin(time * 4.1)
	for i = -1, 1 do
		cordNode(g, originX, originY,
			waistX + (i * 3.5 + pulse * 1.6) * scale, waistY + (3 - i * pulse * 1.6) * scale,
			0.33 + i * 0.16, (3.8 - math.abs(i) * 0.45) * weight * scale)
	end

	for i = 0, 5 do
		local side = if i % 2 == 0 then 1 else -1
		local strand = i // 2
		local phase = time * (3.7 + 0.72 * strand) + i * 1.53
		local swing = math.sin(phase)
		local curl = math.cos(phase)
		local startX = waistX + side * (1 + strand * 1.15) * scale
		local startY = waistY - strand * 4.7 * scale
		local endX = waistX + (side * (8.7 + strand * 1.6 + swing * 3.9) - flow * (0.78 + strand * 0.17)) * weight * scale
		local endY = waistY + (8.2 - strand * 7.6 + curl * 4.2 - math.abs(flow) * 0.26) * weight * scale
		Field.cubicTendril(g, originX, originY,
			startX, startY,
			startX + side * (3.8 - curl * 3.6) * scale, startY + (4.5 + swing * 3.6) * scale,
			endX + side * (7.0 + 1.8 * swing) * scale, endY + (5.0 + 3.3 * curl) * scale,
			endX, endY,
			(3.1 - strand * 0.38) * scale * weight, 0.87 * scale * weight,
			0.35 + 0.23 * swing, 14, 0.96)
	end
end

function Field.isSolid(g: Grid, index: number): boolean
	return readf32(g.density, index * 4) >= SURFACE
end

function Field.kind(g: Grid, index: number): number
	return readu8(g.kinds, index)
end

function Field.setKind(g: Grid, index: number, kind: number)
	writeu8(g.kinds, index, kind)
end

function Field.cordDepthAt(g: Grid, index: number): number
	return readf32(g.cordDepth, index * 4)
end

return table.freeze(Field)
