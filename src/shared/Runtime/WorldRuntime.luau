--!strict

local AABB = require("../Math/AABB")
local Arena = require("../Levels/SandboxArenaLevel")
local ArenaMovement = require("../Sim/ArenaMovement")
local Packets = require("../Net/PacketTypes")
local Collision = require("../Sim/WorldCollision")
local CombatState = require("../Sim/CombatState")
local Types = require("../Sim/CombatTypes")
local Relics = require("../Config/RelicRegistry")
local Controls = require("../Sim/ControlInput")
local GooChunks = require("../Void/GooChunks")
local Hill = require("../Sim/HillMatch")
local Deathmatch = require("../Sim/DeathmatchMatch")
local MapTypes = require("../Maps/MapTypes")
local MapRegistry = require("../Maps/MapRegistry")
local MapRotation = require("../Maps/MapRotation")
local MapLogicRuntime = require("../Maps/MapLogicRuntime")
local MapEntitiesRuntime = require("../Maps/MapEntitiesRuntime")
local VoteCoordinator = require("../Maps/VoteCoordinator")
local AutoBalancer = require("./AutoBalancer")
local CombatResolver = require("./CombatResolver")
local DummyController = require("./DummyController")
local BotManager = require("../BotBrain/BotManager")

export type WorldConfig = {
	mode: MapTypes.GameMode?,
	mapId: string?,
	rotation: { string }?,
	roundsPerMap: number?,
	shuffleRotation: boolean?,
	enableDummies: boolean?,
	enableMapVote: boolean?,
	autoBalance: boolean?,
	friendlyBots: number?,
	enemyBots: number?,
	autofillTarget: number?,
	seed: number?,
}

export type MatchConfigUpdate = {
	mode: MapTypes.GameMode?,
	mapId: string?,
	rotation: { string }?,
	roundsPerMap: number?,
	autofillTarget: number?,
	enableMapVote: boolean?,
}

export type Session = {
	reserve: { [Relics.FormId]: CombatState.State }?,
	ack: number,
	queue: { [number]: Packets.Input },
	readyTick: number?,
	lastInputTick: number,
	held: Controls.Input,
	lastActionTick: number,
	isBot: boolean,
	spectator: boolean,
	spectatorActor: Types.Actor?,
	joinedTick: number,
	kills: number,
	devolutions: number,
}

export type WorldEvent =
	{ kind: "MapChanged", mapId: string, displayName: string, mode: MapTypes.GameMode, revision: number }
	| { kind: "KillFeed", victimId: number, victimName: string, attackerId: number?, attackerName: string?, source: string, team: Collision.Team }
	| { kind: "VoteStarted", title: string }
	| { kind: "VoteEnded", passed: boolean, winnerId: string?, winnerLabel: string? }
	| { kind: "Banner", text: string }

local WorldRuntime = {}

local function pickSpawnPoint(
	mode: MapTypes.GameMode,
	team: Collision.Team,
	excludeUserId: number,
	actors: { [number]: Types.Actor },
	cursors: { [Collision.Team]: number }
): MapTypes.Point2D
	local spawns = Arena.spawns
	if mode == "FFA" then
		local pool: { MapTypes.Point2D } = {}
		if spawns then
			for _, pt in spawns.Free do table.insert(pool, pt) end
			for _, pt in spawns.Red do table.insert(pool, pt) end
			for _, pt in spawns.Blue do table.insert(pool, pt) end
		end
		if #pool == 0 then
			table.insert(pool, Arena.playerSpawns.Red)
			table.insert(pool, Arena.playerSpawns.Blue)
		end
		local bestPt = pool[1]
		local bestScore = -1
		for _, pt in pool do
			local nearest = math.huge
			for id, other in actors do
				if id ~= excludeUserId and not other.state.devolved then
					local d2 = (other.state.x - pt.x) ^ 2 + (other.state.y - pt.y) ^ 2
					if d2 < nearest then
						nearest = d2
					end
				end
			end
			if nearest > bestScore then
				bestScore = nearest
				bestPt = pt
			end
		end
		return bestPt
	end
	local teamList = if spawns then (if team == "Red" then spawns.Red else spawns.Blue) else nil
	if teamList and #teamList > 0 then
		local idx = (cursors[team] or 0) % #teamList + 1
		cursors[team] = idx
		return teamList[idx]
	end
	return Arena.playerSpawns[team]
end

local function resetActor(
	actor: Types.Actor,
	team: Collision.Team,
	session: Session?,
	keepGoo: boolean?,
	spawnOverride: MapTypes.Point2D?
)
	actor.epoch += 1
	if not keepGoo then
		actor.goo = GooChunks.new(0)
	end
	actor.goo.suppress = true
	actor.state = ArenaMovement.spawn(team, actor.equipped, spawnOverride)
	actor.combat = CombatState.new(actor.equipped)
	if session then
		session.reserve = nil
		actor.aimX = actor.state.x + (if team == "Red" then 1 else -1)
		actor.aimY = actor.state.y + 9
		table.clear(session.queue)
		session.readyTick = nil
		session.held = ArenaMovement.Idle
	end
