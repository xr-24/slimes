--!strict

-- Void parity: pose timing, split guard, the procedural pixel hitbox (ported from OpenGarrison's
-- VoidProceduralHitboxTests) and the goo chunk rules from the Lua.VoidClass plugin.

local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local ArenaMovement = require("../src/shared/Sim/ArenaMovement")
local Combat = require("../src/shared/Sim/CombatState")
local Types = require("../src/shared/Sim/CombatTypes")
local Devolution = require("../src/shared/Sim/DevolutionRules")
local Codec = require("../src/shared/Net/BufferCodec")
local Field = require("../src/shared/Void/VoidField")
local Hitbox = require("../src/shared/Void/VoidHitbox")
local GooChunks = require("../src/shared/Void/GooChunks")
local Rules = require("../src/shared/Void/VoidRules")

local function controls(primary: boolean, alt: boolean, moveX: number?)
	return { moveX = moveX or 0, jump = false, drop = false, primary = primary, alt = alt, slot = 1 }
end

local function check(name: string, test: () -> ())
	local ok, failure = pcall(test)
	if not ok then
		error(`{name}: {failure}`, 0)
	end
	print(`PASS {name}`)
end

check("pose blend rises 2 and falls 1 per source tick, with M1 taking priority", function()
	local state = ArenaMovement.spawn("Red", "Base")
	for tick = 1, 12 do
		state = ArenaMovement.step(state, controls(true, true))
		assert(state.pose == "Split" and state.poseBlend == math.min(12, tick) and state.split)
	end
	state = ArenaMovement.step(state, controls(false, false))
	assert(state.pose == "Split" and state.poseBlend == 11.5 and not state.split)
	for _ = 1, 22 do
		state = ArenaMovement.step(state, controls(false, false))
	end
	assert(state.pose == "Split" and state.poseBlend == 0.5)
	state = ArenaMovement.step(state, controls(false, false))
	assert(state.pose == "Normal" and state.poseBlend == 0)
	-- Switching straight to M2 keeps the accumulated blend, as the plugin does.
	state = ArenaMovement.step(state, controls(true, false))
	state = ArenaMovement.step(state, controls(false, true))
	assert(state.pose == "Melt" and state.poseBlend == 2 and not state.split)
	local embers = ArenaMovement.step(ArenaMovement.spawn("Red", "Magma"), controls(true, false))
	assert(embers.pose == "Normal" and embers.poseBlend == 0 and not embers.split)
end)

check("holding Split resists 30% of combat damage and Melt keeps full speed", function()
	local actor: Types.Actor = {
		userId = 1, kind = "Player", state = ArenaMovement.spawn("Blue", "Base"), combat = Combat.new("Base"),
		equipped = "Base", epoch = 1, falls = 0, aimX = 0, aimY = 0, goo = GooChunks.new(50),
	}
	actor.state = ArenaMovement.step(actor.state, controls(true, false))
	local dealt = Devolution.damage(actor, 10)
	assert(math.abs(dealt - 7) < 1e-9 and math.abs(actor.combat.hp - 43) < 1e-9)
	local walk, melt = ArenaMovement.spawn("Red", "Base"), ArenaMovement.spawn("Red", "Base")
	for _ = 1, 40 do
		walk = ArenaMovement.step(walk, controls(false, false, 1))
		melt = ArenaMovement.step(melt, controls(false, true, 1))
	end
	assert(walk.x == melt.x and melt.pose == "Melt" and melt.poseBlend == 12)
	assert(Rules.SplitDamageScale == 0.70 and Rules.ReabsorbRegenTicks == 180)
end)

local grid = Hitbox.newGrid()
local function params(pose: Hitbox.Pose, blend: number, grounded: boolean, vx: number?, time: number?): Hitbox.Params
	return { time = time or 0, vx = vx or 0, vy = 0, grounded = grounded, facingLeft = false, pose = pose, poseBlend = blend, reabsorb = 0 }
end
local X, Y = 260, 200
local function rifle(p: Hitbox.Params, ox: number, oy: number, dx: number, dy: number, distance: number): number?
	local t = Hitbox.segmentHit(p, grid, X, Y, 1, ox, oy, dx * distance, dy * distance, 0)
	return if t then t * distance else nil
end
local function solid(x: number, y: number): boolean
	return Hitbox.isPointSolid(grid, x, y, X, Y, 1)
end

check("Normal pose hits the torso and chest and misses above the crown", function()
	local p = params("Normal", 0, false)
	Hitbox.evaluate(p, grid)
	assert(rifle(p, 100, Y - 2, 1, 0, 400) ~= nil)
	assert(rifle(p, 100, Y - 20, 1, 0, 400) ~= nil)
	assert(rifle(p, 100, Y - 28, 1, 0, 400) == nil)
end)

