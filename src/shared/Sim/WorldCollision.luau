--!strict

local Config = require("../Config/SimulationConfig")
local AABB = require("../Math/AABB")

export type Team = "Red" | "Blue"
export type ColliderKind = "Solid" | "OneWay" | "TeamGate"
export type Collider = {
read id: string,
read bounds: AABB.Bounds,
read kind: ColliderKind,
read passTeam: Team?,
}
export type World = { read colliders: { read [number]: Collider } }
export type Motion = {
	dx: number,
	dy: number,
	hitWall: boolean,
	hitCeiling: boolean,
	ground: Collider?,
}

local EPSILON = 1e-7
local WorldCollision = {}

local function blocksTeam(collider: Collider, team: Team): boolean
	return collider.kind ~= "TeamGate" or collider.passTeam ~= team
end

local function sweepX(world: World, team: Team, box: AABB.Bounds, dx: number): (number, Collider?)
	if dx == 0 then
		return 0, nil
	end
	local direction = math.sign(dx)
	local travel = math.abs(dx)
	local wall: Collider? = nil
	for _, collider in world.colliders do
		local target = collider.bounds
		if collider.kind ~= "OneWay" and blocksTeam(collider, team)
			and box.bottom > target.top + EPSILON and box.top < target.bottom - EPSILON
		then
			local gap = if direction > 0 then target.left - box.right else box.left - target.right
			if gap >= -EPSILON and gap <= travel + EPSILON then
				travel = math.max(gap, 0)
				wall = collider
			end
		end
	end
	return travel * direction, wall
end

local function sweepY(
	world: World,
	team: Team,
	box: AABB.Bounds,
	dy: number,
	ignoredOneWay: string?
): (number, Collider?)
	local down = dy >= 0
	local travel = math.abs(dy)
	local hit: Collider? = nil
	for _, collider in world.colliders do
		local target = collider.bounds
		local oneWay = collider.kind == "OneWay"
		if blocksTeam(collider, team)
			and (not oneWay or (down and collider.id ~= ignoredOneWay))
			and box.right > target.left + EPSILON and box.left < target.right - EPSILON
		then
			local gap = if down then target.top - box.bottom else box.top - target.bottom
			if gap >= -EPSILON and gap <= travel + EPSILON then
				-- At a shared surface, prefer solid support so pressing drop cannot bypass it.
				local sameSurface = hit ~= nil and math.abs(gap - travel) <= EPSILON
				if not (sameSurface and oneWay) then
					travel = math.max(gap, 0)
					hit = collider
				end
			end
		end
	end
	return (if down then travel else -travel), hit
end

function WorldCollision.move(
	world: World,
	team: Team,
	box: AABB.Bounds,
	dx: number,
	dy: number,
	canStepUp: boolean,
	ignoredOneWay: string?
): Motion
	local horizontal, wall = sweepX(world, team, box, dx)
	local lift = 0
	if wall and canStepUp then
		local rise = box.bottom - wall.bounds.top
		if rise > EPSILON and rise <= Config.MaxStepHeight then
			local _, ceiling = sweepY(world, team, box, -rise, ignoredOneWay)
			if not ceiling then
				local raised = AABB.at(box, 0, -rise, 1)
				local raisedHorizontal, raisedWall = sweepX(world, team, raised, dx)
				if not raisedWall then
					lift = -rise
					horizontal = raisedHorizontal
					wall = nil
				end
			end
		end
	end

	local moved = AABB.at(box, horizontal, lift, 1)
	local vertical, hit = sweepY(world, team, moved, dy, ignoredOneWay)
	return {
		dx = horizontal,
		dy = lift + vertical,
		hitWall = wall ~= nil,
		hitCeiling = hit ~= nil and dy < 0,
		ground = if dy >= 0 then hit else nil,
	}
end

function WorldCollision.isPassingThrough(world: World, box: AABB.Bounds, platformId: string): boolean
	for _, collider in world.colliders do
		if collider.id == platformId then
			local platform = collider.bounds
			return box.top < platform.top
				and box.left < platform.right and box.right > platform.left
		end
	end
	return false
end

return WorldCollision
