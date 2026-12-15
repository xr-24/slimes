--!strict

local AABB = require("../Math/AABB")
local Arena = require("../Levels/SandboxArenaLevel")
local Controls = require("../Sim/ControlInput")
local Types = require("../Sim/CombatTypes")
local Hill = require("../Sim/HillMatch")
local Relics = require("../Config/RelicRegistry")
local Collision = require("../Sim/WorldCollision")
local Rng = require("../Math/Rng")
local NavGraph = require("./NavGraph")
local NavGraphBuilder = require("./NavGraphBuilder")
local KitPolicy = require("./KitPolicy")

export type BotOutput = {
	controls: Controls.Input,
	aimX: number,
	aimY: number,
	pendingAction: string?,
}

export type Controller = {
	think: (
		selfActor: Types.Actor,
		actors: { [number]: Types.Actor },
		member: Hill.Member?,
		hillView: Hill.View?,
		tick: number
	) -> BotOutput,
	stepCached: (selfActor: Types.Actor, tick: number) -> BotOutput,
	reset: () -> (),
}

local BotBrainController = {}

local REPATH_INTERVAL = 24
local STUCK_THRESHOLD = 28

function BotBrainController.new(slotSeed: number, laneBias: number): Controller
	local rng = Rng.new(slotSeed * 131 + 17)
	local graph: NavGraph.Graph? = nil
	local graphMapId = ""
	local currentPath: NavGraph.NavPath? = nil
	local pathIndex = 1
	local repathTick = -999
	local blockedEdges: { [string]: number } = {}
	local lastCheckX, lastCheckY = 0, 0
	local stuckTicks = 0
	local recoveryTicks = 0
	local recoveryDir = 1
	local smoothedAimX, smoothedAimY = 800, 480
	local hasAim = false
	local cachedOutput: BotOutput = {
		controls = Controls.Idle,
		aimX = 800,
		aimY = 480,
		pendingAction = nil,
	}

	local function ensureGraph(): NavGraph.Graph
		if not graph or graphMapId ~= Arena.id then
			graph = NavGraphBuilder.getOrBuild(Arena.definition)
			graphMapId = Arena.id
			currentPath = nil
			pathIndex = 1
			table.clear(blockedEdges)
		end
		return graph :: NavGraph.Graph
	end

	local function pickGoal(
		g: NavGraph.Graph,
		selfActor: Types.Actor,
		enemy: Types.Actor?,
		member: Hill.Member?,
		hillView: Hill.View?,
		retreat: boolean
	): (number?, number?, number?)
		local s = selfActor.state
		if s.devolved then
			-- Seek nearest dropped goo chunk to heal faster, or retreat toward spawn
			local bestGooX: number? = nil
			local bestGooY: number? = nil
			local bestD = math.huge
			for _, chunk in selfActor.goo.chunks do
				local d = (chunk.x - s.x) ^ 2 + (chunk.y - s.y) ^ 2
				if d < bestD then
					bestD, bestGooX, bestGooY = d, chunk.x, chunk.y
				end
			end
			if bestGooX and bestGooY and bestD < 260 ^ 2 then
				return NavGraph.nearestNode(g, bestGooX, bestGooY), bestGooX, bestGooY
			end
			local sp = Arena.playerSpawns[s.team]
			return g.spawnNodes[s.team] or NavGraph.nearestNode(g, sp.x, sp.y + 24), sp.x, sp.y
		end

		if retreat then
			local sp = Arena.playerSpawns[s.team]
			return g.spawnNodes[s.team] or NavGraph.nearestNode(g, sp.x, sp.y + 24), sp.x, sp.y
		end

		if hillView and Hill.active(hillView) then
			-- Consider Primordial or unowned side pickup if close and eligible
			if member and member.prime == 0 then
				for i, drop in hillView.drops do
					local site = Arena.sites[i]
					if site and drop.wait == 0 and (drop.form == "Base" or not Hill.owns(member.mask, drop.form)) then
						local dist = math.sqrt((site.x - s.x) ^ 2 + (site.y - s.y) ^ 2)
						local maxDist = if drop.form == "Base" then 340 else 220
						if dist < maxDist then
							return NavGraph.nearestNode(g, site.x, site.y + 20), site.x, site.y
						end
					end
				end
			end

			-- Primary KOTH objective: move to hill point
			if Arena.mode == "KOTH" and Arena.hill then
				if #g.pointNodes > 0 then
					local targetIdx = math.abs(slotSeed) % #g.pointNodes + 1
					local nodeId = g.pointNodes[targetIdx]
					local node = g.nodes[nodeId]
					return nodeId, node.x, node.y
				end
				local cx = (Arena.point.left + Arena.point.right) * 0.5
				local cy = Arena.point.bottom
				return NavGraph.nearestNode(g, cx, cy), cx, cy
			end
		end

		-- Practice or fallback: approach enemy within kit range
		if enemy then
			return NavGraph.nearestNode(g, enemy.state.x, enemy.state.y + 24), enemy.state.x, enemy.state.y
		end
		local cx = Arena.width * 0.5
		local cy = Arena.playerSpawns[s.team].y + 24
		return NavGraph.nearestNode(g, cx, cy), cx, cy
	end

	local function steerAlongPath(
		g: NavGraph.Graph,
		selfActor: Types.Actor,
		goalX: number,
		goalY: number,
		idealDist: number,
		enemy: Types.Actor?
	): (number, boolean, boolean)
		local s = selfActor.state
		local footY = s.y + 24

		local p = currentPath
		if p and pathIndex <= #p.nodes then
			while pathIndex < #p.nodes do
				local wp = g.nodes[p.nodes[pathIndex]]
				if math.abs(wp.x - s.x) <= 22 and math.abs(wp.y - footY) <= 26 then
					pathIndex += 1
				else
					break
				end
			end
			local wp = g.nodes[p.nodes[pathIndex]]
			local incomingEdge: NavGraph.NavEdge? = if pathIndex > 1 then p.edges[pathIndex - 1] else nil
			local dx = wp.x - s.x
			local dy = wp.y - footY
			local moveX = if math.abs(dx) > 6 then math.sign(dx) else 0
			local jump = false
			local drop = false

			if incomingEdge then
				if incomingEdge.kind == "Jump" then
					if s.grounded and not s.jumpHeld then
						jump = true
					elseif not s.grounded and dy < -20 and s.airJumpsRemaining > 0 and not s.jumpHeld then
						jump = true
					end
				elseif incomingEdge.kind == "DoubleJump" then
					if s.grounded and not s.jumpHeld then
						jump = true
					elseif not s.grounded and s.vy >= -40 and s.airJumpsRemaining > 0 and not s.jumpHeld then
						jump = true
					end
				elseif incomingEdge.kind == "Drop" then
					if s.groundedOneWay then
						drop = true
					end
				end
			elseif dy < -24 and s.grounded and not s.jumpHeld then
				jump = true
			elseif dy > 30 and s.groundedOneWay and footY < Arena.killbox.top - 150 then
				drop = true
			end

			-- If already on hill & in combat, strafe around ideal engagement distance
			if enemy and not s.devolved and math.abs(goalX - s.x) < 70 and math.abs(goalY - footY) < 60 then
				local edx = enemy.state.x - s.x
				local dist = math.abs(edx)
				if dist < idealDist * 0.7 then
					moveX = -math.sign(edx)
				elseif dist > idealDist * 1.25 then
					moveX = math.sign(edx)
				end
			end

			return moveX, jump, drop
		end

		-- Direct fallback steering if no path
		local dx = goalX - s.x
		local moveX = if math.abs(dx) > 12 then math.sign(dx) else 0
		local jump = (goalY - footY) < -24 and s.grounded and not s.jumpHeld
		local drop = (goalY - footY) > 32 and s.groundedOneWay ~= nil and footY < Arena.killbox.top - 150
		return moveX, jump, drop
	end

	local function think(
		selfActor: Types.Actor,
		actors: { [number]: Types.Actor },
		member: Hill.Member?,
		hillView: Hill.View?,
		tick: number
	): BotOutput
		local s = selfActor.state
		local g = ensureGraph()

		-- Expire temporary blocked edges
		for k, untilTick in blockedEdges do
			if tick >= untilTick then
				blockedEdges[k] = nil
			end
		end

		-- Auto-pick core in spawn during KOTH/TDM or anywhere in Practice/FFA
		local pendingAction: string? = nil
		local canPickHere = Arena.mode == "Practice" or Arena.mode == "FFA"
			or AABB.contains(Arena.spawnRooms[s.team], s.x, s.y)
		if s.formId == "Base" and not s.devolved and canPickHere then
			local allies: { Types.Actor } = {}
			for _, other in actors do
				if other ~= selfActor and other.kind == "Player" and (Arena.mode == "FFA" or other.state.team == s.team) then
					table.insert(allies, other)
				end
			end
			local choice = KitPolicy.pickBestCore(member, allies, rng)
			pendingAction = "Select" .. choice
		end

		-- Find nearest visible/active enemy and wounded ally
		local bestEnemy: Types.Actor? = nil
		local bestEnemyScore = math.huge
		local bestAlly: Types.Actor? = nil
		local bestAllyScore = math.huge
		for _, other in actors do
			if other ~= selfActor then
				local d = math.sqrt((other.state.x - s.x) ^ 2 + (other.state.y - s.y) ^ 2)
				if Collision.isHostile(Arena.mode, selfActor.userId, s.team, other.userId, other.state.team) then
					local penalty = if other.state.devolved then 220 else 0
					if d + penalty < bestEnemyScore then
						bestEnemyScore = d + penalty
						bestEnemy = other
					end
				elseif Arena.mode ~= "FFA" and other.kind == "Player" and not other.state.devolved then
					local cap = Relics.Forms[other.state.formId].maxHealth
					local hurtScore = d - (cap - other.combat.hp) * 1.5
					if hurtScore < bestAllyScore then
						bestAllyScore = hurtScore
						bestAlly = other
					end
				end
			end
		end

		local intent = KitPolicy.evaluate(selfActor, bestEnemy, bestAlly, hillView, tick, rng)
		if not hasAim then
			smoothedAimX, smoothedAimY = intent.aimX, intent.aimY
			hasAim = true
		else
			smoothedAimX += (intent.aimX - smoothedAimX) * 0.45
			smoothedAimY += (intent.aimY - smoothedAimY) * 0.45
		end

		local goalNode, goalX, goalY = pickGoal(g, selfActor, bestEnemy, member, hillView, intent.retreat)
		local gx = goalX or (Arena.width * 0.5)
		local gy = goalY or (s.y + 24)

		-- Stuck / anti-statue check
		if math.abs(s.x - lastCheckX) < 3 and math.abs(s.y - lastCheckY) < 3 and math.abs(gx - s.x) > 36 then
			stuckTicks += 1
		else
			stuckTicks = 0
			lastCheckX, lastCheckY = s.x, s.y
		end
		if stuckTicks >= STUCK_THRESHOLD then
			stuckTicks = 0
			recoveryTicks = 14
			recoveryDir = if rng:NextNumber() < 0.5 then 1 else -1
			local p = currentPath
			if p and pathIndex > 1 and pathIndex <= #p.nodes then
				local edge = p.edges[pathIndex - 1]
				if edge then
					blockedEdges[NavGraph.edgeKey(edge.fromNode, edge.toNode)] = tick + 150
				end
			end
			currentPath = nil
		end

		if (not currentPath or tick - repathTick >= REPATH_INTERVAL) and goalNode then
			repathTick = tick
			local startNode = NavGraph.nearestNode(g, s.x, s.y + 24)
			if startNode then
				local canDouble = Relics.Forms[s.formId].maxAirJumps > 0
				currentPath = NavGraph.findPath(g, startNode, goalNode, s.team, canDouble, laneBias, blockedEdges, Arena.mode == "FFA")
				pathIndex = 1
			end
		end

		local moveX, jump, drop = steerAlongPath(g, selfActor, gx, gy, intent.idealDist, bestEnemy)
		if recoveryTicks > 0 then
			recoveryTicks -= 1
			moveX = recoveryDir
			if recoveryTicks == 13 or recoveryTicks == 7 then
				jump = true
			end
		end

		local ctrl: Controls.Input = table.freeze({
			moveX = moveX,
			jump = jump,
			drop = drop,
			primary = intent.primary,
			alt = intent.alt,
			slot = intent.slot,
		})
		cachedOutput = {
			controls = ctrl,
			aimX = math.round(smoothedAimX),
			aimY = math.round(smoothedAimY),
			pendingAction = pendingAction,
		}
		return cachedOutput
	end

	local function stepCached(selfActor: Types.Actor, tick: number): BotOutput
		local out = cachedOutput
		local s = selfActor.state
		-- Keep jump/alt edges crisp between full think frames
		local nextControls: Controls.Input = {
			moveX = out.controls.moveX,
			jump = out.controls.jump and not s.jumpHeld,
			drop = out.controls.drop,
			primary = out.controls.primary,
			alt = out.controls.alt and not s.altHeld,
			slot = out.controls.slot,
		}
		return {
			controls = nextControls,
			aimX = out.aimX,
			aimY = out.aimY,
			pendingAction = nil,
		}
	end

	local function reset()
		currentPath = nil
		pathIndex = 1
		repathTick = -999
		stuckTicks = 0
		recoveryTicks = 0
		hasAim = false
		table.clear(blockedEdges)
	end

	return {
		think = think,
		stepCached = stepCached,
		reset = reset,
	}
end

return BotBrainController
