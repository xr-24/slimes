--!strict

local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Body = require("../src/shared/Void/VoidBody")
local Raster = require("../src/shared/Void/VoidRaster")
local Goo = require("../src/shared/Void/VoidGoo")
local Comp = require("../src/shared/Void/VoidCompositor")
local RigProfile = require("../src/shared/Void/RigProfile")
local Hill = require("../src/shared/Sim/HillMatch")
local HillRaster = require("../src/shared/Slimes/HillRaster")
local AttackRaster = require("../src/shared/Slimes/AttackRaster")
local WorldRuntime = require("../src/shared/Runtime/WorldRuntime")
local Relics = require("../src/shared/Config/RelicRegistry")

local function hashBuf(buf: buffer): number
	local h = 2166136261
	local len = buffer.len(buf)
	for i = 0, len - 4, 4 do
		local v = buffer.readu32(buf, i)
		if v ~= 0 then
			h = bit32.bxor(h, i)
			h = (h * 16777619) % 4294967296
			h = bit32.bxor(h, v)
			h = (h * 16777619) % 4294967296
		end
	end
	return h
end

local EXPECTED: { [string]: number } = {
	Base = 3652194696,
	Magma = 2141348557,
	Ice = 631773222,
	Water = 1832548760,
	Tempest = 2045058920,
	Gale = 2318425864,
	Geode = 3672488632,
	Bloom = 985452600,
	VoidMelt = 2020087528,
	GooPatch = 844162224,
}

-- 1. Bit-exact parity across all 8 Forms, VoidMelt, GooPatch, and deterministic Hill + Composite pipeline.
Arena.load("koth_basalt")
local forms: { Relics.FormId } = { "Base", "Magma", "Ice", "Water", "Tempest", "Gale", "Geode", "Bloom" }
local c = Comp.new(864, 540)
Comp.begin(c, 380, 140)
local v = Hill.new(1)
v.phase = "Live"
v.drops = {
	{ form = "Magma", wait = 0 },
	{ form = "Ice", wait = 0 },
	{ form = "Base", wait = 0 },
}
HillRaster.draw(c, v, 1.5)
local hillHash = hashBuf(c.pixels)
assert(hillHash ~= 0, "Expected non-empty HillRaster output")
local hillRepeat = Comp.new(864, 540)
Comp.begin(hillRepeat, 380, 140)
HillRaster.draw(hillRepeat, v, 1.5)
assert(hashBuf(hillRepeat.pixels) == hillHash, "HillRaster output must be deterministic")

for i, f in forms do
	local b = Body.new(if f == "Base" then RigProfile.Void else RigProfile.ByName[f])
	local cv = Raster.newCanvas()
	for step = 1, 10 do
		Body.advance(Arena, b, {
			x = 500 + i * 50,
			y = 536,
			simY = 536,
			vx = 60,
			vy = 0,
			grounded = true,
			facingLeft = i > 4,
			aimRadians = 0.25,
			primordial = true,
			pose = if f == "Base" then "Split" else "Normal",
			poseBlend = if f == "Base" then 10 else 0,
			scale = 1,
			health = 100,
			reabsorb = 0,
			alive = true,
			firing = true,
			cast = if f == "Base" or f == "Ice" then 0 else 0.8,
			special = f == "Ice",
		}, 1 / 60, step / 60)
	end
	Raster.rasterize(Arena, b, cv, if i <= 4 then "Red" else "Blue", 500 + i * 50, 536)
	local fh = hashBuf(cv.colors)
	assert(fh == EXPECTED[f], string.format("Form[%s] hash mismatch: got %u, expected %u", f, fh, EXPECTED[f]))
	Comp.worldTar(c, b, cv.baseGx, cv.baseGy, 1)
	Comp.body(c, cv, 1)
end

local vb = Body.new(RigProfile.Void)
local vc = Raster.newCanvas()
for step = 1, 10 do
	Body.advance(Arena, vb, {
		x = 760,
		y = 536,
		simY = 536,
		vx = 80,
		vy = 0,
		grounded = true,
		facingLeft = false,
		aimRadians = 0,
		primordial = true,
		pose = "Melt",
		poseBlend = 12,
		scale = 0.6,
		health = 25,
		reabsorb = 0.5,
		alive = true,
	}, 1 / 60, step / 60)
end
Raster.rasterize(Arena, vb, vc, "Red", 760, 536)
local vmHash = hashBuf(vc.colors)
assert(vmHash == EXPECTED.VoidMelt, string.format("VoidMelt hash mismatch: got %u, expected %u", vmHash, EXPECTED.VoidMelt))
Comp.body(c, vc, 1)

local gp = Goo.newPatch()
Goo.rasterize(Arena, gp, 700, 550, 720, 550, 12, -4, 2, 1, true, -1, 1.5, "Red")
local gooHash = hashBuf(gp.colors)
assert(gooHash == EXPECTED.GooPatch, string.format("GooPatch hash mismatch: got %u, expected %u", gooHash, EXPECTED.GooPatch))
Comp.goo(c, gp, 1)

for s = 1, 5 do
	AttackRaster.shot(c, { id = s, kind = "Flame", team = "Red", x = 700 + s * 12, y = 510, angle = 0.1, age = 5 }, 700 + s * 12, 510, 1.5)
