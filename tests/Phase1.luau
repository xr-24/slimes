--!strict

local Config = require("../src/shared/Config/SimulationConfig")
local Relics = require("../src/shared/Config/RelicRegistry")
local AABB = require("../src/shared/Math/AABB")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Movement = require("../src/shared/Sim/MovementModel")
local PlayerState = require("../src/shared/Sim/PlayerState")
local step = require("../src/shared/Sim/StepPlayer")
local Collision = require("../src/shared/Sim/WorldCollision")

local idle = table.freeze({ moveX = 0, jump = false, drop = false })
local right = table.freeze({ moveX = 1, jump = false, drop = false })
local jump = table.freeze({ moveX = 0, jump = true, drop = false })
local drop = table.freeze({ moveX = 0, jump = false, drop = true })
local tests = 0

local function near(actual: number, expected: number)
	assert(math.abs(actual - expected) < 1e-6, `expected {expected}, got {actual}`)
end

local function check(name: string, test: () -> ())
	local ok, failure = pcall(test)
	if not ok then
		error(`{name}: {failure}`, 0)
	end
	tests += 1
	print(`PASS {name}`)
end

local function advance(world: Collision.World, player: PlayerState.State, input: step.Input, ticks: number)
	for _ = 1, ticks do
		player = step(world, player, input)
	end
	return player
end

check("60 Hz movement follows the reference half-tick response", function()
	near(Config.FixedDt, 1 / 60)
	near(Config.SourceTicksPerStep, 0.5)
	near(Movement.advanceHorizontal(0, 1.1, 1, 1, "None"), 30 * 1.1 * 0.85 * 0.5 / 1.075)
	near(Movement.advanceHorizontal(200, 1.1, 1, 0, "Airblast"), 200 / 1.025)
	near(Movement.advanceHorizontal(100, 1.1, 1, 0, "FriendlyJuggle"), 100)
	near(Movement.advanceHorizontal(500, 1.1, 1, 0, "RocketJuggle"), 500 / 1.075)
	near(Movement.advanceHorizontal(5, 1.1, 1, 0, "None"), 0)
	near(Movement.jumpVelocity(8.3), -249)
	near(Movement.advanceVerticalHalfStep(-10, "None"), -5.5)
	near(Movement.advanceVerticalHalfStep(-10, "Airblast"), -5.5)
	near(Movement.advanceVerticalHalfStep(-10, "RocketJuggle"), -5.95)
	near(Movement.advanceVerticalHalfStep(0, "None"), 5.625)
	near(Movement.advanceVerticalHalfStep(719, "None"), 720)
end)

check("form bounds retain their asymmetric offsets at quarter scale", function()
	local player = PlayerState.new(100, 100, "Red", "Base")
	player.scale = 0.25
	local body = PlayerState.bounds(player)
	near(body.left, 98)
	near(body.top, 94.5)
	near(body.right, 102)
	near(body.bottom, 106)
end)

check("sweeps stop at the nearest thin solid and cannot tunnel vertically", function()
	local world = { colliders = {
		{ id = "far", kind = "Solid", bounds = AABB.fromEdges(80, -10, 81, 40) },
		{ id = "near", kind = "Solid", bounds = AABB.fromEdges(50, -10, 51, 40) },
		{ id = "floor", kind = "Solid", bounds = AABB.fromEdges(-10, 30, 90, 31) },
	} } :: Collision.World
	local motion = Collision.move(world, "Red", AABB.fromEdges(0, 0, 10, 10), 110, 90, false, nil)
	near(motion.dx, 40)
	near(motion.dy, 20)
	assert(motion.hitWall and motion.ground and motion.ground.id == "floor")
end)

check("step-up needs ground support and clearance above the body", function()
	local stepBlock: Collision.Collider = {
		id = "step", kind = "Solid", bounds = AABB.fromEdges(20, 45, 40, 60),
	}
	local ceiling: Collision.Collider = {
		id = "low-ceiling", kind = "Solid", bounds = AABB.fromEdges(-10, 25, 40, 32),
	}
	local body = AABB.fromEdges(0, 35, 10, 50)
	local clear = { colliders = { stepBlock } }
	local stepped = Collision.move(clear, "Red", body, 15, 0, true, nil)
	assert(not stepped.hitWall and stepped.ground == stepBlock)
	near(stepped.dx, 15)
	near(stepped.dy, -5)

	local airborne = Collision.move(clear, "Red", body, 15, 0, false, nil)
	assert(airborne.hitWall)
	near(airborne.dx, 10)

	local blocked = Collision.move({ colliders = { stepBlock, ceiling } }, "Red", body, 15, 0, true, nil)
	assert(blocked.hitWall)
	near(blocked.dx, 10)
	near(blocked.dy, 0)
	local headBump = Collision.move({ colliders = { ceiling } }, "Red", body, 0, -20, false, nil)
	assert(headBump.hitCeiling and headBump.ground == nil)
	near(headBump.dy, -3)
end)

