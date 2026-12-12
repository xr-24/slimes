--!strict

local Controls = require("../Sim/ControlInput")
local PlayerState = require("../Sim/PlayerState")
local CombatState = require("../Sim/CombatState")
local CombatTypes = require("../Sim/CombatTypes")

export type Input = {
	seq: number,
	controls: Controls.Input,
	aimX: number,
	aimY: number,
}

export type InputBatch = {
	epoch: number,
	inputs: { Input },
}

export type PlayerSnapshot = {
	userId: number,
	kind: CombatTypes.Kind,
	epoch: number,
	ack: number,
	falls: number,
	state: PlayerState.State,
	combat: CombatState.State,
	aimX: number,
	aimY: number,
}

export type Snapshot = {
	tick: number,
	time: number,
	players: { PlayerSnapshot },
	projectiles: { CombatTypes.ProjectileView },
	effects: { CombatTypes.Effect },
}

export type SnapshotPage = {
	tick: number,
	time: number,
	page: number,
	pageCount: number,
	players: { PlayerSnapshot },
	projectiles: { CombatTypes.ProjectileView },
	effects: { CombatTypes.Effect },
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
