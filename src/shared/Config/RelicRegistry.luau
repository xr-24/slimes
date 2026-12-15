--!strict

local AABB = require("../Math/AABB")

export type FormId = "Base" | "Magma" | "Ice" | "Water" | "Tempest" | "Gale" | "Geode" | "Bloom"
export type Form = {
read displayName: string,
read maxHealth: number,
read runPower: number,
read jumpStrength: number,
read maxAirJumps: number,
read bounds: AABB.Bounds,
}

local forms: { [FormId]: Form } = {
	Base = table.freeze({
		displayName = "Base Elemental",
		maxHealth = 50,
		runPower = 1.15,
		jumpStrength = 8.0,
		maxAirJumps = 1,
		bounds = table.freeze(AABB.fromEdges(-8, -22, 8, 24)),
	}),
	-- Firebug (Pyro): stock pyro.json movement.
	Magma = table.freeze({
		displayName = "Magma Slime",
		maxHealth = 120,
		runPower = 1.1,
		jumpStrength = 8.3,
		maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-7, -6, 8, 24)),
	}),
	-- Overweight (Heavy): stock heavy.json movement.
	Ice = table.freeze({
		displayName = "Ice Slime",
		maxHealth = 200,
		runPower = 0.8,
		jumpStrength = 8.3,
		maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-9, -12, 10, 24)),
	}),
	-- Healer (Medic): stock medic.json movement.
	Water = table.freeze({
		displayName = "Water Slime",
		maxHealth = 120,
		runPower = 1.09,
		jumpStrength = 8.3,
		maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-7, -8, 8, 24)),
	}),
	Tempest = table.freeze({
		displayName = "Tempest Slime", maxHealth = 100, runPower = 1.4, jumpStrength = 8.3, maxAirJumps = 1,
		bounds = table.freeze(AABB.fromEdges(-6, -10, 7, 24)),
	}),
	Gale = table.freeze({
		displayName = "Gale Slime", maxHealth = 120, runPower = 1, jumpStrength = 8.3, maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-7, -10, 8, 24)),
	}),
	Geode = table.freeze({
		displayName = "Geode Slime", maxHealth = 160, runPower = 0.9, jumpStrength = 8.3, maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-6, -8, 7, 24)),
	}),
	Bloom = table.freeze({
		displayName = "Bloom Slime", maxHealth = 120, runPower = 1, jumpStrength = 8.3, maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-6, -10, 7, 24)),
	}),
}

return table.freeze({
	DefaultRelic = "Magma" :: FormId,
	-- Base is Void's primordial form. It can be chosen in spawn and is also the devolved form.
	Selectable = table.freeze({ "Base", "Magma", "Ice", "Water", "Tempest", "Gale", "Geode", "Bloom" } :: { FormId }),
	Forms = table.freeze(forms),
})
