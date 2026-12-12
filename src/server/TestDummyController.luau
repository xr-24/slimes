--!strict

local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Types = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local StepPlayer = require("@game/ReplicatedStorage/Shared/Sim/StepPlayer")
local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local Turret = require("@game/ReplicatedStorage/Shared/Config/WeaponRegistry").Turret

local DummyController = {}
local kinds: { Types.Kind } = { "Target", "Turret", "BurningAlly" }

function DummyController.reset(actor: Types.Actor)
	local spawn = if actor.kind == "Target" then Arena.dummySpawns.Target
		elseif actor.kind == "Turret" then Arena.dummySpawns.Turret else Arena.dummySpawns.BurningAlly
	local team = if spawn.team == "Blue" then "Blue" else "Red"
	actor.state = StepPlayer(Arena, PlayerState.new(spawn.x, spawn.y, team, actor.equipped), ArenaMovement.Idle)
	actor.aimX = spawn.x - 1
	actor.aimY = spawn.y + 9
	actor.combat = CombatState.new(actor.equipped)
end

function DummyController.addTo(actors: { [number]: Types.Actor })
	for index, kind in kinds do
		local id = -1_000_000 - index
		local actor: Types.Actor = {
			userId = id, kind = kind, equipped = "Embers",
			state = ArenaMovement.spawn("Red", "Embers"), combat = CombatState.new("Embers"),
			epoch = 1, falls = 0, aimX = 0, aimY = 0,
		}
		DummyController.reset(actor)
		actors[id] = actor
	end
end

function DummyController.action(actor: Types.Actor, tick: number): ("Fire" | "Ignite")?
	if actor.state.devolved then
		return nil
	end
	if actor.kind == "Turret" and tick % Turret.Interval == 0 then
		return "Fire"
	end
	if actor.kind == "BurningAlly" and tick % 210 == 60 then
		return "Ignite"
	end
	return nil
end

return DummyController
