--!strict

local RelicRegistry = require("../Config/RelicRegistry")
local AABB = require("../Math/AABB")
local MovementModel = require("./MovementModel")
local WorldCollision = require("./WorldCollision")
local VoidRules = require("../Void/VoidRules")

export type State = {
	team: WorldCollision.Team,
	formId: RelicRegistry.FormId,
	splashSwap: boolean?, -- presentation of the last accepted core change
	core: RelicRegistry.FormId?,
	x: number,
	y: number,
	vx: number,
	vy: number,
	scale: number,
	movementScale: number,
	movementState: MovementModel.State,
	knockbackTicks: number,
	devolved: boolean,
	-- Primordial pose and its blend in source ticks (0 to 12). Split guards while M1 is held.
	pose: VoidRules.Pose,
	poseBlend: number,
	split: boolean,
	-- Held attack buttons, kept for presentation (aim limbs, Ice block) and replay.
	primaryHeld: boolean,
	altHeld: boolean,
	grounded: boolean,
	groundedOneWay: string?,
	ignoredOneWay: string?,
	airJumpsRemaining: number,
	jumpHeld: boolean,
	bounceY: number?, -- takeoff height of a held Water jump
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
		pose = "Normal",
		poseBlend = 0,
		split = false,
		primaryHeld = false,
		altHeld = false,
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
