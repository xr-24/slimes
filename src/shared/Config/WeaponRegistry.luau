--!strict

local Config = require("./SimulationConfig")
local source = Config.SourceTicksPerSecond
local ticks = Config.TickRate / source

return table.freeze({
	Embers = table.freeze({
		Energy = 200,
		Regen = 1 / ticks,
		FlameCost = 2,
		FlameInterval = ticks,
		FlameSpreadDegrees = 5,
		FlameMinSpeed = 5 * source,
		FlameMaxSpeed = 10 * source,
		FlameLife = 26,
		FlameDrag = 0.975,
		FlameDamage = 5,
		BurstCost = 20,
		BurstCooldown = 22 * ticks,
		BurstRange = 108,
		BurstConeDot = math.cos(math.rad(37)),
		BurstImpulse = 270,
		BurstLift = 82,
		BurstLockTicks = 32,
		ReflectionDamageScale = 1.15,
		LanceCooldown = 45 * ticks,
		LanceReload = 15 * ticks,
		LanceSpeed = 15 * source,
		LanceGravity = 150,
		LanceDamage = 20,
		LanceBurningDamage = 45,
		BurnDuration = 144,
		BurnPulse = 15,
		BurnStackLimit = 5,
	}),
	Devolution = table.freeze({
		InitialScale = 0.25,
		RegenPerTick = 8.2 / Config.TickRate,
		MoteHeal = 3,
		MoteBoostTicks = 48,
		MotePickupTicks = 24,
		SplitDamageScale = 0.7,
	}),
	Turret = table.freeze({ Interval = 100, Speed = 210, Damage = 32 }),
})
