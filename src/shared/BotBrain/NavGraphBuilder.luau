--!strict

local AABB = require("../Math/AABB")
local MapTypes = require("../Maps/MapTypes")
local Collision = require("../Sim/WorldCollision")
local NavGraph = require("./NavGraph")

type NavNode = NavGraph.NavNode
type NavEdge = NavGraph.NavEdge

local NavGraphBuilder = {}

local cache: { [string]: NavGraph.Graph } = {}

local SAMPLE_SPACING = 40
local HEADROOM = 28
local MAX_SINGLE_JUMP_UP = 94
local MAX_DOUBLE_JUMP_UP = 166
local MAX_JUMP_HORIZ = 168
local MAX_DROP_DOWN = 240
local MAX_FALL_HORIZ = 115
local BUCKET_W = 192

local function bucketOf(x: number): number
	return math.floor(x / BUCKET_W)
end

local function pointInSolid(mapDef: MapTypes.MapDefinition, x: number, y: number): boolean
	for _, c in Collision.inSpan(mapDef,x,x) do
		if c.kind == "Solid" then
			local b = c.bounds
			if x > b.left + 1 and x < b.right - 1 and y > b.top + 1 and y < b.bottom - 1 then
				return true
			end
		end
	end
	return false
end

local function segmentBlockedBySolid(mapDef: MapTypes.MapDefinition, x0: number, y0: number, x1: number, y1: number): boolean
	local steps = 6
	for i = 1, steps - 1 do
		local t = i / steps
		local px = x0 + (x1 - x0) * t
		local py = y0 + (y1 - y0) * t
		if pointInSolid(mapDef, px, py) then
			return true
		end
	end
	return false
end

local function gateBetween(mapDef: MapTypes.MapDefinition, x0: number, y0: number, x1: number, y1: number): Collision.Team?
	local minX, maxX = math.min(x0, x1), math.max(x0, x1)
	local minY, maxY = math.min(y0, y1) - 18, math.max(y0, y1)
	for _, c in Collision.inSpan(mapDef,minX,maxX) do
		if c.kind == "TeamGate" and c.passTeam then
			local b = c.bounds
			if maxX >= b.left and minX <= b.right and maxY >= b.top and minY <= b.bottom then
				return c.passTeam
			end
		end
	end
	return nil
end

