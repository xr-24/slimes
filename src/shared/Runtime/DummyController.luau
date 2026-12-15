--!strict

local Arena = require("../Levels/SandboxArenaLevel")
local Types = require("../Sim/CombatTypes")
local CombatState = require("../Sim/CombatState")
local PlayerState = require("../Sim/PlayerState")
local StepPlayer = require("../Sim/StepPlayer")
local ArenaMovement = require("../Sim/ArenaMovement")
local Relics = require("../Config/RelicRegistry")
local Collision = require("../Sim/WorldCollision")
local GooChunks = require("../Void/GooChunks")

local DummyController = {}

local function place(actor: Types.Actor, team: Collision.Team, x: number, wounded: boolean)
	local y = Arena.playerSpawns[team].y
	actor.state = StepPlayer(Arena, PlayerState.new(x, y, team, actor.equipped), ArenaMovement.Idle)
	actor.aimX = x + (if team == "Red" then 96 else -96)
	actor.aimY = actor.state.y
	actor.combat = CombatState.new(actor.equipped)
	if wounded then
		actor.combat.hp /= 3
	end
	actor.goo = GooChunks.new(actor.combat.hp)
	actor.epoch += 1
end

function DummyController.new(actors: { [number]: Types.Actor })
	local function add(id: number): Types.Actor
		local actor: Types.Actor = {
			userId = id,
			kind = "Target",
			equipped = "Magma",
			state = ArenaMovement.spawn("Red", "Magma"),
			combat = CombatState.new("Magma"),
			epoch = 0,
			falls = 0,
			aimX = 0,
			aimY = 0,
			goo = GooChunks.new(0),
		}
		actors[id] = actor
		return actor
	end

	local ally, enemy = add(-1000001), add(-1000002)
	local fullTicks = 0
	local function arrange(team: Collision.Team)
		fullTicks = 0
		local red = team == "Red"
		if Arena.id=="ctf_vesper" then
			place(ally,team,if red then 1320 else 3170,true)
			place(enemy,if red then "Blue" else "Red",if red then 1542 else 2940,false)
			return
		end
		place(ally, team, if red then 224 else Arena.width - 224, true)
		place(enemy, if red then "Blue" else "Red", if red then 424 else Arena.width - 424, false)
	end
	arrange("Red")

	local function step(actor: Types.Actor)
		-- Keep a level gaze during knockback and reformation.
		actor.aimX = actor.state.x + (if actor.state.team == "Red" then 96 else -96)
		actor.aimY = actor.state.y
		if actor.state.devolved then
			return
		end
		local cap = Relics.Forms[actor.equipped].maxHealth
		if actor == ally then
			fullTicks = if actor.combat.hp >= cap then fullTicks + 1 else 0
			if fullTicks >= 180 and actor.combat.shield == 0 then
				actor.combat.hp = cap / 3
				fullTicks = 0
			end
		end
	end

	local function destroy()
		actors[-1000001] = nil
		actors[-1000002] = nil
	end

	return {
		arrange = arrange,
		step = step,
		destroy = destroy,
	}
end

return DummyController
