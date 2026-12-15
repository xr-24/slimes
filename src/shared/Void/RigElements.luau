--!strict
--!native

-- Element anatomy and shading for slimes built on Void's rig. VoidRaster calls these hooks for any
-- profile other than Void, so the physics (globules, cords, feelers, roots, crawl, squibs) is
-- shared and only the features and the material change.

local VoidPalette = require("./VoidPalette")
local WorldCollision = require("../Sim/WorldCollision")
local Field = require("./VoidField")
local Body = require("./VoidBody")
local SlimePalette = require("../Slimes/SlimePalette")

export type Canvas = {
	grid: Field.Grid,
	tags: buffer,
	before: buffer,
	colors: buffer,
	columnSurface: { number },
	baseGx: number,
	baseGy: number,
	minCx: number,
	maxCx: number,
	minCy: number,
	maxCy: number,
	prevMinCy: number,
	prevMaxCy: number,
}

local Elements = {}

local CELL_W, CELL_H = 76, 60
local COUNT = CELL_W * CELL_H
local SURFACE = Field.SurfaceThreshold

-- Feature tags.
local FLAME, CRYSTAL, LIMB, TENTACLE, DRIP, CORE, CRYSTAL_LIT = 1, 2, 3, 4, 5, 6, 7
Elements.Tags = table.freeze({ Flame = FLAME, Crystal = CRYSTAL, Limb = LIMB, Tentacle = TENTACLE, Drip = DRIP, Core = CORE })

local sin, cos, abs, sqrt, max, min, clamp, floor = math.sin, math.cos, math.abs, math.sqrt, math.max, math.min, math.clamp, math.floor
local PI = math.pi
local readf32, writef32, readu8, writeu8, writeu32 = buffer.readf32, buffer.writef32, buffer.readu8, buffer.writeu8, buffer.writeu32
local lerp = Body.lerp

-- Snapshot the field, stamp, then tag every cell the stamp added to.
local function begin(c: Canvas)
	buffer.copy(c.before, 0, c.grid.density, 0, COUNT * 4)
	Field.resetStampBounds(c.grid)
end

local function commit(c: Canvas, tag: number)
	local g = c.grid
	if g.stampMaxGx < g.stampMinGx or g.stampMaxGy < g.stampMinGy then
		return
	end
	local density, before, tags = g.density, c.before, c.tags
	for cy = max(0, g.stampMinGy), min(CELL_H - 1, g.stampMaxGy) do
		local row = cy * CELL_W
		for cx = max(0, g.stampMinGx), min(CELL_W - 1, g.stampMaxGx) do
			local i = row + cx
			if readf32(density, i * 4) >= SURFACE and readf32(before, i * 4) < SURFACE then
				writeu8(tags, i, tag)
			end
		end
	end
end

local function triangle(c: Canvas, ax: number, ay: number, bx: number, by: number, tx: number, ty: number)
	local density, tags = c.grid.density, c.tags
	local abx, aby = bx - ax, by - ay
	local area = abx * (ty - ay) - aby * (tx - ax)
	if abs(area) < 0.01 then
		return
	end
	local x0, x1 = max(0, floor(min(ax, bx, tx) * 0.5)), min(CELL_W - 1, floor(max(ax, bx, tx) * 0.5))
	local y0, y1 = max(0, floor(min(ay, by, ty) * 0.5)), min(CELL_H - 1, floor(max(ay, by, ty) * 0.5))
	if x1 < x0 or y1 < y0 then
		return
	end
	Field.markDirty(c.grid, x0, y0, x1, y1)
	local tbx, tby = tx - bx, ty - by
	local atx, aty = ax - tx, ay - ty
	for gy = y0, y1 do
		local y = gy * 2 + 1
		local row = gy * CELL_W
		for gx = x0, x1 do
			local x = gx * 2 + 1
			local w0 = (tbx * (y - by) - tby * (x - bx)) / area
			local w1 = (atx * (y - ty) - aty * (x - tx)) / area
			if w0 >= -0.05 and w1 >= -0.05 and 1 - w0 - w1 >= -0.05 then
				local index = row + gx
				writef32(density, index * 4, max(readf32(density, index * 4), 1.1))
				writeu8(tags, index, if w0 > w1 then CRYSTAL_LIT else CRYSTAL)
			end
		end
	end
end

-- Smooth overlapping lobes stay round at rest. Directional squibs would
-- turn their tails inside out every time a spring reversed velocity.
local function lobe(c: Canvas, x: number, y: number, rx: number, ry: number)
	if min(rx, ry) < 0.4 then return end
	local x0, x1 = max(0, floor((x - rx - 1) / 2)), min(CELL_W - 1, floor((x + rx + 1) / 2))
	local y0, y1 = max(0, floor((y - ry - 1) / 2)), min(CELL_H - 1, floor((y + ry + 1) / 2))
	if x1 < x0 or y1 < y0 then return end
	Field.markDirty(c.grid, x0, y0, x1, y1)
	local density = c.grid.density
	for gy = y0, y1 do
		local dy = (gy * 2 + 1 - y) / ry
		local dy2 = dy * dy
		local row = gy * CELL_W
		for gx = x0, x1 do
			local dx = (gx * 2 + 1 - x) / rx
			local amount = 1.24 - dx * dx - dy2
			if amount > 0 then
				local offset = (row + gx) * 4
				writef32(density, offset, min(2.4, readf32(density, offset) + amount))
			end
		end
	end
