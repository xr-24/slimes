--!strict
--!native

-- Point and surface queries over a level's colliders. Void's goo, squibs and floor contact
-- treat solid walls and one-way ledges as walkable ground. Team gates are left out.

local AABB = require("../Math/AABB")
local WorldCollision = require("../Sim/WorldCollision")

local ArenaQuery = {}

local function counts(world: WorldCollision.World, collider: WorldCollision.Collider): boolean
	return WorldCollision.isActive(world, collider)
		and collider.kind ~= "TeamGate"
		and (collider :: WorldCollision.ExtendedCollider).blocksPlayers ~= false
end

function ArenaQuery.solidAt(world: WorldCollision.World, x: number, y: number): boolean
	for _, collider in WorldCollision.near(world,x,y,x,y) do
		local b = collider.bounds
		if counts(world, collider) and x >= b.left and x < b.right and y >= b.top and y < b.bottom then
			return true
		end
	end
	return false
end

-- First collider overlapping the rectangle, if any.
function ArenaQuery.firstOverlap(world: WorldCollision.World, left: number, top: number, width: number, height: number): AABB.Bounds?
	local right, bottom = left + width, top + height
	for _, collider in WorldCollision.near(world,left,top,right,bottom) do
		local b = collider.bounds
		if counts(world, collider) and left < b.right and right > b.left and top < b.bottom and bottom > b.top then
			return b
		end
	end
	return nil
end

-- The exposed top surface at x closest to refY within [refY - climb, refY + drop].
function ArenaQuery.surfaceY(world: WorldCollision.World, x: number, refY: number, climb: number, drop: number): number?
	local minTop, maxTop = refY - climb, refY + drop
	local best: number? = nil
	local bestDistance = math.huge
	for _, collider in WorldCollision.near(world,x,minTop,x,maxTop) do
		local b = collider.bounds
		if counts(world, collider) and x >= b.left and x < b.right and b.top >= minTop and b.top <= maxTop then
			local distance = math.abs(b.top - refY)
			if distance < bestDistance and not ArenaQuery.solidAt(world, x, b.top - 0.25) then
				best, bestDistance = b.top, distance
			end
		end
	end
	return best
end

return ArenaQuery
