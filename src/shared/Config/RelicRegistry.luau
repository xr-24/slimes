--!strict

local AABB = require("../Math/AABB")

export type FormId = "Base" | "Embers"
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
	Embers = table.freeze({
		displayName = "Relic of Embers",
		maxHealth = 120,
		runPower = 1.1,
		jumpStrength = 8.3,
		maxAirJumps = 0,
		bounds = table.freeze(AABB.fromEdges(-7, -6, 8, 24)),
	}),
}

return table.freeze({
	DefaultRelic = "Embers" :: FormId,
	Forms = table.freeze(forms),
})
