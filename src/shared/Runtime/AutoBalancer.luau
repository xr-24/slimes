--!strict

-- Port of SGG's Server/Runtime/AutoBalancer.cs:
-- Detects sustained team imbalances (>= 2 difference), shifting bots first before
-- falling back to the most recently joined or devolved human player.

local Collision = require("../Sim/WorldCollision")

export type Candidate = {
	userId: number,
	team: Collision.Team,
	isBot: boolean,
	devolved: boolean,
	joinedTick: number,
}

export type BalanceDecision = {
	userId: number,
	fromTeam: Collision.Team,
	toTeam: Collision.Team,
	isBot: boolean,
}

local AutoBalancer = {}

function AutoBalancer.new(graceTicks: number?)
	local thresholdTicks = graceTicks or 300
	local imbalanceTicks = 0
	local lastAlertTick = -math.huge

	local function pickCandidate(candidates: { Candidate }, heavyTeam: Collision.Team): Candidate?
		local best: Candidate? = nil
		for _, c in candidates do
			if c.team == heavyTeam then
				if not best then
					best = c
				elseif c.isBot ~= best.isBot then
					if c.isBot then
						best = c
					end
				elseif c.devolved ~= best.devolved then
					if c.devolved then
						best = c
					end
				elseif c.joinedTick > best.joinedTick then
					best = c
				elseif c.joinedTick == best.joinedTick and c.userId < best.userId then
					best = c
				end
			end
		end
		return best
	end

	local function check(tick: number, candidates: { Candidate }, immediate: boolean?): BalanceDecision?
		local redCount, blueCount = 0, 0
		for _, c in candidates do
			if c.team == "Red" then
				redCount += 1
			else
				blueCount += 1
			end
		end
		local diff = math.abs(redCount - blueCount)
		if diff < 2 then
			imbalanceTicks = 0
			return nil
		end
		local heavyTeam: Collision.Team = if redCount > blueCount then "Red" else "Blue"
		local lightTeam: Collision.Team = if heavyTeam == "Red" then "Blue" else "Red"

		-- Bots can always be balanced immediately without waiting for the human grace timer.
		local picked = pickCandidate(candidates, heavyTeam)
		if not picked then
			return nil
		end
		if picked.isBot or immediate then
			imbalanceTicks = 0
			lastAlertTick = tick
			return { userId = picked.userId, fromTeam = heavyTeam, toTeam = lightTeam, isBot = picked.isBot }
		end

		imbalanceTicks += 1
		if imbalanceTicks >= thresholdTicks and tick - lastAlertTick >= 180 then
			imbalanceTicks = 0
			lastAlertTick = tick
			return { userId = picked.userId, fromTeam = heavyTeam, toTeam = lightTeam, isBot = false }
		end
		return nil
	end

	local function reset()
		imbalanceTicks = 0
	end

	return {
		check = check,
		reset = reset,
	}
end

return AutoBalancer
