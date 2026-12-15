--!strict
--!native
-- Generalized static pixel-art sheet decoder (12-bit run length + 12-bit palette index or previous-row copy).

local digits: { [number]: number } = {}
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
for i = 1, #alphabet do
	digits[string.byte(alphabet, i)] = i - 1
end

export type Sheet = {
	x: number,
	y: number,
	w: number,
	h: number,
	fx: number,
	fy: number,
	palette: string,
	runs: string,
}

export type ArtSheet = Sheet & {
	layer: ("bg" | "parallax" | "fg")?,
	zOrder: number?,
	opacity: number?,
	jungle: boolean?,
	insideOpacity: number?,
	outsideOpacity: number?,
	entityId: string?,
	worldX: number?,
	worldY: number?,
	worldW: number?,
	worldH: number?,
	columns: number?,
	rows: number?,
	framerate: number?,
}

local function decode(sheet: Sheet): buffer
	local lut: { number } = {}
	for i = 1, #sheet.palette, 8 do
		local word = assert(tonumber(string.sub(sheet.palette, i, i + 7), 16))
		table.insert(lut, bit32.byteswap(word))
	end
	local out = buffer.create(sheet.w * sheet.h * 4)
	local pos = 0
	local s = sheet.runs
	for i = 1, #s, 4 do
		local a, b, c, d = string.byte(s, i, i + 3)
		local bytes = (digits[a] * 64 + digits[b]) * 4
		local key = digits[c] * 64 + digits[d]
		if key == 0 then
			buffer.copy(out, pos, out, pos - sheet.w * 4, bytes)
		else
			local color = lut[key]
			if color ~= 0 then
				for j = pos, pos + bytes - 4, 4 do
					buffer.writeu32(out, j, color)
				end
			end
		end
		pos += bytes
	end
	assert(pos == buffer.len(out))
	return out
end

return {
	decode = decode,
}
