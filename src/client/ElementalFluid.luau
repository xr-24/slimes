--!strict

export type Pose = {
	embers: boolean,
	crawl: boolean,
	split: boolean,
	grounded: boolean,
	vx: number,
	vy: number,
	facing: number,
	fire: boolean,
	burst: number,
}

type Globule = { x: number, y: number, dx: number, dy: number, rx: number, ry: number }
type Point = { x: number, y: number, oldX: number, oldY: number }
type Droplet = { x: number, y: number, dx: number, dy: number, life: number, heat: boolean }

local Fluid = {}
local SIZE = 64
local FLOOR = 55
local CENTER = 32
local TAU = math.pi * 2

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function spring(node: Globule, x: number, y: number, rx: number, ry: number, init: boolean)
	if init then
		node.x, node.y, node.rx, node.ry = x, y, rx, ry
		return
	end
	node.dx = (node.dx + (x - node.x) * 0.26) * 0.72
	node.dy = (node.dy + (y - node.y) * 0.26) * 0.72
	node.x += node.dx
	node.y += node.dy
	node.rx, node.ry = lerp(node.rx, rx, 0.22), lerp(node.ry, ry, 0.22)
end

local function plot(mask: buffer, x: number, y: number, tone: number, bottom: number)
	if x > 0 and x < SIZE - 1 and y > 0 and y <= bottom then
		local index = y * SIZE + x
		if buffer.readu8(mask, index) < tone then
			buffer.writeu8(mask, index, tone)
		end
	end
end

local function strand(mask: buffer, ax: number, ay: number, bx: number, by: number, width: number, tone: number, bottom: number)
	local steps = math.max(1, math.ceil(math.max(math.abs(bx - ax), math.abs(by - ay))))
	for i = 0, steps do
		local t = i / steps
		local x, y = math.round(lerp(ax, bx, t)), math.round(lerp(ay, by, t))
		plot(mask, x, y, tone, bottom)
		if width >= 1.3 then
			plot(mask, x + 1, y, tone, bottom)
			plot(mask, x, y + 1, tone, bottom)
		end
		if width >= 2.4 then
			plot(mask, x - 1, y, tone, bottom)
			plot(mask, x, y - 1, tone, bottom)
		end
	end
end

