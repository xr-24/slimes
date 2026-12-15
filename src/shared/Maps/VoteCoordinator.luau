--!strict

-- Pure-Luau vote coordinator supporting both end-of-round map votes (multi-option)
-- and mid-round RTV / map-change votes (yes/no threshold with cooldown).

export type VoteKind = "MapVote" | "RTV"

export type VoteOption = {
	id: string,
	label: string,
	votes: number,
}

export type ActiveVote = {
	id: number,
	kind: VoteKind,
	title: string,
	options: { VoteOption },
	ballots: { [number]: number },
	ticksRemaining: number,
	durationTicks: number,
	eligibleCount: number,
}

export type VoteResolution = {
	kind: VoteKind,
	passed: boolean,
	winnerId: string?,
	winnerLabel: string?,
}

export type Coordinator = {
	active: ActiveVote?,
	cooldownTicks: number,
	nextId: number,
	startMapVote: (options: { { id: string, label: string } }, durationTicks: number, eligibleCount: number) -> ActiveVote,
	startRtv: (initiatorId: number, targetMapId: string, targetLabel: string, durationTicks: number, eligibleCount: number) -> (boolean, string?),
	cast: (userId: number, optionIndex: number) -> boolean,
	step: (eligibleCount: number) -> VoteResolution?,
	clear: () -> (),
}

local VoteCoordinator = {}

function VoteCoordinator.new(): Coordinator
	local coord: Coordinator

	local function resolve(current: ActiveVote): VoteResolution
		coord.active = nil
		if current.kind == "RTV" then
			local yes = current.options[1].votes
			local no = current.options[2].votes
			local needed = math.max(1, math.floor(current.eligibleCount / 2) + 1)
			local passed = yes >= needed and yes > no
			coord.cooldownTicks = if passed then 600 else 1800
			return {
				kind = "RTV",
				passed = passed,
				winnerId = if passed then current.options[1].id else nil,
				winnerLabel = if passed then current.options[1].label else nil,
			}
		end

		local bestIndex = 1
		local bestVotes = -1
		for idx, opt in current.options do
			if opt.votes > bestVotes then
				bestVotes = opt.votes
				bestIndex = idx
			end
		end
		local winner = current.options[bestIndex]
		return {
			kind = "MapVote",
			passed = winner ~= nil,
			winnerId = if winner then winner.id else nil,
			winnerLabel = if winner then winner.label else nil,
		}
	end

	local function recount(current: ActiveVote)
		for _, opt in current.options do
			opt.votes = 0
		end
		for _, choice in current.ballots do
			local opt = current.options[choice]
			if opt then
				opt.votes += 1
			end
		end
	end

	coord = {
		active = nil :: ActiveVote?,
		cooldownTicks = 0,
		nextId = 0,
		startMapVote = function(options: { { id: string, label: string } }, durationTicks: number, eligibleCount: number): ActiveVote
			coord.nextId += 1
			local list: { VoteOption } = {}
			for _, item in options do
				table.insert(list, { id = item.id, label = item.label, votes = 0 })
			end
			local vote: ActiveVote = {
				id = coord.nextId,
				kind = "MapVote",
				title = "VOTE NEXT MAP",
				options = list,
				ballots = {},
				ticksRemaining = math.max(1, durationTicks),
				durationTicks = math.max(1, durationTicks),
				eligibleCount = math.max(1, eligibleCount),
			}
			coord.active = vote
			return vote
		end,
		startRtv = function(initiatorId: number, targetMapId: string, targetLabel: string, durationTicks: number, eligibleCount: number): (boolean, string?)
			if coord.active ~= nil then
				return false, "A vote is already active."
			end
			if coord.cooldownTicks > 0 then
				return false, "Vote cooldown active."
			end
			coord.nextId += 1
			local vote: ActiveVote = {
				id = coord.nextId,
				kind = "RTV",
				title = "CHANGE MAP TO " .. string.upper(targetLabel) .. "?",
				options = {
					{ id = targetMapId, label = "YES", votes = 1 },
					{ id = "no", label = "NO", votes = 0 },
				},
				ballots = { [initiatorId] = 1 },
				ticksRemaining = math.max(1, durationTicks),
				durationTicks = math.max(1, durationTicks),
				eligibleCount = math.max(1, eligibleCount),
			}
			coord.active = vote
			return true, nil
		end,
		cast = function(userId: number, optionIndex: number): boolean
			local current = coord.active
			if not current then
				return false
			end
			if optionIndex < 1 or optionIndex > #current.options then
				return false
			end
			if current.ballots[userId] == optionIndex then
				return false
			end
			current.ballots[userId] = optionIndex
			recount(current)
			return true
		end,
		step = function(eligibleCount: number): VoteResolution?
			coord.cooldownTicks = math.max(0, coord.cooldownTicks - 1)
			local current = coord.active
			if not current then
				return nil
			end
			current.eligibleCount = math.max(1, eligibleCount)
			current.ticksRemaining -= 1
			local totalVotes = 0
			for _ in current.ballots do
				totalVotes += 1
			end
			if current.kind == "RTV" then
				local needed = math.max(1, math.floor(current.eligibleCount / 2) + 1)
				if current.options[1].votes >= needed then
					return resolve(current)
				end
				if current.options[2].votes > current.eligibleCount - needed then
					return resolve(current)
				end
			elseif totalVotes >= current.eligibleCount and current.eligibleCount > 0 then
				return resolve(current)
			end
			if current.ticksRemaining <= 0 then
				return resolve(current)
			end
			return nil
		end,
		clear = function()
			coord.active = nil
		end,
	}

	return coord
end

return VoteCoordinator
