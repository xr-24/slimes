--!strict

local StepPlayer = require("./StepPlayer")

export type Input = StepPlayer.Input & {
	read primary: boolean,
	read alt: boolean,
	read slot: number,
}

-- Keep the simulation's compact input packet. Slot describes this action
-- only, so a released secondary immediately returns control to M1.
local function action(form: string, m1: boolean, m2: boolean, space: boolean, shift: boolean): (boolean, boolean, number)
	if form == "Base" then return m1,m2,1 end
	if form == "Water" then
		if m2 then return true,false,2 end
		return m1,space,1
	end
	if form == "Bloom" and m2 then return false,true,if shift then 2 else 1 end
	if space then return true,m2,2 end
	return m1,m2,1
end

return table.freeze({
	action = action,
	Idle = table.freeze({ moveX = 0, jump = false, drop = false, primary = false, alt = false, slot = 1 }),
})
