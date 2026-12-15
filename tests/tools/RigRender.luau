--!strict

-- Offline render harness for the elemental slimes on Void's rig. Prints frames for void_sheet.py.
-- Run: luau tests/tools/RigRender.luau > frames.txt

local Arena = require("../../src/shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("../../src/shared/Sim/ArenaMovement")
local PlayerState = require("../../src/shared/Sim/PlayerState")
local Relics = require("../../src/shared/Config/RelicRegistry")
local Body = require("../../src/shared/Void/VoidBody")
local Raster = require("../../src/shared/Void/VoidRaster")
local RigProfile = require("../../src/shared/Void/RigProfile")
local RigElements = require("../../src/shared/Void/RigElements")
local Compositor = require("../../src/shared/Void/VoidCompositor")

type Step = { ticks: number, moveX: number, jump: boolean?, fire: boolean?, special: boolean?, crawl: boolean?,
	aim: number?, hit: number?, shots: { number }, label: string }

-- Pass -a motion to sample every second tick for a 30 fps preview.
local motion = ... == "motion"
local W, H = if motion then 96 else 168, if motion then 84 else 132
local comp = Compositor.new(W, H)

local function hex(b: buffer): string
	local parts = table.create(buffer.len(b))
	for i = 0, buffer.len(b) - 1 do
		parts[i + 1] = string.format("%02x", buffer.readu8(b, i))
	end
	return table.concat(parts)
end

local function scenario(name: "Magma" | "Ice" | "Water", team: "Red" | "Blue", startX: number, steps: { Step })
	local form = name :: Relics.FormId
	local state = ArenaMovement.step(PlayerState.new(startX, 536, team, form), ArenaMovement.Idle)
	local body = Body.new(RigProfile.ByName[name])
	local canvas = Raster.newCanvas()
	local clock, hp = 2, Relics.Forms[form].maxHealth
	local tar = RigElements.residueColors(name, team)
	for _, s in steps do
		for i = 1, s.ticks do
			state = ArenaMovement.step(state, { moveX = s.moveX, jump = s.jump == true, drop = false, primary = false, alt = false, slot = 1 })
			if s.hit and i == s.hit then
				hp -= 30
			end
			clock += 1 / 60
			local aim = s.aim or (if s.moveX < 0 then math.pi else 0)
			Body.advance(Arena, body, {
				x = state.x, y = state.y, simY = state.y, vx = state.vx, vy = state.vy, grounded = state.grounded,
				facingLeft = math.cos(aim) < 0, aimRadians = aim, primordial = true,
				pose = if s.crawl then "Melt" else "Normal", poseBlend = if s.crawl then 12 else 0,
				scale = 1, health = hp, reabsorb = 0, alive = true, firing = s.fire == true, special = s.special == true,
			}, 1 / 60, clock)
			if (motion and body.simTick % 2 == 0) or (not motion and table.find(s.shots, i)) then
				local ox = math.floor((state.x - W / 2) / 2) * 2
				local oy = math.floor((state.y - H * (if motion then 0.56 else 0.62)) / 2) * 2
				Compositor.begin(comp, ox, oy)
				buffer.fill(comp.pixels, 0, 0)
				Raster.rasterize(Arena, body, canvas, team, state.x, state.y)
				Compositor.worldTar(comp, body, canvas.baseGx, canvas.baseGy, 1, tar)
				Compositor.body(comp, canvas)
				print(string.format("FRAME %s_%s_%s_t%d %d %d %d %d %s", name, team, s.label, i, ox, oy, W, H, hex(comp.pixels)))
			end
		end
	end
end

local up = -math.pi / 5
for _, name in { "Magma", "Ice", "Water" } :: { "Magma" | "Ice" | "Water" } do
	for _, team in { "Red", "Blue" } :: { "Red" | "Blue" } do
		local steps: { Step } = {
			{ ticks = 70, moveX = 0, shots = { 40, 70 }, label = "idle" },
			{ ticks = 45, moveX = 1, shots = { 20, 45 }, label = "walk" },
			{ ticks = 15, moveX = 0, shots = { 6 }, label = "brake" },
			{ ticks = 40, moveX = 0, fire = true, aim = up, shots = { 25, 40 }, label = "fire" },
			{ ticks = 45, moveX = 1, jump = true, shots = { 6, 16, 28, 38 }, label = "jump" },
			{ ticks = 30, moveX = 0, hit = 3, shots = { 3, 10, 30 }, label = "land" },
			{ ticks = 45, moveX = 1, crawl = true, shots = { 25, 45 }, label = "crawl" },
			{ ticks = 30, moveX = 0, shots = { 30 }, label = "rise" },
		}
		if name ~= "Magma" then
			table.insert(steps, { ticks = 50, moveX = 0, special = true, aim = 0.3, shots = { 14, 50 }, label = "special" })
		end
		if motion then
			local sequence: { Step } = {
				{ ticks = 72, moveX = 0, shots = {}, label = "idle" },
				{ ticks = 36, moveX = 1, shots = {}, label = "glide" },
				{ ticks = 42, moveX = 0, fire = true, aim = up, shots = {}, label = "fire" },
				{ ticks = 42, moveX = -1, jump = true, shots = {}, label = "jump" },
				{ ticks = 30, moveX = 0, aim = math.pi, hit = 9, shots = {}, label = "land" },
				{ ticks = 54, moveX = 0, special = name ~= "Magma", fire = name == "Magma", aim = 0.15, shots = {}, label = "action" },
				{ ticks = 36, moveX = 0, shots = {}, label = "rest" },
			}
			steps = sequence
		end
		scenario(name, team, if team == "Red" then 700 else 760, steps)
	end
end