check("grounded hover keeps suspended tendrils off the floor row", function()
	local center = 22
	local floorRow = 22 + 24 // 2 - 1
	local waistRow = 22 + 3
	for _, speed in { 0, 180, -180 } do
		for phase = 0, 11 do
			Hitbox.evaluate(params("Normal", 0, true, speed, phase * 0.17), grid)
			assert(Field.isSolid(grid, waistRow * Hitbox.Width + center), `waist empty at {speed} {phase}`)
			for gx = 0, Hitbox.Width - 1 do
				assert(not Field.isSolid(grid, floorRow * Hitbox.Width + gx), `floor row solid at {speed} {phase}`)
			end
		end
	end
end)

check("full Split opens a center channel while the halves and waist still hit", function()
	local p = params("Split", 12, false)
	Hitbox.evaluate(p, grid)
	assert(not solid(X, Y - 6) and not solid(X, Y - 12))
	local down = rifle(p, X, Y - 24, 0, 1, 60) or -1
	assert(down >= 25, `down ray hit at {down}`)
	assert(solid(X - 13, Y - 1) or solid(X + 13, Y - 1))
	assert(rifle(p, 100, Y + 12, 1, 0, 400) ~= nil)
end)

check("full Melt drops the profile so chest shots miss and low shots hit", function()
	local p = params("Melt", 12, false)
	Hitbox.evaluate(p, grid)
	assert(rifle(p, 100, Y - 12, 1, 0, 400) == nil)
	assert(rifle(p, 100, Y - 4, 1, 0, 400) == nil)
	assert(rifle(p, 100, Y + 18, 1, 0, 400) ~= nil)
end)

check("the silhouette is 2 × 2 quantized with braided cords and partial-split ichor bridges", function()
	for _, case in { { "Normal", 0 }, { "Split", 12 }, { "Melt", 12 } } do
		Hitbox.evaluate(params(case[1] :: Hitbox.Pose, case[2] :: number, false), grid)
		for cy = 0, Hitbox.Height - 1 do
			for cx = 0, Hitbox.Width - 1 do
				local bx, by = X - Hitbox.OriginX + cx * 2 + 0.5, Y - Hitbox.OriginY + cy * 2 + 0.5
				local s = solid(bx, by)
				assert(s == solid(bx + 1, by) and s == solid(bx, by + 1) and s == solid(bx + 1, by + 1))
			end
		end
	end
	Hitbox.evaluate(params("Split", 12, false), grid)
	local count = 0
	local low: number = math.huge
	local high: number = -math.huge
	for i = 0, Hitbox.Width * Hitbox.Height - 1 do
		if Field.kind(grid, i) == Field.BraidedCord and Field.isSolid(grid, i) then
			count += 1
			low = math.min(low, Field.cordDepthAt(grid, i))
			high = math.max(high, Field.cordDepthAt(grid, i))
		end
	end
	assert(count > 10 and low < -0.2 and high > 0.2, `{count} cords, depth [{low}, {high}]`)
	Hitbox.evaluate(params("Split", 4, false), grid)
	local exposed = false
	for i = 0, Hitbox.Width * Hitbox.Height - 1 do
		exposed = exposed or (Field.kind(grid, i) == Field.ExposedCore and Field.isSolid(grid, i))
	end
	assert(exposed)
end)

