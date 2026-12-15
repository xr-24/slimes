--!strict

-- Offline render harness: drives the shared movement sim and the ported Void renderer, then
-- prints frames as hex for tests/tools/void_sheet.py to assemble into a PNG contact sheet.
-- Run: luau tests/tools/VoidRender.luau > frames.txt

local Arena = require("../../src/shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("../../src/shared/Sim/ArenaMovement")
local PlayerState = require("../../src/shared/Sim/PlayerState")
local Body = require("../../src/shared/Void/VoidBody")
local Raster = require("../../src/shared/Void/VoidRaster")
local Goo = require("../../src/shared/Void/VoidGoo")
local GooChunks = require("../../src/shared/Void/GooChunks")
local Compositor = require("../../src/shared/Void/VoidCompositor")
local VoidRules = require("../../src/shared/Void/VoidRules")

type Input = { moveX: number, jump: boolean, drop: boolean, primary: boolean, alt: boolean, slot: number }
local function input(moveX: number, jump: boolean?, primary: boolean?, alt: boolean?): Input
	return { moveX = moveX, jump = jump == true, drop = false, primary = primary == true, alt = alt == true, slot = 1 }
end

local W, H = 168, 132
local canvas = Raster.newCanvas()
local patch = Goo.newPatch()
local comp = Compositor.new(W, H)

local function hex(b: buffer): string
	local parts = table.create(buffer.len(b))
	for i = 0, buffer.len(b) - 1 do
		parts[i + 1] = string.format("%02x", buffer.readu8(b, i))
	end
	return table.concat(parts)
end

local function emit(label: string, centerX: number, centerY: number)
	local ox = math.floor((centerX - W / 2) / 2) * 2
	local oy = math.floor((centerY - H * 0.62) / 2) * 2
	return ox, oy, label
end

local function frame(label: string, ox: number, oy: number)
	print(string.format("FRAME %s %d %d %d %d %s", label, ox, oy, W, H, hex(comp.pixels)))
end

local function scenario(name: string, team: "Red" | "Blue", form: "Base", startX: number, startY: number,
	script: { { ticks: number, input: Input, shots: { number }?, label: string? } }, opts: { devolved: boolean?, hp: number?, goo: boolean? }?)
	local state = PlayerState.new(startX, startY, team, form)
	state = ArenaMovement.step(state, input(0))
	local body = Body.new()
	local options: { devolved: boolean?, hp: number?, goo: boolean? } = opts or { devolved = false }
	local hp = options.hp or 50
	if options.devolved then
		state.devolved = true
		state.scale = VoidRules.recoveryScale(hp, 50)
	end
	local goo = GooChunks.new(hp)
	if options.goo then
		GooChunks.spawnDevolution(goo, state.x + 30, state.y)
	end
	local clock = 3.0
	local tick = 0
	for _, segment in script do
		local shots = segment.shots or {}
		for i = 1, segment.ticks do
			tick += 1
			local previousX, previousY = state.x, state.y
			state = ArenaMovement.step(state, segment.input)
			if options.devolved then
				state.devolved = true
				state.pose, state.poseBlend = "Melt", 12
			end
			local pickups = 0
			if tick % 2 == 0 then
				pickups = GooChunks.sourceTick(goo, Arena, state.x, state.y, true, hp, options.devolved == true, false, 900)
			end
			if pickups > 0 then
				hp = math.min(50, hp + 3)
			end
			clock += 1 / 60
			local aim = if segment.input.moveX < 0 then math.pi else 0
			Body.advance(Arena, body, {
				x = state.x, y = state.y, simY = state.y, vx = state.vx, vy = state.vy, grounded = state.grounded,
				facingLeft = aim > 1, aimRadians = aim, primordial = true, pose = state.pose, poseBlend = state.poseBlend,
				scale = state.scale, health = hp, reabsorb = goo.reabsorbTicks / 14, alive = true,
			}, 1 / 60, clock)
			if table.find(shots, i) then
				local ox, oy = emit(name, state.x, state.y)
				Compositor.begin(comp, ox, oy)
				buffer.fill(comp.pixels, 0, 0)
				Compositor.worldTar(comp, body, nil, nil)
				for _, chunk in goo.chunks do
					Goo.rasterize(Arena, patch, chunk.x, chunk.y, chunk.x, chunk.y, chunk.vx, chunk.vy, chunk.tier,
						if chunk.seeking then chunk.facing else 0, chunk.grounded, -1, clock + chunk.sequence * 0.217, team)
					Compositor.goo(comp, patch)
				end
				if goo.reabsorbTicks > 0 then
					local progress = 1 - goo.reabsorbTicks / 14
					Goo.rasterize(Arena, patch, state.x + goo.reabsorbDx, state.y + goo.reabsorbDy, state.x,
						state.y - (if state.pose == "Melt" then -5 else 5) * state.scale, 0, 0, goo.reabsorbTier, 0, true, progress, clock, team)
					Compositor.goo(comp, patch)
				end
				Raster.rasterize(Arena, body, canvas, team, state.x, state.y)
				Compositor.body(comp, canvas)
				frame(string.format("%s_%s_t%d", name, segment.label or "", i), ox, oy)
			end
			local _ = previousX + previousY
		end
	end
end

local floorY = 536 -- grounded origin on the west floor (floor top 560 - 24)
scenario("idle", "Red", "Base", 700, floorY, {
	{ ticks = 120, input = input(0), shots = { 30, 60, 90, 120 }, label = "idle" },
})
scenario("walk", "Blue", "Base", 560, floorY, {
	{ ticks = 70, input = input(1), shots = { 20, 40, 55, 70 }, label = "walk" },
	{ ticks = 20, input = input(0), shots = { 8, 20 }, label = "brake" },
})
scenario("split", "Red", "Base", 700, floorY, {
	{ ticks = 40, input = input(0), shots = {}, label = "settle" },
	{ ticks = 40, input = input(0, false, true), shots = { 3, 6, 10, 40 }, label = "split" },
	{ ticks = 30, input = input(1, false, true), shots = { 15, 30 }, label = "splitwalk" },
	{ ticks = 30, input = input(0), shots = { 6, 14, 30 }, label = "reform" },
})
scenario("melt", "Blue", "Base", 600, floorY, {
	{ ticks = 40, input = input(0), shots = {}, label = "settle" },
	{ ticks = 30, input = input(0, false, false, true), shots = { 8, 30 }, label = "melt" },
	{ ticks = 50, input = input(1, false, false, true), shots = { 15, 30, 50 }, label = "crawl" },
	{ ticks = 30, input = input(0), shots = { 10, 30 }, label = "rise" },
})
scenario("jump", "Red", "Base", 560, floorY, {
	{ ticks = 40, input = input(0), shots = {}, label = "settle" },
	{ ticks = 60, input = input(1, true), shots = { 3, 8, 14, 20, 26, 32, 38, 44 }, label = "jump" },
	{ ticks = 40, input = input(0), shots = { 2, 6, 12, 24, 40 }, label = "land" },
})
scenario("devolved", "Blue", "Base", 700, floorY, {
	{ ticks = 80, input = input(1), shots = { 20, 50, 80 }, label = "crawl" },
	{ ticks = 140, input = input(0), shots = { 40, 70, 100, 140 }, label = "reabsorb" },
}, { devolved = true, hp = 12, goo = true })
