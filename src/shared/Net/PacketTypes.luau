--!strict

local Hill = require("../Sim/HillMatch")
local Controls = require("../Sim/ControlInput")
local PlayerState = require("../Sim/PlayerState")
local CombatState = require("../Sim/CombatState")
local CombatTypes = require("../Sim/CombatTypes")
local Collision = require("../Sim/WorldCollision")
local MapTypes = require("../Maps/MapTypes")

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
	member: Hill.Member?,
	userId: number,
	kind: CombatTypes.Kind,
	bot: boolean?,
	spectator: boolean?,
	epoch: number,
	ack: number,
	falls: number,
	state: PlayerState.State,
	combat: CombatState.State,
	aimX: number,
	aimY: number,
	-- The last reabsorbed chunk, drawn as a stream flowing back into the body.
	reabsorbTicks: number,
	reabsorbSequence: number,
	reabsorbDx: number,
	reabsorbDy: number,
	reabsorbTier: number,
}

export type MatchMeta = {
	mapCode: number,
	mapRevision: number,
	mode: MapTypes.GameMode,
	voteActive: boolean,
	voteKind: number, -- 1 = MapVote, 2 = RTV
	voteTimer: number,
	voteOptions: { number },
	voteTallies: { number },
}

export type Snapshot = {
	meta: MatchMeta?,
	hill: Hill.View?,
	tick: number,
	time: number,
	players: { PlayerSnapshot },
	projectiles: { CombatTypes.ProjectileView },
	effects: { CombatTypes.Effect },
	goo: { CombatTypes.GooView },
}

export type SnapshotPage = {
	meta: MatchMeta?,
	hill: Hill.View?,
	tick: number,
	time: number,
	page: number,
	pageCount: number,
	players: { PlayerSnapshot },
	projectiles: { CombatTypes.ProjectileView },
	effects: { CombatTypes.Effect },
	goo: { CombatTypes.GooView },
}

export type RosterEntry = {
	userId: number,
	name: string,
	isBot: boolean,
	spectator: boolean,
	kills: number,
	devolutions: number,
}

export type KillFeedPayload = {
	attackerId: number?,
	attackerName: string?,
	victimId: number,
	victimName: string,
	source: string,
	team: Collision.Team,
}

export type ControlMessage =
	{ kind: "Roster", entries: { RosterEntry } }
	| { kind: "KillFeed", event: KillFeedPayload }
	| { kind: "MapChange", mapId: string, displayName: string, mode: MapTypes.GameMode, revision: number }
	| { kind: "Banner", text: string }

return table.freeze({
	RemoteFolder = "ArenaNetwork",
	InputRemote = "Input",
	SnapshotRemote = "Snapshot",
	ActionRemote = "Action",
	ControlRemote = "Control",
	LobbyRemote = "Lobby",
	SettingsRemote = "Settings",
	HistorySize = 180,
	InputBatchSize = 8,
	SendInputEveryTicks = 2,
	SnapshotEveryTicks = 3,
	InputBufferTicks = 3,
	InputHoldTicks = 4,
	MaxQueuedInputTicks = 8,
	InterpolationDelay = 0.1,
})
