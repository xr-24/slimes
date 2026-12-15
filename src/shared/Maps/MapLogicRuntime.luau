--!strict

local AABB = require("../Math/AABB")
local Config = require("../Config/SimulationConfig")
local MapTypes = require("./MapTypes")
local Types = require("../Sim/CombatTypes")
local Collision = require("../Sim/WorldCollision")

export type DamageableInfo = {
	hp: number,
	maxHp: number,
	destroyed: boolean,
	lastDamageTick: number,
	lastHealTick: number,
	lastDamageTeam: Collision.Team?,
}

export type StepContext = {
	tick: number,
	dt: number?,
	mode: MapTypes.GameMode,
	pointOwner: Collision.Team?,
	actors: { [number]: Types.Actor },
	isSpectator: ((number) -> boolean)?,
	getDamageable: ((string) -> DamageableInfo?)?,
}

export type LightRuntimeState = {
	on: boolean,
	alpha: number,
	colorSlot: number,
	angle: number,
}

export type StepResult = {
	messages: { string },
	scoreChanges: { { team: Collision.Team, change: string, value: number } },
	roundWinner: string?,
}

type NodeState = {
	def: MapTypes.SggLogicNode,
	value: boolean,
	prevValue: boolean,
	prevInput: boolean,
	prevReset: boolean,
	prevStart: boolean,
	prevEnd: boolean,
	latched: boolean,
	elapsed: number,
	fires: number,
	oscActive: boolean,
	oscState: boolean,
	oscTimer: number,
	lastAnyDmgTick: number,
	lastDmgHp: number?,
}

type ActivatorState = {
	def: MapTypes.SggLogicActivator,
	prevInput: boolean,
}

local function norm(s: string?): string
	if not s then
		return ""
	end
	local trimmed = (string.gsub(string.gsub(s, "^%s+", ""), "%s+$", ""))
	return string.lower(trimmed)
end

local MapLogicRuntime = {}

