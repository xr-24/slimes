--!strict

-- Void's flat quantized symbiote palette (VoidSymbiotePalette), packed as little-endian RGBA
-- words for EditableImage buffers: R | G << 8 | B << 16 | A << 24.

local function rgba(r: number, g: number, b: number, a: number?): number
	return r + g * 256 + b * 65536 + (a or 255) * 16777216
end

local Elements = require("../Slimes/SlimePalette").Elements
local dyes: {[string]: {[string]: number}} = {}
for name,ramp in Elements do
	if name == "Base" then continue end
	dyes[name] = {
		ichorDark=ramp.deep, ichorMid=ramp.mid, ichorHot=ramp.hot,
		mantleShadow=ramp.deep, mantleDark=ramp.mid, mantleCrest=ramp.hot,
	}
end

return table.freeze({
	dyes = dyes,
	elements = Elements,
	rgba = rgba,
	AbyssRim = rgba(8, 7, 13),
	TarDeep = rgba(14, 13, 22),
	TarBase = rgba(23, 21, 36),
	TarSheen = rgba(39, 36, 58),
	TarGlint = rgba(61, 56, 86),
	Void = table.freeze({
		ichorDark = rgba(71,39,113), ichorMid = rgba(150,95,211), ichorHot = rgba(228,203,255),
		mantleShadow = rgba(21,14,35), mantleDark = rgba(43,27,67), mantleCrest = rgba(89,57,137),
	}),
})
