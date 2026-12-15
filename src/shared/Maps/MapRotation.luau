--!strict

local MapRegistry = require("./MapRegistry")
local Rng = require("../Math/Rng")

export type RotationState = {
	maps: { string },
	index: number,
	roundsPerMap: number,
	roundsCompleted: number,
	shuffle: boolean,
	queuedMap: string?,
	rng: Rng.Generator,
}

local MapRotation = {}

local function normalizeMaps(maps: { string }?): { string }
	local out: { string } = {}
	if maps then
		for _, id in maps do
			if MapRegistry.get(id) and not table.find(out, id) then
				table.insert(out, id)
			end
		end
	end
	if #out == 0 then
		out = MapRegistry.kothRotation()
	end
	return out
end

function MapRotation.new(
	initialMapId: string?,
	rotation: { string }?,
	roundsPerMap: number?,
	shuffle: boolean?,
	seed: number?
): RotationState
	local list = normalizeMaps(rotation)
	local currentId = if initialMapId and MapRegistry.get(initialMapId) then initialMapId else list[1]
	local idx = table.find(list, currentId) or 1
	return {
		maps = list,
		index = idx,
		roundsPerMap = math.max(1, math.floor(roundsPerMap or 1)),
		roundsCompleted = 0,
		shuffle = shuffle == true,
		queuedMap = nil,
		rng = Rng.new(seed or 7919),
	}
end

function MapRotation.current(state: RotationState): string
	return state.maps[state.index] or state.maps[1]
end

function MapRotation.queueNext(state: RotationState, mapId: string): boolean
	if not MapRegistry.get(mapId) then
		return false
	end
	state.queuedMap = mapId
	return true
end

function MapRotation.setCurrent(state: RotationState, mapId: string)
	local idx = table.find(state.maps, mapId)
	if idx then
		state.index = idx
	end
	state.roundsCompleted = 0
	if state.queuedMap == mapId then
		state.queuedMap = nil
	end
end

function MapRotation.peekCandidates(state: RotationState, count: number): { string }
	local candidates: { string } = {}
	local n = #state.maps
	if n == 0 then
		return candidates
	end
	local current = MapRotation.current(state)
	for offset = 1, n do
		local id = state.maps[(state.index + offset - 1) % n + 1]
		if id ~= current or n == 1 then
			table.insert(candidates, id)
			if #candidates >= count then
				break
			end
		end
	end
	while #candidates < count and n > 0 do
		table.insert(candidates, state.maps[(#candidates % n) + 1])
	end
	return candidates
end

function MapRotation.shouldSwitchAfterRound(state: RotationState): boolean
	if state.queuedMap ~= nil then
		return true
	end
	return state.roundsCompleted + 1 >= state.roundsPerMap
end

-- Advance round state and return (nextMapId, changedMap).
function MapRotation.advanceRound(state: RotationState): (string, boolean)
	state.roundsCompleted += 1
	local current = MapRotation.current(state)
	if state.queuedMap then
		local chosen = state.queuedMap
		state.queuedMap = nil
		MapRotation.setCurrent(state, chosen)
		return chosen, true
	end
	if state.roundsCompleted < state.roundsPerMap then
		return current, false
	end
	state.roundsCompleted = 0
	if #state.maps <= 1 then
		return current, false
	end
	if state.shuffle and #state.maps > 2 then
		local nextIdx = state.index
		while nextIdx == state.index do
			nextIdx = state.rng:NextInteger(1, #state.maps)
		end
		state.index = nextIdx
	else
		state.index = state.index % #state.maps + 1
	end
	local nextId = state.maps[state.index]
	return nextId, nextId ~= current
end

return MapRotation
