--!strict
--!native

local AABB = require("../Math/AABB")
local Arena = require("../Levels/SandboxArenaLevel")
local Collision = require("./WorldCollision")

local ProjectileSim = {}

local function slab(start: number, delta: number, low: number, high: number): (number, number)
	if delta == 0 then
		if start < low or start > high then
			return math.huge, -math.huge
		end
		return -math.huge, math.huge
	end
	local entry, exit = (low - start) / delta, (high - start) / delta
	return math.min(entry, exit), math.max(entry, exit)
end

function ProjectileSim.hitTime(bounds: AABB.Bounds, x: number, y: number, dx: number, dy: number, radius: number): number?
	local left, right = slab(x, dx, bounds.left - radius, bounds.right + radius)
	local top, bottom = slab(y, dy, bounds.top - radius, bounds.bottom + radius)
	local enter, leave = math.max(left, top, 0), math.min(right, bottom, 1)
	return if enter <= leave then enter else nil
end

local function blocksShot(collider: Collision.Collider, team: Collision.Team, dx: number, dy: number): boolean
	if not Collision.isActive(Arena, collider) then
		return false
	end
	local ext = collider :: Collision.ExtendedCollider
	if ext.blocksShots == false or collider.kind == "OneWay" then
		return false
	end
	if collider.kind == "TeamGate" or collider.kind == "Barrier" then
		if Arena.mode == "FFA" and collider.passTeam ~= nil then
			return false
		end
		if collider.passTeam == team then
			return false
		end
	elseif collider.kind == "DirectionalWall" then
		local pd = ext.passDir
		if (pd == "Right" and dx > 0) or (pd == "Left" and dx < 0)
			or (pd == "Down" and dy > 0) or (pd == "Up" and dy < 0)
		then
			return false
		end
	end
	return true
end

function ProjectileSim.worldHit(team: Collision.Team, x: number, y: number, dx: number, dy: number, radius: number): number?
	local nearest: number? = nil
	local top, bottom = y + math.min(0, dy) - radius, y + math.max(0, dy) + radius

	local function testList(list: { read [number]: Collision.Collider })
		for _, collider in list do
			if collider.bounds.bottom >= top and collider.bounds.top <= bottom
				and blocksShot(collider, team, dx, dy)
			then
				local at = ProjectileSim.hitTime(collider.bounds, x, y, dx, dy, radius)
				local best = nearest
				if at and (best == nil or at < best) then
					nearest = at
				end
			end
		end
	end

	local colIndex, colSize = Collision.columnIndex(Arena)
	if colIndex and math.abs(dx) + radius * 2 > 48 then
		local startCol = math.floor((x + (if dx >= 0 then -radius else radius)) / colSize)
		local endCol = math.floor((x + dx + (if dx >= 0 then radius else -radius)) / colSize)
		local stepDir = if endCol >= startCol then 1 else -1
		local absDx = math.abs(dx)
		local tested: { [Collision.Collider]: boolean } = {}
		for col = startCol, endCol, stepDir do
			local best = nearest
			if best ~= nil and absDx > 1e-6 then
				local enterT = if dx > 0
					then (col * colSize - radius - x) / dx
					else (x - ((col + 1) * colSize + radius)) / absDx
				if enterT > best then
					break
				end
			end
			local bucket = colIndex[col]
			if bucket then
				for _, collider in bucket do
					if not tested[collider] then
						tested[collider] = true
						if collider.bounds.bottom >= top and collider.bounds.top <= bottom
							and blocksShot(collider, team, dx, dy)
						then
							local at = ProjectileSim.hitTime(collider.bounds, x, y, dx, dy, radius)
							local curBest = nearest
							if at and (curBest == nil or at < curBest) then
								nearest = at
							end
						end
					end
				end
			end
		end
	else
		testList(Collision.near(Arena, x + math.min(0, dx) - radius, top, x + math.max(0, dx) + radius, bottom))
	end
	local dyn = Arena.dynamicColliders
	if dyn and #dyn > 0 then
		testList(dyn)
	end
	return nearest
end

return ProjectileSim
