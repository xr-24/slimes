--!strict

-- Offline render harness for the elemental slimes. Prints frames for void_sheet.py.
-- Run: luau tests/tools/SlimeRender.luau > frames.txt

local Arena = require("../../src/shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("../../src/shared/Sim/ArenaMovement")
local PlayerState = require("../../src/shared/Sim/PlayerState")
local Body = require("../../src/shared/Slimes/SlimeBody")
local Raster = require("../../src/shared/Slimes/SlimeRaster")
local Compositor = require("../../src/shared/Void/VoidCompositor")

type Step = { ticks: number, moveX: number, jump: boolean?, fire: boolean?, special: boolean?, aim: number?, hit: number?, shots: { number }, label: string }

local W, H = 168, 132
local comp = Compositor.new(W, H)

local function hex(b: buffer): string
	local parts = table.create(buffer.len(b))
	for i = 0, buffer.len(b) - 1 do
		parts[i + 1] = string.format("%02x", buffer.readu8(b, i))
	end
	return table.concat(parts)
end

local function scenario(element: Body.Element, team: "Red" | "Blue", startX: number, steps: { Step })
	local state = ArenaMovement.step(PlayerState.new(startX, 536, team, element), ArenaMovement.Idle)
	local body = Body.new(element)
	local canvas = Raster.newCanvas()
	local clock, hp = 2, 120
	for _, s in steps do
		for i = 1, s.ticks do
			state = ArenaMovement.step(state, { moveX = s.moveX, jump = s.jump == true, drop = false, primary = false, alt = false, slot = 1 })
			if s.hit and i == s.hit then
				hp -= 20
			end
			clock += 1 / 60
			local aim = s.aim or (if s.moveX < 0 then math.pi else 0)
			Body.advance(Arena, body, {
				x = state.x, y = state.y, simY = state.y, vx = state.vx, vy = state.vy, grounded = state.grounded,
				facingLeft = math.cos(aim) < 0, aimRadians = aim, scale = 1, health = hp,
				firing = s.fire == true, special = s.special == true, alive = true,
			}, 1 / 60, clock)
			if table.find(s.shots, i) then
				local ox = math.floor((state.x - W / 2) / 2) * 2
				local oy = math.floor((state.y - H * 0.62) / 2) * 2
				Compositor.begin(comp, ox, oy)
				buffer.fill(comp.pixels, 0, 0)
				Raster.drawResidue(comp, body, team)
				Raster.rasterize(Arena, body, canvas, team, state.x, state.y)
				Compositor.body(comp, canvas)
				Raster.drawParticles(comp, body, team)
				print(string.format("FRAME %s_%s_%s_t%d %d %d %d %d %s", element, team, s.label, i, ox, oy, W, H, hex(comp.pixels)))
			end
		end
	end
end

local up = -math.pi / 4
for _, element in { "Magma", "Ice", "Water" } :: { Body.Element } do
	for _, team in { "Red", "Blue" } :: { "Red" | "Blue" } do
		local steps: { Step } = {
			{ ticks = 60, moveX = 0, shots = { 40, 60 }, label = "idle" },
			{ ticks = 40, moveX = 1, shots = { 30 }, label = "walk" },
			{ ticks = 30, moveX = 0, fire = true, aim = up, shots = { 20, 30 }, label = "fire" },
			{ ticks = 40, moveX = 1, jump = true, shots = { 8, 20, 32 }, label = "jump" },
			{ ticks = 30, moveX = 0, hit = 2, shots = { 4, 24 }, label = "land" },
		}
		if element ~= "Magma" then
			table.insert(steps, { ticks = 50, moveX = 0, special = true, aim = 0.3, shots = { 12, 50 }, label = "special" })
		end
		scenario(element, team, if team == "Red" then 700 else 760, steps)
	end
end
