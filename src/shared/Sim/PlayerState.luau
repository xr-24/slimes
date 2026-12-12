--!strict

local RelicRegistry = require("../Config/RelicRegistry")
local AABB = require("../Math/AABB")
local MovementModel = require("./MovementModel")
local WorldCollision = require("./WorldCollision")

export type State = {
	team: WorldCollision.Team,
	formId: RelicRegistry.FormId,
	x: number,
	y: number,
	vx: number,
	vy: number,
	scale: number,
	movementScale: number,
	movementState: MovementModel.State,
	knockbackTicks: number,
	devolved: boolean,
	split: boolean,
	grounded: boolean,
	groundedOneWay: string?,
	ignoredOneWay: string?,
	airJumpsRemaining: number,
	jumpHeld: boolean,
	dropHeld: boolean,
}

local PlayerState = {}

function PlayerState.new(x: number, y: number, team: WorldCollision.Team, formId: RelicRegistry.FormId): State
	return {
		team = team,
		formId = formId,
		x = x,
		y = y,
		vx = 0,
		vy = 0,
		scale = 1,
		movementScale = 1,
		movementState = "None",
		knockbackTicks = 0,
		devolved = false,
		split = false,
		grounded = false,
		groundedOneWay = nil,
		ignoredOneWay = nil,
		airJumpsRemaining = RelicRegistry.Forms[formId].maxAirJumps,
		jumpHeld = false,
		dropHeld = false,
	}
end

function PlayerState.bounds(state: State): AABB.Bounds
	return AABB.at(RelicRegistry.Forms[state.formId].bounds, state.x, state.y, state.scale)
end

return PlayerState
