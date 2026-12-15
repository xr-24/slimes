--!strict

local Config = require("./SimulationConfig")
local VoidRules = require("../Void/VoidRules")
local source = Config.SourceTicksPerSecond
local ticks = Config.TickRate / source

return table.freeze({
	Embers = table.freeze({
		Energy = 200,
		-- SGG uses tenths of a unit for Pyro fuel, overriding the item JSON.
		Regen = 1.8 / ticks,
		RefillDelay = 7 * ticks,
		EmptyDelay = 14 * ticks,
		FlameCost = 1.8,
		FlameInterval = ticks,
		FlameSpreadBase = 3,
		FlameMinSpeed = 6.5 * source,
		FlameMaxSpeed = 10 * source,
		FlameLife = 15 * ticks,
		FlameGravity = 0.15 * source ^ 2,
		FlameDamage = 3.14,
		FlightTicks = 1.5 * Config.TickRate, FlightRecharge = 150, FlightSpeed = 330,
		ImpactDamage = 30, ImpactBurn = 60 * ticks, ImpactHeat = 8,
		BurnDuration = 210 * ticks,
		MagmaDuration = 10 * ticks,
		BurnDelay = 90 * ticks,
		BurnDecay = 90 * ticks,
		BurnLimit = 13,
		FlameBurn = 30 * ticks,
	}),
	Tempest = table.freeze({
		Clip = 6, Delay = 20 * ticks, Reload = 15 * ticks,
		Damage = 6 * 8, Reach = 105, HalfAngle = math.rad(32),
		BoltDamage = math.round(6 * 8 * 1.2), BoltRadius = 42, BoltDelay = 45 * ticks, Cooldown = 90 * ticks,
		ZipSpeed = 540, ZipTicks = 18,
	}),
	Gale = table.freeze({
		Clip = 8, Delay = 26 * ticks, Reload = 15 * ticks,
		Reach = 215, Speed = 12 * source, Launch = 18 * source, Health = 30,
		Damage = 48, Radius = 56, Limit = 8, Cooldown = 40 * ticks, BurstDamage = 22,
		BurstRange = 150,
		BurstOrigin = 25,
		BurstRight = 96,
		BurstBottom = 14,
		BurstImpulse = 15 * source,
		BurstLift = 2 * source,
		BurstLockTicks = 32,
		ReflectionDamageScale = 1.15,
	}),
	Geode = table.freeze({
		Clip = 4, Delay = 30 * ticks, Reload = 22 * ticks,
		Speed = 13 * source, Range = 800, Direct = 25, Splash = 30, Radius = 65,
		Reach = 210, Trigger = 64, Fuse = 45 * ticks, Cooldown = 120 * ticks,
	}),
	Bloom = table.freeze({
		Reach = 190, WhipReach = 125, Damage = 29, Pull = 260,
		Delay = 24 * ticks, Windup = 3 * ticks, Extend = 6 * ticks, Retract = 7 * ticks,
		RootDelay = 45 * ticks, RootLife = 150 * ticks, RootRadius = 50, RootScale = 0.8, Cooldown = 120 * ticks,
		Capacity = 6, SeedInterval = 90 * ticks, ThornCost = 3, LilyCost = 2, Health = 90,
		SeedSpeed = 17 * source, SeedDamage = 9, Interval = 12 * ticks, Sight = 255, HealRadius = 92, HealRate = 12,
	}),
	Ice = table.freeze({
		Capacity = 200, Regen = 1 / ticks, Cost = 4, Interval = 2 * ticks, MoveScale = 0.375,
		Freeze = 124 * ticks, Recovery = 1350 * ticks, Heal = 200,
		Clip = 4, Delay = 20 * ticks, Reload = 15 * ticks,
	}),
	Water = table.freeze({
		Clip = 40, Delay = 3 * ticks, Reload = 55 * ticks,
		Range = 300, AimRadius = 8, CursorRange = 150, Charge = 2000, Surge = 8 * Config.TickRate,
		Drain = 7 / Config.TickRate, LifeSteal = 0.75,
		Heal = 1 / ticks, HealthyGain = 1.75 / ticks, HurtGain = 2.5 / ticks,
		Grace = 3 * ticks, RegenInterval = Config.TickRate,
	}),
	-- Speed and gravity are converted from the 30 Hz stock projectile entities.
	Shots = table.freeze({
		Shard = table.freeze({ Count = 1, Damage = 8, Spread = 7, Min = 12 * source, Max = 13 * source,
			Gravity = 0.15 * source ^ 2, Life = 40 * ticks, Push = 1.25 * source }),
		Hail = table.freeze({ Count = 5, Damage = 7, Spread = 5, Min = 11 * source, Max = 15 * source,
			Gravity = 0.15 * source ^ 2, Life = 40 * ticks, Push = 4 * source / 5 }),
		Drop = table.freeze({ Count = 1, Damage = 4, Spread = 4, Min = 7 * source, Max = 10 * source,
			Gravity = 0.2 * source ^ 2, Life = 40 * ticks, Push = 0 }),
	}),
	Devolution = table.freeze({
		InitialScale = VoidRules.RecoveryScale,
		RegenPerTick = VoidRules.CrawlRegenPerSecond / Config.TickRate,
		GooHeal = VoidRules.GooHeal,
		ReabsorbRegenPerTick = VoidRules.ReabsorbRegenPerSecond / Config.TickRate,
		ReabsorbRegenTicks = VoidRules.ReabsorbRegenTicks,
		SplitDamageScale = VoidRules.SplitDamageScale,
		DevolvedDamageScale = VoidRules.DevolvedDamageScale,
	}),
	Turret = table.freeze({ Interval = 100, Speed = 210, Damage = 32 }),
})
