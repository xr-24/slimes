--!strict

-- Interpolates replicated goo chunks between snapshots and draws them into the world canvas.

local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Types = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local Goo = require("@game/ReplicatedStorage/Shared/Void/VoidGoo")
local Compositor = require("@game/ReplicatedStorage/Shared/Void/VoidCompositor")

type Track = { view: Types.GooView, previous: Vector2, position: Vector2, time: number, step: number }

local GooRenderer = {}

function GooRenderer.new()
	local tracks: { [string]: Track } = {}
	local patch = Goo.newPatch()
	local lastTime = 0

	local function push(time: number, chunks: { Types.GooView })
		local seen: { [string]: boolean } = {}
		local step = math.clamp(time - lastTime, 1 / 60, 0.12)
		lastTime = time
		for _, view in chunks do
			local key = `{view.owner}:{view.sequence}`
			seen[key] = true
			local position = Vector2.new(view.x, view.y)
			local track = tracks[key]
			if track then
				track.previous, track.position, track.view, track.time, track.step = track.position, position, view, time, step
			else
				tracks[key] = { view = view, previous = position, position = position, time = time, step = step }
			end
		end
		for key in tracks do
			if not seen[key] then
				tracks[key] = nil
			end
		end
	end

	local function draw(comp: Compositor.Compositor, now: number)
		for _, track in tracks do
			local view = track.view
			local p = track.previous:Lerp(track.position, math.clamp((now - track.time) / track.step, 0, 1))
			Goo.rasterize(Arena, patch, p.X, p.Y, p.X, p.Y, view.vx, view.vy, view.tier, view.seek, view.grounded, -1,
				now + view.sequence * 0.217, view.team, view.core)
			Compositor.goo(comp, patch)
		end
	end

	local function clear()
		table.clear(tracks)
		lastTime = 0
	end

	return { push = push, draw = draw, clear = clear }
end

return GooRenderer
