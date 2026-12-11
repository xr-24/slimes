--!strict

local StepPlayer = require("../Sim/StepPlayer")
local PlayerState = require("../Sim/PlayerState")

export type Input = {
	seq: number,
	controls: StepPlayer.Input,
	aimX: number,
	aimY: number,
}

export type InputBatch = {
	epoch: number,
	inputs: { Input },
}

export type PlayerSnapshot = {
	userId: number,
	epoch: number,
	ack: number,
	falls: number,
	state: PlayerState.State,
	aimX: number,
	aimY: number,
}

export type Snapshot = {
	tick: number,
	time: number,
	players: { PlayerSnapshot },
}

export type SnapshotPage = {
	tick: number,
	time: number,
	page: number,
	pageCount: number,
	players: { PlayerSnapshot },
}

return table.freeze({
	RemoteFolder = "ArenaNetwork",
	InputRemote = "Input",
	SnapshotRemote = "Snapshot",
	ActionRemote = "Action",
	HistorySize = 180,
	InputBatchSize = 8,
	SendInputEveryTicks = 2,
	SnapshotEveryTicks = 3,
	InputBufferTicks = 3,
	InputHoldTicks = 4,
	MaxQueuedInputTicks = 8,
	InterpolationDelay = 0.1,
})
