--!strict

local TICK_RATE = 60
local SOURCE_TICK_RATE = 30

return table.freeze({
	TickRate = TICK_RATE,
	FixedDt = 1 / TICK_RATE,
	SourceTicksPerSecond = SOURCE_TICK_RATE,
	SourceTicksPerStep = SOURCE_TICK_RATE / TICK_RATE,
	GravityPerSourceTick = 0.6,
	BlastGravityPerSourceTick = 0.54,
	FallGravityMultiplier = 1.25,
	MaxFallSpeedPerSourceTick = 24,
	MaxStepSpeedPerSourceTick = 24,
	BaseControlFactor = 0.85,
	BaseFrictionFactor = 1.15,
	StopSpeedPerSourceTick = 0.195,
	MaxStepHeight = 6,
})
