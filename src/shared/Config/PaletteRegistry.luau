--!strict

local Relics = require("./RelicRegistry")
local WorldCollision = require("../Sim/WorldCollision")

export type Palette = {
	read rim: number,
	read shade: number,
	read body: number,
	read light: number,
	read core: number,
}

type Teams = { read [WorldCollision.Team]: Palette }

local base: Teams = {
	Red = table.freeze({ rim = 0x211924, shade = 0x49384D, body = 0x805870, light = 0xF37582, core = 0xFFE4C5 }),
	Blue = table.freeze({ rim = 0x111F31, shade = 0x2E4163, body = 0x526E9D, light = 0x7BC8F4, core = 0xD9FCF9 }),
}
local embers: Teams = {
	Red = table.freeze({ rim = 0x361521, shade = 0xAC3440, body = 0xEF603F, light = 0xFFAE63, core = 0xFFF2BF }),
	Blue = table.freeze({ rim = 0x12203F, shade = 0x2752A3, body = 0x3785F5, light = 0x67DAFD, core = 0xE1FEFF }),
}
local palettes: { read [Relics.FormId]: Teams } = { Base = table.freeze(base), Embers = table.freeze(embers) }

return table.freeze(palettes)
