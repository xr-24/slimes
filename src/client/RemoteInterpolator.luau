--!strict

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")

type Sample = { time: number, player: Packets.PlayerSnapshot }
export type Track = { Sample }

local RemoteInterpolator = {}
local MAX_EXTRAPOLATION_SECONDS = 0.05

local function position(player: Packets.PlayerSnapshot): Vector2
	return Vector2.new(player.state.x, player.state.y)
end

local function aim(player: Packets.PlayerSnapshot): Vector2
	return Vector2.new(player.aimX, player.aimY)
end

function RemoteInterpolator.push(track: Track, time: number, player: Packets.PlayerSnapshot)
	if #track > 0 and time <= track[#track].time then
		track[#track] = { time = time, player = player }
	else
		table.insert(track, { time = time, player = player })
	end
	if #track > 14 then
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
	if not second then
		local dt = math.clamp(time - first.time, 0, MAX_EXTRAPOLATION_SECONDS)
		local vel = Vector2.new(player.state.vx, player.state.vy)
		return player, position(player) + vel * dt, aim(player)
	end
	if player.epoch ~= second.player.epoch or player.state.formId ~= second.player.state.formId or time <= first.time then
		return player, position(player), aim(player)
	end

	local span = second.time - first.time
	if span <= 1e-5 then
		return second.player, position(second.player), aim(second.player)
	end
	local blend = math.clamp((time - first.time) / span, 0, 1)
	return player, position(player):Lerp(position(second.player), blend), aim(player):Lerp(aim(second.player), blend)
end

return RemoteInterpolator
