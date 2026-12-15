--!strict

local CombatState = require("./CombatState")
local PlayerState = require("./PlayerState")
local Collision = require("./WorldCollision")
local Relics = require("../Config/RelicRegistry")
local GooChunks = require("../Void/GooChunks")

export type Kind = "Player" | "Target" | "Turret" | "BurningAlly"
export type Actor = {
	userId: number,
	kind: Kind,
	state: PlayerState.State,
	combat: CombatState.State,
	equipped: Relics.FormId,
	epoch: number,
	falls: number,
	aimX: number,
	aimY: number,
	goo: GooChunks.State,
}

export type ProjectileKind = "Flame" | "Orb" | "Shard" | "Hail" | "Drop" | "BoltMark" | "Bubble" | "Crystal" | "Spire" | "Fuse" | "RootMark" | "Roots" | "Thorn" | "Lily" | "Seed"
export type ProjectileView = {
	id: number,
	kind: ProjectileKind,
	angle: number?,
	age: number?,
	hp: number?,
	team: Collision.Team,
	x: number,
	y: number,
}

export type EffectKind = "Damage" | "Burst" | "Devolve" | "Reform" | "Extinguish" | "Reflect" | "Mote" | "Steam" | "Shatter" | "Splash" | "Shock" | "Bolt" | "Pop" | "Fracture" | "Wilt" | "Fizzle" | "Uproot"
export type Effect = {
	id: number,
	kind: EffectKind,
	team: Collision.Team,
	x: number,
	y: number,
	value: number,
}

-- A replicated goo chunk. Velocity is in pixels per source tick; seek is -1, 0 or 1.
export type GooView = {
	core: Relics.FormId?,
	owner: number,
	team: Collision.Team,
	x: number,
	y: number,
	vx: number,
	vy: number,
	tier: number,
	grounded: boolean,
	seek: number,
	sequence: number,
}

-- Damage effects carry a stable source index in their existing value field.
local hits = {"Flame","Wildfire","Afterburn","Shard","Hail","Drop","Shock","Bolt","Burst","Pop","Crystal","Spire","Vine","Seed","Stream"}
return table.freeze({
	Hits = table.freeze(hits),
	Names = table.freeze({ Target = "TARGET", Turret = "ORB TURRET", BurningAlly = "BURNING ALLY" }),
})
