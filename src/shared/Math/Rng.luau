--!strict

-- Deterministic pure-Luau PRNG (xorshift32) so shared simulation runs identically
-- in headless Luau tests, client prediction/practice, and Roblox servers.
local Rng = {}

export type Generator = {
	state: number,
	NextNumber: (self: Generator, min: number?, max: number?) -> number,
	NextInteger: (self: Generator, min: number, max: number) -> number,
}

local function step(self: Generator): number
	local x = self.state
	x = bit32.bxor(x, bit32.lshift(x, 13))
	x = bit32.bxor(x, bit32.rshift(x, 17))
	x = bit32.bxor(x, bit32.lshift(x, 5))
	if x == 0 then
		x = 0x9E3779B9
	end
	self.state = x
	return x / 4294967296
end

function Rng.new(seed: number?): Generator
	local initial = bit32.band(math.floor(seed or 1), 0xFFFFFFFF)
	if initial == 0 then
		initial = 0x9E3779B9
	end
	local gen: Generator = {
		state = initial,
		NextNumber = function(self: Generator, min: number?, max: number?): number
			local u = step(self)
			if min == nil then
				return u
			elseif max == nil then
				return u * min
			end
			return min + (max - min) * u
		end,
		NextInteger = function(self: Generator, min: number, max: number): number
			local lo = math.floor(min)
			local hi = math.floor(max)
			if hi <= lo then
				return lo
			end
			return lo + math.floor(step(self) * (hi - lo + 1))
		end,
	}
	return gen
end

return Rng
