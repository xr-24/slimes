--!strict
-- Team Deathmatch (TDM) and Free-For-All (FFA) match progression using Hill.View state.

local Hill = require("./HillMatch")
local Types = require("./CombatTypes")
local TeamTypes = require("./WorldCollision")

type Team = TeamTypes.Team

local DeathmatchMatch = {}
DeathmatchMatch.Setup = 300 -- 5s
DeathmatchMatch.Duration = 18000 -- 5 minutes
DeathmatchMatch.Victory = 480 -- 8s
DeathmatchMatch.TdmLimit = 25
DeathmatchMatch.FfaLimit = 15

function DeathmatchMatch.new(round: number, isFfa: boolean): Hill.View
	local limit = if isFfa then DeathmatchMatch.FfaLimit else DeathmatchMatch.TdmLimit
	return {
		round = round,
		phase = if round == 0 then "Waiting" else "Setup",
		timer = DeathmatchMatch.Setup,
		red = 0,
		blue = if isFfa then limit else 0,
		owner = nil,
		taking = nil,
		progress = limit,
		contested = false,
		drops = Hill.buildDrops(if isFfa then 300 else 600),
	}
end

function DeathmatchMatch.recordKill(
	v: Hill.View,
	isFfa: boolean,
	attackerTeam: Team,
	killerKills: number,
	isTie: boolean
)
	if not Hill.active(v) then
		return
	end
	if isFfa then
		if killerKills > v.red then
			v.red = killerKills
		end
		if killerKills >= DeathmatchMatch.FfaLimit or (v.phase == "Overtime" and not isTie) then
			v.owner = attackerTeam
			v.phase = "Victory"
			v.timer = DeathmatchMatch.Victory
		end
	else
		if attackerTeam == "Red" then
			v.red += 1
		else
			v.blue += 1
		end
		if v.red >= DeathmatchMatch.TdmLimit or v.blue >= DeathmatchMatch.TdmLimit then
			v.owner = if v.red >= v.blue then "Red" else "Blue"
			v.phase = "Victory"
			v.timer = DeathmatchMatch.Victory
		elseif v.phase == "Overtime" and v.red ~= v.blue then
			v.owner = if v.red > v.blue then "Red" else "Blue"
			v.phase = "Victory"
			v.timer = DeathmatchMatch.Victory
		end
	end
end

function DeathmatchMatch.step(
	v: Hill.View,
	isFfa: boolean,
	actors: { [number]: Types.Actor },
	members: { [number]: Hill.Member },
	leaderKills: number,
	isTie: boolean,
	leaderTeam: Team?
)
	if v.phase == "Waiting" then
		return
	end
	if v.phase == "Setup" then
		v.timer -= 1
		if v.timer <= 0 then
			v.phase = "Live"
			v.timer = DeathmatchMatch.Duration
		end
		return
	end
	if v.phase == "Victory" then
		v.timer -= 1
		return
	end

	for _, member in members do
		member.prime = math.max(0, member.prime - 1)
	end
	Hill.collectDrops(v, actors, members, isFfa)

	if isFfa then
		v.red = leaderKills
	end

	if v.phase == "Live" then
		v.timer = math.max(0, v.timer - 1)
		if v.timer == 0 then
			if isFfa then
				if not isTie and leaderKills > 0 and leaderTeam then
					v.owner = leaderTeam
					v.phase = "Victory"
					v.timer = DeathmatchMatch.Victory
				else
					v.phase = "Overtime"
				end
			else
				if v.red ~= v.blue then
					v.owner = if v.red > v.blue then "Red" else "Blue"
					v.phase = "Victory"
					v.timer = DeathmatchMatch.Victory
				else
					v.phase = "Overtime"
				end
			end
		end
	end
end

return DeathmatchMatch
