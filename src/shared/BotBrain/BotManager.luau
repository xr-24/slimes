--!strict

-- Unified BotManager (port of SGG's ServerBotManager.cs + BotBrainPracticeBotController.cs):
-- Runs identical autonomous BotBrain controllers for both Online Server Autofill
-- and Client-Local Practice, with staggered tick budgets and clean slot yielding.

local Types = require("../Sim/CombatTypes")
local Controls = require("../Sim/ControlInput")
local Collision = require("../Sim/WorldCollision")
local Hill = require("../Sim/HillMatch")
local BotBrainController = require("./BotBrainController")

export type BotOutput = BotBrainController.BotOutput

export type BotSlot = {
	userId: number,
	name: string,
	team: Collision.Team,
	controller: BotBrainController.Controller,
	lastThinkTick: number,
}

export type ManagerMode = "Practice" | "Autofill"

local BOT_ID_BASE = -2000000
local THINK_INTERVAL_TICKS = 3
local MAX_THINK_SLOTS_PER_TICK = 2

local NAME_POOL = {
	"Gloop",
	"Sludge",
	"Sparky",
	"Mire",
	"Nimbus",
	"Pebble",
	"Dewdrop",
	"Cinder",
	"Bramble",
	"Frosty",
	"Quartz",
	"Zephyr",
	"Ooze",
	"Lichen",
	"Ripple",
	"Basalt",
}

local BotManager = {}

function BotManager.new(
	mode: ManagerMode,
	friendlyBots: number?,
	enemyBots: number?,
	autofillPerTeam: number?
)
	local currentMode: ManagerMode = mode
	local targetFriendly = math.max(0, math.floor(friendlyBots or 0))
	local targetEnemy = math.max(0, math.floor(enemyBots or 0))
	local autofillTarget = math.max(0, math.floor(autofillPerTeam or 0))

	local slots: { [number]: BotSlot } = {}
	local slotOrder: { number } = {}
	local nextIndex = 1
	local roundRobinCursor = 1

	local function pickName(index: number): string
		return NAME_POOL[(index - 1) % #NAME_POOL + 1]
	end

	local function allocateBot(team: Collision.Team): BotSlot
		local idx = nextIndex
		nextIndex += 1
		local userId = BOT_ID_BASE - idx
		local laneBias = if idx % 3 == 0 then 1 elseif idx % 3 == 1 then -1 else 0
		local bot: BotSlot = {
			userId = userId,
			name = pickName(idx),
			team = team,
			controller = BotBrainController.new(idx, laneBias),
			lastThinkTick = -999,
		}
		slots[userId] = bot
		table.insert(slotOrder, userId)
		return bot
	end

	local function releaseBot(userId: number)
		slots[userId] = nil
		local pos = table.find(slotOrder, userId)
		if pos then
			table.remove(slotOrder, pos)
		end
	end

	local function pickRemovableBot(team: Collision.Team, actors: { [number]: Types.Actor }): number?
		local fallback: number? = nil
		for _, id in slotOrder do
			local b = slots[id]
			if b and b.team == team then
				local a = actors[id]
				if a and a.state.devolved then
					return id
				end
				fallback = id
			end
		end
		return fallback
	end

	local function reconcileRoster(
		actors: { [number]: Types.Actor },
		humanTeams: { [number]: Collision.Team },
		addBot: (userId: number, team: Collision.Team, name: string) -> (),
		removeBot: (userId: number) -> ()
	)
		local redHumans, blueHumans = 0, 0
		local primaryHumanTeam: Collision.Team = "Red"
		local sawHuman = false
		for _, team in humanTeams do
			if not sawHuman then
				primaryHumanTeam = team
				sawHuman = true
			end
			if team == "Red" then
				redHumans += 1
			else
				blueHumans += 1
			end
		end

		local desiredRed, desiredBlue = 0, 0
		if currentMode == "Practice" then
			if primaryHumanTeam == "Red" then
				desiredRed = targetFriendly
				desiredBlue = targetEnemy
			else
				desiredBlue = targetFriendly
				desiredRed = targetEnemy
			end
		else
			if redHumans + blueHumans > 0 and autofillTarget > 0 then
				desiredRed = math.max(0, autofillTarget - redHumans)
				desiredBlue = math.max(0, autofillTarget - blueHumans)
			end
		end

		local redBots, blueBots = 0, 0
		for _, b in slots do
			if b.team == "Red" then
				redBots += 1
			else
				blueBots += 1
			end
		end

		while redBots > desiredRed do
			local victim = pickRemovableBot("Red", actors)
			if not victim then
				break
			end
			releaseBot(victim)
			removeBot(victim)
			redBots -= 1
		end
		while blueBots > desiredBlue do
			local victim = pickRemovableBot("Blue", actors)
			if not victim then
				break
			end
			releaseBot(victim)
			removeBot(victim)
			blueBots -= 1
		end

		while redBots < desiredRed do
			local bot = allocateBot("Red")
			addBot(bot.userId, "Red", bot.name)
			redBots += 1
		end
		while blueBots < desiredBlue do
			local bot = allocateBot("Blue")
			addBot(bot.userId, "Blue", bot.name)
			blueBots += 1
		end
	end

	local function buildInputs(
		tick: number,
		actors: { [number]: Types.Actor },
		members: { [number]: Hill.Member },
		hillView: Hill.View?
	): ({ [number]: { controls: Controls.Input, aimX: number, aimY: number } }, { { userId: number, request: string, epoch: number } })
		local out: { [number]: { controls: Controls.Input, aimX: number, aimY: number } } = {}
		local actions: { { userId: number, request: string, epoch: number } } = {}
		local count = #slotOrder
		if count == 0 then
			return out, actions
		end

		local budget = MAX_THINK_SLOTS_PER_TICK
		local visited = 0
		local thoughtThisTick: { [number]: boolean } = {}
		while visited < count and budget > 0 do
			if roundRobinCursor > count then
				roundRobinCursor = 1
			end
			local id = slotOrder[roundRobinCursor]
			roundRobinCursor += 1
			visited += 1
			local bot = slots[id]
			local actor = actors[id]
			if bot and actor and tick - bot.lastThinkTick >= THINK_INTERVAL_TICKS then
				bot.lastThinkTick = tick
				budget -= 1
				thoughtThisTick[id] = true
				local res = bot.controller.think(actor, actors, members[id], hillView, tick)
				out[id] = { controls = res.controls, aimX = res.aimX, aimY = res.aimY }
				if res.pendingAction then
					table.insert(actions, { userId = id, request = res.pendingAction, epoch = actor.epoch })
				end
			end
		end

		for _, id in slotOrder do
			if not thoughtThisTick[id] then
				local bot = slots[id]
				local actor = actors[id]
				if bot and actor then
					local res = bot.controller.stepCached(actor, tick)
					out[id] = { controls = res.controls, aimX = res.aimX, aimY = res.aimY }
					if res.pendingAction then
						table.insert(actions, { userId = id, request = res.pendingAction, epoch = actor.epoch })
					end
				end
			end
		end

		return out, actions
	end

	local function resetAll()
		for _, bot in slots do
			bot.controller.reset()
		end
	end

	local function clearAll(removeBot: (userId: number) -> ())
		local ids = table.clone(slotOrder)
		table.clear(slotOrder)
		table.clear(slots)
		roundRobinCursor = 1
		for _, id in ids do
			removeBot(id)
		end
	end

	return {
		reconcileRoster = reconcileRoster,
		buildInputs = buildInputs,
		resetAll = resetAll,
		clearAll = clearAll,
		setPracticeCounts = function(friendly: number, enemy: number)
			currentMode = "Practice"
			targetFriendly = math.max(0, math.floor(friendly))
			targetEnemy = math.max(0, math.floor(enemy))
		end,
		setAutofillTarget = function(perTeam: number)
			currentMode = "Autofill"
			autofillTarget = math.max(0, math.floor(perTeam))
		end,
		getBotCount = function(): number
			return #slotOrder
		end,
		isBotId = function(userId: number): boolean
			return slots[userId] ~= nil
		end,
		syncTeam = function(userId: number, team: Collision.Team)
			local bot = slots[userId]
			if bot then
				bot.team = team
			end
		end,
	}
end

return BotManager