end

-- Two opposing facets share a wide waist. The long tip and short heel
-- can swing independently of the body as the spring carrying them moves.
local function shard(c: Canvas, x: number, y: number, dx: number, dy: number, radius: number)
	local r = radius / max(0.01,sqrt(dx*dx+dy*dy))
	local a,b = -dy*r,dx*r
	triangle(c,x-a,y-b,x+a,y+b,x+dx,y+dy)
	triangle(c,x-a,y-b,x+a,y+b,x-dx*0.56,y-dy*0.56)
end

-- Keep the eye on its spring. The mantle folds around it, then unfurls
-- according to vertical speed so a short hop and a long fall both read.
local function airborne(body: Body.Body, c: Canvas, x: number, y: number, s: number)
	local name, t = body.profile.name, body.time
	local arc = clamp(body.prevVy / 240, -1, 1)
	local crest = 1 - arc * arc
	local drift = clamp(body.prevVx / 180, -1, 1)
	local dir = if body.facingLeft then -1 else 1
	if name == "Magma" then
		lobe(c,x,y,(14+3*crest)*s,17*s)
		begin(c)
		for i=-1,1 do
			local tail = (38-10*abs(i))*s
			local bend = (i*12+sin(t*17+i)*4-14*drift-16*dir*crest)*s
			Field.cubicTendril(c.grid,0,0,x+i*7*s,y,x+i*14*s,y-arc*tail*0.5,
				x+bend+6*s,y-arc*tail*0.7,x+bend,y-arc*tail+i*7*s,8*s,0.9*s,0.5,16)
		end
		commit(c,FLAME)
	elseif name == "Ice" then
		lobe(c,x,y,17*s,17*s)
		begin(c)
		for i=0,5 do
			local a = PI*i/3+arc*0.8
			local u,v = cos(a)*s,sin(a)*s
			shard(c,x+12*u,y+12*v,u*16,v*16,7*s)
			for side=-1,1,2 do
				local q = side*(4+4*crest)
				shard(c,x+17*u,y+17*v,6*u-q*v,6*v+q*u,2.6*s)
			end
		end
		commit(c,CRYSTAL_LIT)
	elseif name == "Water" then
		local squash = body.landingCompression
		local r = (16+3*crest+11*squash)*s
		lobe(c,x,y,r,(18-9*squash)*s)
		triangle(c,x-r*0.81,y,x+r*0.81,y,x-drift*12*s,y-arc*(27-18*squash)*s)
		for i=-1,1,2 do
			local a = t*6+i*1.2
			local b = (4+sin(a))*s
			lobe(c,x+i*(18+6*cos(a)+14*squash)*s,y+(11*sin(a)-arc*18)*s,b,b)
		end
	elseif name == "Tempest" then
		lobe(c,x,y,16*s,15*s)
		begin(c)
		shard(c,x,y,dir*19*s,arc*24*s,13*s)
		for side=-1,1,2 do
			local bx,by = x-dir*16*s,y+(side*9-arc*8)*s
			triangle(c,x,y+side*15*s,x,y,bx-dir*8*s,by)
			triangle(c,bx+dir*9*s,by+side*6*s,bx,by-side*2*s,
				bx-dir*(13+3*sin(t*23))*s,by+(side*3-arc*14)*s)
		end
		commit(c,CRYSTAL)
	elseif name == "Gale" then
		lobe(c,x,y,16*s,16*s)
		for side=-1,1,2 do
			local a = t*8+arc
			local u,v = cos(a)*side*s,sin(a)*side*s
			Field.cubicTendril(c.grid,0,0,x+10*u,y+10*v,x+23*u-32*v,y+23*v+32*u,
				x-36*u-22*v,y-36*v+22*u,x-22*u+10*v,y-22*v-10*u,7*s,1*s,0.6,24)
		end
	elseif name == "Geode" then
		shard(c,x,y+6*s,0,-27*s,17*s)
		shard(c,x,y-5*s,0,25*s,17*s)
		begin(c)
		for i=0,4 do
			local a = i*PI*0.4+arc*1.35
			local u,v = cos(a)*s,sin(a)*s
			local r = 16+10*crest
			shard(c,x+r*u,y+r*v,9*u-4*v,9*v+4*u,6*s)
		end
		commit(c,CRYSTAL_LIT)
	else -- Bloom opens from a wrapped seed into a flower at the apex.
		lobe(c,x,y,14*s,17*s)
		begin(c)
		for i=0,5 do
			local a = i*PI/3+arc
			local u,v = cos(a)*s,sin(a)*s
			local r = 8+10*crest
			lobe(c,x+r*u,y+r*v,9*s,9*s)
			shard(c,x+r*u,y+r*v,10*u-4*v,10*v+4*u,6*s)
		end
		commit(c,CRYSTAL)
		for side=-1,1,2 do
			local q = s*side
			Field.cubicTendril(c.grid,0,0,x,y-10*s,x+33*q,y-14*s,x+22*q,y+29*s,
				x+5*q,y+(19-arc*12)*s,4*s,1*s,0.5,20)
		end
	end
end