end
AttackRaster.stream(c, "Blue", 620, 510, 740, 495, 1.5, true)
assert(hashBuf(c.pixels) ~= 0, "Expected non-empty FinalComp output")
print("PASS All 10 Form/Void/Goo bit-exact checksums match animation baseline (0 pixel differences)")

-- 2. Verify finishRegions + extractReusable matches full-canvas state with zero ghosting across movement & clears.
local targetScreen = buffer.create(c.width * c.height * 4)
local function applyRegions(comp: Comp.Compositor)
	for _, r in Comp.finishRegions(comp) do
		local sub = Comp.extractReusable(comp, r)
		local rw = r.x1 - r.x0 + 1
		local rh = r.y1 - r.y0 + 1
		for row = 0, rh - 1 do
			buffer.copy(targetScreen, ((r.y0 + row) * comp.width + r.x0) * 4, sub, row * rw * 4, rw * 4)
		end
	end
	assert(hashBuf(targetScreen) == hashBuf(comp.pixels), "Simulated EditableImage upload out of sync with Compositor buffer!")
end

local tc = Comp.new(864, 540)
buffer.fill(targetScreen, 0, 0)
-- Frame 1: draw Magma at x=500
Comp.begin(tc, 380, 140)
local tb = Body.new(RigProfile.ByName.Magma)
local tcv = Raster.newCanvas()
Body.advance(Arena, tb, {
	x = 500, y = 536, simY = 536, vx = 0, vy = 0, grounded = true, facingLeft = false,
	aimRadians = 0, primordial = true, pose = "Normal", poseBlend = 0, scale = 1, health = 100, reabsorb = 0, alive = true,
}, 1 / 60, 0.1)
Raster.rasterize(Arena, tb, tcv, "Red", 500, 536)
Comp.body(tc, tcv, 1)
applyRegions(tc)

-- Frame 2: jump to x=900 (tests old region clear AND new region upload + form swap to Base Split)
tb = Body.new(RigProfile.Void)
Body.advance(Arena, tb, {
	x = 900, y = 536, simY = 536, vx = 50, vy = 0, grounded = true, facingLeft = true,
	aimRadians = 3.1, primordial = true, pose = "Split", poseBlend = 10, scale = 1, health = 50, reabsorb = 0, alive = true,
}, 1 / 60, 0.2)
Raster.rasterize(Arena, tb, tcv, "Blue", 900, 536)
Comp.begin(tc, 400, 140)
Comp.body(tc, tcv, 1)
applyRegions(tc)

-- Frame 3: completely empty frame (tests zero ghosting on finishRegions clear)
Comp.begin(tc, 400, 140)
applyRegions(tc)
assert(hashBuf(targetScreen) == hashBuf(buffer.create(4)), "Expected clean empty buffer after blank frame")
print("PASS Tile-based finishRegions + extractReusable syncs with zero ghosting")

-- 3. Multi-actor performance check
local perfForms = { "Magma", "Ice", "Water", "Tempest", "Gale", "Bloom" }
local pbodies, pcanvases = {}, {}
for i, f in perfForms do
	pbodies[i] = Body.new(RigProfile.ByName[f])
	pcanvases[i] = Raster.newCanvas()
end
local pc = Comp.new(864, 540)
local pv = Hill.new(1)
pv.phase = "Live"
local pw = WorldRuntime.new({ mode = "KOTH", mapId = "koth_basalt", friendlyBots = 2, enemyBots = 3, enableDummies = false })
pw.addPlayer(1, "Tester")
for _ = 1, 620 do pw.step() end

local N = 40
local tStart = os.clock()
for f = 1, N do
	pw.step()
	for i = 1, 6 do
		Body.advance(Arena, pbodies[i], {
			x = 500 + i * 90, y = 536, simY = 536, vx = 60, vy = 0,
			grounded = true, facingLeft = i > 3, aimRadians = 0.2, primordial = true,
			pose = "Normal", poseBlend = 0, scale = 1, health = 100, reabsorb = 0,
			alive = true, firing = true, special = false,
		}, 1 / 60, f / 60)
		Raster.rasterize(Arena, pbodies[i], pcanvases[i], if i <= 3 then "Red" else "Blue", 500 + i * 90, 536)
	end
	Comp.begin(pc, 380, 140)
	HillRaster.draw(pc, pv, f / 60)
	for i = 1, 6 do
		Comp.worldTar(pc, pbodies[i], pcanvases[i].baseGx, pcanvases[i].baseGy, 1)
		Comp.body(pc, pcanvases[i], 1)
	end
	for s = 1, 15 do
		AttackRaster.shot(pc, { id = s, kind = "Flame", team = "Red", x = 700 + s * 8, y = 510, angle = 0, age = 5 }, 700 + s * 8, 510, f / 60)
	end
	for _, r in Comp.finishRegions(pc) do
		Comp.extractReusable(pc, r)
	end
end
local perFrameMs = (os.clock() - tStart) * 1000 / N
assert(perFrameMs < 12.0, string.format("Expected 6-actor + 15-flame frame time < 12ms, got %.2f ms", perFrameMs))
print(string.format("PASS Performance check: %.2f ms/frame (6 actors + 15 flames + KOTH + 5 bots)", perFrameMs))
print("3 Phase 18 checks passed")