check("hits of 4+ shed one goo chunk each, up to four, but never while crawling", function()
	local goo = GooChunks.new(50)
	local px, py = 700, 536
	GooChunks.sourceTick(goo, Arena, px, py, true, 50, false, false, 900)
	GooChunks.sourceTick(goo, Arena, px, py, true, 47, false, false, 900)
	assert(#goo.chunks == 0)
	GooChunks.sourceTick(goo, Arena, px, py, true, 20, false, false, 900)
	assert(#goo.chunks == 1 and goo.chunks[1].tier == 4 and goo.chunks[1].ttl == 299)
	for hp = 15, 0, -5 do
		GooChunks.sourceTick(goo, Arena, px, py, true, hp, false, false, 900)
	end
	assert(#goo.chunks == 4 and goo.chunks[1].sequence == 2)
	local crawling = GooChunks.new(30)
	GooChunks.sourceTick(crawling, Arena, px, py, true, 30, true, false, 900)
	GooChunks.sourceTick(crawling, Arena, px, py, true, 10, true, false, 900)
	assert(#crawling.chunks == 0)
end)

check("devolution chunks bounce, settle, crawl back and heal when reabsorbed", function()
	local goo = GooChunks.new(1)
	local px, py = 700, 536
	GooChunks.spawnDevolution(goo, px, py)
	assert(#goo.chunks == 3 and goo.chunks[2].tier == 2 and goo.chunks[1].vx < 0 and goo.chunks[3].vx > 0)
	-- Keep Void away until every chunk has landed on the west floor.
	for _ = 1, 40 do
		GooChunks.sourceTick(goo, Arena, 100, py, true, 1, true, false, 900)
	end
	for _, chunk in goo.chunks do
		assert(chunk.grounded and math.abs(chunk.y - 558) < 0.5, `chunk at {chunk.x}, {chunk.y}`)
	end
	local healed = 0
	for _ = 1, 200 do
		healed += GooChunks.sourceTick(goo, Arena, px, py, true, 1, true, false, 900)
	end
	assert(healed == 3 and #goo.chunks == 0 and goo.reabsorbSequence == 3)
end)

check("goo chunk rows survive the snapshot codec", function()
	local pages = Codec.encodeSnapshot({
		tick = 9, time = 4, players = {}, projectiles = {}, effects = {},
		goo = { { owner = -1000001, team = "Blue", x = 700.5, y = 558, vx = -1.25, vy = 3.5, tier = 6, grounded = true, seek = -1, sequence = 250 } },
	})
	local page = assert(Codec.decodeSnapshotPage(pages[1]))
	local chunk = page.goo[1]
	assert(chunk.owner == -1000001 and chunk.team == "Blue" and chunk.x == 700.5 and chunk.y == 558)
	assert(chunk.vx == -1.25 and chunk.vy == 3.5 and chunk.tier == 6 and chunk.grounded and chunk.seek == -1 and chunk.sequence == 250)
end)

check("elemental bodies retain their visible mass through takeoff and the apex", function()
	local Body = require("../src/shared/Void/VoidBody")
	local Raster = require("../src/shared/Void/VoidRaster")
	local Profiles = require("../src/shared/Void/RigProfile")
	local PlayerState = require("../src/shared/Sim/PlayerState")
	for _, name in { "Magma", "Ice", "Water", "Tempest", "Gale", "Geode", "Bloom" } :: { "Magma" | "Ice" | "Water" | "Tempest" | "Gale" | "Geode" | "Bloom" } do
		local body, canvas = Body.new(Profiles.ByName[name]), Raster.newCanvas()
		assert(canvas.grid.w == 76 and canvas.grid.h == 60)
		local state = PlayerState.new(700, 536, "Red", name)
		local resting = 0
		for tick = 1, 90 do
			state = ArenaMovement.step(state, {
				moveX = if tick > 60 then 1 else 0, jump = tick == 61,
				drop = false, primary = false, alt = false, slot = 1,
			})
			Body.advance(Arena, body, {
				x = state.x, y = state.y, simY = state.y, vx = state.vx, vy = state.vy,
				grounded = state.grounded, facingLeft = false, aimRadians = 0, primordial = true,
				pose = "Normal", poseBlend = 0, scale = 1, health = 120, reabsorb = 0, alive = true,
			}, 1 / 60, tick / 60)
			if tick >= 60 and tick % 3 == 0 then
				Raster.rasterize(Arena, body, canvas, "Red", state.x, state.y)
				-- Count the chest region only. Shed droplets and floor residue
				-- should not mask a collapsing body.
				local cells = 0
				for y = 24, 41 do
					for x = 31, 45 do
						if buffer.readu32(canvas.colors, (y * canvas.grid.w + x) * 4) ~= 0 then
							cells += 1
						end
					end
				end
				if tick == 60 then
					resting = cells
					assert(resting > 80, `{name} missing at rest`)
				else
					assert(not state.grounded and cells > resting * 0.5, `{name} tick {tick}: {cells}/{resting}`)
				end
			end
		end
	end
end)

check("Bloom runs without shedding debris and the whip stays attached", function()
	local Art = require("../src/shared/Slimes/AttackRaster")
	local Canvas = require("../src/shared/Void/VoidCompositor")
	local Body = require("../src/shared/Void/VoidBody")
	local Profiles = require("../src/shared/Void/RigProfile")
	local body = Body.new(Profiles.ByName.Bloom)
	for tick = 1, 90 do
		local x = 500 + math.min(tick, 60)*3
		Body.advance(Arena,body,{
			x=x, y=536, simY=536, vx=if tick <= 60 then 180 else 0, vy=0, grounded=true,
			facingLeft=false, aimRadians=0, primordial=true, pose="Normal", poseBlend=0,
			scale=1, health=120, reabsorb=0, alive=true,
		},1/60,tick/60)
		assert(#body.squibs == 0 and body.floorCount == 0)
	end
	local c = Canvas.new(420, 180)
	for _, dir in {-1,1} do
		for _, reach in {0.25,0.5,1} do
			Canvas.begin(c,0,0)
			Art.vine(c,210,90,210+dir*120,90,0,reach)
			local rect = c.current
			Canvas.finish(c)
			local tip = 210+dir*120*reach
			assert(rect.x0 >= math.min(210,tip)-6 and rect.x1 <= math.max(210,tip)+6)
			assert(rect.y0 >= 82 and rect.y1 <= 98)
			assert(rect.x1-rect.x0 >= 120*reach)
		end
	end
end)

check("every shared module loads", function()
	local _ = require("../src/shared/Config/PaletteRegistry")
	local _ = require("../src/shared/Slimes/SlimePalette")
	local _ = require("../src/shared/Slimes/SlimeBody")
	local _ = require("../src/shared/Slimes/SlimeRaster")
	local _ = require("../src/shared/Void/VoidCompositor")
	local _ = require("../src/shared/Void/VoidPalette")
	local _ = require("../src/shared/Void/RigProfile")
	local _ = require("../src/shared/Void/RigElements")
end)
