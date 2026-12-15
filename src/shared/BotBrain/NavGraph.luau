--!strict

local Collision = require("../Sim/WorldCollision")

export type EdgeKind = "Walk" | "Jump" | "DoubleJump" | "Drop" | "Fall"

export type NavNode = {
	id: number,
	x: number,
	y: number, -- foot Y (top surface of supporting collider)
	colliderId: string,
	oneWay: boolean,
	surfaceId: number,
	inPoint: boolean,
	spawnTeam: Collision.Team?,
}

export type NavEdge = {
	fromNode: number,
	toNode: number,
	kind: EdgeKind,
	cost: number,
	passTeam: Collision.Team?,
}

export type NavPath = {
	nodes: { number },
	edges: { NavEdge },
	totalCost: number,
}

export type Graph = {
	mapId: string,
	nodes: { NavNode },
	adjacency: { { NavEdge } },
	pointNodes: { number },
	spawnNodes: { [Collision.Team]: number? },
	pathCache: { [string]: NavPath },
	failedCache: { [string]: boolean },
	xBuckets: { [number]: { NavNode } }?,
	minBucket: number?,
	maxBucket: number?,
}

local BUCKET_SIZE = 192
local NavGraph = {}

function NavGraph.new(
	mapId: string,
	nodes: { NavNode },
	adjacency: { { NavEdge } },
	pointNodes: { number },
	spawnNodes: { [Collision.Team]: number? }
): Graph
	local xBuckets: { [number]: { NavNode } } = {}
	local minB = math.huge
	local maxB = -math.huge
	for _, node in nodes do
		local b = math.floor(node.x / BUCKET_SIZE)
		local list = xBuckets[b]
		if not list then
			list = {}
			xBuckets[b] = list
		end
		table.insert(list, node)
		if b < minB then
			minB = b
		end
		if b > maxB then
			maxB = b
		end
	end
	if #nodes == 0 then
		minB = 0
		maxB = -1
	end
	return {
		mapId = mapId,
		nodes = nodes,
		adjacency = adjacency,
		pointNodes = pointNodes,
		spawnNodes = spawnNodes,
		pathCache = {},
		failedCache = {},
		xBuckets = xBuckets,
		minBucket = minB,
		maxBucket = maxB,
	}
end

function NavGraph.supportsEdge(edge: NavEdge, team: Collision.Team, canDoubleJump: boolean, ignoreTeamGates: boolean?): boolean
	if not ignoreTeamGates and edge.passTeam ~= nil and edge.passTeam ~= team then
		return false
	end
	if edge.kind == "DoubleJump" and not canDoubleJump then
		return false
	end
	return true
end

local function scanBucket(
	list: { NavNode }?,
	x: number,
	y: number,
	dyLimit: number,
	yWeight: number,
	bestId: number?,
	bestDist: number
): (number?, number)
	if not list then
		return bestId, bestDist
	end
	for _, node in list do
		local dy = math.abs(node.y - y)
		if dy <= dyLimit then
			local dx = node.x - x
			local wy = dy * yWeight
			local d2 = dx * dx + wy * wy
			if d2 < bestDist or (d2 == bestDist and (not bestId or node.id < bestId)) then
				bestDist = d2
				bestId = node.id
			end
		end
	end
	return bestId, bestDist
end

local function searchBuckets(
	buckets: { [number]: { NavNode } },
	minB: number,
	maxB: number,
	x: number,
	y: number,
	dyLimit: number,
	yWeight: number
): number?
	if minB > maxB then
		return nil
	end
	local centerB = math.floor(x / BUCKET_SIZE)
	local bestId: number? = nil
	local bestDist = math.huge
	local ring = 0
	while true do
		if ring == 0 then
			if centerB >= minB and centerB <= maxB then
				bestId, bestDist = scanBucket(buckets[centerB], x, y, dyLimit, yWeight, bestId, bestDist)
			end
		else
			local leftB = centerB - ring
			local rightB = centerB + ring
			if leftB < minB and rightB > maxB then
				break
			end
			if leftB >= minB and leftB <= maxB then
				bestId, bestDist = scanBucket(buckets[leftB], x, y, dyLimit, yWeight, bestId, bestDist)
			end
			if rightB >= minB and rightB <= maxB then
				bestId, bestDist = scanBucket(buckets[rightB], x, y, dyLimit, yWeight, bestId, bestDist)
			end
		end
		ring += 1
		local nextLeft = centerB - ring
		local nextRight = centerB + ring
		local leftGap = if nextLeft >= minB then x - (nextLeft + 1) * BUCKET_SIZE else math.huge
		local rightGap = if nextRight <= maxB then nextRight * BUCKET_SIZE - x else math.huge
		local minDx = math.min(leftGap, rightGap)
		if minDx == math.huge or (bestId ~= nil and minDx > 0 and minDx * minDx > bestDist) then
			break
		end
	end
	return bestId
end

function NavGraph.nearestNode(
	graph: Graph,
	x: number,
	y: number,
	maxDy: number?
): number?
	local dyLimit = maxDy or 140
	local buckets, minB, maxB = graph.xBuckets, graph.minBucket, graph.maxBucket
	if buckets and minB and maxB then
		local bestId = searchBuckets(buckets, minB, maxB, x, y, dyLimit, 1.4)
		if not bestId then
			bestId = searchBuckets(buckets, minB, maxB, x, y, math.huge, 1.0)
		end
		return bestId
	end
	local bestId: number? = nil
	local bestDist = math.huge
	bestId, bestDist = scanBucket(graph.nodes, x, y, dyLimit, 1.4, bestId, bestDist)
	if not bestId then
		bestId = scanBucket(graph.nodes, x, y, math.huge, 1.0, nil, math.huge)
	end
	return bestId
