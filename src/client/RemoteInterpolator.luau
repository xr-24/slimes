--!strict

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")

type Sample = { time: number, player: Packets.PlayerSnapshot }
export type Track = { Sample }

local RemoteInterpolator = {}

local function position(player: Packets.PlayerSnapshot): Vector2
	return Vector2.new(player.state.x, player.state.y)
end

local function aim(player: Packets.PlayerSnapshot): Vector2
	return Vector2.new(player.aimX, player.aimY)
end

function RemoteInterpolator.push(track: Track, time: number, player: Packets.PlayerSnapshot)
	table.insert(track, { time = time, player = player })
	if #track > 12 then
		table.remove(track, 1)
	end
end

function RemoteInterpolator.sample(track: Track, time: number): (Packets.PlayerSnapshot, Vector2, Vector2)
	while #track > 1 and track[2].time <= time do
		table.remove(track, 1)
	end

	local first = track[1]
	local second = track[2]
	local player = first.player
	if not second or player.epoch ~= second.player.epoch or player.state.formId ~= second.player.state.formId or time <= first.time then
		return player, position(player), aim(player)
	end

	local blend = math.clamp((time - first.time) / (second.time - first.time), 0, 1)
	return player, position(player):Lerp(position(second.player), blend), aim(player):Lerp(aim(second.player), blend)
end

return RemoteInterpolator
