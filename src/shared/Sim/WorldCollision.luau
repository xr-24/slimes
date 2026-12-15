--!strict
--!native

local Config = require("../Config/SimulationConfig")
local AABB = require("../Math/AABB")

export type Team = "Red" | "Blue"
export type ColliderKind = "Solid" | "OneWay" | "TeamGate" | "Barrier" | "DirectionalWall"
export type PassDirection = "Up" | "Down" | "Left" | "Right"

export type Collider = {
	read id: string,
	read bounds: AABB.Bounds,
	read kind: ColliderKind,
	read passTeam: Team?,
}

export type ExtendedCollider = Collider & {
	read blocksPlayers: boolean?,
	read blocksShots: boolean?,
	read passDir: PassDirection?,
	read entityId: string?,
	read startActive: boolean?,
}

export type World = {
	read colliders: { read [number]: Collider },
}

type WorldExt = {
	read activeEntities: { [string]: boolean }?,
	read dynamicColliders: { read [number]: Collider }?,
	read mode: string?,
}

export type Motion = {
	dx: number,
	dy: number,
	hitWall: boolean,
	hitCeiling: boolean,
	ground: Collider?,
}

local EPSILON = 1e-7
local WorldCollision = {}

function WorldCollision.isActive(world: World, collider: Collider): boolean
	local c = collider :: ExtendedCollider
	local eid = c.entityId
	if eid then
		local activeMap = (world :: WorldExt).activeEntities
		if activeMap ~= nil then
			local state = activeMap[eid]
			if state ~= nil then
				return state
			end
		end
	end
	return c.startActive ~= false
end

function WorldCollision.isHostile(
	mode: string?,
	attackerId: number,
	attackerTeam: Team,
	targetId: number,
	targetTeam: Team
): boolean
	return attackerId ~= targetId and (mode == "FFA" or attackerTeam ~= targetTeam)
end

-- Large immutable walkmasks have many small stair steps. Pre-index each
-- column with its right neighbor so short sweeps need no temporary arrays.
type List = { read [number]: Collider }
local indices: { [List]: { [number]: { Collider } } } = {}
local COLUMN_SIZE = 96

local function ensureColumnIndex(list: List): { [number]: { Collider } }?
	if #list < COLUMN_SIZE or not table.isfrozen(list) then
		return nil
	end
	local index = indices[list]
	if not index then
		index = {}
		for _, c in list do
			for key = math.floor(c.bounds.left / COLUMN_SIZE) - 1, math.floor(c.bounds.right / COLUMN_SIZE) do
				local bucket = index[key]
				if not bucket then
					bucket = {}
					index[key] = bucket
				end
				table.insert(bucket, c)
			end
		end
		indices[list] = index
	end
	return index
end

function WorldCollision.columnIndex(world: World): ({ [number]: { Collider } }?, number)
	return ensureColumnIndex(world.colliders), COLUMN_SIZE
end

function WorldCollision.inSpan(world: World, left: number, right: number): List
	local list = world.colliders
	if #list < COLUMN_SIZE or right - left > COLUMN_SIZE or not table.isfrozen(list) then
		return list
	end
	local index = ensureColumnIndex(list)
	return if index then (index[math.floor(left / COLUMN_SIZE)] or list) else list
end

-- The rasterizer makes hundreds of point/foot probes per frame. Short
-- probes only need the nearby cells, in original collider order.
local nearby: { [List]: { [number]: { Collider } } } = {}
local empty: List = table.freeze({} :: { Collider })
function WorldCollision.near(world: World, left: number, top: number, right: number, bottom: number): List
	local list = world.colliders
	if #list < 96 then
		return list
	end
	if right - left > 48 or bottom - top > 48 then
		return WorldCollision.inSpan(world, left, right)
	end
	if not table.isfrozen(list) then
		return list
	end
	local cells = nearby[list]
	if not cells then
		cells = {}
		for _, c in list do
			local b = c.bounds
			for row = math.floor(b.top / 48) - 1, math.floor(b.bottom / 48) do
				for col = math.floor(b.left / 48) - 1, math.floor(b.right / 48) do
					local key = row * 65536 + col
					local bucket = cells[key]
					if not bucket then
						bucket = {}
						cells[key] = bucket
					end
					table.insert(bucket, c)
				end
			end
		end
		nearby[list] = cells
	end
	return cells[math.floor(top / 48) * 65536 + math.floor(left / 48)] or empty
end

local function blocksTeam(world: World, collider: Collider, team: Team): boolean
	if not WorldCollision.isActive(world, collider) then
		return false
	end
	local c = collider :: ExtendedCollider
	if c.blocksPlayers == false then
		return false
	end
	local w = world :: WorldExt
	if collider.kind == "TeamGate" then
		if w.mode == "FFA" then
			return false
		end
		return collider.passTeam ~= team
	end
	if collider.kind == "Barrier" then
		if w.mode == "FFA" and collider.passTeam ~= nil then
			return false
		end
		return collider.passTeam ~= team
	end
	return true
end

local function blocksHorizontal(world: World, collider: Collider, team: Team, direction: number): boolean
	if collider.kind == "OneWay" or not blocksTeam(world, collider, team) then
		return false
	end
	if collider.kind == "DirectionalWall" then
		local pd = (collider :: ExtendedCollider).passDir
		if pd == "Up" or pd == "Down" then
			return false
		end
		if pd == "Right" and direction > 0 then
			return false
		end
		if pd == "Left" and direction < 0 then
			return false
		end
	end
	return true
