--!strict
--!native

-- A world-aligned RGBA canvas at one pixel per world pixel. Every Void body, squib, tar pool and
-- goo chunk is drawn into it so the client uploads a single EditableImage per frame. Sprites get
-- the reference renderer's drop shadow: black at 32% opacity, offset one pixel down and right.

local Body = require("./VoidBody")
local Raster = require("./VoidRaster")
local Goo = require("./VoidGoo")
local Field = require("./VoidField")
local Palette = require("./VoidPalette")

-- Anything laid out like a body raster: one RGBA word per art cell on the 76 × 60 window.
export type BodyCanvas = {
	read colors: buffer,
	read baseGx: number,
	read baseGy: number,
	read drawScale: number,
	read anchorCellX: number,
	read anchorCellY: number,
	read minCx: number?,
	read maxCx: number?,
	read minCy: number?,
	read maxCy: number?,
}
export type Rect = { x0: number, y0: number, x1: number, y1: number }
export type Compositor = {
	width: number,
	height: number,
	cellScale: number,
	pixels: buffer,
	originX: number,
	originY: number,
	originGx: number,
	originGy: number,
	current: Rect,
	previous: Rect,
	tileCols: number,
	tileRows: number,
	curTiles: buffer,
	prevTiles: buffer,
	extractCache: { [number]: buffer },
	extractBytes: number,
}

local Compositor = {}

local TILE = 64
local readu32, writeu32 = buffer.readu32, buffer.writeu32
local readu8, writeu8 = buffer.readu8, buffer.writeu8
local band, rshift = bit32.band, bit32.rshift
local floor, max, min, clamp = math.floor, math.max, math.min, math.clamp
local SHADOW = Palette.rgba(0, 0, 0, 82)

local function emptyRect(): Rect
	return { x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge }
end

function Compositor.new(width: number, height: number, cellScale: number?): Compositor
	local tileCols = math.ceil(width / TILE)
	local tileRows = math.ceil(height / TILE)
	return {
		width = width,
		height = height,
		cellScale = if cellScale == 1 then 1 else 2,
		pixels = buffer.create(width * height * 4),
		originX = 0,
		originY = 0,
		originGx = 0,
		originGy = 0,
		current = emptyRect(),
		previous = emptyRect(),
		tileCols = tileCols,
		tileRows = tileRows,
		curTiles = buffer.create(tileCols * tileRows),
		prevTiles = buffer.create(tileCols * tileRows),
		extractCache = {},
		extractBytes = 0,
	}
end

local function markTileRect(c: Compositor, x0: number, y0: number, x1: number, y1: number)
	local fx0, fy0, fx1, fy1 = floor(x0), floor(y0), floor(x1), floor(y1)
	if fx0 ~= fx0 or fy0 ~= fy0 or fx1 ~= fx1 or fy1 ~= fy1 then
		return
	end
	local cx0 = if fx0 < 0 then 0 else fx0
	local cy0 = if fy0 < 0 then 0 else fy0
	local cx1 = if fx1 >= c.width then c.width - 1 else fx1
	local cy1 = if fy1 >= c.height then c.height - 1 else fy1
	if cx1 < cx0 or cy1 < cy0 then
		return
	end
	local r = c.current
	if cx0 < r.x0 then r.x0 = cx0 end
	if cy0 < r.y0 then r.y0 = cy0 end
	if cx1 > r.x1 then r.x1 = cx1 end
	if cy1 > r.y1 then r.y1 = cy1 end

	local tx0 = cx0 // TILE
	local tx1 = cx1 // TILE
	local ty0 = cy0 // TILE
	local ty1 = cy1 // TILE
	local cols = c.tileCols
	local curTiles = c.curTiles
	local span = tx1 - tx0 + 1
	for ty = ty0, ty1 do
		buffer.fill(curTiles, ty * cols + tx0, 1, span)
	end
end

