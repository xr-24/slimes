--!strict

-- Element colors stay fixed. Only the hill and gates use the team palette.
local WorldCollision = require("../Sim/WorldCollision")

local function rgba(r: number, g: number, b: number, a: number?): number
	return r + g * 256 + b * 65536 + (a or 255) * 16777216
end

export type Ramp = {
	read rim: number,
	read deep: number,
	read mid: number,
	read hot: number,
}

local teams: { read [WorldCollision.Team]: Ramp } = {
	Red = table.freeze({ rim = rgba(42, 8, 12), deep = rgba(150, 30, 26), mid = rgba(236, 92, 44), hot = rgba(255, 214, 120) }),
	Blue = table.freeze({ rim = rgba(8, 16, 46), deep = rgba(24, 66, 176), mid = rgba(62, 160, 250), hot = rgba(200, 246, 255) }),
}

local function ramp(rim: number, deep: number, mid: number, hot: number): Ramp
	return table.freeze({rim=rim,deep=deep,mid=mid,hot=hot})
end

local elements: {[string]: Ramp} = {
	Base = ramp(rgba(14,10,24),rgba(59,39,88),rgba(154,105,216),rgba(232,201,255)),
	Magma = ramp(rgba(43,15,28),rgba(162,35,34),rgba(255,91,25),rgba(255,210,69)),
	Ice = ramp(rgba(20,38,78),rgba(54,86,158),rgba(144,192,250),rgba(231,251,255)),
	Water = ramp(rgba(7,32,79),rgba(18,85,169),rgba(21,180,230),rgba(110,252,248)),
	Tempest = ramp(rgba(33,18,62),rgba(83,46,159),rgba(255,213,37),rgba(255,255,167)),
	Gale = ramp(rgba(8,46,59),rgba(19,109,114),rgba(94,227,190),rgba(220,255,232)),
	Geode = ramp(rgba(39,17,58),rgba(110,48,152),rgba(208,108,248),rgba(255,191,232)),
	Bloom = ramp(rgba(11,42,39),rgba(28,107,72),rgba(132,215,75),rgba(255,184,92)),
}

local sources: {[string]:string} = {
	Wildfire="Magma", Afterburn="Magma", Vine="Bloom", Flame="Magma", Steam="Magma", Shard="Ice", Hail="Ice", Shatter="Ice", Drop="Water", Splash="Water", Stream="Water",
	BoltMark="Tempest", Bolt="Tempest", Shock="Tempest", Bubble="Gale", Pop="Gale", Burst="Gale", Fizzle="Gale",
	Crystal="Geode", Spire="Geode", Fuse="Geode", Fracture="Geode", RootMark="Bloom", Roots="Bloom",
	Thorn="Bloom", Lily="Bloom", Seed="Bloom", Wilt="Bloom", Uproot="Bloom",
}

local function effect(kind: string): Ramp
	return elements[sources[kind] or "Base"]
end

return table.freeze({
	rgba = rgba,
	Volt = rgba(255, 229, 85), Arc = rgba(255, 253, 207),
	Mist = rgba(137, 232, 214), Wind = rgba(211, 255, 244),
	Quartz = rgba(181, 113, 243), Prism = rgba(252, 199, 255), Basalt = rgba(63, 43, 87),
	Briar = rgba(15, 50, 43), Fern = rgba(69, 161, 77), Leaf = rgba(132, 210, 92), Moss = rgba(40, 103, 62), Bud = rgba(245, 255, 155),
	Teams = table.freeze(teams),
	Elements = table.freeze(elements),
	effect = effect,
	Magma = table.freeze({
		crustDark = rgba(30, 21, 25),
		crustMid = rgba(56, 40, 43),
		crustLight = rgba(90, 68, 64),
		ash = rgba(122, 102, 94),
	}),
	Ice = table.freeze({
		shadow = rgba(66, 96, 132),
		mid = rgba(124, 164, 200),
		light = rgba(192, 220, 240),
		glint = rgba(250, 253, 255),
		block = rgba(206, 234, 250, 118),
		blockEdge = rgba(238, 250, 255, 225),
		frost = rgba(216, 236, 248, 190),
	}),
	Water = table.freeze({
		deep = rgba(28, 104, 152, 190),
		body = rgba(66, 156, 204, 150),
		light = rgba(146, 214, 238, 175),
		caustic = rgba(196, 242, 252, 205),
		highlight = rgba(238, 252, 255, 255),
		puddle = rgba(70, 150, 196, 140),
	}),
})