end

local function consumeInput(actor: Types.Actor, session: Session, tick: number): Controls.Input
	local readyTick = session.readyTick
	if not readyTick or tick < readyTick then
		return ArenaMovement.Idle
	end
	local seq = session.ack + 1
	if not session.queue[seq] then
		seq = math.huge
		for queuedSeq in session.queue do
			seq = math.min(seq, queuedSeq)
		end
	end
	local input = session.queue[seq]
	if input then
		session.queue[input.seq] = nil
		session.ack = input.seq
		session.lastInputTick = tick
		actor.aimX = input.aimX
		actor.aimY = input.aimY
		session.held = input.controls
	elseif tick - session.lastInputTick > Packets.InputHoldTicks then
		local held = session.held
		return { moveX = 0, jump = held.jump, drop = held.drop, primary = false, alt = false, slot = held.slot }
	end
	return session.held
end

function WorldRuntime.new(configOrPractice: (WorldConfig | boolean)?)
	local cfg: WorldConfig = if type(configOrPractice) == "boolean"
		then {
			mode = if configOrPractice then "Practice" else "KOTH",
			mapId = if configOrPractice then MapRegistry.DefaultPracticeId else MapRegistry.DefaultKothId,
			enableDummies = configOrPractice,
			enableMapVote = false,
		}
		elseif type(configOrPractice) == "table" then configOrPractice
		else {
			mode = "KOTH",
			mapId = MapRegistry.DefaultKothId,
			enableDummies = false,
			enableMapVote = true,
		}

	local mode: MapTypes.GameMode = cfg.mode or (if cfg.mapId then MapRegistry.require(cfg.mapId).mode else "KOTH")
	local initialMapId = cfg.mapId or (if mode == "Practice" then MapRegistry.DefaultPracticeId else MapRegistry.DefaultKothId)
	Arena.load(initialMapId, mode)

	local actors: { [number]: Types.Actor } = {}
	local sessions: { [number]: Session } = {}
	local names: { [number]: string } = {}
	local inputs: { [number]: Controls.Input } = {}
	local spawnCursors: { [Collision.Team]: number } = { Red = 0, Blue = 0 }
	local listeners: { (WorldEvent) -> () } = {}
	local tick = 0
	local rotation = MapRotation.new(initialMapId, cfg.rotation, cfg.roundsPerMap, cfg.shuffleRotation, cfg.seed)
	local votes = VoteCoordinator.new()
	local balancer = AutoBalancer.new(300)
	local mapVoteStartedForRound = -1
	local logicRuntime = MapLogicRuntime.new(Arena.sgg, Arena.activeEntities, Arena.colliders)
	local entitiesRuntime = MapEntitiesRuntime.new(Arena.sgg, Arena.dynamicColliders)
	local match = if mode == "TDM" or mode == "FFA"
		then Deathmatch.new(0, mode == "FFA")
		else Hill.new(0)
	local members: { [number]: Hill.Member } = {}

	local function isPracticeMode(): boolean
		return mode == "Practice"
	end

	local function isDeathmatchMode(): boolean
		return mode == "TDM" or mode == "FFA"
	end

	local function newMatchView(round: number): Hill.View
		if isDeathmatchMode() then
			return Deathmatch.new(round, mode == "FFA")
		end
		return Hill.new(round)
	end

	local function ffaLeaderStats(): (number, boolean, Collision.Team?)
		local topKills = 0
		local ties = false
		local topTeam: Collision.Team? = nil
		for id, sess in sessions do
			if not sess.spectator and actors[id] then
				if sess.kills > topKills then
					topKills = sess.kills
					ties = false
					topTeam = actors[id].state.team
				elseif sess.kills == topKills and topKills > 0 then
					ties = true
				end
			end
		end
		return topKills, ties, topTeam
	end

	local function emitEvent(ev: WorldEvent)
		for _, cb in listeners do
			cb(ev)
		end
	end

	local combat = CombatResolver.new(actors, function(ev)
		if ev.kind == "Devolve" then
			local victim = actors[ev.victimId]
			local vSess = sessions[ev.victimId]
			if vSess then
				vSess.devolutions += 1
			end
			if ev.attackerId and ev.attackerId ~= ev.victimId then
				local aSess = sessions[ev.attackerId]
				if aSess then
					aSess.kills += 1
					local aActor = actors[ev.attackerId]
					if isDeathmatchMode() and aActor then
						local leaderKills, isTie = ffaLeaderStats()
						Deathmatch.recordKill(match, mode == "FFA", aActor.state.team, leaderKills, isTie)
					end
				end
			end
			emitEvent({
				kind = "KillFeed",
				victimId = ev.victimId,
				victimName = names[ev.victimId] or ("Player" .. tostring(ev.victimId)),
				attackerId = ev.attackerId,
				attackerName = if ev.attackerId then (names[ev.attackerId] or ("Player" .. tostring(ev.attackerId))) else nil,
				source = ev.source,
				team = if victim then victim.state.team else "Red",
			})
		end
	end, cfg.seed, {
		intercept = function(team, x, y, dx, dy, before)
			return entitiesRuntime.interceptShot(team, x, y, dx, dy, before)
		end,
		hurt = function(entityId, amount, attackerTeam)
			entitiesRuntime.hurtDamageable(entityId, amount, tick, attackerTeam)
		end,
	})

	local useDummies = if cfg.enableDummies ~= nil then cfg.enableDummies else mode == "Practice"
	local dummies = if useDummies and isPracticeMode() then DummyController.new(actors) else nil
	local hasExplicitPracticeBots = cfg.friendlyBots ~= nil or cfg.enemyBots ~= nil
	local botMode: BotManager.ManagerMode = if hasExplicitPracticeBots or mode == "Practice" then "Practice" else "Autofill"
	local botManager = BotManager.new(botMode, cfg.friendlyBots, cfg.enemyBots, cfg.autofillTarget)

	local function alignPractice()
		if not dummies then
			return
		end
		local only: Types.Actor? = nil
		for id, sess in sessions do
			if not sess.isBot then
				if only then
					return
				end
				only = actors[id]
			end
		end
		dummies.arrange(if only then only.state.team else "Red")
	end

	local function addBotActor(botId: number, team: Collision.Team, name: string)
		local equipped: Relics.FormId = if isPracticeMode() then Relics.DefaultRelic else "Base"
		local spawnPt = pickSpawnPoint(mode, team, botId, actors, spawnCursors)
		local state = ArenaMovement.spawn(team, equipped, spawnPt)
		local combatState = CombatState.new(equipped)
		names[botId] = name
		actors[botId] = {
			userId = botId,
			kind = "Player",
			state = state,
			equipped = equipped,
			combat = combatState,
			epoch = 1,
			falls = 0,
			aimX = state.x + (if team == "Red" then 1 else -1),
			aimY = state.y + 9,
			goo = GooChunks.new(combatState.hp),
		}
		sessions[botId] = {
			ack = 0,
			queue = {},
			readyTick = nil,
			lastInputTick = 0,
			held = ArenaMovement.Idle,
			lastActionTick = -math.huge,
			isBot = true,
			spectator = false,
			spectatorActor = nil,
			joinedTick = tick,
			kills = 0,
			devolutions = 0,
		}
		if not isPracticeMode() then
			members[botId] = Hill.draft()
		end
	end

	local function removeBotActor(botId: number)
		actors[botId], sessions[botId], members[botId], names[botId] = nil, nil, nil, nil
	end

	local function syncBots()
		local humanTeams: { [number]: Collision.Team } = {}
		for id, sess in sessions do
			if not sess.isBot and not sess.spectator and actors[id] then
				humanTeams[id] = actors[id].state.team
			end
		end
		botManager.reconcileRoster(actors, humanTeams, addBotActor, removeBotActor)
	end

	local function nextRound()
		match = newMatchView(match.round + 1)
		logicRuntime.reset()
		entitiesRuntime.reset()
		if isDeathmatchMode() then
			for _, sess in sessions do
				sess.kills = 0
				sess.devolutions = 0
			end
		end
		local red: { number } = {}
		local blue: { number } = {}
		for id, sess in sessions do
			if not sess.spectator and actors[id] then
				table.insert(if actors[id].state.team == "Red" then red else blue, id)
			end
		end
		table.sort(red)
		table.sort(blue)
		local function assign(ids: { number }, team: Collision.Team, other: Collision.Team, count: number)
			for i, id in ids do
				local actor = actors[id]
				local assignedTeam = if mode ~= "FFA" and i > count then other else team
				actor.equipped, actor.falls = "Base", 0
				members[id] = Hill.draft()
				resetActor(actor, assignedTeam, sessions[id], false, pickSpawnPoint(mode, assignedTeam, id, actors, spawnCursors))
			end
		end
		local cap = math.ceil((#red + #blue) / 2)
		assign(red, "Red", "Blue", cap)
		assign(blue, "Blue", "Red", cap)
		combat.clear()
		balancer.reset()
		mapVoteStartedForRound = -1
	end

	local function loadMap(mapId: string, modeOverride: MapTypes.GameMode?)
		local def = MapRegistry.require(mapId)
		if modeOverride then
			mode = modeOverride
		elseif mode ~= "TDM" and mode ~= "FFA" then
			mode = def.mode
		elseif def.mode == "Practice" then
			mode = "Practice"
		end
		Arena.load(mapId, mode)
		logicRuntime = MapLogicRuntime.new(Arena.sgg, Arena.activeEntities, Arena.colliders)
		entitiesRuntime = MapEntitiesRuntime.new(Arena.sgg, Arena.dynamicColliders)
		rotation = MapRotation.new(def.id, rotation.maps, rotation.roundsPerMap, rotation.shuffle, cfg.seed)
		votes.clear()
		combat.clear()
		botManager.resetAll()
		if dummies and not isPracticeMode() then
			dummies.destroy()
			dummies = nil
		elseif dummies and isPracticeMode() then
			alignPractice()
		elseif not dummies and isPracticeMode() and useDummies then
			dummies = DummyController.new(actors)
		end
		if isPracticeMode() then
			match = Hill.new(0)
			for id, actor in actors do
				local session = sessions[id]
				if session then
					actor.equipped = Relics.DefaultRelic
					actor.falls = 0
					members[id] = nil
					resetActor(actor, actor.state.team, session, false, pickSpawnPoint(mode, actor.state.team, id, actors, spawnCursors))
				end
			end
		else
			match = newMatchView(0)
			if next(sessions) ~= nil then
				nextRound()
			end
		end
		syncBots()
		emitEvent({
			kind = "MapChanged",
			mapId = def.id,
			displayName = def.displayName,
			mode = mode,
			revision = Arena.revision,
		})
	end

	local function addPlayer(userId: number, displayName: string?, preferredTeam: Collision.Team?)
		if sessions[userId] then
			return
		end
		names[userId] = displayName or ("Player" .. tostring(userId))
		local balance = 0
		for id, sess in sessions do
			if actors[id] and not sess.isBot then
				balance += if actors[id].state.team == "Red" then 1 else -1
			end
		end
		local team: Collision.Team = preferredTeam or (if balance > 0 then "Blue" else "Red")
		local equipped: Relics.FormId = if isPracticeMode() then Relics.DefaultRelic else "Base"
		local spawnPt = pickSpawnPoint(mode, team, userId, actors, spawnCursors)
		local state = ArenaMovement.spawn(team, equipped, spawnPt)
		local combatState = CombatState.new(equipped)
		actors[userId] = {
			userId = userId,
			kind = "Player",
			state = state,
			equipped = equipped,
			combat = combatState,
			epoch = 1,
			falls = 0,
			aimX = state.x + (if team == "Red" then 1 else -1),
			aimY = state.y + 9,
			goo = GooChunks.new(combatState.hp),
		}
		sessions[userId] = {
			ack = 0,
			queue = {},
			readyTick = nil,
			lastInputTick = 0,
			held = ArenaMovement.Idle,
			lastActionTick = -math.huge,
			isBot = false,
			spectator = false,
			spectatorActor = nil,
			joinedTick = tick,
			kills = 0,
			devolutions = 0,
		}
		syncBots()
		if isPracticeMode() then
			alignPractice()
		elseif match.phase == "Waiting" then
			nextRound()
		else
			members[userId] = Hill.draft()
		end
	end

	local function humanCount(): number
		local count = 0
		for _, sess in sessions do
			if not sess.isBot and not sess.spectator then
				count += 1
			end
		end
		return count
	end

	local function removePlayer(userId: number)
		actors[userId], sessions[userId], members[userId], names[userId] = nil, nil, nil, nil
		syncBots()
		if isPracticeMode() then
			alignPractice()
		elseif humanCount() == 0 then
			-- Clean up remaining autofill bots via BotManager when the last human leaves
			botManager.clearAll(removeBotActor)
			if next(sessions) == nil then
				match = Hill.new(0)
				votes.clear()
				combat.clear()
			end
		end
	end

	local function receive(userId: number, batch: Packets.InputBatch)
		local session = sessions[userId]
		local actor = actors[userId] or (if session then session.spectatorActor else nil)
		if not session or not actor or batch.epoch ~= actor.epoch then
			return
		end
		local newest = session.ack
		for _, input in batch.inputs do
			if input.seq > session.ack and input.seq <= session.ack + Packets.HistorySize and not session.queue[input.seq] then
				session.queue[input.seq] = input
				session.readyTick = session.readyTick or (tick + Packets.InputBufferTicks)
				newest = math.max(newest, input.seq)
			end
		end

		local discardThrough = newest - Packets.MaxQueuedInputTicks
		if discardThrough > session.ack then
			for seq in session.queue do
				if seq <= discardThrough then
					session.queue[seq] = nil
				end
			end
			session.ack = discardThrough
		end
	end

	local function runAutoBalance(immediate: boolean?)
		if cfg.autoBalance == false or isPracticeMode() or mode == "FFA" then
			return
		end
		local candidates: { AutoBalancer.Candidate } = {}
		for id, sess in sessions do
			if not sess.spectator then
				local actor = actors[id]
				if actor then
					table.insert(candidates, {
						userId = id,
						team = actor.state.team,
						isBot = sess.isBot,
						devolved = actor.state.devolved,
						joinedTick = sess.joinedTick,
					})
				end
			end
		end
		local decision = balancer.check(tick, candidates, immediate)
		if decision then
			local actor = actors[decision.userId]
			local sess = sessions[decision.userId]
			if actor and sess then
				resetActor(actor, decision.toTeam, sess)
				if sess.isBot then
					botManager.syncTeam(decision.userId, decision.toTeam)
				end
				local label = names[decision.userId] or ("Player" .. tostring(decision.userId))
				emitEvent({ kind = "Banner", text = label .. " balanced to " .. decision.toTeam })
			end
		end
	end

	-- Swap bodies in place. A stowed kit keeps its own ammo and cooldowns.
	local function switchFfa(actor: Types.Actor, session: Session, form: Relics.FormId, splash: boolean)
		local old = actor.state.formId
		if old == form then return end
		local resized = ArenaMovement.resize(actor.state, form, 1)
		if not resized then return end
		local reserve: { [Relics.FormId]: CombatState.State } = session.reserve or {}
		resized.splashSwap = splash
		local current = actor.combat
		local kit = reserve[form] or CombatState.new(form)
		reserve[form] = nil
		if old ~= "Base" then
			if old == "Magma" and current.motion > 0 then ArenaMovement.endFlight(resized, current) end
			if current.freeze > 0 then current.recovery = math.max(current.recovery,current.freeze) end
			current.motion, current.freeze, current.link, current.surge = 0, 0, 0, 0
			current.draining = nil
			reserve[old] = current
		end
		session.reserve = reserve
		kit.hp = current.hp / Relics.Forms[old].maxHealth * Relics.Forms[form].maxHealth
		kit.burn, kit.burnTicks, kit.burnAge, kit.burnFraction =
			current.burn, current.burnTicks, current.burnAge, current.burnFraction
		kit.hit, kit.rooted, kit.slow, kit.shield = current.hit, current.rooted, current.slow, current.shield
		kit.regenBoost, kit.unhurt = current.regenBoost, current.unhurt
		resized.airJumpsRemaining = math.min(actor.state.airJumpsRemaining, Relics.Forms[form].maxAirJumps)
		actor.equipped, actor.combat, actor.state = form, kit, resized
		actor.goo.lastHealth = kit.hp
		actor.epoch += 1
		table.clear(session.queue)
		session.readyTick, session.held, session.lastActionTick = nil, ArenaMovement.Idle, tick
	end

	local function action(userId: number, request: string, epoch: number)
		local session = sessions[userId]
		if not session then
			return
		end
		local actor = actors[userId] or session.spectatorActor
		if not actor then
			return
		end
		if string.sub(request, 1, 4) == "Vote" then
			if session.isBot then
				return
			end
			local idx = tonumber(string.sub(request, 5))
			if idx then
				votes.cast(userId, idx)
			end
			return
		elseif request == "RTV" and not isPracticeMode() then
			if session.isBot then
				return
			end
			local candidates = MapRotation.peekCandidates(rotation, 1)
			local targetId = candidates[1]
			if targetId then
				local ok, reason = votes.startRtv(userId, targetId, MapRegistry.require(targetId).displayName, 900, math.max(1, humanCount()))
				if ok then
					emitEvent({ kind = "VoteStarted", title = "RTV" })
				elseif reason then
					emitEvent({ kind = "Banner", text = reason })
				end
			end
			return
		elseif request == "Spectate" and not isPracticeMode() then
			if tick - session.lastActionTick < 12 then
				return
			end
			session.lastActionTick = tick
			session.spectator = not session.spectator
			if session.spectator then
				actor.equipped = "Base"
				resetActor(actor, actor.state.team, session)
				session.spectatorActor = actor
				actors[userId] = nil
				members[userId] = nil
			else
				session.spectatorActor = nil
				actors[userId] = actor
				actor.equipped = "Base"
				members[userId] = Hill.draft()
				resetActor(actor, actor.state.team, session)
			end
			syncBots()
			return
		end

		if epoch ~= actor.epoch or (mode ~= "FFA" and tick - session.lastActionTick < 12) or session.spectator then
			return
		end
		local state = actor.state
		local member = members[userId]
		local spawnRoom = Arena.spawnRooms[state.team]
		local inSpawn = (mode == "KOTH" or mode == "TDM")
			and spawnRoom.right > spawnRoom.left
			and AABB.contains(spawnRoom, state.x, state.y)
		local prime = member ~= nil and member.prime > 0
		local freePractice = isPracticeMode()
		local ffa = mode == "FFA"
		if state.devolved or match.phase == "Victory" or (not inSpawn and not prime and not freePractice and not ffa) then
			return
		end
		local team = state.team
		local splash = string.sub(request,1,5) == "Cycle"
		if request == "Team" then
			if mode == "FFA" or (not inSpawn and not freePractice) then
				return
			end
			if not isPracticeMode() then
				local balance, count = 0, 0
				for id, sess in sessions do
					if not sess.isBot and not sess.spectator then
						local otherActor = actors[id]
						if otherActor then
							count += 1
							balance += if otherActor.state.team == team then 1 else -1
						end
					end
				end
				if count > 1 and balance <= 0 then
					return
				end
			end
			team = if team == "Red" then "Blue" else "Red"
		elseif splash or string.sub(request, 1, 6) == "Select" then
			local index = table.find(Relics.Selectable :: { string }, string.sub(request, if splash then 6 else 7))
			if not index then
				return
			end
			local form = Relics.Selectable[index]
			if splash and form == "Base" then return end
			if member and (form == "Base" or (not prime and not Hill.owns(member.mask, form))) then
				return
			end
			if ffa then
				if member and form ~= "Base" then switchFfa(actor, session, form, splash) end
				return
			end
			if not inSpawn then
				if freePractice then
					if form == actor.equipped then
						return
					end
					local resized = ArenaMovement.resize(state, form, 1)
					if resized then
						local kit = CombatState.new(form)
						resized.airJumpsRemaining = math.min(state.airJumpsRemaining, Relics.Forms[form].maxAirJumps)
						resized.splashSwap = splash
						actor.equipped, actor.combat, actor.state = form, kit, resized
						actor.epoch += 1
						table.clear(session.queue)
						session.readyTick, session.held, session.lastActionTick = nil, ArenaMovement.Idle, tick
						return
					end
				else
					if form == actor.equipped or tick - session.lastActionTick < 60 then
						return
					end
					local resized = ArenaMovement.resize(state, form, 1)
					if not resized then
						return
					end
					local kit = CombatState.new(form)
					kit.hp *= actor.combat.hp / Relics.Forms[state.formId].maxHealth
					kit.burn, kit.burnTicks, kit.burnAge, kit.burnFraction =
						actor.combat.burn, actor.combat.burnTicks, actor.combat.burnAge, actor.combat.burnFraction
					resized.airJumpsRemaining = math.min(state.airJumpsRemaining, Relics.Forms[form].maxAirJumps)
					resized.splashSwap = splash
					actor.equipped, actor.combat, actor.state = form, kit, resized
					actor.epoch += 1
					table.clear(session.queue)
					session.readyTick, session.held, session.lastActionTick = nil, ArenaMovement.Idle, tick
					return
				end
			end
			actor.equipped = form
		else
			return
		end
		session.lastActionTick = tick
		resetActor(actor, team, session, false, pickSpawnPoint(mode, team, userId, actors, spawnCursors))
		actor.state.splashSwap = splash
		if request == "Team" then
			syncBots()
			alignPractice()
		end
	end

	local function maybeStartMapVote()
		if cfg.enableMapVote ~= false
			and match.phase == "Victory"
			and mapVoteStartedForRound ~= match.round
			and MapRotation.shouldSwitchAfterRound(rotation)
			and #rotation.maps > 1
		then
			mapVoteStartedForRound = match.round
			local choices: { { id: string, label: string } } = {}
			for _, mapId in MapRotation.peekCandidates(rotation, 3) do
				table.insert(choices, { id = mapId, label = MapRegistry.require(mapId).displayName })
			end
			if #choices > 0 then
				votes.startMapVote(choices, math.max(60, Hill.Victory - 30), math.max(1, humanCount()))
				emitEvent({ kind = "VoteStarted", title = "VOTE NEXT MAP" })
			end
		end
	end

	local function step(): number
		tick += 1
		local resolution = votes.step(math.max(1, humanCount()))
		if resolution then
			emitEvent({
				kind = "VoteEnded",
				passed = resolution.passed,
				winnerId = resolution.winnerId,
				winnerLabel = resolution.winnerLabel,
			})
			if resolution.passed and resolution.winnerId then
				if resolution.kind == "MapVote" then
					MapRotation.queueNext(rotation, resolution.winnerId)
				elseif resolution.kind == "RTV" then
					loadMap(resolution.winnerId)
					return tick
				end
			end
		end

		local function stepMatch()
			if isPracticeMode() then
				return
			end
			if isDeathmatchMode() then
				local topK, tie, topTeam = ffaLeaderStats()
				Deathmatch.step(match, mode == "FFA", actors, members, topK, tie, topTeam)
			else
				Hill.step(match, actors, members)
			end
		end

		local function stepLogic()
			if not Arena.sgg then
				return
			end
			local res = logicRuntime.step({
				tick = tick,
				mode = mode,
				pointOwner = match.owner,
				actors = actors,
				isSpectator = function(id: number): boolean
					local s = sessions[id]
					return s ~= nil and s.spectator
				end,
				getDamageable = entitiesRuntime.getDamageable,
			})
			for _, msg in res.messages do
				emitEvent({ kind = "Banner", text = msg })
			end
			if not isPracticeMode() and Hill.active(match) then
				for _, sc in res.scoreChanges do
					local delta = sc.value
					if sc.change == "sub" or sc.change == "subtract" then
						delta = -delta
					elseif sc.change == "set" then
						if sc.team == "Red" then match.red = math.max(0, sc.value) else match.blue = math.max(0, sc.value) end
						delta = 0
					end
					if delta ~= 0 then
						if sc.team == "Red" then match.red = math.max(0, match.red + delta) else match.blue = math.max(0, match.blue + delta) end
					end
				end
				if res.roundWinner then
					local w = string.lower(res.roundWinner)
					match.owner = if w == "blue" then "Blue" else "Red"
					match.phase = "Victory"
					match.timer = Hill.Victory
				end
			end
		end

		if not isPracticeMode() and not Hill.active(match) then
			entitiesRuntime.stepPlatforms(actors)
			stepMatch()
			stepLogic()
			maybeStartMapVote()
			if match.phase == "Setup" and botManager.getBotCount() > 0 then
				local _, botActions = botManager.buildInputs(tick, actors, members, match)
				for _, act in botActions do
					action(act.userId, act.request, act.epoch)
				end
			end
			if match.phase == "Victory" and match.timer <= 0 then
				local nextId, changed = MapRotation.advanceRound(rotation)
				if changed then
					loadMap(nextId)
				else
					nextRound()
					runAutoBalance(true)
				end
			end
			for id, session in sessions do
				local targetActor = actors[id] or session.spectatorActor
				if targetActor then
					consumeInput(targetActor, session, tick)
				end
			end
			return tick
		end

		local function handleHazardKill(actor: Types.Actor, prevX: number, prevY: number, source: string, attackerId: number?)
			local session = sessions[actor.userId]
			actor.falls += 1
			combat.dropRemains(actor, prevX, prevY)
			resetActor(actor, actor.state.team, session, true, pickSpawnPoint(mode, actor.state.team, actor.userId, actors, spawnCursors))
			if not isPracticeMode() then
				if session then
					session.devolutions += 1
				end
				emitEvent({
					kind = "KillFeed",
					victimId = actor.userId,
					victimName = names[actor.userId] or ("Player" .. tostring(actor.userId)),
					attackerId = attackerId,
					attackerName = if attackerId then (names[attackerId] or ("Player" .. tostring(attackerId))) else nil,
					source = source,
					team = actor.state.team,
				})
			end
		end

		runAutoBalance(false)
		entitiesRuntime.stepPlatforms(actors)
		local botInputs, botActions = botManager.buildInputs(tick, actors, members, if isPracticeMode() then nil else match)
		for _, act in botActions do
			action(act.userId, act.request, act.epoch)
		end
		table.clear(inputs)
		for id, actor in actors do
			local session: Session? = sessions[id]
			local input: Controls.Input = ArenaMovement.Idle
			if session then
				local reserve = session.reserve
				if reserve then
					if actor.state.devolved then
						session.reserve = nil
					else
						for form, kit in reserve do
							CombatState.stepWeapons(kit, form, Controls.Idle)
							if form == "Magma" then kit.lance = math.max(0,kit.lance-1) end
						end
					end
				end
				if session.isBot then
					local bi = botInputs[id]
					if bi then
						actor.aimX = bi.aimX
						actor.aimY = bi.aimY
						input = bi.controls
					end
				else
					input = consumeInput(actor, session, tick)
				end
			end
			local previous = actor.state
			local state, fell = ArenaMovement.step(previous, input, actor.combat, actor.aimX, actor.aimY)
			if fell then
				handleHazardKill(actor, previous.x, previous.y, "Pit", nil)
			else
				actor.state = state
				if session then
					if not isPracticeMode() and ArenaMovement.sheltered(state) and not state.devolved then
						actor.combat.hp = math.min(Relics.Forms[state.formId].maxHealth, actor.combat.hp + 1)
						CombatState.extinguish(actor.combat)
					end
					inputs[id] = ArenaMovement.combatInput(state, input)
				elseif dummies then
					local activeDummies = dummies
					if activeDummies then
						activeDummies.step(actor)
					end
				end
			end
		end
		entitiesRuntime.stepEntities(tick, actors, logicRuntime, {
			onKill = function(victim, source, attackerId)
				handleHazardKill(victim, victim.state.x, victim.state.y, source, attackerId)
			end,
			onDamage = function(victim, amount, source)
				combat.damageExternal(victim, amount, source, nil)
			end,
		})
		combat.step(tick, inputs)
		for _, session in sessions do
			if session.spectator and session.spectatorActor then
				consumeInput(session.spectatorActor, session, tick)
			end
		end
		stepLogic()
		stepMatch()
		maybeStartMapVote()
		return tick
	end

	local function buildMeta(): Packets.MatchMeta
		local active = votes.active
		local opts: { number } = { 0, 0, 0 }
		local tallies: { number } = { 0, 0, 0 }
		local voteKind = 0
		local voteTimer = 0
		if active then
			voteKind = if active.kind == "MapVote" then 1 else 2
			voteTimer = active.ticksRemaining
			for i = 1, math.min(3, #active.options) do
				local opt = active.options[i]
				local m = MapRegistry.get(opt.id)
				opts[i] = if m then m.code else 0
				tallies[i] = opt.votes
			end
		end
		return {
			mapCode = Arena.code,
			mapRevision = Arena.revision,
			mode = mode,
			voteActive = active ~= nil,
			voteKind = voteKind,
			voteTimer = voteTimer,
			voteOptions = opts,
			voteTallies = tallies,
		}
	end

	local function packPlayer(id: number, actor: Types.Actor, session: Session?): Packets.PlayerSnapshot
		return {
			userId = id,
			kind = actor.kind,
			bot = if session then session.isBot else false,
			spectator = if session then session.spectator else false,
			state = actor.state,
			combat = actor.combat,
			member = members[id],
			epoch = actor.epoch,
			ack = if session then session.ack else 0,
			falls = actor.falls,
			aimX = actor.aimX,
			aimY = actor.aimY,
			reabsorbTicks = actor.goo.reabsorbTicks,
			reabsorbSequence = actor.goo.reabsorbSequence,
			reabsorbDx = actor.goo.reabsorbDx,
			reabsorbDy = actor.goo.reabsorbDy,
			reabsorbTier = actor.goo.reabsorbTier,
		}
	end

	local function snapshot(time: number): Packets.Snapshot
		local players: { Packets.PlayerSnapshot } = {}
		for id, actor in actors do
			table.insert(players, packPlayer(id, actor, sessions[id]))
		end
		for id, session in sessions do
			if session.spectator and session.spectatorActor then
				table.insert(players, packPlayer(id, session.spectatorActor, session))
			end
		end
		local projectiles, effects, goo = combat.snapshot()
		return {
			meta = buildMeta(),
			hill = if isPracticeMode() then nil else match,
			tick = tick,
			time = time,
			players = players,
			projectiles = projectiles,
			effects = effects,
			goo = goo,
		}
	end

	local function getRoster(): { Packets.RosterEntry }
		local list: { Packets.RosterEntry } = {}
		for id, session in sessions do
			table.insert(list, {
				userId = id,
				name = names[id] or ("Player" .. tostring(id)),
				isBot = session.isBot,
				spectator = session.spectator,
				kills = session.kills,
				devolutions = session.devolutions,
			})
		end
		return list
	end

	local function setPlayerName(userId: number, displayName: string)
		if sessions[userId] then
			names[userId] = displayName
		end
	end

	local function configureMatch(opts: MatchConfigUpdate)
		if opts.enableMapVote ~= nil then
			cfg.enableMapVote = opts.enableMapVote
		end
		local targetMap = opts.mapId or Arena.id
		local rotList = opts.rotation or rotation.maps
		local rounds = opts.roundsPerMap or rotation.roundsPerMap
		rotation = MapRotation.new(targetMap, rotList, rounds, rotation.shuffle, cfg.seed)
		if opts.autofillTarget ~= nil then
			botManager.setAutofillTarget(opts.autofillTarget)
		end
		if opts.mapId and MapRegistry.get(opts.mapId) then
			loadMap(opts.mapId, opts.mode)
		else
			if opts.mode then
				mode = opts.mode
				Arena.setMode(opts.mode)
			end
			syncBots()
		end
	end

	return {
		addPlayer = addPlayer,
		removePlayer = removePlayer,
		receive = receive,
		action = action,
		step = step,
		snapshot = snapshot,
		loadMap = loadMap,
		configureMatch = configureMatch,
		getMode = function() return mode end,
		getLogic = function() return logicRuntime end,
		getEntities = function() return entitiesRuntime end,
		getMapId = function() return Arena.id end,
		getMapRevision = function() return Arena.revision end,
		getMatch = function() return match end,
		getActiveVote = function() return votes.active end,
		getRotation = function() return rotation end,
		getRoster = getRoster,
		setPlayerName = setPlayerName,
		getHumanCount = humanCount,
		getBotCount = function(): number
			return botManager.getBotCount()
		end,
		setPracticeBots = function(friendly: number, enemy: number)
			botManager.setPracticeCounts(friendly, enemy)
			syncBots()
		end,
		setAutofillTarget = function(perTeam: number)
			botManager.setAutofillTarget(perTeam)
			syncBots()
		end,
		onEvent = function(cb: (WorldEvent) -> ())
			table.insert(listeners, cb)
		end,
	}
end

export type World = typeof(WorldRuntime.new())

return WorldRuntime