end

local function sweepX(world: World, team: Team, box: AABB.Bounds, dx: number): (number, Collider?)
	if dx == 0 then
		return 0, nil
	end
	local direction = math.sign(dx)
	local travel = math.abs(dx)
	local wall: Collider? = nil

	local function testList(list: List)
		for _, collider in list do
			local target = collider.bounds
			if blocksHorizontal(world, collider, team, direction)
				and box.bottom > target.top + EPSILON and box.top < target.bottom - EPSILON
			then
				local gap = if direction > 0 then target.left - box.right else box.left - target.right
				if gap >= -EPSILON and gap <= travel + EPSILON then
					travel = math.max(gap, 0)
					wall = collider
				end
			end
		end
	end

	testList(WorldCollision.near(world, box.left + math.min(0, dx), box.top, box.right + math.max(0, dx), box.bottom))
	local dyn = (world :: WorldExt).dynamicColliders
	if dyn and #dyn > 0 then
		testList(dyn)
	end

	return travel * direction, wall
end

local function sweepY(
	world: World,
	team: Team,
	box: AABB.Bounds,
	dy: number,
	ignoredOneWay: string?,
	throughLedges: boolean?
): (number, Collider?)
	local down = dy >= 0
	local travel = math.abs(dy)
	local hit: Collider? = nil

	local function testList(list: List)
		for _, collider in list do
			local target = collider.bounds
			local kind = collider.kind
			local dir = (collider :: ExtendedCollider).passDir
			if kind == "DirectionalWall" and (dir == "Left" or dir == "Right") then
				continue
			end
			if kind == "DirectionalWall" and dir == "Down" and down then
				continue
			end
			local oneWay = kind == "OneWay" or (kind == "DirectionalWall" and dir == "Up")
			if blocksTeam(world, collider, team)
				and (not oneWay or (down and not throughLedges and collider.id ~= ignoredOneWay))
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
	end

	testList(WorldCollision.near(world, box.left, box.top + math.min(0, dy), box.right, box.bottom + math.max(0, dy)))
	local dyn = (world :: WorldExt).dynamicColliders
	if dyn and #dyn > 0 then
		testList(dyn)
	end

	return (if down then travel else -travel), hit
end

local STEP_EPS = 1e-4
local MAX_TOTAL_STEP = Config.MaxStepHeight * 2

function WorldCollision.move(
	world: World,
	team: Team,
	box: AABB.Bounds,
	dx: number,
	dy: number,
	canStepUp: boolean,
	ignoredOneWay: string?,
	throughLedges: boolean?
): Motion
	local curBox = box
	local remDx = dx
	local totalDx = 0
	local totalLift = 0
	local hitWall = false

	for _ = 1, 4 do
		if math.abs(remDx) <= EPSILON then
			break
		end
		local stepDx, wall = sweepX(world, team, curBox, remDx)
		totalDx += stepDx
		remDx -= stepDx
		curBox = AABB.at(curBox, stepDx, 0, 1)

		if not wall or math.abs(remDx) <= EPSILON then
			break
		end
		if not canStepUp then
			hitWall = true
			break
		end

		local rise = curBox.bottom - wall.bounds.top
		if rise <= EPSILON or rise > Config.MaxStepHeight + STEP_EPS or totalLift + rise > MAX_TOTAL_STEP + STEP_EPS then
			hitWall = true
			break
		end

		local _, ceiling = sweepY(world, team, curBox, -rise, ignoredOneWay)
		if ceiling then
			hitWall = true
			break
		end

		local raised = AABB.at(curBox, 0, -rise, 1)
		local afterDx, afterWall = sweepX(world, team, raised, remDx)
		if afterWall and math.abs(afterDx) <= EPSILON then
			hitWall = true
			break
		end

		totalLift += rise
		totalDx += afterDx
		remDx -= afterDx
		curBox = AABB.at(raised, afterDx, 0, 1)
		if not afterWall or math.abs(remDx) <= EPSILON then
			break
		end
	end

	local vertical, hit = sweepY(world, team, curBox, dy, ignoredOneWay, throughLedges)
	if canStepUp and dy == 0 and totalLift == 0 and hit == nil and math.abs(totalDx) > EPSILON then
		local downDy, downHit = sweepY(world, team, curBox, Config.MaxStepHeight + STEP_EPS, ignoredOneWay, throughLedges)
		if downHit ~= nil and downDy > EPSILON and downDy <= Config.MaxStepHeight + STEP_EPS then
			vertical = downDy
			hit = downHit
		end
	end

	return {
		dx = totalDx,
		dy = -totalLift + vertical,
		hitWall = hitWall,
		hitCeiling = hit ~= nil and dy < 0,
		ground = if dy >= 0 then hit else nil,
	}
end

function WorldCollision.isPassingThrough(world: World, box: AABB.Bounds, platformId: string): boolean
	for _, collider in WorldCollision.inSpan(world, box.left, box.right) do
		if collider.id == platformId then
			local platform = collider.bounds
			return box.top < platform.top
				and box.left < platform.right and box.right > platform.left
		end
	end
	local dyn = (world :: WorldExt).dynamicColliders
	if dyn then
		for _, collider in dyn do
			if collider.id == platformId then
				local platform = collider.bounds
				return box.top < platform.top
					and box.left < platform.right and box.right > platform.left
			end
		end
	end
	return false
end

return WorldCollision
