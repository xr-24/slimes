--!strict

local Config = require("../Config/SimulationConfig")
local RelicRegistry = require("../Config/RelicRegistry")
local MovementModel = require("./MovementModel")
local PlayerState = require("./PlayerState")
local WorldCollision = require("./WorldCollision")

export type Input = {
	read moveX: number,
	read jump: boolean,
	read drop: boolean,
}

-- Advance exactly one fixed tick. All input edge and contact history stays in the state for replay.
local function stepPlayer(
	world: WorldCollision.World,
	player: PlayerState.State,
	input: Input,
	movementScale: number?
): PlayerState.State
	local nextPlayer = table.clone(player)
	nextPlayer.movementScale = movementScale or player.movementScale
	local form = RelicRegistry.Forms[player.formId]
	local startedGrounded = player.grounded
	local dropPlatform = player.groundedOneWay
	local jumped = false
	if player.formId ~= "Water" or not input.jump or input.drop then
		nextPlayer.bounceY = nil
	end

	if startedGrounded and input.drop and not player.dropHeld and dropPlatform then
		nextPlayer.ignoredOneWay = dropPlatform
		startedGrounded = false
	elseif input.jump and not player.jumpHeld and (startedGrounded or player.airJumpsRemaining > 0) then
		nextPlayer.vy = MovementModel.jumpVelocity(form.jumpStrength)
		jumped = true
		if player.formId=="Water" and not input.drop then
			nextPlayer.bounceY = math.round(player.y)
		end
		if not startedGrounded then
			nextPlayer.airJumpsRemaining -= 1
		end
	end
	nextPlayer.jumpHeld = input.jump
	nextPlayer.dropHeld = input.drop

	local canStepUp = startedGrounded and not jumped
	nextPlayer.vx = MovementModel.advanceHorizontal(
		player.vx,
		form.runPower,
		nextPlayer.movementScale,
		math.sign(input.moveX),
		player.movementState
	)
	if not canStepUp then
		nextPlayer.vy = MovementModel.advanceVerticalHalfStep(nextPlayer.vy, player.movementState)
	end

	local maxStepSpeed = Config.MaxStepSpeedPerSourceTick * Config.SourceTicksPerSecond
	local move = WorldCollision.move(
		world,
		player.team,
		PlayerState.bounds(player),
		math.clamp(nextPlayer.vx, -maxStepSpeed, maxStepSpeed) * Config.FixedDt,
		nextPlayer.vy * Config.FixedDt,
		canStepUp,
		nextPlayer.ignoredOneWay
	)
	nextPlayer.x += move.dx
	nextPlayer.y += move.dy
	if move.hitWall then
		nextPlayer.vx = 0
	end

	local ground = move.ground
	nextPlayer.grounded = ground ~= nil
	nextPlayer.groundedOneWay = if ground and ground.kind == "OneWay" then ground.id else nil
	if ground then
		local origin = nextPlayer.bounceY
		if origin and not startedGrounded and nextPlayer.vy>0 then
			-- Civilian's held pogo. Only a lower landing adds fall energy.
			local speed = -MovementModel.jumpVelocity(form.jumpStrength)
			local excess = math.max(0,nextPlayer.vy-speed*1.125)
			local bonus = if nextPlayer.y>origin+1 then 1.3*(1-math.exp(-excess/(0.7*speed))) else 0
			nextPlayer.vy = -speed*(1.125+bonus)
			nextPlayer.bounceY = math.round(nextPlayer.y)
			nextPlayer.grounded, nextPlayer.groundedOneWay = false, nil
		else
			nextPlayer.vy = 0
			nextPlayer.bounceY = nil
		end
		nextPlayer.airJumpsRemaining = form.maxAirJumps
	elseif move.hitCeiling then
		nextPlayer.vy = 0
	elseif not canStepUp then
		nextPlayer.vy = MovementModel.advanceVerticalHalfStep(nextPlayer.vy, player.movementState)
	end

	local ignored = nextPlayer.ignoredOneWay
	if ignored and not WorldCollision.isPassingThrough(world, PlayerState.bounds(nextPlayer), ignored) then
		nextPlayer.ignoredOneWay = nil
	end
	return nextPlayer
end

return stepPlayer