function Elements.stampBody(body: Body.Body, c: Canvas, toX: (number) -> number, toY: (number) -> number, geom: number)
	local name, t = body.profile.name, body.time
	local size = geom * (1 - body.meltBlend)
	if size < 0.05 then return end
	local foot, chest, upper, crown = body.globules[1], body.globules[2], body.globules[3], body.globules[4]
	local x, y = toX(chest.x), toY(chest.y)
	local air = body.airBlend
	if air > 0.01 then
		airborne(body,c,x,y,size*math.sqrt(air))
		if air > 0.94 then return end
	end
	local fx, fy = lerp(toX(foot.x),x,air), lerp(toY(foot.y),y,air)
	local ux, uy = lerp(toX(upper.x),x,air), lerp(toY(upper.y),y,air)
	local hx, hy = lerp(toX(crown.x),x,air), lerp(toY(crown.y),y,air)
	size *= 1-air
	local spread = 1 + body.landingCompression * 0.4 - air * 0.09
	local w, h = size * spread, size / spread
	local facing = if body.facingLeft then -1 else 1
	if name == "Tempest" then
		-- Streamlined mantle with two long, broken forks of lightning.
		lobe(c,x,y,12*w,10*h)
		lobe(c,fx,fy,8*w,5*h)
		lobe(c,ux,uy,11*w,10*h)
		lobe(c,fx-facing*7*w,fy-3*h,6*w,4*h)
		lobe(c,x-facing*10*w,y-2*h,8*w,7*h)
		for i=-1,1,2 do
			local sweep = 0.86+body.walkBlend*0.16+body.fireBlend*0.16
			local ax,ay = ux-facing*4*w,uy+4*i*h
			local bx,by = ax-facing*14*w*sweep,ay+(i*2-4+sin(t*8+i)*2)*h
			triangle(c,ax,ay-5*h,ax,ay+5*h,bx,by)
			local elbow = bx+facing*6*w
			triangle(c,bx,by,elbow,by+4*i*h,elbow,by-4*i*h)
			triangle(c,elbow,by+i*4*h,bx,by,ax-facing*(25-i*3)*sweep*w,by+(i*2-4+sin(t*9)*2)*h)
		end
		triangle(c,ux-5*w,uy,ux+5*w,uy,hx-facing*6*w,hy-(8+sin(t*9)*2)*h)
	elseif name == "Gale" then
		-- A corkscrew waist with a broad, tilted, open loop of wind.
		lobe(c,x,y,10*w,9*h)
		lobe(c,ux,uy,14*w,7*h)
		lobe(c,hx,hy,10*w,5*h)
		for i=0,2 do
			local a=t*5-i*1.7
			local rx=(14-i*3+sin(a))*w
			local cx,cy=x+sin(a)*4*w,y+(i*5-1)*h
			lobe(c,cx,cy,rx,(4-i*0.4)*h)
		end
		Field.cubicTendril(c.grid,0,0,x,y,fx+10*w,fy,fx-10*w,fy,fx,fy+6*h,6*w,1.1*w,0.35,18)
		local tilt = (sin(t*3)*3+body.glideLeanX*0.48)*h
		local drift = cos(t*4)*4*w
		local span = (18+3*body.fireBlend)*w
		-- The crest sweeps back into the trough on the far side.
		Field.cubicTendril(c.grid,0,0,ux+10*w,uy+2*h,ux+span*2,uy-15*h-tilt,
			hx-span,hy-15*h+tilt,hx-span+drift,hy-h,4*w,1.5*w,0.25,28)
		Field.cubicTendril(c.grid,0,0,x+3*w,y+4*h,x-span*1.65,y+4*h+tilt,
			hx-span*1.6,hy-6*h+tilt,hx+drift,hy-4*h,3.5*w,1*w,0.3,22)
	elseif name == "Geode" then
		-- Dark suspended stone cradled by an asymmetric split crystal.
		lobe(c,fx,fy,8*w,6*h)
		lobe(c,x,y,13*w,11*h)
		lobe(c,ux,uy,11*w,9*h)
		local spreadOut=body.fireBlend*3+body.recoil
		for side=-1,1,2 do
			local sway=sin(t*3+side)*2
			local ax=hx+side*(8+spreadOut)*w
			local ay=hy+(3+sway)*h
			shard(c,ax,ay,side*6*w,-(13-facing*side*4+sway)*h,5.8*w)
			shard(c,x+side*(16+spreadOut)*w,y+(5-sway)*h,side*3*w,-8*h,3.8*w)
		end
		shard(c,fx,fy+2*h,0,6*h,5*w)
		shard(c,hx,hy-(10+2*sin(t*3)+spreadOut)*h,0,-7*h,4*w)
	elseif name == "Bloom" then
		-- A suspended seed wrapped in two counter-rotating runners. Each
		-- runner loops out past the crown, turns back and coils into a bud.
		lobe(c,x,y-2*h,9*w,9*h)
		lobe(c,fx,fy,7*w,4*h)
		for side = -1, 1, 2 do
			local phase = t*3.4 + side*1.8
			local drift = sin(phase)*3
			local reach = (15 + drift + side*2 + 2*body.fireBlend)*w
			Field.cubicTendril(c.grid,0,0,fx-side*6*w,fy+3*h,
				x+side*21*w,y+6*h,ux+side*12*w,uy-7*h,hx-side*3*w,hy,
				3.6*w,2.4*w,0.3,24)
			local ax, ay = hx+side*reach, hy-(3+drift-side*3)*h
			Field.cubicTendril(c.grid,0,0,ux+side*5*w,uy+6*h,
				ax+side*10*w,uy+9*h,ax+side*6*w,ay-7*h,ax,ay,
				2.6*w,1.4*w,0.5,22)
			Field.taperedTendril(c.grid,0,0,ax,ay,ax-side*5*w,ay+h,ax-side*3*w,ay+5*h,1.5*w,0.9*w,0.5,10)
			lobe(c,ax-side*3*w,ay+5*h,2*w,2.2*h)
			-- Pairs of folded leaves open as the tendrils recoil.
			local lift = (6+sin(phase)*2-body.fireBlend*3)*h
			shard(c,ax+side*2*w,ay,side*6*w,-lift,3.8*w)
			shard(c,hx+side*4*w,hy-3*h,side*5*w,-lift,3.1*w)
		end
		Field.cubicTendril(c.grid,0,0,fx+6*w,fy,x-22*w,y-4*h,
			hx+12*w,hy-9*h,hx,hy,3*w,2*w,0.65,22)
	elseif name == "Magma" then
		lobe(c, x, y, 12 * w, 10 * h)
		lobe(c, ux, uy, 12 * w, 9 * h)
		lobe(c, hx, hy, 7 * w, 5 * h)
		lobe(c, fx, fy, 8 * w, 6 * h)
		for side=-1,1,2 do
			local curl=sin(t*5+side)*2
			Field.cubicTendril(c.grid,0,0,x+side*6*w,y+5*h,x+side*17*w,y+2*h,
				ux+side*14*w,uy-3*h,hx+side*(11+curl)*w,hy-(5+curl)*h,4*w,1.6*w,0.2,15)
		end
		begin(c)
		for k = -1, 1 do
			local phase = (t * 1.35 + k * 0.34) % 1
			local root = fx + k * 4 * w
			local sway = (sin(t * 5 + k) * 1.6 - body.glideLeanX * 0.85) * size
			local tip = fy + (5 + 3 * sin(phase * 2 * PI - 1) - abs(k)) * size
			Field.taperedTendril(c.grid, 0, 0, root, fy, root, (fy + tip) / 2, root + sway, tip, 3 * w, w, 0.3, 8)
			if phase > 0.45 then
				local fall = (phase - 0.45) / 0.55
				lobe(c, root + sway, tip + fall * fall * 14 * size, 1.6 * w, 2 * h)
			end
		end
		commit(c, DRIP)
	elseif name == "Ice" then
		-- Glacial shoulder plates fan open from the spine as the body braces.
		lobe(c, fx, fy, 11 * w, 7 * h)
		-- Slush pushes out in alternating lobes beneath the rigid shell.
		for side = -1, 1, 2 do
			local roll = sin(t * 11) * side * body.walkBlend
			local pad = (1 - body.airBlend) * size
			lobe(c, fx + side * (7 + roll * 2) * w, fy + (2 + roll) * h, 6 * pad, 4.6 * pad)
		end
		lobe(c, x, y, 16 * w, 12 * h)
		lobe(c, ux, uy, 16 * w, 11 * h)
		lobe(c, hx, hy, 13 * w, 9 * h)
		for side=-1,1,2 do
			local ax = ux+side*15*w
			local ay = uy+4*h
			lobe(c,ax,ay,7*w,9*h)
			triangle(c,ax-side*6*w,ay,ax+side*8*w,ay-3*h,ax+side*4*w,ay-12*h)
			triangle(c,ax-4*w,ay,ax+5*w,ay,ax+side*4*w,ay+(10+sin(t*4+side))*h)
		end
		local back = -facing
		for k = 0, 2 do
			local bx, by = hx + back * (k * 4 - 1) * w, hy + (k * k + 1) * h
			local angle = back * (0.14 + 0.51 * k)
			local dx, dy = sin(angle), -cos(angle)
			local len = (17 + (k % 2) * 6 + body.fireBlend * 3 - body.specialBlend * 5) * size
			local px, py = -dy * 7 * w, dx * 7 * w
			triangle(c, bx - px, by - py, bx + px, by + py, bx + dx * len, by + dy * len)
		end
	else
		local pulse = sin(t * body.profile.bobRate)
		local bell = w * (1 - pulse * 0.18 + 0.12 * body.specialBlend)
		lobe(c, hx, hy-2*h, 10 * bell, 8 * h)
		local crest = (7+2*sin(t*4.2))*h
		Field.cubicTendril(c.grid,0,0,hx+facing*4*w,hy,hx+facing*3*w,hy-12*h,
			hx-facing*13*w,hy-crest-13*h,hx-facing*14*w,hy-crest,5*w,1.7*w,0.15,16)
		lobe(c,hx-facing*14*w,hy-crest,2.7*w,3*h)
		lobe(c, ux, uy, 14 * bell, 10 * h)
		lobe(c, x, y, 15 * bell, 7 * h)
		for k = -2, 2 do
			local wave = sin(t * 5 - k * 1.25)
			lobe(c, fx + k * 5 * bell, fy + (wave - abs(k) * 0.75) * h, 3.8 * bell, (3.6 + wave * 0.6) * h)
		end
	end
