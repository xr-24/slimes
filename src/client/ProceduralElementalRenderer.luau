--!strict

-- Per-actor presentation. The Base form is Void's procedural body (ported from OpenGarrison);
-- the elemental slimes run on the same rig with their own RigProfile (anatomy) and RigElements
-- shader. Everything draws into the shared WorldCanvas compositor.

local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Movement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Body = require("@game/ReplicatedStorage/Shared/Void/VoidBody")
local Raster = require("@game/ReplicatedStorage/Shared/Void/VoidRaster")
local Goo = require("@game/ReplicatedStorage/Shared/Void/VoidGoo")
local GooChunks = require("@game/ReplicatedStorage/Shared/Void/GooChunks")
local Compositor = require("@game/ReplicatedStorage/Shared/Void/VoidCompositor")
local RigProfile = require("@game/ReplicatedStorage/Shared/Void/RigProfile")
local RigElements = require("@game/ReplicatedStorage/Shared/Void/RigElements")
local Feedback = require("@game/ReplicatedStorage/Shared/Slimes/BodyFeedback")
local Art = require("@game/ReplicatedStorage/Shared/Slimes/AttackRaster")
local Shift = require("@game/ReplicatedStorage/Shared/Slimes/CoreShift")
local REABSORB_SECONDS = GooChunks.ReabsorbTicks / 30

export type Reabsorb = { ticks: number, sequence: number, dx: number, dy: number, tier: number }
export type DrawFrame = {
	state: PlayerState.State,
	combat: CombatState.State,
	position: Vector2, -- rendered world position
	aim: Vector2, -- aim relative to position
	reabsorb: Reabsorb?,
	target: Vector2?,
	trainingTarget: boolean?,
	isLocal: boolean?,
	epoch: number,
	shake: boolean,
}

local Renderer = {}
local nextInstancePhase = 0

