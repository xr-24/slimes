--!strict

local StepPlayer = require("./StepPlayer")

export type Input = StepPlayer.Input & {
	read primary: boolean,
	read alt: boolean,
	read slot: number,
}

return table.freeze({
	Idle = table.freeze({ moveX = 0, jump = false, drop = false, primary = false, alt = false, slot = 1 }),
})