end

-- Flame tongues (Magma) or trailing tentacles (Water) from the rig's Verlet feelers.
function Elements.stampFeelers(body: Body.Body, c: Canvas, toX: (number) -> number, toY: (number) -> number, geom: number, melt: number)
	local feelers = body.profile.feelers
	if feelers.count == 0 or melt > 0.8 or body.airBlend > 0.9 then
		return
	end
	local name = body.profile.name
	local vis = (1-body.airBlend) * clamp(1 - melt, 0, 1) * (1 + (if name == "Magma" then body.fireBlend * 0.14 else 0))
	begin(c)
	for w, whip in body.whips do
		local nodes = #whip
		if name == "Magma" then
			-- A hot fleck breaks away along the last segment of the flame.
			local phase = (body.time * 1.7 + w * 0.39) % 1
			if phase < 0.7 then
				local tip = whip[nodes]
				local radius = (1.55 - phase) * geom * vis
				lobe(c, toX(tip.x) - body.glideLeanX * phase * geom,
					toY(tip.y) - phase * 10 * geom, radius, radius)
			end
		end
		for n = 1, nodes - 1 do
			local u0, u1 = (n - 1) / (nodes - 1), n / (nodes - 1)
			local a, b = whip[n], whip[n + 1]
			local x0, y0, x1, y1 = toX(a.x), toY(a.y), toX(b.x), toY(b.y)
			local r0 = lerp(feelers.radius, feelers.tipRadius, u0) * vis * geom
			local r1 = lerp(feelers.radius, feelers.tipRadius, u1) * vis * geom
			Field.taperedTendril(c.grid, 0, 0, x0, y0, (x0 + x1) * 0.5, (y0 + y1) * 0.5, x1, y1, r0, r1,
				0.1 + (w - 1) * 0.12, 4)
		end
	end
	commit(c, if name == "Magma" then FLAME else TENTACLE)