function Renderer.new(parent: Frame, fullRate: (() -> boolean)?)
	local spark = Instance.new("Frame")
	spark.Name = "Afterburn"
	spark.Visible = false
	spark.BorderSizePixel = 0
	spark.BackgroundColor3 = Color3.fromRGB(255, 164, 84)
	spark.Rotation = 45
	spark.ZIndex = 8
	spark.Parent = parent

	local body = Body.new()
	local canvas = Raster.newCanvas()
	local swap: Shift.Transition? = nil
	local patch = Goo.newPatch()
	local scratch = buffer.create(buffer.len(canvas.colors))
	local epoch, hp, hitAge, hitAmount, seed = -1, 0, 1, 0, 0
	local wasDown, reform = false, 1
	local bodyForm = "Base"
	local lastTeam = ""
	local lastCore = ""
	local lastDevolved = false
	local lastPose = ""
	local clock = 0
	local grasp = 0
	local rasterTick = -1
	nextInstancePhase += 1
	local nextRaster = (nextInstancePhase % 3) * (1 / 60)
	local rasterCellX, rasterCellY = math.huge, math.huge
	local sparkTime = 0
	local hooked = false
	local transformBlend = 0
	local lastVelocity = Vector2.zero
	local visible = true
	local reabsorbSequence = -1
	local reabsorbStart = Vector2.zero
	local reabsorbAge = math.huge

	-- Advance the simulation and draw world goo that sits behind every body.
	local function drawBehind(frame: DrawFrame, dt: number, comp: Compositor.Compositor?)
		local state, combat, position = frame.state, frame.combat, frame.position
		clock += dt
		local form = state.formId
		local primordial = form == "Base"
		local active = swap
		if active then
			active.age += dt
			if active.age >= Shift.Duration then swap = nil end
		end
		if state.devolved or epoch < 0 or state.team ~= lastTeam then
			swap = nil
		elseif form ~= bodyForm then
			-- A second input can interrupt the first curl at any point.
			local prior = swap
			local source = if prior then prior.frame else canvas
			swap = if not primordial and not wasDown and rasterTick >= 0
				then Shift.begin(source,bodyForm,form,frame.aim.X<0,state.splashSwap) else nil
		end
		hitAge += dt
		reform = math.min(1,reform+dt/0.46)
		if epoch ~= frame.epoch then
			grasp = 0
			hitAge, reform = 1, 1
		else
			if wasDown and not state.devolved then reform = 0 end
			if form ~= bodyForm and not wasDown then reform = 1 end
			if combat.hp < hp and (combat.hit > 0 or state.devolved) then
				hitAge, hitAmount, seed = 0, hp-combat.hp, seed+1
			end
		end
		if state.devolved then reform = 1 end
		epoch, hp, wasDown = frame.epoch, combat.hp, state.devolved
		if form ~= bodyForm then
			body = Body.new(if primordial then RigProfile.Void else RigProfile.ByName[form])
			bodyForm = form
			transformBlend = 0
			rasterTick = -1
		end
		local changing = (form=="Tempest" or form=="Magma") and combat.motion>0
		if changing then
			lastVelocity = Vector2.new(state.vx,state.vy)
			transformBlend = math.min(1,transformBlend + dt*18)
		else
			transformBlend = math.max(0,transformBlend - dt*14)
		end
		local firing = CombatState.firing(combat, form)
		local aim = frame.aim
		local hx, hy, lash, reach, slack = 0, 0, 0, 0, 0
		if form ~= "Bloom" then
			hooked = false
		else
			if combat.motion > 0 then
				hooked = true
			elseif hooked and state.grounded then
				hooked = false
				body.landingCompression = math.max(body.landingCompression, 0.56)
			end
			if firing then
				hx, hy, lash, reach, slack = Movement.vinePose(state, combat)
				aim = Vector2.new(hx-position.X, hy-position.Y-6)
			end
		end
		local special = if form == "Ice" then combat.freeze > 0 elseif form == "Water" then frame.target ~= nil else false
		-- Reuse the last raster between idle target poses. All moving,
		-- injured and reforming bodies still get the full update rate.
		local resting = reform >= 1 and frame.trainingTarget and state.grounded and not state.devolved
			and state.vx == 0 and state.vy == 0 and combat.hit == 0 and combat.burn == 0
			and (not frame.reabsorb or frame.reabsorb.ticks == 0)
		local clampedDt = math.min(dt, 1 / 30)
		local stepped = Body.advance(Arena, body, {
			x = position.X, y = position.Y, simY = state.y, vx = state.vx, vy = state.vy,
			grounded = state.grounded, facingLeft = aim.X < 0,
			lash = lash, aimRadians = math.atan2(aim.Y, aim.X), primordial = true,
			pose = state.pose, poseBlend = state.poseBlend, scale = state.scale, health = combat.hp,
			reabsorb = math.clamp(1 - reabsorbAge / REABSORB_SECONDS, 0, 1), alive = true,
			firing = firing, special = special, cast = CombatState.castPulse(combat, form),
		}, if resting then clampedDt * 0.45 else clampedDt, clock)
		local cellX, cellY = math.floor(position.X * 0.5), math.floor(position.Y * 0.5)
		local coreKey = state.core or ""
		local hardDirty = rasterTick < 0
			or state.team ~= lastTeam
			or coreKey ~= lastCore
			or state.devolved ~= lastDevolved
			or state.pose ~= lastPose
		local interval = if resting then 1 / 12 elseif frame.isLocal then 1 / 30 else 1 / 20
		local needsRaster = hardDirty or (fullRate ~= nil and fullRate())
			or (clock >= nextRaster and (stepped or body.simTick ~= rasterTick or cellX ~= rasterCellX or cellY ~= rasterCellY))
		if needsRaster then
			nextRaster = clock + interval
			Raster.rasterize(Arena, body, canvas, state.team, position.X, position.Y, state.core)
			rasterTick, rasterCellX, rasterCellY = body.simTick, cellX, cellY
			lastTeam, lastCore, lastDevolved, lastPose = state.team, coreKey, state.devolved, state.pose
		elseif cellX ~= rasterCellX or cellY ~= rasterCellY then
			local dx = cellX - rasterCellX
			local dy = cellY - rasterCellY
			canvas.baseGx += dx
			canvas.baseGy += dy
			canvas.anchorCellX += dx
			canvas.anchorCellY += dy
			rasterCellX = cellX
			rasterCellY = cellY
		end

		-- The last reabsorbed chunk streams back into the body.
		local info = frame.reabsorb
		if info and info.ticks > 0 and info.sequence ~= reabsorbSequence then
			reabsorbSequence = info.sequence
			reabsorbStart = Vector2.new(state.x + info.dx, state.y + info.dy)
			reabsorbAge = 0
		end
		reabsorbAge += dt
		if not comp or not visible then
			return
		end
		if reach > 0 then
			local _, _, tx, ty = RigElements.limbTip(body, position.X, position.Y)
			Art.vine(comp, tx, ty, hx, hy, slack, reach)
		end
		local linked = frame.target
		if linked then
			local _, _, tx, ty = RigElements.limbTip(body, position.X, position.Y)
			Art.stream(comp, state.team, tx, ty, linked.X, linked.Y, clock, combat.surge > 0, combat.draining)
		end
		Compositor.worldTar(comp, body, canvas.baseGx, canvas.baseGy, 1,
			if (state.core or form) == 'Base' then nil else RigElements.residueColors(state.core or form, state.team))
		if info and reabsorbAge < REABSORB_SECONDS then
			local melt = state.pose == "Melt"
			local target = position - Vector2.new(0, (if melt then -5 else 5) * state.scale)
			Goo.rasterize(Arena, patch, reabsorbStart.X, reabsorbStart.Y, target.X, target.Y, 0, 0, info.tier, 0, true,
				reabsorbAge / REABSORB_SECONDS, clock, state.team, state.core or form)
			Compositor.goo(comp, patch)
		end
	end

	-- Draw the body itself, plus its GUI overlays.
	local function drawBody(frame: DrawFrame, dt: number, zoom: number, comp: Compositor.Compositor?)
		local state, combat, position = frame.state, frame.combat, frame.position
		local unit = state.scale * zoom
		local screen = position * zoom
		local feetY = screen.Y + 24 * unit
		sparkTime += dt
		spark.Visible = visible and combat.burn > 0 and transformBlend == 0
		if spark.Visible then
			spark.Position = UDim2.fromOffset(math.round(screen.X + math.sin(sparkTime * 16) * 8 * unit),
				math.round(feetY - (31 + math.sin(sparkTime * 23) * 5) * unit))
			spark.Size = UDim2.fromOffset(3 * zoom, 3 * zoom)
		end
		if not comp or not visible then
			return
		end
		if transformBlend < 1 then
			local shift = swap
			local sprite = if shift then Shift.sample(shift,canvas,shift.age/Shift.Duration,state.grounded) else canvas
			local scale = sprite.drawScale
			sprite.drawScale = scale*(1-0.78*transformBlend)
			local dx,dy,tint = Feedback.rumble(hitAge,hitAmount,seed)
			Feedback.draw(comp,sprite,scratch,state.formId,position.X,position.Y,1-transformBlend,
				reform,tint,if frame.shake then dx else 0,if frame.shake then dy else 0)
			sprite.drawScale = scale
		end
		if transformBlend > 0 then
			local shape = if state.formId=="Tempest" then Art.ball else Art.wildfire
			shape(comp,state.team,position.X,position.Y+9,lastVelocity.X,lastVelocity.Y,clock,transformBlend)
		end

		if state.formId == "Magma" and combat.flame > 0 and CombatState.firing(combat, "Magma") and combat.slot == 1 then
			local _, _, tx, ty = RigElements.limbTip(body, position.X, position.Y)
			Art.jet(comp, state.team, tx, ty, body.aimAngle, clock)
		end
		local bound = combat.rooted > 0 and state.grounded
		grasp = math.clamp(grasp + dt*(if bound then 9 else -12),0,1)
		if grasp > 0 then
			local feet = position.Y + (PlayerState.bounds(state).bottom - state.y)
			Art.grasp(comp,position.X,feet,clock,grasp,state.scale)
		end
		if combat.shield > 0 then Art.shield(comp, state.team, position.X, position.Y + 5, clock) end
	end

	return {
		drawBehind = drawBehind,
		drawBody = drawBody,
		setVisible = function(value: boolean)
			visible = value
			if not value then epoch = -1 end
		end,
	}
end

return Renderer
