--!strict

local Config = require("../Config/SimulationConfig")

export type State = "None" | "ExplosionRecovery" | "RocketJuggle" | "Airblast" | "FriendlyJuggle"

local control: { [State]: number } = {
	None = Config.BaseControlFactor,
	ExplosionRecovery = 0.65,
	RocketJuggle = 0.45,
	Airblast = 0.35,
	FriendlyJuggle = Config.BaseControlFactor,
}
local friction: { [State]: number } = {
	None = Config.BaseFrictionFactor,
	ExplosionRecovery = 1,
	RocketJuggle = 1.05,
	Airblast = 1.05,
	FriendlyJuggle = 1,
}
local gravity: { [State]: number } = {
	None = Config.GravityPerSourceTick,
	ExplosionRecovery = Config.BlastGravityPerSourceTick,
	RocketJuggle = Config.BlastGravityPerSourceTick,
	Airblast = Config.GravityPerSourceTick,
	FriendlyJuggle = Config.BlastGravityPerSourceTick,
}

table.freeze(control)
table.freeze(friction)
table.freeze(gravity)

local MovementModel = {}

function MovementModel.advanceHorizontal(
	speed: number,
	runPower: number,
	movementScale: number,
	direction: number,
	state: State
): number
	local hasInput = direction ~= 0
	local isDriving = hasInput and movementScale > 0
	local speedPerSourceTick = speed / Config.SourceTicksPerSecond
	if isDriving then
		speedPerSourceTick += direction * runPower * movementScale * control[state] * Config.SourceTicksPerStep
	end

	local steadySpeed = runPower * Config.BaseControlFactor / (Config.BaseFrictionFactor - 1)
	local magnitude = math.abs(speedPerSourceTick)
	local factor = friction[state]
	if magnitude > steadySpeed * 2 or (hasInput and magnitude < steadySpeed) then
		factor = Config.BaseFrictionFactor
	end

	-- Interpolate the divisor over a half source tick to match the reference's 60 Hz movement.
	speedPerSourceTick /= 1 + (factor - 1) * Config.SourceTicksPerStep
	if not isDriving and math.abs(speedPerSourceTick) < Config.StopSpeedPerSourceTick then
		return 0
	end
	return speedPerSourceTick * Config.SourceTicksPerSecond
end

function MovementModel.jumpVelocity(jumpStrength: number): number
	return -jumpStrength * Config.SourceTicksPerSecond
end

function MovementModel.advanceVerticalHalfStep(speed: number, state: State): number
	local acceleration = gravity[state] * Config.SourceTicksPerSecond ^ 2
	local elapsed = Config.FixedDt * 0.5
	local rising = math.clamp(-speed / acceleration, 0, elapsed)
	local falling = elapsed - rising
	local nextSpeed = speed + acceleration * (rising + Config.FallGravityMultiplier * falling)
	return math.min(nextSpeed, Config.MaxFallSpeedPerSourceTick * Config.SourceTicksPerSecond)
end

return MovementModel