end

-- The aim limb grows from the shoulder toward the cursor; shots leave from its tip.
local function armScale(body: Body.Body): number
	return 1-body.airBlend*(1-max(body.fireBlend,body.specialBlend,body.cast))
end

function Elements.limbTip(body: Body.Body, anchorX: number, anchorY: number): (number, number, number, number)
	local limb = body.profile.limb
	local scale = max(0.25, body.scale)
	if not limb then
		return anchorX, anchorY, anchorX, anchorY
	end
	local upper = body.globules[3]
	local shoulderX = upper.x + cos(body.aimAngle) * 2 * scale
	local shoulderY = lerp(upper.y, anchorY + (limb.shoulderY + body.hoverY) * scale, 0.3)
	local fold = if body.profile.name == "Ice" then 1 - body.specialBlend * 0.85 else 1
	local extension = if body.profile.name == "Bloom" then 0 elseif body.profile.name == "Geode" then 16 else 10
	local length = armScale(body) * fold * scale * (1 - body.meltBlend * 0.5)
		* (limb.length + limb.firingReach * (body.reach - 1) * 2 + extension*(if body.profile.name == "Magma" then body.fireBlend else body.cast) - body.recoil)
	return shoulderX, shoulderY, shoulderX + cos(body.aimAngle) * length, shoulderY + sin(body.aimAngle) * length
end

