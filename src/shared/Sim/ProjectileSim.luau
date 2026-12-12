--!strict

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

function ProjectileSim.worldHit(team: Collision.Team, x: number, y: number, dx: number, dy: number, radius: number): number?
	local nearest: number? = nil
	for _, collider in Arena.colliders do
		if collider.kind ~= "OneWay" and collider.passTeam ~= team then
			local at = ProjectileSim.hitTime(collider.bounds, x, y, dx, dy, radius)
			if at and (nearest == nil or at < nearest) then
				nearest = at
			end
		end
	end
	return nearest
end

return ProjectileSim