-- Start a frame. Moving the origin keeps image-space dirty tracking valid because the old
-- region is cleared in image space before anything new is drawn.
function Compositor.begin(c: Compositor, originX: number, originY: number)
	local cols, rows = c.tileCols, c.tileRows
	local w, h = c.width, c.height
	local pixels, prevTiles, curTiles = c.pixels, c.prevTiles, c.curTiles
	for ty = 0, rows - 1 do
		local rowBase = ty * cols
		local tx = 0
		while tx < cols do
			if readu8(prevTiles, rowBase + tx) ~= 0 or readu8(curTiles, rowBase + tx) ~= 0 then
				local spanStart = tx
				tx += 1
				while tx < cols and (readu8(prevTiles, rowBase + tx) ~= 0 or readu8(curTiles, rowBase + tx) ~= 0) do
					tx += 1
				end
				local px0 = spanStart * TILE
				local px1 = min(w - 1, tx * TILE - 1)
				local py0 = ty * TILE
				local py1 = min(h - 1, py0 + TILE - 1)
				local fillBytes = (px1 - px0 + 1) * 4
				for y = py0, py1 do
					buffer.fill(pixels, (y * w + px0) * 4, 0, fillBytes)
				end
			else
				tx += 1
			end
		end
	end
	local prev, cur = c.previous, c.current
	if cur.x1 >= cur.x0 and cur.y1 >= cur.y0 then
		if cur.x0 < prev.x0 then prev.x0 = cur.x0 end
		if cur.y0 < prev.y0 then prev.y0 = cur.y0 end
		if cur.x1 > prev.x1 then prev.x1 = cur.x1 end
		if cur.y1 > prev.y1 then prev.y1 = cur.y1 end
	end
	c.originX, c.originY = floor(originX), floor(originY)
	c.originGx, c.originGy = floor(c.originX * 0.5), floor(c.originY * 0.5)
	c.current = emptyRect()
	buffer.fill(curTiles, 0, 0)
end