function Elements.stampLimb(body: Body.Body, c: Canvas, toX: (number) -> number, toY: (number) -> number, geom: number,
	anchorX: number, anchorY: number)
	local limb = body.profile.limb
	if not limb or body.meltBlend > 0.85 then
		return
	end
	local name = body.profile.name
	local t = body.time
	local sx, sy, tx, ty = Elements.limbTip(body, anchorX, anchorY)
	local x0, y0, x1, y1 = toX(sx), toY(sy), toX(tx), toY(ty)
	local dx, dy = cos(body.aimAngle), sin(body.aimAngle)
	local nx, ny = -dy, dx
	local reach = sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
	geom *= (1 - body.meltBlend) * armScale(body)
	if geom < 0.08 then return end
	local squash = 1 + body.recoil * 0.12
	local g = c.grid
	begin(c)
	if name == "Magma" then
		-- Molten jet: bulges travel out along it, faster while firing.
		local speed = 6 + body.fireBlend * 10
		local steps = 14
		for s = 0, steps do
			local u = s / steps
			local wave = sin(u * 4 + t * 7) * 1.1 * geom * (1 - u * 0.5)
			local px = x0 + dx * reach * u + nx * wave
			local py = y0 + dy * reach * u + ny * wave + sin(u * PI) * 1.2 * geom
			local radius = lerp(limb.radius, limb.tipRadius * (1 + body.fireBlend * 0.5), u) * geom * (1 + 0.22 * sin(u * 9 - t * speed))
			Field.cord(g, 0, 0, px, py, 0.4 - u * 0.2, radius)
		end
	elseif name == "Tempest" then
		-- A fork of charge extends from the wrist.
		for k=-1,1,2 do
			local q = k*(4+sin(t*10))*geom
			triangle(c,x0,y0,x0+nx*q,y0+ny*q,x1+nx*q*0.6,y1+ny*q*0.6)
		end
	elseif name == "Gale" then
		for k=-1,1,2 do
			local q = k*(7+sin(t*6))*geom
			Field.cubicTendril(g,0,0,x0,y0,x0+nx*q,y0+ny*q,x1+nx*q,y1+ny*q,x1,y1,
				3*geom,1.4*geom,0.4,14)
		end
	elseif name == "Geode" then
		shard(c,x1,y1,dx*7*geom,dy*7*geom,4.5*geom)
	elseif name == "Ice" then
		-- Heavy arm that hardens into an icicle spike; it braces flatter while spun up.
		local sag = 2.2 * geom * (1 - body.fireBlend)
		Field.cubicTendril(g, 0, 0, x0, y0, x0 + dx * reach * 0.4, y0 + dy * reach * 0.4 + sag,
			x1 - dx * 3, y1 - dy * 3 + sag * 0.4, x1, y1, limb.radius * geom, limb.tipRadius * geom * squash, 0.45, 14, 0.9)
	elseif name == "Bloom" then
		-- The same pair of vines continues down the whip during a cast.
		for side = -1, 1, 2 do
			local wrap = side * (5+sin(t*5)) * geom
			Field.cubicTendril(g,0,0,x0,y0,x0+nx*wrap,y0+ny*wrap,
				x1-nx*wrap,y1-ny*wrap,x1,y1,2.5*geom,1.3*geom,0.5,14)
		end
	else
		-- A smooth stream that wobbles like poured water; the tip swells into a drop.
		local wave = sin(t * 7) * 1.8 * geom
		Field.cubicTendril(g, 0, 0, x0, y0, x0 + dx * reach * 0.33 + nx * wave, y0 + dy * reach * 0.33 + ny * wave + 1.5 * geom,
			x0 + dx * reach * 0.66 - nx * wave, y0 + dy * reach * 0.66 - ny * wave + geom, x1, y1,
			limb.radius * geom, limb.tipRadius * geom * squash, 0.5, 14, 0.9)
		local drop = (3.4 + 0.45 * sin(t * 8) + body.specialBlend) * geom
		lobe(c, x1, y1, drop, drop)
		if body.specialBlend > 0.1 then
			-- Two beads travel up the healing stream and rejoin at the tip.
			for k = 0, 1 do
				local u = (t * 1.8 + k * 0.5) % 1
				local bend = sin(u * PI) * (if k == 0 then 6 else -6) * geom
				local bead = (1.5 + sin(u * PI)) * geom * body.specialBlend
				lobe(c, lerp(x0, x1, u) + nx * bend, lerp(y0, y1, u) + ny * bend, bead, bead)
			end
		end
	end
	commit(c, LIMB)
	-- The release grows out of the limb, following the same aim as its tip.
	local pulse = body.cast
	if name == "Magma" then pulse = body.fireBlend*(0.8+0.2*sin(t*32)) end
	if name == "Water" then pulse = max(pulse,body.specialBlend*(0.7+0.3*sin(t*16))) end
	if pulse > 0.03 then
		local p = pulse*geom
		if name == "Water" then
			begin(c)
			local swell = 5*p
			lobe(c,x1+dx*swell,y1+dy*swell,swell,swell)
			commit(c,LIMB)
		elseif name == "Gale" then
			for i=0,11 do
				local a = PI*i/6
				local r = (9-4*pulse)*geom
				lobe(c,x1+r*cos(a),y1+r*sin(a),3*p,3*p)
			end
		else
			for side=-1,1,2 do
				local q = side*p
				if name == "Magma" then
					triangle(c,x1,y1,x1-6*dx+nx*5*q,y1-6*dy+ny*5*q,
						x1+dx*12*p+nx*7*q,y1+dy*12*p+ny*7*q)
				elseif name == "Bloom" then
					shard(c,x1,y1,dx*6*p+nx*12*q,dy*6*p+ny*12*q,4*p)
				elseif name == "Tempest" then
					local bx,by = x1+dx*9*p+nx*9*q,y1+dy*9*p+ny*9*q
					triangle(c,x1,y1,x1+dx*7*p,y1+dy*7*p,bx,by)
					triangle(c,bx,by,bx-nx*6*q,by-ny*6*q,bx+dx*10*p,by+dy*10*p)
				elseif name == "Geode" then
					shard(c,x1+nx*6*q,y1+ny*6*q,dx*13*p+nx*4*q,dy*13*p+ny*4*q,4*p)
				else -- Ice vents backward with each shard.
					shard(c,x1,y1,-dx*10*p+nx*10*q,-dy*10*p+ny*10*q,4*p)
				end
			end
		end
	end
	if name == "Ice" then
		local spike = (5 + body.fireBlend * 2 - body.recoil) * geom * (1 - body.specialBlend)
		local w = 4.2 * geom
		triangle(c, x1 - nx * w, y1 - ny * w, x1 + nx * w, y1 + ny * w, x1 + dx * spike, y1 + dy * spike)
	end
end

