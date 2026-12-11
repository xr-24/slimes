--!strict

local Relics = require("../Config/RelicRegistry")
local Arena = require("../Levels/SandboxArenaLevel")
local AABB = require("../Math/AABB")
local PlayerState = require("./PlayerState")
local StepPlayer = require("./StepPlayer")
local Collision = require("./WorldCollision")

local ArenaMovement = {}
local crawlScale = 0.8 / Relics.Forms.Base.runPower

ArenaMovement.Idle = table.freeze({ moveX = 0, jump = false, drop = false })

function ArenaMovement.spawn(team: Collision.Team, form: Relics.FormId): PlayerState.State
	local location = Arena.playerSpawns[team]
	return StepPlayer(Arena, PlayerState.new(location.x, location.y, team, form), ArenaMovement.Idle)
end

function ArenaMovement.step(player: PlayerState.State, input: StepPlayer.Input): (PlayerState.State, boolean)
	local movementScale = if player.formId == "Base" and input.drop then crawlScale else 1
	local nextPlayer = StepPlayer(Arena, player, input, movementScale)
	if AABB.overlaps(PlayerState.bounds(nextPlayer), Arena.killbox) or nextPlayer.y >= Arena.height then
		return ArenaMovement.spawn(player.team, player.formId), true
	end
	return nextPlayer, false
end

return ArenaMovement
