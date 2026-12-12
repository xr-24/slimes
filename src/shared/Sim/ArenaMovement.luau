--!strict

local Relics = require("../Config/RelicRegistry")
local Arena = require("../Levels/SandboxArenaLevel")
local AABB = require("../Math/AABB")
local PlayerState = require("./PlayerState")
local StepPlayer = require("./StepPlayer")
local Collision = require("./WorldCollision")
local Controls = require("./ControlInput")

local ArenaMovement = {}
local crawlScale = 0.8 / Relics.Forms.Base.runPower

ArenaMovement.Idle = Controls.Idle

function ArenaMovement.spawn(team: Collision.Team, form: Relics.FormId): PlayerState.State
	local location = Arena.playerSpawns[team]
	return StepPlayer(Arena, PlayerState.new(location.x, location.y, team, form), ArenaMovement.Idle)
end

function ArenaMovement.step(player: PlayerState.State, input: Controls.Input): (PlayerState.State, boolean)
	local crawling = player.formId == "Base" and (player.devolved or input.drop or input.alt)
	local movementScale = if crawling then crawlScale else 1
	local nextPlayer = StepPlayer(Arena, player, input, movementScale)
	nextPlayer.split = player.formId == "Base" and input.primary == true
	if nextPlayer.knockbackTicks > 0 then
		nextPlayer.knockbackTicks -= 1
		if nextPlayer.knockbackTicks == 0 then
			nextPlayer.movementState = "None"
		end
	end
	if AABB.overlaps(PlayerState.bounds(nextPlayer), Arena.killbox) or nextPlayer.y >= Arena.height then
		return ArenaMovement.spawn(player.team, player.formId), true
	end
	return nextPlayer, false
end

function ArenaMovement.resize(player: PlayerState.State, form: Relics.FormId, scale: number): PlayerState.State?
	local feet = PlayerState.bounds(player).bottom
	local nextPlayer = table.clone(player)
	nextPlayer.formId, nextPlayer.scale = form, scale
	nextPlayer.y = feet - Relics.Forms[form].bounds.bottom * scale
	for _, shift in { 0, -2, 2, -4, 4, -8, 8 } do
		nextPlayer.x = player.x + shift
		local bounds = PlayerState.bounds(nextPlayer)
		local inner = AABB.fromEdges(bounds.left + 1e-7, bounds.top + 1e-7, bounds.right - 1e-7, bounds.bottom - 1e-7)
		local blocked = false
		for _, collider in Arena.colliders do
			if collider.kind ~= "OneWay" and collider.passTeam ~= player.team and AABB.overlaps(inner, collider.bounds) then
				blocked = true
				break
			end
		end
		if not blocked then
			return nextPlayer
		end
	end
	return nil
end

return ArenaMovement
