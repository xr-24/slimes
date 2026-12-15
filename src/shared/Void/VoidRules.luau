--!strict

-- Void's primordial rules from OpenGarrison's Lua.VoidClass plugin and core hooks. The plugin
-- runs at 30 source ticks per second; Relic Arena steps at 60 Hz, so per-tick changes halve.

local Config = require("../Config/SimulationConfig")

export type Pose = "Normal" | "Split" | "Melt"

local STEP = Config.SourceTicksPerStep

local VoidRules = {
	-- Pose blend is counted in source ticks: holding adds 2 per source tick, releasing removes 1.
	MaxPoseBlend = 12,
	PoseRisePerStep = 2 * STEP,
	PoseFallPerStep = 1 * STEP,
	-- CombatSystem scales damage by 0.70 while M1 is held in the Split pose,
	-- and grants 80% damage resistance (0.20 scale) while devolved.
	SplitDamageScale = 0.70,
	DevolvedDamageScale = 0.20,
	-- Forced devolution: 1 HP, quarter scale, 8.2 HP/s, scale = 0.25 + 0.75 * frac^0.82.
	RecoveryScale = 0.25,
	RecoveryExponent = 0.82,
	CrawlRegenPerSecond = 8.2,
	-- Reabsorbing a goo chunk: +3 HP and 5 HP/s for 3 seconds (91-tick layer, 90 healing ticks).
	GooHeal = 3,
	ReabsorbRegenPerSecond = 5,
	ReabsorbRegenTicks = math.round(90 / STEP),
	ReabsorbVisualTicks = 14,
}

-- Advance the pose after movement, exactly as the plugin's passive tick does.
local function advancePose(pose: Pose, blend: number, primary: boolean, alt: boolean, forcedCrawl: boolean): (Pose, number)
	if forcedCrawl then
		return "Melt", VoidRules.MaxPoseBlend
	end
	if primary then
		return "Split", math.min(VoidRules.MaxPoseBlend, blend + VoidRules.PoseRisePerStep)
	elseif alt then
		return "Melt", math.min(VoidRules.MaxPoseBlend, blend + VoidRules.PoseRisePerStep)
	end
	local nextBlend = math.max(0, blend - VoidRules.PoseFallPerStep)
	return (if nextBlend <= 0 then "Normal" else pose), nextBlend
end

local function recoveryScale(hp: number, maxHealth: number): number
	local frac = math.clamp((hp - 1) / math.max(1, maxHealth - 1), 0, 1)
	return VoidRules.RecoveryScale + (1 - VoidRules.RecoveryScale) * frac ^ VoidRules.RecoveryExponent
end

return table.freeze({
	MaxPoseBlend = VoidRules.MaxPoseBlend,
	PoseRisePerStep = VoidRules.PoseRisePerStep,
	PoseFallPerStep = VoidRules.PoseFallPerStep,
	SplitDamageScale = VoidRules.SplitDamageScale,
	DevolvedDamageScale = VoidRules.DevolvedDamageScale,
	RecoveryScale = VoidRules.RecoveryScale,
	RecoveryExponent = VoidRules.RecoveryExponent,
	CrawlRegenPerSecond = VoidRules.CrawlRegenPerSecond,
	GooHeal = VoidRules.GooHeal,
	ReabsorbRegenPerSecond = VoidRules.ReabsorbRegenPerSecond,
	ReabsorbRegenTicks = VoidRules.ReabsorbRegenTicks,
	ReabsorbVisualTicks = VoidRules.ReabsorbVisualTicks,
	advancePose = advancePose,
	recoveryScale = recoveryScale,
})