end

-- Binary min-heap for A* open set
local function heapPush(heap: { number }, fScore: { [number]: number }, nodeId: number)
	table.insert(heap, nodeId)
	local idx = #heap
	while idx > 1 do
		local parent = idx // 2
		if fScore[heap[parent]] <= fScore[heap[idx]] then
			break
		end
		heap[parent], heap[idx] = heap[idx], heap[parent]
		idx = parent
	end
end

local function heapPop(heap: { number }, fScore: { [number]: number }): number
	local top = heap[1]
	local last = table.remove(heap)
	if #heap > 0 and last then
		heap[1] = last
		local idx = 1
		local n = #heap
		while true do
			local left = idx * 2
			local right = left + 1
			local smallest = idx
			if left <= n and fScore[heap[left]] < fScore[heap[smallest]] then
				smallest = left
			end
			if right <= n and fScore[heap[right]] < fScore[heap[smallest]] then
				smallest = right
			end
			if smallest == idx then
				break
			end
			heap[idx], heap[smallest] = heap[smallest], heap[idx]
			idx = smallest
		end
	end
	return top
end

function NavGraph.edgeKey(fromNode: number, toNode: number): string
	return tostring(fromNode) .. ">" .. tostring(toNode)
end

function NavGraph.findPath(
	graph: Graph,
	startNode: number,
	goalNode: number,
	team: Collision.Team,
	canDoubleJump: boolean,
	laneBias: number?,
	blockedEdges: { [string]: number }?,
	ignoreTeamGates: boolean?
): NavPath?
	if startNode < 1 or startNode > #graph.nodes or goalNode < 1 or goalNode > #graph.nodes then
		return nil
	end
	if startNode == goalNode then
		return { nodes = { startNode }, edges = {}, totalCost = 0 }
	end

	local hasBlocked = blockedEdges ~= nil and next(blockedEdges) ~= nil
	local bias = laneBias or 0
	local cacheKey = if not hasBlocked and bias == 0
		then string.format("%d:%d:%s:%s:%s", startNode, goalNode, team, if canDoubleJump then "1" else "0", if ignoreTeamGates then "1" else "0")
		else nil
	if cacheKey then
		local cached = graph.pathCache[cacheKey]
		if cached then
			return cached
		end
		if graph.failedCache[cacheKey] then
			return nil
		end
	end

	local goal = graph.nodes[goalNode]
	local openHeap: { number } = {}
	local closed: { [number]: boolean } = {}
	local gScore: { [number]: number } = { [startNode] = 0 }
	local fScore: { [number]: number } = {
		[startNode] = math.abs(goal.x - graph.nodes[startNode].x) + math.abs(goal.y - graph.nodes[startNode].y),
	}
	local cameFrom: { [number]: number } = {}
	local cameEdge: { [number]: NavEdge } = {}
	heapPush(openHeap, fScore, startNode)

	while #openHeap > 0 do
		local current = heapPop(openHeap, fScore)
		if current == goalNode then
			local revNodes: { number } = {}
			local revEdges: { NavEdge } = {}
			local cursor: number? = goalNode
			while cursor do
				table.insert(revNodes, cursor)
				local e = cameEdge[cursor]
				if e then
					table.insert(revEdges, e)
				end
				cursor = cameFrom[cursor]
			end
			local nodesOut: { number } = {}
			local edgesOut: { NavEdge } = {}
			for i = #revNodes, 1, -1 do
				table.insert(nodesOut, revNodes[i])
			end
			for i = #revEdges, 1, -1 do
				table.insert(edgesOut, revEdges[i])
			end
			local result: NavPath = { nodes = nodesOut, edges = edgesOut, totalCost = gScore[goalNode] }
			if cacheKey then
				graph.pathCache[cacheKey] = result
			end
			return result
		end

		if closed[current] then
			continue
		end
		closed[current] = true

		local currentG = gScore[current]
		for _, edge in graph.adjacency[current] do
			if closed[edge.toNode] or not NavGraph.supportsEdge(edge, team, canDoubleJump, ignoreTeamGates) then
				continue
			end
			if blockedEdges and blockedEdges[NavGraph.edgeKey(edge.fromNode, edge.toNode)] then
				continue
			end

			local penalty = 0
			if bias ~= 0 then
				-- Deterministic lane dispersion: high routes vs low routes
				local toNode = graph.nodes[edge.toNode]
				if bias > 0 and toNode.y < 480 then
					penalty = 35
				elseif bias < 0 and toNode.y >= 480 then
					penalty = 35
				end
			end

			local tentativeG = currentG + edge.cost + penalty
			if tentativeG < (gScore[edge.toNode] or math.huge) then
				cameFrom[edge.toNode] = current
				cameEdge[edge.toNode] = edge
				gScore[edge.toNode] = tentativeG
				local n = graph.nodes[edge.toNode]
				local h = math.sqrt((goal.x - n.x) ^ 2 + (goal.y - n.y) ^ 2)
				fScore[edge.toNode] = tentativeG + h
				heapPush(openHeap, fScore, edge.toNode)
			end
		end
	end

	if cacheKey then
		graph.failedCache[cacheKey] = true
	end
	return nil
end

return NavGraph