-- The image-space rectangle that must be uploaded this frame, or nil when nothing changed.
function Compositor.finish(c: Compositor): Rect?
	local a, b = c.previous, c.current
	c.previous = b
	buffer.copy(c.prevTiles, 0, c.curTiles, 0, c.tileCols * c.tileRows)
	local x0: number = max(0, floor(min(a.x0, b.x0)))
	local y0: number = max(0, floor(min(a.y0, b.y0)))
	local x1: number = min(c.width - 1, floor(max(a.x1, b.x1)))
	local y1: number = min(c.height - 1, floor(max(a.y1, b.y1)))
	if x1 < x0 or y1 < y0 or x0 >= c.width or y0 >= c.height or x1 < 0 or y1 < 0 then
		return nil
	end
	return { x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
end

-- Returns tight horizontal strips covering only tiles active in either this or the previous frame.
function Compositor.finishRegions(c: Compositor): { Rect }
	local a, b = c.previous, c.current
	c.previous = b
	local uX0 = max(0, min(a.x0, b.x0))
	local uY0 = max(0, min(a.y0, b.y0))
	local uX1 = min(c.width - 1, max(a.x1, b.x1))
	local uY1 = min(c.height - 1, max(a.y1, b.y1))
	local cols, rows = c.tileCols, c.tileRows
	local curTiles, prevTiles = c.curTiles, c.prevTiles
	local regions: { Rect } = {}
	local strips: { [number]: Rect } = {}
	if uX1 >= uX0 and uY1 >= uY0 then
		local tStartY = uY0 // TILE
		local tEndY = uY1 // TILE
		local tStartX = uX0 // TILE
		local tEndX = uX1 // TILE
		for ty = tStartY, tEndY do
			local rowBase = ty * cols
			local ry0 = max(uY0, ty * TILE)
			local ry1 = min(uY1, ty * TILE + TILE - 1)
			local tx = tStartX
			while tx <= tEndX do
				local idx = rowBase + tx
				if readu8(curTiles, idx) ~= 0 or readu8(prevTiles, idx) ~= 0 then
					local spanStart = tx
					tx += 1
					while tx <= tEndX do
						local nIdx = rowBase + tx
						if readu8(curTiles, nIdx) == 0 and readu8(prevTiles, nIdx) == 0 then
							break
						end
						tx += 1
					end
					-- Consecutive equal spans need only one Roblox texture write.
					local above = strips[spanStart]
					local right = min(uX1, tx * TILE - 1)
					if above and above.y1 + 1 == ry0 and above.x1 == right then
						above.y1 = ry1
					else
						local strip = {x0=max(uX0, spanStart*TILE), y0=ry0, x1=right, y1=ry1}
						strips[spanStart] = strip
						table.insert(regions, strip)
					end
				else
					tx += 1
				end
			end
		end
	end
	buffer.copy(prevTiles, 0, curTiles, 0, cols * rows)
	return regions
end

-- Copy a rectangle out of the canvas into a tightly packed buffer for WritePixelsBuffer.
function Compositor.extract(c: Compositor, r: Rect): buffer
	local x0, y0 = floor(r.x0), floor(r.y0)
	local x1, y1 = floor(r.x1), floor(r.y1)
	local w, h = x1 - x0 + 1, y1 - y0 + 1
	local out = buffer.create(w * h * 4)
	local rowBytes = w * 4
	local stride = c.width * 4
	local base = (y0 * c.width + x0) * 4
	for row = 0, h - 1 do
		buffer.copy(out, row * rowBytes, c.pixels, base + row * stride, rowBytes)
	end
	return out
end

-- Pooled extract buffer for repeated same-size WritePixelsBuffer calls without GC churn.
function Compositor.extractReusable(c: Compositor, r: Rect): buffer
	local x0, y0 = floor(r.x0), floor(r.y0)
	local x1, y1 = floor(r.x1), floor(r.y1)
	local w, h = x1 - x0 + 1, y1 - y0 + 1
	local need = w * h * 4
	local out = c.extractCache[need]
	if not out then
		-- Combat and camera motion produce many distinct rectangle sizes.
		-- Bound the pool instead of retaining every past upload indefinitely.
		if c.extractBytes + need > 4*1024*1024 then
			table.clear(c.extractCache)
			c.extractBytes = 0
		end
		out = buffer.create(need)
		c.extractCache[need] = out
		c.extractBytes += need
	end
	local rowBytes = w * 4
	local stride = c.width * 4
	local base = (y0 * c.width + x0) * 4
	for row = 0, h - 1 do
		buffer.copy(out, row * rowBytes, c.pixels, base + row * stride, rowBytes)
	end
	return out
end

local function blendRaw(pixels: buffer, offset: number, color: number, alpha: number)
	if alpha >= 0.999 then
		writeu32(pixels, offset, color)
	else
		local dest = readu32(pixels, offset)
		local destA = rshift(dest, 24)
		local r, g, b = band(color, 255), band(rshift(color, 8), 255), band(rshift(color, 16), 255)
		local srcA = rshift(color, 24) / 255 * alpha
		if destA == 0 then
			writeu32(pixels, offset, Palette.rgba(r, g, b, floor(srcA * 255 + 0.5)))
		else
			local dr, dg, db = band(dest, 255), band(rshift(dest, 8), 255), band(rshift(dest, 16), 255)
			writeu32(pixels, offset, Palette.rgba(
				floor(dr + (r - dr) * srcA + 0.5), floor(dg + (g - dg) * srcA + 0.5), floor(db + (b - db) * srcA + 0.5),
				max(destA, floor(srcA * 255 + 0.5))))
		end
	end
end

local function blend(c: Compositor, x: number, y: number, color: number, alpha: number)
	if x < 0 or y < 0 or x >= c.width or y >= c.height or alpha <= 0.004 then
		return
	end
	blendRaw(c.pixels, (y * c.width + x) * 4, color, alpha)
	markTileRect(c, x, y, x, y)
end

local function shadowRaw(pixels: buffer, offset: number)
	local dest = readu32(pixels, offset)
	if rshift(dest, 24) == 0 then
		writeu32(pixels, offset, SHADOW)
	else
		local r, g, b = band(dest, 255), band(rshift(dest, 8), 255), band(rshift(dest, 16), 255)
		writeu32(pixels, offset, Palette.rgba(floor(r * 0.68), floor(g * 0.68), floor(b * 0.68), rshift(dest, 24)))
	end
end

local function shadow(c: Compositor, x: number, y: number)
	if x < 0 or y < 0 or x >= c.width or y >= c.height then
		return
	end
	shadowRaw(c.pixels, (y * c.width + x) * 4)
	markTileRect(c, x, y, x, y)
end

-- One art cell at world cell (gx, gy).
function Compositor.cell(c: Compositor, gx: number, gy: number, color: number, alpha: number?)
	local fgx, fgy = floor(gx), floor(gy)
	if fgx ~= fgx or fgy ~= fgy then
		return
	end
	if c.cellScale == 1 then
		local x, y = fgx - c.originGx, fgy - c.originGy
		local w, h = c.width, c.height
		if x < 0 or y < 0 or x >= w or y >= h then
			return
		end
		local a = alpha or 1
		if a <= 0.004 then
			return
		end
		local r = c.current
		if x < r.x0 then r.x0 = x end
		if y < r.y0 then r.y0 = y end
		if x > r.x1 then r.x1 = x end
		if y > r.y1 then r.y1 = y end
		writeu8(c.curTiles, (y // TILE) * c.tileCols + (x // TILE), 1)
		local off = (y * w + x) * 4
		if a >= 0.999 then
			writeu32(c.pixels, off, color)
		else
			blendRaw(c.pixels, off, color, a)
		end
		return
	end
	local x, y = fgx * 2 - c.originX, fgy * 2 - c.originY
	local w, h = c.width, c.height
	if x + 1 < 0 or y + 1 < 0 or x >= w or y >= h then
		return
	end
	local a = alpha or 1
	if a <= 0.004 then
		return
	end
	local pixels = c.pixels
	if x >= 0 and y >= 0 and x + 1 < w and y + 1 < h then
		local r = c.current
		local x1, y1 = x + 1, y + 1
		if x < r.x0 then r.x0 = x end
		if y < r.y0 then r.y0 = y end
		if x1 > r.x1 then r.x1 = x1 end
		if y1 > r.y1 then r.y1 = y1 end
		local cols = c.tileCols
		local curTiles = c.curTiles
		local tx0, ty0 = x // TILE, y // TILE
		local tx1, ty1 = x1 // TILE, y1 // TILE
		local row0 = ty0 * cols
		writeu8(curTiles, row0 + tx0, 1)
		if tx1 ~= tx0 then
			writeu8(curTiles, row0 + tx1, 1)
		end
		if ty1 ~= ty0 then
			local row1 = ty1 * cols
			writeu8(curTiles, row1 + tx0, 1)
			if tx1 ~= tx0 then
				writeu8(curTiles, row1 + tx1, 1)
			end
		end
		local o0 = (y * w + x) * 4
		local o1 = o0 + w * 4
		if a >= 0.999 then
			writeu32(pixels, o0, color)
			writeu32(pixels, o0 + 4, color)
			writeu32(pixels, o1, color)
			writeu32(pixels, o1 + 4, color)
		else
			blendRaw(pixels, o0, color, a)
			blendRaw(pixels, o0 + 4, color, a)
			blendRaw(pixels, o1, color, a)
			blendRaw(pixels, o1 + 4, color, a)
		end
		return
	end
	markTileRect(c, x, y, x + 1, y + 1)
	if x >= 0 and y >= 0 then blendRaw(pixels, (y * w + x) * 4, color, a) end
	if x + 1 < w and y >= 0 then blendRaw(pixels, (y * w + x + 1) * 4, color, a) end
	if x >= 0 and y + 1 < h then blendRaw(pixels, ((y + 1) * w + x) * 4, color, a) end
	if x + 1 < w and y + 1 < h then blendRaw(pixels, ((y + 1) * w + x + 1) * 4, color, a) end
end

-- Filled world-grid disc centered at world pixel (cx, cy) with radius r.
function Compositor.disc(c: Compositor, cx: number, cy: number, radius: number, color: number, alpha: number?)
	if cx ~= cx or cy ~= cy or radius ~= radius or radius < 0 then
		return
	end
	local a = alpha or 1
	if a <= 0.004 then
		return
	end
	local cw, ch = c.width, c.height
	if c.cellScale == 1 then
		local ogx, ogy = c.originGx, c.originGy
		local gx0 = max(floor((cx - radius) * 0.5), ogx)
		local gx1 = min(floor((cx + radius) * 0.5), ogx + cw - 1)
		local gy0 = max(floor((cy - radius) * 0.5), ogy)
		local gy1 = min(floor((cy + radius) * 0.5), ogy + ch - 1)
		if gx1 < gx0 or gy1 < gy0 then
			return
		end
		markTileRect(c, gx0 - ogx, gy0 - ogy, gx1 - ogx, gy1 - ogy)
		local r2 = radius * radius
		local pixels = c.pixels
		local opaque = a >= 0.999
		for gy = gy0, gy1 do
			local dy = gy * 2 + 1 - cy
			local dy2 = dy * dy
			local rowOff = (gy - ogy) * cw
			for gx = gx0, gx1 do
				local dx = gx * 2 + 1 - cx
				if dx * dx + dy2 <= r2 then
					local off = (rowOff + (gx - ogx)) * 4
					if opaque then
						writeu32(pixels, off, color)
					else
						blendRaw(pixels, off, color, a)
					end
				end
			end
		end
		return
	end
	local originX, originY = c.originX, c.originY
	local gx0 = max(floor((cx - radius) * 0.5), math.ceil((originX - 1) * 0.5))
	local gx1 = min(floor((cx + radius) * 0.5), floor((originX + cw - 1) * 0.5))
	local gy0 = max(floor((cy - radius) * 0.5), math.ceil((originY - 1) * 0.5))
	local gy1 = min(floor((cy + radius) * 0.5), floor((originY + ch - 1) * 0.5))
	if gx1 < gx0 or gy1 < gy0 then
		return
	end
	local px0, py0 = gx0 * 2 - originX, gy0 * 2 - originY
	local px1, py1 = gx1 * 2 - originX, gy1 * 2 - originY
	markTileRect(c, px0, py0, px1 + 1, py1 + 1)
	local r2 = radius * radius
	local pixels = c.pixels
	local interior = px0 >= 0 and py0 >= 0 and px1 + 1 < cw and py1 + 1 < ch
	if interior then
		local rowStride = cw * 4
		local opaque = a >= 0.999
		for gy = gy0, gy1 do
			local dy = gy * 2 + 1 - cy
			local dy2 = dy * dy
			local py = gy * 2 - originY
			local row0 = py * rowStride
			local row1 = row0 + rowStride
			for gx = gx0, gx1 do
				local dx = gx * 2 + 1 - cx
				if dx * dx + dy2 <= r2 then
					local off0 = row0 + (gx * 2 - originX) * 4
					local off1 = row1 + (gx * 2 - originX) * 4
					if opaque then
						writeu32(pixels, off0, color)
						writeu32(pixels, off0 + 4, color)
						writeu32(pixels, off1, color)
						writeu32(pixels, off1 + 4, color)
					else
						blendRaw(pixels, off0, color, a)
						blendRaw(pixels, off0 + 4, color, a)
						blendRaw(pixels, off1, color, a)
						blendRaw(pixels, off1 + 4, color, a)
					end
				end
			end
		end
		return
	end
	for gy = gy0, gy1 do
		local dy = gy * 2 + 1 - cy
		local dy2 = dy * dy
		local py = gy * 2 - originY
		for gx = gx0, gx1 do
			local dx = gx * 2 + 1 - cx
			if dx * dx + dy2 <= r2 then
				local px = gx * 2 - originX
				if py >= 0 and py < ch then
					if px >= 0 and px < cw then blendRaw(pixels, (py * cw + px) * 4, color, a) end
					if px + 1 >= 0 and px + 1 < cw then blendRaw(pixels, (py * cw + px + 1) * 4, color, a) end
				end
				if py + 1 >= 0 and py + 1 < ch then
					if px >= 0 and px < cw then blendRaw(pixels, ((py + 1) * cw + px) * 4, color, a) end
					if px + 1 >= 0 and px + 1 < cw then blendRaw(pixels, ((py + 1) * cw + px + 1) * 4, color, a) end
				end
			end
		end
	end
end

-- Blit a rasterized Void body. At draw scale 1 every cell lands on the world 2 × 2 grid;
-- smaller bodies are point-sampled around the snapped anchor like the scaled body texture.
function Compositor.body(c: Compositor, canvas: BodyCanvas, opacity: number?)
	local alpha = opacity or 1
	if alpha <= 0.004 then
		return
	end
	local colors = canvas.colors
	local cellW, cellH = Raster.CellWidth, Raster.CellHeight
	local drawScale = canvas.drawScale
	local rawBaseGx, rawBaseGy = canvas.baseGx, canvas.baseGy
	local rawAnchorX, rawAnchorY = canvas.anchorCellX, canvas.anchorCellY
	if drawScale ~= drawScale or drawScale <= 0 or rawBaseGx ~= rawBaseGx or rawBaseGy ~= rawBaseGy
		or rawAnchorX ~= rawAnchorX or rawAnchorY ~= rawAnchorY then
		return
	end
	local minCx = canvas.minCx or 0
	local maxCx = canvas.maxCx or (cellW - 1)
	local minCy = canvas.minCy or 0
	local maxCy = canvas.maxCy or (cellH - 1)
	if maxCx < minCx or maxCy < minCy then
		return
	end
	local pixels = c.pixels
	local cw, ch = c.width, c.height
	if c.cellScale == 1 then
		if math.abs(drawScale - 1) < 0.001 then
			local baseX, baseY = floor(rawBaseGx) - c.originGx, floor(rawBaseGy) - c.originGy
			local cx0 = max(minCx, -1 - baseX)
			local cx1 = min(maxCx, cw - 1 - baseX)
			local cy0 = max(minCy, -1 - baseY)
			local cy1 = min(maxCy, ch - 1 - baseY)
			if cx1 < cx0 or cy1 < cy0 then
				return
			end
			markTileRect(c, baseX + cx0, baseY + cy0, baseX + cx1 + 1, baseY + cy1 + 1)
			local interior = (baseX + cx0 >= 0) and (baseX + cx1 + 1 < cw)
				and (baseY + cy0 >= 0) and (baseY + cy1 + 1 < ch)
			if interior then
				for cy = cy0, cy1 do
					local row = cy * cellW
					local sRow = (baseY + cy + 1) * cw
					for cx = cx0, cx1 do
						if readu32(colors, (row + cx) * 4) ~= 0 then
							shadowRaw(pixels, (sRow + baseX + cx + 1) * 4)
						end
					end
				end
				local opaque = alpha >= 0.999
				for cy = cy0, cy1 do
					local row = cy * cellW
					local pRow = (baseY + cy) * cw
					for cx = cx0, cx1 do
						local color = readu32(colors, (row + cx) * 4)
						if color ~= 0 then
							local off = (pRow + baseX + cx) * 4
							if opaque then
								writeu32(pixels, off, color)
							else
								blendRaw(pixels, off, color, alpha)
							end
						end
					end
				end
			else
				for cy = cy0, cy1 do
					local row = cy * cellW
					local y = baseY + cy
					if y + 1 >= 0 and y + 1 < ch then
						local sRow = (y + 1) * cw
						for cx = cx0, cx1 do
							if readu32(colors, (row + cx) * 4) ~= 0 then
								local sx = baseX + cx + 1
								if sx >= 0 and sx < cw then
									shadowRaw(pixels, (sRow + sx) * 4)
								end
							end
						end
					end
				end
				for cy = cy0, cy1 do
					local row = cy * cellW
					local y = baseY + cy
					if y >= 0 and y < ch then
						local pRow = y * cw
						for cx = cx0, cx1 do
							local color = readu32(colors, (row + cx) * 4)
							if color ~= 0 then
								local x = baseX + cx
								if x >= 0 and x < cw then
									blendRaw(pixels, (pRow + x) * 4, color, alpha)
								end
							end
						end
					end
				end
			end
			return
		end

		local originCellX, originCellY = Raster.OriginCellX, Raster.OriginCellY
		local anchorX, anchorY = floor(rawAnchorX), floor(rawAnchorY)
		local ogx, ogy = c.originGx, c.originGy
		local x0 = floor(anchorX - originCellX * drawScale) - ogx
		local y0 = floor(anchorY - originCellY * drawScale) - ogy
		local x1 = math.ceil(anchorX + (cellW - originCellX) * drawScale) - ogx
		local y1 = math.ceil(anchorY + (cellH - originCellY) * drawScale) - ogy
		local inv = 1 / drawScale
		for pass = 1, 2 do
			for y = y0, y1 do
				local cy = floor((y + ogy - anchorY) * inv + originCellY)
				if cy >= minCy and cy <= maxCy then
					for x = x0, x1 do
						local cx = floor((x + ogx - anchorX) * inv + originCellX)
						if cx >= minCx and cx <= maxCx then
							local color = readu32(colors, (cy * cellW + cx) * 4)
							if color ~= 0 then
								if pass == 1 then
									shadow(c, x + 1, y + 1)
								else
									blend(c, x, y, color, alpha)
								end
							end
						end
					end
				end
			end
		end
		return
	end
	if math.abs(drawScale - 1) < 0.001 then
		local baseX, baseY = floor(rawBaseGx) * 2 - c.originX, floor(rawBaseGy) * 2 - c.originY
		local cx0 = max(minCx, floor((-2 - baseX) * 0.5))
		local cx1 = min(maxCx, floor((cw - 1 - baseX) * 0.5))
		local cy0 = max(minCy, floor((-2 - baseY) * 0.5))
		local cy1 = min(maxCy, floor((ch - 1 - baseY) * 0.5))
		if cx1 < cx0 or cy1 < cy0 then
			return
		end
		markTileRect(c, baseX + cx0 * 2, baseY + cy0 * 2, baseX + cx1 * 2 + 2, baseY + cy1 * 2 + 2)
		local interior = (baseX + cx0 * 2 >= 0) and (baseX + cx1 * 2 + 2 < cw)
			and (baseY + cy0 * 2 >= 0) and (baseY + cy1 * 2 + 2 < ch)
		local rowStride = cw * 4
		if interior then
			for cy = cy0, cy1 do
				local row = cy * cellW
				local y = baseY + cy * 2
				local pRow1 = (y + 1) * rowStride
				local pRow2 = pRow1 + rowStride
				for cx = cx0, cx1 do
					if readu32(colors, (row + cx) * 4) ~= 0 then
						local x = baseX + cx * 2
						local off1 = pRow1 + (x + 1) * 4
						local off2 = pRow2 + (x + 1) * 4
						shadowRaw(pixels, off1)
						shadowRaw(pixels, off1 + 4)
						shadowRaw(pixels, off2)
						shadowRaw(pixels, off2 + 4)
					end
				end
			end
			local opaque = alpha >= 0.999
			for cy = cy0, cy1 do
				local row = cy * cellW
				local y = baseY + cy * 2
				local pRow0 = y * rowStride
				local pRow1 = pRow0 + rowStride
				for cx = cx0, cx1 do
					local color = readu32(colors, (row + cx) * 4)
					if color ~= 0 then
						local x = baseX + cx * 2
						local off0 = pRow0 + x * 4
						local off1 = pRow1 + x * 4
						if opaque then
							writeu32(pixels, off0, color)
							writeu32(pixels, off0 + 4, color)
							writeu32(pixels, off1, color)
							writeu32(pixels, off1 + 4, color)
						else
							blendRaw(pixels, off0, color, alpha)
							blendRaw(pixels, off0 + 4, color, alpha)
							blendRaw(pixels, off1, color, alpha)
							blendRaw(pixels, off1 + 4, color, alpha)
						end
					end
				end
			end
		else
			for cy = cy0, cy1 do
				local row = cy * cellW
				local y = baseY + cy * 2
				for cx = cx0, cx1 do
					if readu32(colors, (row + cx) * 4) ~= 0 then
						local x = baseX + cx * 2
						if x + 1 >= 0 and x + 1 < cw then
							if y + 1 >= 0 and y + 1 < ch then shadowRaw(pixels, ((y + 1) * cw + x + 1) * 4) end
							if y + 2 >= 0 and y + 2 < ch then shadowRaw(pixels, ((y + 2) * cw + x + 1) * 4) end
						end
						if x + 2 >= 0 and x + 2 < cw then
							if y + 1 >= 0 and y + 1 < ch then shadowRaw(pixels, ((y + 1) * cw + x + 2) * 4) end
							if y + 2 >= 0 and y + 2 < ch then shadowRaw(pixels, ((y + 2) * cw + x + 2) * 4) end
						end
					end
				end
			end
			for cy = cy0, cy1 do
				local row = cy * cellW
				local y = baseY + cy * 2
				for cx = cx0, cx1 do
					local color = readu32(colors, (row + cx) * 4)
					if color ~= 0 then
						local x = baseX + cx * 2
						if y >= 0 and y < ch then
							if x >= 0 and x < cw then blendRaw(pixels, (y * cw + x) * 4, color, alpha) end
							if x + 1 >= 0 and x + 1 < cw then blendRaw(pixels, (y * cw + x + 1) * 4, color, alpha) end
						end
						if y + 1 >= 0 and y + 1 < ch then
							if x >= 0 and x < cw then blendRaw(pixels, ((y + 1) * cw + x) * 4, color, alpha) end
							if x + 1 >= 0 and x + 1 < cw then blendRaw(pixels, ((y + 1) * cw + x + 1) * 4, color, alpha) end
						end
					end
				end
			end
		end
		return
	end

	local originPxX, originPxY = Raster.OriginCellX * 2, Raster.OriginCellY * 2
	local anchorX, anchorY = floor(rawAnchorX) * 2, floor(rawAnchorY) * 2
	local x0 = floor(anchorX - originPxX * drawScale) - c.originX
	local y0 = floor(anchorY - originPxY * drawScale) - c.originY
	local x1 = math.ceil(anchorX + (cellW * 2 - originPxX) * drawScale) - c.originX
	local y1 = math.ceil(anchorY + (cellH * 2 - originPxY) * drawScale) - c.originY
	local inv = 1 / drawScale
	for pass = 1, 2 do
		for y = y0, y1 do
			local py = (y + c.originY - anchorY) * inv + originPxY
			local cy = floor(py * 0.5)
			if cy >= minCy and cy <= maxCy then
				for x = x0, x1 do
					local px = (x + c.originX - anchorX) * inv + originPxX
					local cx = floor(px * 0.5)
					if cx >= minCx and cx <= maxCx then
						local color = readu32(colors, (cy * cellW + cx) * 4)
						if color ~= 0 then
							if pass == 1 then
								shadow(c, x + 1, y + 1)
							else
								blend(c, x, y, color, alpha)
							end
						end
					end
				end
			end
		end
	end
end

-- Blit a square RGBA sprite whose pixel (originPx, originPy) lands on world (x, y).
function Compositor.sprite(c: Compositor, pixels: buffer, size: number, x: number, y: number, originPx: number, originPy: number,
	scale: number)
	local s = max(0.05, scale)
	local x0 = floor(x - originPx * s) - c.originX
	local y0 = floor(y - originPy * s) - c.originY
	local span = math.ceil(size * s)
	local inv = 1 / s
	local left, top = x - originPx * s, y - originPy * s
	for pass = 1, 2 do
		for j = 0, span do
			local wy = y0 + j
			local sy = floor((wy + c.originY + 0.5 - top) * inv)
			if sy >= 0 and sy < size then
				for i = 0, span do
					local wx = x0 + i
					local sx = floor((wx + c.originX + 0.5 - left) * inv)
					if sx >= 0 and sx < size then
						local color = readu32(pixels, (sy * size + sx) * 4)
						if color // 16777216 ~= 0 then
							if pass == 1 then
								shadow(c, wx + 1, wy + 1)
							else
								blend(c, wx, wy, color, 1)
							end
						end
					end
				end
			end
		end
	end
end

function Compositor.goo(c: Compositor, patch: Goo.Patch, opacity: number?)
	local size = Goo.Size
	local alpha = opacity or 1
	local minCx = patch.minCx or 0
	local maxCx = patch.maxCx or (size - 1)
	local minCy = patch.minCy or 0
	local maxCy = patch.maxCy or (size - 1)
	if maxCx < minCx or maxCy < minCy then
		return
	end
	for y = minCy, maxCy do
		local row = y * size
		for x = minCx, maxCx do
			local color = readu32(patch.colors, (row + x) * 4)
			if color ~= 0 then
				Compositor.cell(c, patch.baseGx + x, patch.baseGy + y, color, alpha)
			end
		end
	end
end

-- Settled floor tar and in-flight squibs outside the body window (inside it they are welded
-- into the body raster).
export type TarColors = { rim: number, deep: number, base: number, sheen: number }
local VOID_TAR: TarColors = { rim = Palette.AbyssRim, deep = Palette.TarDeep, base = Palette.TarBase, sheen = Palette.TarSheen }

function Compositor.worldTar(c: Compositor, body: Body.Body, skipGx: number?, skipGy: number?, alpha: number?, colors: TarColors?)
	local opacity = alpha or 1
	local tar = colors or VOID_TAR
	local scroll = body.time * 0.35
	local winX0, winY0 = skipGx or math.huge, skipGy or math.huge
	local winX1, winY1 = winX0 + Raster.CellWidth, winY0 + Raster.CellHeight
	local fadeStart, maxAge = Body.FloorTarFadeStartAge, Body.FloorTarMaxAge
	for _, cell in body.floor do
		if cell.amount < 0.14 then
			continue
		end
		local gx, gy = cell.gx, cell.gy
		if gx >= winX0 and gx < winX1 and gy >= winY0 and gy < winY1 then
			continue
		end
		local fade = if cell.age >= fadeStart then clamp(1 - (cell.age - fadeStart) / max(1, maxAge - fadeStart), 0.15, 1) else 1
		local edge = not Body.floorHas(body, gx - 1, gy) or not Body.floorHas(body, gx + 1, gy)
			or not Body.floorHas(body, gx, gy - 1) or not Body.floorHas(body, gx, gy + 1)
		local color
		if edge then
			color = tar.rim
		else
			local shade = Field.tarShade(gx, gy, scroll)
			color = if shade < 0.32 then tar.deep elseif shade < 0.72 then tar.base else tar.sheen
		end
		Compositor.cell(c, gx, gy, color, fade * opacity)
	end
	for _, sq in body.squibs do
		local speed = math.sqrt(sq.vx * sq.vx + sq.vy * sq.vy)
		local dirX = if speed > 0.05 then sq.vx / speed else 0
		local dirY = if speed > 0.05 then sq.vy / speed else 1
		local gx, gy = floor(sq.x * 0.5), floor(sq.y * 0.5)
		if gx >= winX0 and gx < winX1 and gy >= winY0 and gy < winY1 then
			continue
		end
		local tail = 2.6 + sq.scale * 2
		Compositor.cell(c, floor((sq.x - dirX * tail) * 0.5), floor((sq.y - dirY * tail) * 0.5), tar.rim, opacity)
		Compositor.cell(c, gx, gy, tar.base, opacity)
		if sq.scale > 0.48 then
			Compositor.cell(c, gx, gy - 1, tar.rim, opacity)
		end
	end
end

return Compositor