-- The material stays recognizable through motion, attack poses and the shared crawl.
function Elements.shade(_world: WorldCollision.World, body: Body.Body, c: Canvas, _team: WorldCollision.Team,
	anchorX: number, anchorY: number, originPxX: number, originPxY: number, geom: number)
	local g = c.grid
	local density, tags, colors = g.density, c.tags, c.colors
	local name, t = body.profile.name, body.time
	local pigment = SlimePalette.Elements[name]
	local dark, mid, hot = pigment.deep, pigment.mid, pigment.hot
	local ice, water = SlimePalette.Ice, SlimePalette.Water
	local white = ice.glint
	local facing = if body.facingLeft then -1 else 1
	local scale = max(0.25, body.scale)
	local invGeom = 1 / geom
	local orb = body.globules[2]
	local centerX = (orb.x - anchorX) / scale * geom + anchorX - originPxX
	local centerY = (orb.y - anchorY) / scale * geom + anchorY - originPxY
	local gazeX, gazeY = cos(body.aimAngle), sin(body.aimAngle)
	local eyeX = gazeX * (3 - 2*body.airBlend)
	local eyeY = gazeY * 2 - (if name == "Ice" then 5 elseif name == "Water" then 1 elseif name=="Gale" then 4 else 3)
	-- Snap the nucleus as one piece so the glint cannot alternate between
	-- one and four cells as the chest crosses a grid boundary.
	eyeY *= 1-0.8*body.airBlend
	local eyeCellX = floor((centerX + eyeX * geom) * 0.5)
	local eyeCellY = floor((centerY + eyeY * geom) * 0.5)
	local energy = max(body.fireBlend, body.specialBlend, body.hurt)
	local pulse = (1 + 0.045 * sin(t * 4) + energy * 0.09) * (1 - body.meltBlend * 0.4)
	if c.prevMaxCy >= c.prevMinCy then
		local py0 = max(0, c.prevMinCy)
		local py1 = min(CELL_H - 1, c.prevMaxCy)
		if py1 >= py0 then
			buffer.fill(colors, py0 * CELL_W * 4, 0, (py1 - py0 + 1) * CELL_W * 4)
		end
	end

	local minCx, maxCx, minCy, maxCy = CELL_W, -1, CELL_H, -1
	local dMinX, dMaxX = max(0, g.minGx), min(CELL_W - 1, g.maxGx)
	local dMinY, dMaxY = max(0, g.minGy), min(CELL_H - 1, g.maxGy)
	local rowBytes = CELL_W * 4
	local invPulse = 2 * invGeom / pulse
	for cy = dMinY, dMaxY do
		local row = cy * CELL_W
		local y = (cy * 2 + 1 - centerY) * invGeom
		local ey = (cy - eyeCellY) * invPulse
		local interiorY = cy > 0 and cy < CELL_H - 1
		local hasSheenRow = cy >= 2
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
			local dUp = if cy > 0 then readf32(density, offset - rowBytes) else -1
			local dDown = if cy < CELL_H - 1 then readf32(density, offset + rowBytes) else -1
			local edge = cx == 0 or cx == CELL_W - 1 or not interiorY
				or readf32(density, offset - 4) < SURFACE or readf32(density, offset + 4) < SURFACE
				or dUp < SURFACE or dDown < SURFACE
			local tag = readu8(tags, index)
			local x = (cx * 2 + 1 - centerX) * invGeom
			local ex = (cx - eyeCellX) * invPulse
			local under = cy >= CELL_H - 2 or dDown < SURFACE
			local sheen = not edge and (not hasSheenRow or readf32(density, offset - rowBytes * 2) < SURFACE)
			local color = VoidPalette.AbyssRim
			-- Small splashes have no interior cells. Give their exposed crest a
			-- material color so they stay visible against dark arena backgrounds.
			local fleck = under and (cy == 0 or dUp < SURFACE)
			local facet = tag == CRYSTAL or tag == CRYSTAL_LIT
			local lit = tag == CRYSTAL_LIT
			local r = ex*ex+ey*ey
			local front = x*facing
			if name == "Tempest" then
				local seam = abs(ey + facing*ex*0.45 - sin(ex*0.5+t*8))
				if r < 6 and not edge then color = white
				elseif r < 26 and not edge then color = dark
				elseif r < 36 and not edge then color = mid
				elseif facet then
					color = if lit then mid elseif under then dark else hot
				elseif not edge then
					color = if sheen or seam < 1.25 then SlimePalette.Volt
						elseif y>5 then pigment.rim elseif seam<6 then dark else SlimePalette.Prism
				elseif fleck then color=mid end
			elseif name == "Gale" then
				local curl = (y+0.024*x*x+sin(t*4+x*0.24)*1.9+x*0.19)%9
				if not edge and r < 6 then color = white
				elseif not edge and r < 26 then color = pigment.rim
				elseif not edge and r < 45 then color = mid
				elseif edge then
					if y < -5 or fleck then color = if under then dark else mid end
				else
					color = if sheen or curl<1.6 then hot elseif curl<5 then mid else dark
				end
			elseif name == "Geode" then
				local cut = abs(ex)+0.74*abs(ey)
				if cut < 2.5 and not edge then color = white
				elseif cut < 5.6 and not edge then color = hot
				elseif cut < 8 and not edge then color = dark
				elseif facet then
					color = if edge then (if under then pigment.rim else dark)
						elseif lit then (if sheen then white else hot) else mid
				elseif not edge then
					color = if sheen or cut<10 then mid elseif y<0 then dark else SlimePalette.Basalt
				elseif fleck then color=mid end
			elseif name == "Bloom" then
				local seed = ex*ex+ey*ey*0.78
				local twist = (x + 5*sin(y*0.32+t*3) + y*0.6) % 9
				if seed < 39 and not edge then
					color = if seed<5 then white elseif seed<19 then hot else pigment.rim
				elseif facet then
					color = if under then dark elseif lit then SlimePalette.Bud else mid
				elseif tag == TENTACLE or tag == LIMB then
					color = if under then SlimePalette.Moss elseif edge then SlimePalette.Fern else mid
				elseif edge then
					if fleck or (amount>0.65 and not under) then color=SlimePalette.Fern end
				elseif sheen or twist < 1.7 then color=mid
				elseif twist < 4 then color=SlimePalette.Fern
				else color=if twist<6.5 then dark else pigment.rim end
			elseif fleck and tag == 0 then color=mid
			elseif name == "Magma" then
				local seam = abs(ey + 0.56*abs(ex) - 1.1*sin(ex*0.42+t*3))
				local crack = abs(abs(x) - 5 - 2*sin(t*3+y*0.58))
				if tag == FLAME or tag == DRIP or (facet and body.fireBlend > 0.3) then
					color = if edge then mid elseif amount>1.75 then white else hot
				elseif not edge then
					color = if r < 5 then white elseif r < 20 or (tag==LIMB and energy>0.55) then hot
						elseif seam<1.2 or (y>0 and crack<1.4) or tag==LIMB then mid
						elseif seam<3 or sheen or y < -8 or crack<3 then dark
						elseif y>2 then pigment.rim else SlimePalette.Magma.crustMid
				elseif not under and y < -6 then color=dark end
			elseif name == "Ice" then
				local diamond = abs(ex)+abs(ey)*0.8
				local plate = y+abs(x)*0.53
				if not edge and diamond<2.4 then color=white
				elseif not edge and diamond<5 then color=hot
				elseif not edge and diamond<8 then color=pigment.rim
				elseif abs(x)>12 and y<4 and not edge then color=if y+abs(x)*0.4<4 then hot else ice.mid
				elseif facet then
					color = if edge then ice.shadow elseif lit then ice.glint else mid
				elseif not edge then
					color = if sheen or plate < -8 then hot elseif plate < -2 then ice.light
						elseif plate<4 then dark elseif plate<7 then mid
						elseif plate<11 then pigment.rim elseif plate<14 then ice.mid else dark
				end
			else
				local line = y+x*x*0.024-sin(t*4+x*0.32)*1.6
				if tag==TENTACLE then
					color = if under then hot elseif edge then dark else mid
				elseif not edge then
					color = if r<5 or (sheen and x<0) then white
						elseif r<18 or tag==LIMB then hot
						elseif r<36 then pigment.rim
						elseif line < -9 and (x+4)^2+(y+12)^2 < 6 then white
						elseif line < -10 then hot
						elseif line < -5 or abs(line-4)<1.2 then mid
						elseif line < 5 then dark else water.deep
				elseif front < -5 and y < -8 then color=mid end
			end
			writeu32(colors, offset, color)
		end
	end

	-- Ice block: the whole rig freezes mid-pose inside translucent ice while it heals.
	if name == "Ice" and body.specialBlend > 0.05 then
		local frozen = body.specialBlend
		local bx, by = anchorX - originPxX, anchorY - originPxY
		local half = (15 + 3 * frozen) * geom
		local top = by + (-15 + (1 - frozen) * 39) * geom
		local bottom = by + 24 * geom - 1
		local x0, x1 = floor((bx - half) * 0.5), floor((bx + half) * 0.5)
		local y0, y1 = max(0, floor(top * 0.5)), min(CELL_H - 1, floor(bottom * 0.5))
				local cx0, cx1 = max(0, x0), min(CELL_W - 1, x1)
		for cy = y0, y1 do
			for cx = cx0, cx1 do
				local offset = (cy * CELL_W + cx) * 4
				local side = min(cx - x0, x1 - cx)
				local cap = min(cy - y0, y1 - cy)
				local bevel = min(side, cap, side + cap - floor(3 * geom))
				local streak = cx - x0 + cy - y0 - floor(t * 8) % 36
				if bevel < 0 then
					continue
				elseif bevel == 0 then
					writeu32(colors, offset, if cy == y1 or cx == x1 then ice.shadow else ice.blockEdge)
				elseif buffer.readu32(colors, offset) == 0 then
					writeu32(colors, offset, if streak == 0 or streak == 3 then ice.glint
						elseif bevel == 1 then ice.mid else ice.block)
				end
			end
		end
		if cx1 >= cx0 and y1 >= y0 then
			if cx0 < minCx then minCx = cx0 end
			if cx1 > maxCx then maxCx = cx1 end
			if y0 < minCy then minCy = y0 end
			if y1 > maxCy then maxCy = y1 end
		end
	end
	c.minCx, c.maxCx, c.minCy, c.maxCy = minCx, maxCx, minCy, maxCy
	c.prevMinCy, c.prevMaxCy = minCy, maxCy
end

local residueCache: { [string]: { rim: number, deep: number, base: number, sheen: number } } = {}

-- Colors for squibs and floor residue drawn outside the body window.
function Elements.residueColors(name: string, _team: WorldCollision.Team): { rim: number, deep: number, base: number, sheen: number }
	local cached = residueCache[name]
	if not cached then
		local p = SlimePalette.Elements[name]
		cached = { rim = p.rim, deep = p.deep, base = p.mid, sheen = p.hot }
		residueCache[name] = cached
	end
	return cached
end

return Elements
