--!strict

local CombatState = require("./CombatState")
local PlayerState = require("./PlayerState")
local Collision = require("./WorldCollision")
local Relics = require("../Config/RelicRegistry")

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
}

export type ProjectileKind = "Flame" | "Lance" | "Orb" | "Mote"
export type ProjectileView = {
	id: number,
	kind: ProjectileKind,
	team: Collision.Team,
	x: number,
	y: number,
}

export type EffectKind = "Damage" | "Burst" | "Devolve" | "Reform" | "Extinguish" | "Reflect" | "Mote"
export type Effect = {
	id: number,
	kind: EffectKind,
	team: Collision.Team,
	x: number,
	y: number,
	value: number,
}

return table.freeze({
	Names = table.freeze({ Target = "TARGET", Turret = "ORB TURRET", BurningAlly = "BURNING ALLY" }),
})
