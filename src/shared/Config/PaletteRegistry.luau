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
	Red = table.freeze({ rim = 0x110B16, shade = 0x302239, body = 0x624057, light = 0xC65A72, core = 0xFCA6A2 }),
	Blue = table.freeze({ rim = 0x0A111D, shade = 0x202D47, body = 0x3C5978, light = 0x62A9DC, core = 0xAFF5F4 }),
}
local embers: Teams = {
	Red = table.freeze({ rim = 0x28121F, shade = 0x71283C, body = 0xCE473E, light = 0xFF8E51, core = 0xFFF0A5 }),
	Blue = table.freeze({ rim = 0x0A172E, shade = 0x263D7C, body = 0x326DDD, light = 0x60CEF7, core = 0xCFFBFF }),
}
local palettes: { read [Relics.FormId]: Teams } = { Base = table.freeze(base), Embers = table.freeze(embers) }

return table.freeze(palettes)
