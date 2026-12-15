--!strict

-- Anatomy profiles for Void's rig. Void's own numbers are the reference profile; each elemental
-- slime reshapes the same physics (spring globules, Verlet feelers, IK roots, cords, jump fold,
-- crawl) into its own body. Units are local pixels with feet at y = +24.

export type Shader = "Void" | "Magma" | "Ice" | "Water" | "Tempest" | "Gale" | "Geode" | "Bloom"
export type Feelers = {
	read count: number,
	read nodes: number,
	read anchorX: number, -- behind the aim (positive = away from facing)
	read anchorY: number,
	read stepX: number, -- spread across feelers, centered
	read stepY: number,
	read segment: number,
	read segmentIdle: number,
	read gravity: number, -- per-step pull: positive hangs, negative rises
	read pull: number, -- drag away from the facing direction
	read pullIdle: number, -- how much of that drag relaxes at idle
	read flick: number,
	read radius: number,
	read tipRadius: number,
	read meltDrop: number, -- how far anchors sink while crawling
}
export type Limb = {
	read length: number,
	read firingReach: number,
	read radius: number,
	read tipRadius: number,
	read interval: number, -- 60 Hz ticks between recoil kicks, 0 = continuous
	read recoil: number,
	read shoulderY: number,
}
export type Profile = {
	read name: Shader,
	read core: { { number } }, -- ox, oy, scale, stiffness, damping, maxStretch
	read lift: number, -- floats the whole upper body (negative = higher)
	read feelers: Feelers,
	read roots: { number },
	read alwaysPlant: boolean, -- legs stay planted without Split (Ice)
	read legRadius: number,
	read cordCount: number,
	read cordWidth: number,
	read cordRadius: number,
	read cordCrown: number, -- crown height of the coil
	read restingTendrils: boolean,
	read sheath: number, -- waist sheath scale (0 hides it)
	read hover: number, -- resting float height above the feet line (px)
	read bob: number, -- float bob amplitude (px)
	read bobRate: number, -- float bob speed (rad/s)
	read limb: Limb?,
}

local function frozen<T>(value: T): T
	return table.freeze(value :: any) :: any
end

local Void: Profile = frozen({
	name = "Void" :: Shader,
	core = { { -1.5, 0, 1.40, 0.22, 0.76, 2.4 }, { 1.5, -5, 1.55, 0.22, 0.76, 2.4 },
		{ -1.0, -11, 1.55, 0.20, 0.76, 2.5 }, { 1.6, -18, 1.40, 0.24, 0.75, 2.6 } },
	lift = 0,
	feelers = frozen({ count = 5, nodes = 6, anchorX = 2.0, anchorY = -14, stepX = 0, stepY = 3.6, segment = 2.6,
		segmentIdle = 3.0, gravity = 0.06, pull = 0.28, pullIdle = 0.15, flick = 0.13, radius = 1.32, tipRadius = 1.16, meltDrop = 18 }),
	roots = { -14.5, -9.0, -3.4, 3.4, 9.0, 14.5 },
	alwaysPlant = false,
	legRadius = 2.35,
	cordCount = 8,
	cordWidth = 1,
	cordRadius = 1.5,
	cordCrown = -23,
	restingTendrils = true,
	sheath = 1,
	hover = 0,
	bob = 0,
	bobRate = 0,
	limb = nil,
})

-- Elemental spring points run from the trailing skirt to the crown. The mantle
-- follows the springs directly. In crawl the same points feed the shared slug.
local function elemental(name: Shader, core: {{number}}, feelers: Feelers, limb: Limb,
	hover: number, bob: number, rate: number): Profile
	return frozen({
		name = name, core = core, lift = 0, feelers = if table.isfrozen(feelers) then feelers else frozen(feelers), limb = frozen(limb),
		hover = hover, bob = bob, bobRate = rate,
		roots = if name == "Bloom" then { -17, -8, -2, 7, 16 } else {} :: {number},
		alwaysPlant = name == "Bloom", legRadius = if name == "Bloom" then 2.3 else 0, restingTendrils = false,
		cordCount = 0, cordWidth = 1, cordRadius = 1, cordCrown = 0, sheath = 0,
	})
end

local Magma = elemental("Magma", {
	{ -2, 16, 1.4, 0.17, 0.78, 2.4 }, { 0, 10, 1.55, 0.23, 0.75, 2.4 },
	{ 1, 5, 1.55, 0.22, 0.77, 2.5 }, { 0, 0, 1.4, 0.18, 0.79, 2.6 },
}, {
	count = 3, nodes = 6, anchorX = 0, anchorY = 0, stepX = 5.8, stepY = 0,
	segment = 4.4, segmentIdle = 4.2, gravity = -0.72, pull = 0.15, pullIdle = 0.08,
	flick = 0.23, radius = 4.4, tipRadius = 1.1, meltDrop = 0,
}, { length = 9, firingReach = 10, radius = 4.6, tipRadius = 2.8, interval = 0, recoil = 0, shoulderY = 6 }, 4, 1.3, 3.8)

