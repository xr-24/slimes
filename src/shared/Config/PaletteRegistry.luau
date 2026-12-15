--!strict

-- UI colors use RGB, while the procedural compositor stores little-endian RGBA.
local SlimePalette = require("../Slimes/SlimePalette")

local function rgb(color: number): number
	return bit32.rshift(bit32.byteswap(color),8)
end

local accents: {[string]:number} = {}
for name, pigment in SlimePalette.Elements do
	accents[name] = rgb(pigment.mid)
end
return table.freeze({
	forms = table.freeze(accents),
	effect = function(kind: string): number
		return rgb(SlimePalette.effect(kind).mid)
	end,
})