function MapLogicRuntime.new(
	sgg: MapTypes.SggMapData?,
	activeEntities: { [string]: boolean },
	colliders: { read [number]: Collision.Collider }?
)
	local nodeList: { NodeState } = {}
	local nodeByKey: { [string]: NodeState } = {}
	local activators: { ActivatorState } = {}
	local lightStates: { [string]: LightRuntimeState } = {}
	local scoreTriggers: { { def: MapTypes.SggEntity, prevInput: boolean } } = {}
	local msgTriggers: { { def: MapTypes.SggEntity, prevInput: boolean } } = {}
	local roundEndFired = false
	local simTime = 0

	local function resetEntityActives()
		table.clear(activeEntities)
		if colliders then
			for _, col in colliders do
				local c = col :: Collision.ExtendedCollider
				if c.entityId and c.startActive ~= nil then
					activeEntities[c.entityId] = c.startActive
				end
			end
		end
		if sgg then
			for _, e in sgg.entities do
				if e.startActive ~= nil then
					activeEntities[e.id] = e.startActive
				end
			end
			for _, l in sgg.lights do
				activeEntities[l.id] = l.startOn
			end
		end
	end

	local function build()
		table.clear(nodeList)
		table.clear(nodeByKey)
		table.clear(activators)
		table.clear(lightStates)
		table.clear(scoreTriggers)
		table.clear(msgTriggers)
		roundEndFired = false
		simTime = 0
		resetEntityActives()
		if not sgg then
			return
		end

		for _, def in sgg.logicNodes do
			local st: NodeState = {
				def = def,
				value = def.initialValue == true,
				prevValue = false,
				prevInput = false,
				prevReset = false,
				prevStart = false,
				prevEnd = false,
				latched = def.triggerOnStart == true,
				elapsed = 0,
				fires = 0,
				oscActive = def.autostart == true,
				oscState = if def.initialValue ~= nil then def.initialValue else true,
				oscTimer = 0,
				lastAnyDmgTick = -999999,
				lastDmgHp = nil,
			}
			table.insert(nodeList, st)
			local key = norm(def.logicKey)
			if key ~= "" then
				nodeByKey[key] = st
			end
			local idKey = norm(def.id)
			if idKey ~= "" and not nodeByKey[idKey] then
				nodeByKey[idKey] = st
			end
		end

		table.sort(nodeList, function(a: NodeState, b: NodeState): boolean
			local pa = a.def.nodePriority or 0
			local pb = b.def.nodePriority or 0
			if pa ~= pb then
				return pa < pb
			end
			return a.def.id < b.def.id
		end)

		for _, act in sgg.logicActivators do
			table.insert(activators, { def = act, prevInput = false })
			if act.activateOnStart then
				if act.behavior == "enable" then
					activeEntities[act.targetId] = true
				elseif act.behavior == "disable" then
					activeEntities[act.targetId] = false
				end
			end
		end

		for _, l in sgg.lights do
			lightStates[l.id] = {
				on = l.startOn,
				alpha = if l.startOn then 1 else 0,
				colorSlot = 1,
				angle = math.rad(l.direction),
			}
		end

		for _, e in sgg.entities do
			if e.kind == "ScoreTrigger" then
				table.insert(scoreTriggers, { def = e, prevInput = false })
			elseif e.kind == "GameplayMessage" then
				table.insert(msgTriggers, { def = e, prevInput = false })
			end
		end
	end

	build()

	local function resolve(key: string?): boolean
		local k = norm(key)
		if k == "" then
			return false
		end
		if k == "true" or k == "1" then
			return true
		end
		if k == "false" or k == "0" then
			return false
		end
		local st = nodeByKey[k]
		return if st then st.value else false
	end

	local function actorMatchesTeam(actor: Types.Actor, teamFilter: string?): boolean
		local f = norm(teamFilter)
		if f == "" or f == "any" or f == "all" then
			return true
		end
		return norm(actor.state.team) == f
	end

	local function playerInZones(actor: Types.Actor, bounds: AABB.Bounds, extra: { read [number]: AABB.Bounds }?): boolean
		local pb = AABB.fromEdges(actor.state.x - 6, actor.state.y - 10, actor.state.x + 6, actor.state.y + 22)
		if AABB.overlaps(pb, bounds) then
			return true
		end
		if extra then
			for _, b in extra do
				if AABB.overlaps(pb, b) then
					return true
				end
			end
		end
		return false
	end

	local function evaluateNode(st: NodeState, ctx: StepContext, dt: number): string?
		local d = st.def
		local kind = d.kind
		local out = false
		local roundWin: string? = nil

		if kind == "CpTrigger" then
			local req = norm(d.requiredOwner)
			local owner = if ctx.pointOwner then norm(ctx.pointOwner) else "neutral"
			if req == "red" then
				out = owner == "red"
			elseif req == "blue" then
				out = owner == "blue"
			elseif req == "neutral" then
				out = owner == "neutral"
			elseif req == "notneutral" or req == "not_neutral" then
				out = owner ~= "neutral"
			end
		elseif kind == "PlayerTrigger" then
			local active = activeEntities[d.id] ~= false
			local hit = false
			if active and d.bounds then
				for id, actor in ctx.actors do
					if ctx.isSpectator and ctx.isSpectator(id) then
						continue
					end
					if not actor.state.devolved and actorMatchesTeam(actor, d.team) and playerInZones(actor, d.bounds, d.extraBounds) then
						hit = true
						break
					end
				end
			end
			local maxFires = d.maxFires or 0
			if maxFires > 0 and st.fires >= maxFires then
				hit = false
			end
			local sm = norm(d.signalMode)
			if sm == "pulse" or sm == "rising" then
				out = hit and not st.prevInput
			else
				out = hit
			end
			if out and not st.prevValue and maxFires > 0 then
				st.fires += 1
			end
			st.prevInput = hit
		elseif kind == "DamageTrigger" then
			local info = if ctx.getDamageable and d.damageableEntity then ctx.getDamageable(d.damageableEntity) else nil
			if info then
				local triggered = false
				if d.triggerWhenDestroyed and info.destroyed then
					triggered = true
				end
				if d.triggerBelowThreshold and info.maxHp > 0 then
					local pct = (info.hp / info.maxHp) * 100
					if pct <= (d.triggerBelowPercent or 50) then
						triggered = true
					end
				end
				if d.triggerOnAnyDamage and info.lastDamageTick == ctx.tick then
					local cdTicks = math.round((d.anyDamageCooldown or 0) * Config.TickRate)
					if ctx.tick - st.lastAnyDmgTick >= cdTicks then
						st.lastAnyDmgTick = ctx.tick
						triggered = true
					end
				end
				if d.triggerOnHeal and st.lastDmgHp ~= nil and info.hp > st.lastDmgHp then
					triggered = true
				end
				st.lastDmgHp = info.hp
				out = triggered
			end
		elseif kind == "Gate" then
			local gt = norm(d.gateType)
			local vals: { boolean } = {}
			if norm(d.inputKey1) ~= "" then
				table.insert(vals, resolve(d.inputKey1))
			end
			if norm(d.inputKey2) ~= "" then
				table.insert(vals, resolve(d.inputKey2))
			end
			if norm(d.inputKey3) ~= "" then
				table.insert(vals, resolve(d.inputKey3))
			end
			if gt == "or" then
				for _, v in vals do
					if v then
						out = true
						break
					end
				end
			elseif gt == "xor" then
				local count = 0
				for _, v in vals do
					if v then
						count += 1
					end
				end
				out = (count % 2) == 1
			else
				-- AND gate: requires at least one wired input and all wired inputs true
				out = #vals > 0
				for _, v in vals do
					if not v then
						out = false
						break
					end
				end
			end
		elseif kind == "Not" then
			out = not resolve(d.inputKey)
		elseif kind == "RisingEdge" then
			local inp = resolve(d.inputKey)
			out = inp and not st.prevInput
			st.prevInput = inp
		elseif kind == "Latch" then
			local inp = resolve(d.inputKey)
			local rst = resolve(d.resetKey)
			if rst and not st.prevReset then
				st.latched = false
			elseif inp then
				st.latched = true
			end
			st.prevReset = rst
			out = st.latched
		elseif kind == "Timer" then
			local inp = st.latched or resolve(d.inputKey)
			local cd = math.max(0.001, d.countdownSeconds or 1)
			local delayT = d.delayedTrue ~= false
			local delayF = d.delayedFalse == true
			if inp then
				if delayT then
					st.elapsed = math.min(cd, st.elapsed + dt)
					out = st.elapsed >= cd
				else
					st.elapsed = cd
					out = true
				end
			else
				if delayF and st.elapsed > 0 then
					st.elapsed = math.max(0, st.elapsed - dt)
					out = st.elapsed > 0
				else
					st.elapsed = 0
					out = false
				end
			end
		elseif kind == "Oscillator" then
			local sw = resolve(d.startWhen)
			local ew = resolve(d.endWhen)
			if sw and not st.prevStart then
				st.oscActive = true
			end
			if ew and not st.prevEnd then
				st.oscActive = false
			end
			st.prevStart = sw
			st.prevEnd = ew
			if st.oscActive then
				st.oscTimer += dt
				local dur = math.max(0.02, if st.oscState then (d.trueTime or 1) else (d.falseTime or 1))
				if st.oscTimer >= dur then
					st.oscTimer -= dur
					st.oscState = not st.oscState
				end
			end
			out = st.oscState
		elseif kind == "RoundEnd" then
			local inp = resolve(d.inputKey)
			if inp then
				local cd = math.max(0, d.countdownSeconds or 0)
				st.elapsed += dt
				out = st.elapsed < cd
				if st.elapsed >= cd and not roundEndFired then
					roundEndFired = true
					roundWin = d.winner or "Red"
				end
			else
				st.elapsed = 0
				out = false
			end
		end

		st.prevValue = st.value
		st.value = out
		return roundWin
	end

	local function step(ctx: StepContext): StepResult
		local dt = ctx.dt or Config.FixedDt
		simTime += dt
		local result: StepResult = {
			messages = {},
			scoreChanges = {},
			roundWinner = nil,
		}
		if not sgg then
			return result
		end

		for _, st in nodeList do
			local win = evaluateNode(st, ctx, dt)
			if win and not result.roundWinner then
				result.roundWinner = win
			end
		end

		for _, act in activators do
			local inp = resolve(act.def.inputKey)
			local beh = act.def.behavior
			if beh == "toggle" then
				if inp and not act.prevInput then
					local cur = activeEntities[act.def.targetId] ~= false
					activeEntities[act.def.targetId] = not cur
				end
			elseif beh == "enable" then
				if inp then
					activeEntities[act.def.targetId] = true
				end
			elseif beh == "disable" then
				if inp then
					activeEntities[act.def.targetId] = false
				end
			end
			act.prevInput = inp
		end

		for _, stTrigger in scoreTriggers do
			local inp = resolve(stTrigger.def.logicInput)
			if inp and not stTrigger.prevInput then
				local teamRaw = norm(stTrigger.def.team)
				local team: Collision.Team = if teamRaw == "blue" then "Blue" else "Red"
				table.insert(result.scoreChanges, {
					team = team,
					change = stTrigger.def.scoreChange or "add",
					value = stTrigger.def.value or 1,
				})
			end
			stTrigger.prevInput = inp
		end

		for _, msgTrigger in msgTriggers do
			local inp = resolve(msgTrigger.def.logicInput)
			if inp and not msgTrigger.prevInput and msgTrigger.def.message and msgTrigger.def.message ~= "" then
				table.insert(result.messages, msgTrigger.def.message)
			end
			msgTrigger.prevInput = inp
		end

		for _, l in sgg.lights do
			local ls = lightStates[l.id]
			if not ls then
				continue
			end
			if norm(l.followInput) ~= "" then
				ls.on = resolve(l.followInput)
			else
				if norm(l.onInput) ~= "" and resolve(l.onInput) then
					ls.on = true
				end
				if norm(l.offInput) ~= "" and resolve(l.offInput) then
					ls.on = false
				end
				if norm(l.toggleInput) ~= "" and resolve(l.toggleInput) then
					ls.on = not ls.on
				end
			end
			activeEntities[l.id] = ls.on

			local fade = l.fadeTime
			if fade > 0 then
				local stepAmt = dt / fade
				ls.alpha = if ls.on then math.min(1, ls.alpha + stepAmt) else math.max(0, ls.alpha - stepAmt)
			else
				ls.alpha = if ls.on then 1 else 0
			end

			if norm(l.colorInput) ~= "" then
				ls.colorSlot = if resolve(l.colorInput) then 2 else 1
			else
				ls.colorSlot = 1
			end

			local baseAngle = math.rad(l.direction)
			if l.motion == "spin" then
				ls.angle = baseAngle + simTime * math.rad(l.speed) + math.rad(l.phase)
			elseif l.motion == "sweep" then
				local sweep = math.sin(simTime * math.max(0.1, l.speed * 0.1) + math.rad(l.phase))
				ls.angle = baseAngle + sweep * math.rad(l.arc * 0.5)
			else
				ls.angle = baseAngle
			end
		end

		return result
	end

	return {
		reset = build,
		step = step,
		isEntityActive = function(id: string): boolean
			return activeEntities[id] ~= false
		end,
		getNodeValue = function(key: string): boolean
			return resolve(key)
		end,
		getLightState = function(id: string): LightRuntimeState?
			return lightStates[id]
		end,
	}
end

export type Runtime = typeof(MapLogicRuntime.new(nil, {}))

return MapLogicRuntime