local Ice = elemental("Ice", {
	{ 0, 18, 1.4, 0.22, 0.74, 2.4 }, { 0, 11, 1.55, 0.19, 0.75, 2.4 },
	{ 0, 4, 1.55, 0.16, 0.78, 2.5 }, { -1, -2, 1.4, 0.14, 0.79, 2.6 },
}, {
	count = 0, nodes = 0, anchorX = 0, anchorY = 0, stepX = 0, stepY = 0,
	segment = 0, segmentIdle = 0, gravity = 0, pull = 0, pullIdle = 0,
	flick = 0, radius = 0, tipRadius = 0, meltDrop = 0,
}, { length = 13, firingReach = 6, radius = 5, tipRadius = 3.8, interval = 4, recoil = 2.2, shoulderY = 6 }, 0, 0.5, 1.7)

local Water = elemental("Water", {
	{ 0, 12, 1.4, 0.16, 0.79, 2.4 }, { 0, 8, 1.55, 0.19, 0.78, 2.4 },
	{ 0, 4, 1.55, 0.20, 0.78, 2.5 }, { 0, 0, 1.4, 0.18, 0.79, 2.6 },
}, {
	count = 5, nodes = 7, anchorX = 0, anchorY = 0, stepX = 4.8, stepY = 0,
	segment = 3.3, segmentIdle = 3.2, gravity = 0.31, pull = 0.08, pullIdle = 0.06,
	flick = 0.09, radius = 1.95, tipRadius = 1.1, meltDrop = 0,
}, { length = 10, firingReach = 10, radius = 3.2, tipRadius = 1.6, interval = 6, recoil = 1.2, shoulderY = 7 }, 7, 2.8, 4.2)

-- Spring arrays are immutable. Each silhouette is sculpted around those
-- points in RigElements and can reuse the spring response of a sibling.
local Tempest = elemental("Tempest", {
	{ -6, 16, 1.4, 0.14, 0.79, 3.2 }, { 0, 10, 1.5, 0.32, 0.68, 2.4 },
	{ 3, 6, 1.5, 0.3, 0.7, 2.2 }, { -2, 1, 1.4, 0.14, 0.8, 3.2 },
}, Ice.feelers, {
	length = 10, firingReach = 5, radius = 3, tipRadius = 1, interval = 40, recoil = 2, shoulderY = 6,
}, 4, 1.1, 6)
local Gale = elemental("Gale", {
	{ -2, 19, 1.4, 0.13, 0.81, 3.4 }, { 0, 10, 1.5, 0.21, 0.76, 2.6 },
	{ 0, 4, 1.5, 0.18, 0.77, 2.8 }, { 0, -2, 1.4, 0.15, 0.79, 3 },
}, Ice.feelers, {
	length = 12, firingReach = 5, radius = 3, tipRadius = 2, interval = 52, recoil = 1, shoulderY = 6,
}, 2, 2, 3.2)
local Geode = elemental("Geode", {
	{ -2, 17, 1.4, 0.22, 0.72, 2.3 }, { 0, 9, 1.5, 0.24, 0.71, 2.4 },
	{ 1, 4, 1.5, 0.21, 0.73, 2.6 }, { -3, -2, 1.4, 0.12, 0.82, 3.1 },
}, Ice.feelers, {
	length = 11, firingReach = 7, radius = 4, tipRadius = 3, interval = 60, recoil = 3, shoulderY = 7,
}, 2, 1.4, 2.1)
local Bloom = elemental("Bloom", {
	{ -2, 14, 1.4, 0.16, 0.78, 2.4 }, { 0, 7, 1.55, 0.22, 0.76, 2.4 },
	{ 1, 2, 1.55, 0.19, 0.77, 2.5 }, { -2, -4, 1.4, 0.14, 0.8, 2.6 },
}, {
	count = 3, nodes = 7, anchorX = 2, anchorY = 0, stepX = 5, stepY = 1,
	segment = 3.6, segmentIdle = 3.2, gravity = -0.16, pull = 0.21, pullIdle = 0.13,
	flick = 0.16, radius = 2.5, tipRadius = 0.85, meltDrop = 13,
}, {
	length = 12, firingReach = 8, radius = 2, tipRadius = 1, interval = 0, recoil = 0, shoulderY = 5,
}, 0, 1.2, 2.7)

local byName: { [string]: Profile } = {
	Void = Void, Magma = Magma, Ice = Ice, Water = Water,
	Tempest = Tempest, Gale = Gale, Geode = Geode, Bloom = Bloom,
}

return frozen({
	Void = Void,
	Magma = Magma,
	Ice = Ice,
	Water = Water,
	ByName = frozen(byName),
})