function NavGraphBuilder.build(mapDef: MapTypes.MapDefinition): NavGraph.Graph
	local nodes: { NavNode } = {}
	local buckets: { [number]: { number } } = {}
	local adjacency: { { NavEdge } } = {}
	local pointNodes: { number } = {}
	local spawnNodes: { [Collision.Team]: number? } = {}
	local spacing = if mapDef.width > 2400 then 64 else SAMPLE_SPACING
	local walkMaxDx = math.max(72, spacing + 24)

	local function addNode(x: number, y: number, colliderId: string, oneWay: boolean, surfaceId: number): number?
		if x < 12 or x > mapDef.width - 12 or y < 32 or y > mapDef.height - 16 then
			return nil
		end
		if pointInSolid(mapDef, x, y - 6) or pointInSolid(mapDef, x, y - HEADROOM) then
			return nil
		end
		-- Deduplicate nodes closer than 12 px on same Y via X buckets
		local bx = bucketOf(x)
		for d = -1, 1 do
			local list = buckets[bx + d]
			if list then
				for _, eid in list do
					local existing = nodes[eid]
					if math.abs(existing.x - x) < 12 and math.abs(existing.y - y) < 8 then
						return existing.id
					end
				end
			end
		end
		local id = #nodes + 1
		local spawnTeam: Collision.Team? = nil
		if mapDef.hill then
			if AABB.contains(mapDef.spawnRooms.Red, x, y - 10) then
				spawnTeam = "Red"
			elseif AABB.contains(mapDef.spawnRooms.Blue, x, y - 10) then
				spawnTeam = "Blue"
			end
		end
		local inPoint = mapDef.hill and x >= mapDef.point.left and x <= mapDef.point.right and y >= mapDef.point.top and y <= mapDef.point.bottom + 4
		local node: NavNode = {
			id = id,
			x = math.round(x),
			y = math.round(y),
			colliderId = colliderId,
			oneWay = oneWay,
			surfaceId = surfaceId,
			inPoint = inPoint,
			spawnTeam = spawnTeam,
		}
		nodes[id] = node
		adjacency[id] = {}
		local bucket = buckets[bx]
		if not bucket then
			bucket = {}
			buckets[bx] = bucket
		end
		table.insert(bucket, id)
		if inPoint then
			table.insert(pointNodes, id)
		end
		return id
	end

	-- 1. Sample walkable surfaces from all Solid and OneWay colliders
	local surfaceCounter = 0
	for _, c in mapDef.colliders do
		if c.kind == "TeamGate" or c.id == "ceiling" or c.id == "west-wall" or c.id == "east-wall" then
			continue
		end
		local b = c.bounds
		local span = b.right - b.left
		if span < 12 or b.top <= 0 or b.top >= mapDef.height - 20 then
			continue
		end
		surfaceCounter += 1
		local oneWay = c.kind == "OneWay"
		local minX = math.max(16, b.left + 10)
		local maxX = math.min(mapDef.width - 16, b.right - 10)
		if maxX <= minX then
			addNode((b.left + b.right) * 0.5, b.top, c.id, oneWay, surfaceCounter)
		else
			local count = math.max(1, math.floor((maxX - minX) / spacing))
			for i = 0, count do
				local px = minX + (maxX - minX) * (i / count)
				addNode(px, b.top, c.id, oneWay, surfaceCounter)
			end
		end
	end

	-- 2. Add explicit anchors for spawns, pickup sites, and point center
	for _, team in { "Red", "Blue" } :: { Collision.Team } do
		local sp = mapDef.playerSpawns[team]
		spawnNodes[team] = NavGraph.nearestNode(
			NavGraph.new(mapDef.id, nodes, adjacency, pointNodes, spawnNodes),
			sp.x,
			sp.y + 24,
			80
		)
	end

	local function addEdge(fromId: number, toId: number, kind: NavGraph.EdgeKind, cost: number)
		local a, b = nodes[fromId], nodes[toId]
		local passTeam = gateBetween(mapDef, a.x, a.y, b.x, b.y)
		table.insert(adjacency[fromId], {
			fromNode = fromId,
			toNode = toId,
			kind = kind,
			cost = cost,
			passTeam = passTeam,
		})
	end

	-- 3. Connect nodes with Walk, Jump, DoubleJump, Drop, and Fall edges
	for i = 1, #nodes do
		local a = nodes[i]
		local bx = bucketOf(a.x)
		for d = -1, 1 do
			local list = buckets[bx + d]
			if not list then
				continue
			end
			for _, j in list do
				if i == j then
					continue
				end
				local b = nodes[j]
				local dx = b.x - a.x
				local adx = math.abs(dx)
				local dy = b.y - a.y -- negative = climbing up, positive = going down
				local dist = math.sqrt(dx * dx + dy * dy)

				if a.surfaceId == b.surfaceId and math.abs(dy) <= 6 and adx <= walkMaxDx then
					-- Walk along same surface (avoid skipping over closer neighbors too often)
					if not segmentBlockedBySolid(mapDef, a.x, a.y - 12, b.x, b.y - 12) then
						addEdge(i, j, "Walk", dist)
					end
				elseif a.oneWay and dy > 8 and dy <= MAX_DROP_DOWN and adx <= 42 and b.surfaceId ~= a.surfaceId then
					-- Drop down through one-way ledge
					if not segmentBlockedBySolid(mapDef, a.x, a.y + 8, b.x, b.y - 12) then
						addEdge(i, j, "Drop", dist * 1.1 + 10)
					end
				elseif dy > 6 and dy <= MAX_DROP_DOWN and adx <= MAX_FALL_HORIZ and adx >= 18 and b.surfaceId ~= a.surfaceId then
					-- Fall off platform edge onto lower surface
					if not segmentBlockedBySolid(mapDef, a.x, a.y - 14, b.x, b.y - 14) then
						addEdge(i, j, "Fall", dist * 1.15 + 12)
					end
				elseif dy <= 6 and dy >= -MAX_SINGLE_JUMP_UP and adx <= MAX_JUMP_HORIZ and a.surfaceId ~= b.surfaceId then
					-- Jump up or across gap
					local apexY = math.min(a.y, b.y) - 18
					if not segmentBlockedBySolid(mapDef, a.x, a.y - 12, (a.x + b.x) * 0.5, apexY)
						and not segmentBlockedBySolid(mapDef, (a.x + b.x) * 0.5, apexY, b.x, b.y - 12)
					then
						addEdge(i, j, "Jump", dist * 1.25 + 18)
					end
				elseif dy < -MAX_SINGLE_JUMP_UP and dy >= -MAX_DOUBLE_JUMP_UP and adx <= MAX_JUMP_HORIZ and a.surfaceId ~= b.surfaceId then
					-- Double-jump vertical climb (Base / Tempest)
					local apexY = b.y - 16
					if not segmentBlockedBySolid(mapDef, a.x, a.y - 12, (a.x + b.x) * 0.5, apexY)
						and not segmentBlockedBySolid(mapDef, (a.x + b.x) * 0.5, apexY, b.x, b.y - 12)
					then
						addEdge(i, j, "DoubleJump", dist * 1.45 + 30)
					end
				end
			end
		end
	end

	return NavGraph.new(mapDef.id, nodes, adjacency, pointNodes, spawnNodes)
end

function NavGraphBuilder.getOrBuild(mapDef: MapTypes.MapDefinition): NavGraph.Graph
	local existing = cache[mapDef.id]
	if existing then
		return existing
	end
	local built = NavGraphBuilder.build(mapDef)
	cache[mapDef.id] = built
	return built
end

function NavGraphBuilder.clearCache()
	table.clear(cache)
end

return NavGraphBuilder
