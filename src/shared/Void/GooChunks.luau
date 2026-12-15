--!strict

-- Reabsorbable goo chunks from OpenGarrison's Lua.VoidClass plugin. Chunks step once per source
-- tick (30 Hz) with velocities in pixels per source tick, exactly like the plugin.

local Relics = require("../Config/RelicRegistry")
local ArenaQuery = require("../Levels/ArenaQuery")
local WorldCollision = require("../Sim/WorldCollision")

export type Chunk = {
	core: Relics.FormId?,
	x: number,
	y: number,
	vx: number,
	vy: number,
	tier: number,
	ttl: number,
	pickupDelay: number,
	grounded: boolean,
	seeking: boolean,
	facing: number,
	sequence: number,
}

export type State = {
	chunks: { Chunk },
	core: Relics.FormId?,
	sequence: number,
	random: number,
	lastHealth: number,
	suppress: boolean,
	reabsorbTicks: number,
	reabsorbSequence: number,
	reabsorbDx: number,
	reabsorbDy: number,
	reabsorbTier: number,
}

local MAX_CHUNKS = 4
local SEEK_RADIUS = 94
local PICKUP_DELAY = 12
local REABSORB_TICKS = 14

local GooChunks = {}
GooChunks.MaxChunks = MAX_CHUNKS
GooChunks.ReabsorbTicks = REABSORB_TICKS

function GooChunks.new(health: number): State
	return {
		chunks = {},
		sequence = 0,
		random = 1,
		lastHealth = health,
		suppress = true,
		reabsorbTicks = 0,
		reabsorbSequence = 0,
		reabsorbDx = 0,
		reabsorbDy = 0,
		reabsorbTier = 3,
	}
end

local function add(state: State, x: number, y: number, vx: number, vy: number, tier: number, ttl: number)
	if #state.chunks >= MAX_CHUNKS then
		table.remove(state.chunks, 1)
	end
	state.sequence = state.sequence % 255 + 1
	table.insert(state.chunks, {
		x = x, y = y, vx = vx, vy = vy, tier = tier, ttl = ttl,
		pickupDelay = PICKUP_DELAY, grounded = false, seeking = false,
		core = state.core, facing = if vx < 0 then -1 else 1, sequence = state.sequence,
	})
end

-- A chunk torn off by a hit of 4 or more damage. Larger hits throw heavier chunks.
function GooChunks.spawnDamage(state: State, px: number, py: number, damage: number, facingLeft: boolean)
	state.random = (state.random * 7 + 3) % 97
	local side = if state.random % 2 == 0 then 1 else -1
	if facingLeft then
		side = -side
	end
	local jitter = (state.random % 5 - 2) * 0.45
	local tier = math.clamp(math.floor(damage / 12) + 2, 3, 7)
	add(state, px + side * 4, py - 4, side * (2.6 + tier * 0.35) + jitter, -3.6 - tier * 0.35, tier, 300)
end

-- Three chunks fly apart when a lethal hit forces devolution.
function GooChunks.spawnDevolution(state: State, x: number, y: number)
	for side = -1, 1 do
		add(state, x + side * 5, y - 5, side * 4.3 + 0.42, -4.3 + math.abs(side), if side == 0 then 2 else 1, 600)
	end
end

local function move(world: WorldCollision.World, chunk: Chunk, px: number, py: number, canSeek: boolean)
	local solid = function(x: number, y: number): boolean
		return ArenaQuery.solidAt(world, x, y)
	end
	local dx, dy = px - chunk.x, py - chunk.y
	chunk.seeking = canSeek and chunk.grounded and chunk.pickupDelay <= 0
		and dx * dx + dy * dy <= SEEK_RADIUS * SEEK_RADIUS and math.abs(dy) <= 36
	if chunk.seeking then
		local side = if dx < 0 then -1 else 1
		chunk.facing = side
		local pace = 1.1 + 0.42 * math.sin(chunk.ttl * 0.39 + chunk.sequence)
		chunk.vx = chunk.vx * 0.68 + math.clamp(dx, -pace, pace) * 0.32
		local nextX = chunk.x + chunk.vx
		-- Follow small ledges without tunneling through tall walls.
		for step = -4, 4 do
			local nextY = chunk.y + step
			if not solid(nextX, nextY) and not solid(nextX, nextY - 2) and solid(nextX, nextY + 2) then
				chunk.x, chunk.y = nextX, nextY
				return
			end
		end
	elseif chunk.grounded then
		chunk.vx, chunk.vy = 0, 0
		if solid(chunk.x, chunk.y + 2.8) then
			return
		end
		chunk.grounded = false
	end

	if not chunk.grounded then
		chunk.vy = math.min(chunk.vy + 0.38, 8.5)
	end
	local nextX = chunk.x + chunk.vx
	if solid(nextX, chunk.y - 2) then
		chunk.vx = -chunk.vx * 0.45
	else
		chunk.x = nextX
	end

	local fromY = chunk.y
	if chunk.vy >= 0 then
		-- Sweep downward one pixel at a time so chunks settle on thin ledges.
		for step = 1, math.max(1, math.ceil(chunk.vy)) do
			local y = fromY + math.min(chunk.vy, step)
			if solid(chunk.x, y + (if chunk.grounded then 2.8 else 2)) then
				if chunk.vy > 2.25 then
					chunk.vy = -chunk.vy * 0.30
				else
					chunk.vy, chunk.grounded = 0, true
				end
				chunk.vx *= 0.74
				return
			end
			chunk.y = y
		end
		chunk.grounded = false
	elseif solid(chunk.x, fromY + chunk.vy - 2) then
		chunk.vy = 0
	else
		chunk.y = fromY + chunk.vy
	end
	chunk.vx *= 0.925
end

-- One source tick of damage tracking, timers, chunk motion and reabsorption. Returns the number
-- of chunks reabsorbed this tick; each one heals the owner.
function GooChunks.sourceTick(state: State, world: WorldCollision.World, px: number, py: number,
	alive: boolean, health: number, devolved: boolean, facingLeft: boolean, floorY: number): number
	if state.suppress then
		state.lastHealth = health
		state.suppress = false
	elseif health < state.lastHealth then
		local damage = state.lastHealth - health
		if damage >= 4 and not devolved then
			GooChunks.spawnDamage(state, px, py, damage, facingLeft)
		end
		state.lastHealth = health
	else
		state.lastHealth = health
	end

	if state.reabsorbTicks > 0 then
		state.reabsorbTicks -= 1
	end

	local pickups = 0
	local chunks = state.chunks
	local index = 1
	while index <= #chunks do
		local chunk = chunks[index]
		chunk.ttl -= 1
		if chunk.pickupDelay > 0 then
			chunk.pickupDelay -= 1
		end
		if chunk.ttl <= 0 or chunk.y > floorY then
			table.remove(chunks, index)
		else
			move(world, chunk, px, py, alive)
			local dx, dy = chunk.x - px, chunk.y - py
			local canPickUp = alive and chunk.pickupDelay <= 0 and state.reabsorbTicks <= 5
				and math.abs(dx) <= 12 and math.abs(dy) <= 25
				and not ArenaQuery.solidAt(world, px + dx * 0.5, py + dy * 0.5 - 2)
			if canPickUp then
				pickups += 1
				state.reabsorbDx, state.reabsorbDy = dx, dy
				state.reabsorbTier = chunk.tier
				state.reabsorbTicks = REABSORB_TICKS
				state.reabsorbSequence = (state.reabsorbSequence + 1) % 256
				table.remove(chunks, index)
			else
				index += 1
			end
		end
	end
	return pickups
end

return GooChunks