local function whip(points: { Point }, x: number, y: number, tx: number, ty: number, length: number, init: boolean)
	for i, point in points do
		local t = (i - 1) / (#points - 1)
		local desiredX = lerp(x, tx, t)
		local desiredY = lerp(y, ty, t) + math.sin(t * math.pi) * 3
		if i == 1 or init then
			point.x, point.y = desiredX, desiredY
			point.oldX, point.oldY = desiredX, desiredY
		else
			local oldX, oldY = point.x, point.y
			point.x += (point.x - point.oldX) * 0.8 + (desiredX - point.x) * 0.19
			point.y += (point.y - point.oldY) * 0.8 + (desiredY - point.y) * 0.19
			point.oldX, point.oldY = oldX, oldY
		end
	end
	for _ = 1, 2 do
		for i = 2, #points do
			local a, b = points[i - 1], points[i]
			local dx, dy = b.x - a.x, b.y - a.y
			local distance = math.sqrt(dx * dx + dy * dy)
			if distance > length then
				local t = (distance - length) / distance
				b.x -= dx * t
				b.y -= dy * t
			end
		end
	end
end

function Fluid.new()
	local mask = buffer.create(SIZE * SIZE)
	local pixels = buffer.create(SIZE * SIZE * 4)
	local nodes: { Globule } = {}
	local chains: { { Point } } = {}
	local drops: { Droplet } = {}
	for i = 1, 4 do
		nodes[i] = { x = CENTER, y = FLOOR, dx = 0, dy = 0, rx = 1, ry = 1 }
	end
	for i = 1, 5 do
		local chain: { Point } = {}
		for j = 1, 5 do
			chain[j] = { x = CENTER, y = FLOOR, oldX = CENTER, oldY = FLOOR }
		end
		chains[i] = chain
	end
	for i = 1, 16 do
		drops[i] = { x = CENTER, y = FLOOR, dx = 0, dy = 0, life = 0, heat = false }
	end

	local clock, tick, dropIndex = 0, 0, 0
	local air, melt, split, impact, heat, burst = 0, 0, 0, 0, 0, 0
	local facing, lean, previousVy = 1, 0, 0
	local grounded, lastEmbers = false, false

	local function spray(x: number, y: number, dx: number, dy: number, life: number, hot: boolean)
		dropIndex = dropIndex % #drops + 1
		local drop = drops[dropIndex]
		drop.x, drop.y, drop.dx, drop.dy, drop.life, drop.heat = x, y, dx, dy, life, hot
	end

	local function step(pose: Pose)
		local init = tick == 0
		tick += 1
		clock += 1 / 60
		local t = clock
		local motion = math.clamp(pose.vx / 165, -1, 1)
		local vertical = math.clamp(pose.vy / 270, -1, 1)
		local slosh = math.sin(t * (5 + 3 * math.abs(motion)))
		local pressure = pose.burst > 0 and pose.burst <= 44 and pose.burst >= 35
		if not init and pose.grounded and not grounded then
			impact = math.clamp(previousVy / 230, 0.2, 1)
			for i = 1, 6 do
				local side = if i % 2 == 0 then -1 else 1
				spray(CENTER + side * (5 + i), FLOOR - 1, side * (0.23 + i * 0.22) * impact, -0.6 - i * 0.15, 11 + i, pose.embers)
			end
		end
		if not init and pose.embers ~= lastEmbers then
			for i = 1, 8 do
				local angle = i / 8 * TAU
				spray(CENTER + math.cos(angle) * 8, 42 + math.sin(angle) * 8, math.cos(angle) * 0.9, math.sin(angle) * 0.9, 15 + i % 5, pose.embers)
			end
		end
		grounded, previousVy, lastEmbers = pose.grounded, pose.vy, pose.embers
		if init then
			air = if pose.grounded then 0 else 1
			melt = if pose.crawl then 1 else 0
			split = if pose.split then 1 else 0
		end
		air = lerp(air, if pose.grounded then 0 else 1, 0.19)
		melt = lerp(melt, if pose.crawl then 1 else 0, 0.15)
		split = lerp(split, if pose.split then 1 else 0, 0.21)
		facing = lerp(facing, if math.abs(motion) > 0.15 then math.sign(motion) else pose.facing, 0.19)
		lean = lerp(lean, motion * 6, 0.16)
		heat = lerp(heat, if pose.fire then 1 else 0, 0.25)
		burst = lerp(burst, if pressure then 1 else 0, 0.28)
		impact *= 0.87

		local crown = if pose.embers then 25 else 33
		local coreX = CENTER + lean * 0.65 + facing * 2
		local stretch = air * math.abs(vertical)
		local tip = crown + slosh * 2 - stretch * 7 + impact * 6
		local stream = melt * 10 * facing
		spring(nodes[1], lerp(CENTER - lean * 0.38, CENTER - stream * 0.5, melt), lerp(49 - stretch * 2, 52, melt),
			lerp(6.4 + impact * 5, 11 + impact * 3, melt), lerp(4.5 + stretch * 2, 2.5, melt), init)
		spring(nodes[2], lerp(coreX, CENTER + stream * 0.25, melt) + split * 8,
			lerp(41 + impact * 5, 50 - slosh, melt) - split * 7,
			lerp(7.4 + burst * 4, 6.3, melt) - split * 2, lerp(6.1 + stretch * 3, 3.3, melt) + split * 2, init)
		spring(nodes[3], lerp(coreX + 1 + lean * 0.48, CENTER + stream * 0.8, melt) - split * (8 + 4 * melt),
			lerp(tip + 6, 48 - 2 * slosh, melt) - split * 6, lerp(5.7, 5, melt) - split,
			lerp(6.6 + stretch * 2, 3.5, melt) + split * 2.5, init)
		spring(nodes[4], lerp(coreX - 2 - facing + math.sin(t * 11) * 2, CENTER - stream, melt)
			+ split * (10 + 5 * melt),
			lerp(tip - (if pose.embers then 5 else 2), 52 + slosh, melt) + split * 5,
			lerp(if pose.embers then 2.7 else 3.8, 4, melt), lerp(if pose.embers then 8 else 3.4, 1.8, melt), init)

		for i, chain in chains do
			local side = if i % 2 == 0 then -1 else 1
			local root = if i < 3 then nodes[1] else nodes[2]
			local wave = math.sin(t * (6 + i) + i * 1.6)
			local ripple = math.sin(t * 10 + i * 0.8)
			local x = root.x + side * (2.8 + i * 0.65)
			local y = root.y + (if i < 3 then -1 else -5)
			local tx = x + side * (8 + i * 0.8 + 8 * split + wave * 3) - lean * (0.5 + i * 0.2)
			local floorReach = if i < 3 then FLOOR else 42 - i * 2
			if pose.embers and i >= 3 then
				floorReach = 22 - i * 1.5 + wave * 3 - heat * 3
			end
			local ty = lerp(floorReach, 49 + ripple * 4, melt) + air * (9 + wave * 3)
			tx = lerp(tx, CENTER - facing * (15 + i * 2.1) + wave * 4 + side * 20 * split, melt * 0.84)
			ty -= burst * (if i < 3 then 0 else 6)
			whip(chain, x, y, tx, ty, 4.3 + melt * 1.1 + burst * 0.4, init)
		end

		if pose.embers and tick % (if pose.fire then 3 else 7) == 0 then
			local side = if tick % 2 == 0 then -1 else 1
			local seed = math.sin(tick * 4.127)
			spray(nodes[3].x + side * (4 + 3 * seed), nodes[3].y - 8, side * (0.16 + 0.12 * seed) + motion * 0.13,
				-0.43 - 0.35 * math.abs(seed), 12 + math.floor(10 * math.abs(seed)), true)
		elseif not pose.embers and math.abs(motion) > 0.32 and (pose.crawl or pose.split) and tick % 6 == 0 then
			spray(CENTER - facing * 13, FLOOR - 2 - air * 5, -0.65 * facing, -0.45, 12, false)
		end
		for _, drop in drops do
			if drop.life > 0 then
				drop.life -= 1
				drop.x += drop.dx
				drop.y += drop.dy
				drop.dy += if drop.heat then -0.013 else 0.075
				if grounded and drop.y > FLOOR then
					drop.y = FLOOR
					drop.dy = -math.abs(drop.dy) * 0.24
					drop.dx *= 0.7
				end
			end
		end
	end

	local function rasterize(colors: { number }): buffer
		buffer.fill(mask, 0, 0)
		buffer.fill(pixels, 0, 0)
		local bottom = if grounded then FLOOR else 61
		local minX, maxX, minY, maxY = 61, 2, 61, 2
		for _, node in nodes do
			minX = math.min(minX, math.floor(node.x - node.rx * 1.58))
			maxX = math.max(maxX, math.ceil(node.x + node.rx * 1.58))
			minY = math.min(minY, math.floor(node.y - node.ry * 1.58))
			maxY = math.max(maxY, math.ceil(node.y + node.ry * 1.58))
		end

		for y = math.max(2, minY), math.min(bottom, maxY) do
			for x = math.max(2, minX), math.min(61, maxX) do
				local field = 0
				for _, node in nodes do
					local dx, dy = (x - node.x) / node.rx, (y - node.y) / node.ry
					local falloff = math.max(0, 1 - (dx * dx + dy * dy) * 0.48)
					field += falloff * falloff
				end
				if field > 0.31 then
					local slant = x - nodes[3].x + math.sin(y * 0.45 + clock * 6) * 2
					local seam = math.abs(slant + (y - nodes[3].y) * 0.32)
					if split > 0.4 then
						seam = math.min(seam, math.abs(x - nodes[2].x + (y - nodes[2].y) * 0.25))
					end
					local highlight = if lastEmbers then 0.70 + heat * 0.23 + burst * 0.13 else 0.49
					local tone = 2
					if field > 0.49 then
						tone = 3
						if field > 0.64 and seam < 2.5 + heat * 2 then
							tone = if field > 1.12 and seam < highlight * 3 then 5 else 4
						end
					end
					plot(mask, x, y, tone, bottom)
				end
			end
		end

		for i, chain in chains do
			for j = 2, #chain do
				local a, b = chain[j - 1], chain[j]
				local width = if j == 2 then 2.4 elseif j < #chain then 1.4 else 1
				local tone = if lastEmbers and i >= 3 and j <= 3 then 4 elseif j <= 3 then 3 else 2
				strand(mask, a.x, a.y, b.x, b.y, width, tone, bottom)
			end
		end
		for _, drop in drops do
			if drop.life > 0 then
				local x, y = math.round(drop.x), math.round(drop.y)
				plot(mask, x, y, if drop.heat then 4 else 3, bottom)
				if drop.life > 11 then
					plot(mask, x, y + 1, if drop.heat then 3 else 2, bottom)
				end
			end
		end

		local lastY = if grounded then FLOOR else bottom + 1
		for y = 2, lastY do
			for x = 1, 62 do
				local index = y * SIZE + x
				local tone = buffer.readu8(mask, index)
				if tone == 0 and (buffer.readu8(mask, index - 1) ~= 0 or buffer.readu8(mask, index + 1) ~= 0
					or buffer.readu8(mask, index - SIZE) ~= 0 or buffer.readu8(mask, index + SIZE) ~= 0)
				then
					tone = 1
				end
				if tone > 0 then
					buffer.writeu32(pixels, index * 4, colors[tone])
				end
			end
		end
		return pixels
	end

	return { step = step, rasterize = rasterize }
end

return Fluid