check("team gates allow the owning team through on both sides", function()
	local redSpawn = Arena.playerSpawns.Red
	local red = PlayerState.new(redSpawn.x, redSpawn.y, "Red", Relics.DefaultRelic)
	local blue = PlayerState.new(redSpawn.x, redSpawn.y, "Blue", Relics.DefaultRelic)
	local inside = advance(Arena, blue, right, 60)
	near(inside.x, 164)
	assert(inside.grounded)
	assert(advance(Arena, red, right, 60).x > 188)

	local left = { moveX = -1, jump = false, drop = false }
	local fromOutside = PlayerState.new(220, redSpawn.y, "Blue", "Embers")
	near(advance(Arena, fromOutside, left, 60).x, 195)
end)

check("Embers jumps up through a ledge and lands from above", function()
	local initial = PlayerState.new(470, 496, "Red", "Embers")
	local grounded = step(Arena, initial, idle)
	assert(grounded.grounded and grounded.groundedOneWay == nil)
	local landed = advance(Arena, grounded, jump, 50)
	assert(landed.groundedOneWay == "west-ledge")
	near(PlayerState.bounds(landed).bottom, 475)

	local runUp = advance(Arena, landed, right, 42)
	assert(runUp.groundedOneWay == "west-ledge")
	local tierJump = { moveX = 1, jump = true, drop = false }
	local center = advance(Arena, runUp, tierJump, 45)
	assert(center.groundedOneWay == "center-ledge")
end)

check("holding drop passes one ledge and catches the next", function()
	local top: Collision.Collider = { id = "top", kind = "OneWay", bounds = AABB.fromEdges(0, 100, 200, 106) }
	local lower: Collision.Collider = { id = "lower", kind = "OneWay", bounds = AABB.fromEdges(0, 140, 200, 146) }
	local world = { colliders = { top, lower } }
	local grounded = step(world, PlayerState.new(80, 76, "Red", "Embers"), idle)
	assert(grounded.groundedOneWay == top.id)
	local dropping = step(world, grounded, drop)
	assert(not dropping.grounded and dropping.ignoredOneWay == top.id)
	local landed = advance(world, dropping, drop, 50)
	assert(landed.groundedOneWay == lower.id and landed.ignoredOneWay == nil)
end)

check("Base has one air jump and Embers has none", function()
	for _, formId in { "Base" :: Relics.FormId, "Embers" :: Relics.FormId } do
		local grounded = step(Arena, PlayerState.new(220, 536, "Red", formId), idle)
		local firstJump = advance(Arena, grounded, jump, 21)
		local released = step(Arena, firstJump, idle)
		local secondJump = step(Arena, released, jump)
		assert(secondJump.airJumpsRemaining == 0)
		if formId == "Base" then
			assert(secondJump.vy < -220)
		else
			assert(secondJump.vy > released.vy)
		end
		local airborne = step(Arena, secondJump, idle)
		local thirdPress = step(Arena, airborne, jump)
		assert(thirdPress.vy > airborne.vy)
		local landed = advance(Arena, thirdPress, idle, 90)
		assert(landed.grounded and landed.airJumpsRemaining == Relics.Forms[formId].maxAirJumps)
	end
end)

check("a fall through the pit enters the environmental killbox", function()
	local player = PlayerState.new(1240, 520, "Red", "Embers")
	for _ = 1, 60 do
		player = step(Arena, player, idle)
		if AABB.overlaps(PlayerState.bounds(player), Arena.killbox) then
			assert(not player.grounded)
			return
		end
	end
	error("fall missed the killbox")
end)

check("replaying the same inputs produces identical state without mutating its baseline", function()
	local baseline = PlayerState.new(470, 496, "Red", "Embers")
	local function run()
		local player = step(Arena, baseline, idle)
		player = advance(Arena, player, jump, 50)
		player = advance(Arena, player, drop, 12)
		return advance(Arena, player, right, 20)
	end
	local first, second = run(), run()
	assert(first ~= second)
	local firstFields = (first :: unknown) :: { [string]: unknown }
	local secondFields = (second :: unknown) :: { [string]: unknown }
	for key, value in firstFields do
		assert(value == secondFields[key], `replay diverged at {key}`)
	end
	assert(baseline.x == 470 and baseline.y == 496 and not baseline.grounded)
end)

print(`{tests} Phase 1 checks passed`)
