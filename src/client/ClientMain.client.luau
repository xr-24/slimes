--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local CombatTypes = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Camera2D = require("./Camera2D")
local CombatRenderer = require("./CombatRenderer")
local HudController = require("./HudController")
local InputCollector = require("./InputCollector")
local NetworkClient = require("./NetworkClient")
local PredictionController = require("./PredictionController")
local ProceduralElementalRenderer = require("./ProceduralElementalRenderer")
local RemoteInterpolator = require("./RemoteInterpolator")
local WorldRenderer = require("./WorldRenderer2D")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)

local localPlayer = Players.LocalPlayer
local gui = Instance.new("ScreenGui")
gui.Name = "RelicArena"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.None
gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
gui.Parent = localPlayer:WaitForChild("PlayerGui")

local viewport = Instance.new("Frame")
viewport.Name = "Viewport"
viewport.Size = UDim2.fromScale(1, 1)
viewport.BackgroundColor3 = Color3.fromRGB(24, 40, 48)
viewport.BorderSizePixel = 0
viewport.ClipsDescendants = true
viewport.Parent = gui

local world = WorldRenderer.new(viewport)
local body = ProceduralElementalRenderer.new(world.scene)
local visuals = CombatRenderer.new(world.scene)
local hud = HudController.new(viewport)

local hitbox = Instance.new("Frame")
hitbox.Name = "PlayerBounds"
hitbox.BackgroundTransparency = 1
hitbox.ZIndex = 8
hitbox.Visible = false
hitbox.Parent = world.scene
local wire = Instance.new("UIStroke")
wire.Thickness = 1
wire.Color = Color3.fromRGB(189, 250, 194)
wire.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
wire.Parent = hitbox

local aimDot = Instance.new("Frame")
aimDot.Name = "AimDirection"
aimDot.BorderSizePixel = 0
aimDot.BackgroundColor3 = Color3.fromRGB(226, 238, 229)
aimDot.ZIndex = 7
aimDot.Parent = world.scene

type Renderer = typeof(ProceduralElementalRenderer.new(world.scene))
type Remote = {
	track: RemoteInterpolator.Track,
	mount: Frame?,
	renderer: Renderer?,
}
type Draw = { renderer: Renderer, state: PlayerState.State, combat: CombatState.State, position: Vector2, aim: Vector2 }

local prediction = PredictionController.new()
local remotes: { [number]: Remote } = {}
local falls, serverTick = 0, 0
local setSlot: ((number) -> ())? = nil
local network = NetworkClient.connect(function(frame)
	serverTick = frame.tick
	visuals.push(frame)
	local seen: { [number]: boolean } = {}
	for _, snapshot in frame.players do
		local id = snapshot.userId
		if id == localPlayer.UserId then
			local applySlot = setSlot
			if applySlot and prediction.epoch() ~= snapshot.epoch then
				applySlot(snapshot.combat.slot)
			end
			prediction.accept(snapshot)
			falls = snapshot.falls
		else
			seen[id] = true
			local remote = remotes[id]
			if not remote then
				local created: Remote = { track = {} }
				remotes[id] = created
				remote = created
			end
			RemoteInterpolator.push(remote.track, frame.time, snapshot)
		end
	end
	for id, remote in remotes do
		if not seen[id] then
			if remote.mount then
				remote.mount:Destroy()
			end
			remotes[id] = nil
		end
	end
end)

local debugVisible = false
local function canSelect(state: PlayerState.State): boolean
	return not state.devolved and AABB.contains(Arena.spawnRooms[state.team], state.x, state.y)
end

local function selectEmbers()
	local player = prediction.state()
	if player and canSelect(player) then
		hud.closeSelector()
		network.sendAction("SelectEmbers", prediction.epoch())
	end
end

local sampleInput, resetSlot = InputCollector.connect(function(action)
	local player = prediction.state()
	if action == "Debug" then
		debugVisible = not debugVisible
	elseif player and canSelect(player) then
		if action == "Team" then
			network.sendAction("Team", prediction.epoch())
		elseif action == "Form" then
			hud.toggleSelector()
		elseif action == "Confirm" and hud.isSelecting() then
			selectEmbers()
		end
	end
end)
setSlot = resetSlot
hud.connectSelect(selectEmbers)

local arenaSize = Vector2.new(Arena.width, Arena.height)
local fixedDt = Config.FixedDt
local accumulator, inputTicks, drawTurn = 0, 0, 0
local averageDt = fixedDt
local view: Camera2D.View? = nil

local function visible(position: Vector2, camera: Camera2D.View): boolean
	local screen = position * camera.zoom + camera.offset
	local size = viewport.AbsoluteSize
	local padding = 36 * camera.zoom
	return screen.X >= -padding and screen.Y >= -padding and screen.X <= size.X + padding and screen.Y <= size.Y + padding
end

local function mountRemote(id: number, kind: CombatTypes.Kind, remote: Remote): Renderer
	local renderer = remote.renderer
	if renderer then
		return renderer
	end
	local mount = Instance.new("Frame")
	mount.Name = "Remote_" .. tostring(id)
	mount.BackgroundTransparency = 1
	mount.Size = UDim2.fromOffset(0, 0)
	mount.Parent = world.scene
	local name = if kind == "Target" then CombatTypes.Names.Target elseif kind == "Turret" then CombatTypes.Names.Turret
		elseif kind == "BurningAlly" then CombatTypes.Names.BurningAlly else nil
	renderer = ProceduralElementalRenderer.new(mount, name)
	remote.mount = mount
	remote.renderer = renderer
	return renderer
end

RunService.PreRender:Connect(function(dt)
	local current = prediction.state()
	if not current then
		return
	end

	local mouse = UserInputService:GetMouseLocation() - viewport.AbsolutePosition
	local inputView = view or Camera2D.follow(viewport.AbsoluteSize, Vector2.new(current.x, current.y), arenaSize)
	local inputAim = Camera2D.screenToWorld(inputView, mouse)

	accumulator += math.min(dt, fixedDt * 8)
	while accumulator >= fixedDt do
		accumulator -= fixedDt
		local input = sampleInput()
		prediction.step(if hud.isSelecting() then ArenaMovement.Idle else input, inputAim)
		inputTicks += 1
	end
	if inputTicks >= Packets.SendInputEveryTicks then
		inputTicks %= Packets.SendInputEveryTicks
		network.sendInputs(prediction.batch())
	end

	local player = prediction.state() or current
	local combat = prediction.combat()
	if not combat then
		return
	end
	local position = prediction.drawPosition(accumulator / fixedDt, dt)
	local camera = Camera2D.follow(viewport.AbsoluteSize, position, arenaSize)
	view = camera
	world.draw(camera)

	local zoom = camera.zoom
	local aim = Camera2D.screenToWorld(camera, mouse) - position
	local drawings: { Draw } = { { renderer = body, state = player, combat = combat, position = position, aim = aim } }
	local now = Workspace:GetServerTimeNow()
	local renderTime = now - Packets.InterpolationDelay
	local remoteCount = 0
	for id, remote in remotes do
		local sample, remotePosition, remoteAim = RemoteInterpolator.sample(remote.track, renderTime)
		remoteCount += if sample.kind == "Player" then 1 else 0
		if visible(remotePosition, camera) then
			local renderer = mountRemote(id, sample.kind, remote)
			renderer.setVisible(true)
			table.insert(drawings, {
				renderer = renderer, state = sample.state, combat = sample.combat,
				position = remotePosition, aim = remoteAim - remotePosition,
			})
		elseif remote.renderer then
			remote.renderer.setVisible(false)
		end
	end

	-- Each display frame can present one EditableImage update. Every actor still moves each frame.
	drawTurn = drawTurn % #drawings + 1
	for i, draw in drawings do
		draw.renderer.draw(draw.state, draw.combat, draw.position * zoom, zoom, draw.aim, dt, i == drawTurn)
	end
	visuals.draw(zoom, now, dt, camera.offset, viewport.AbsoluteSize)

	local aimPosition = (position + (if aim.Magnitude > 0 then aim.Unit else Vector2.xAxis) * 14) * zoom
	aimDot.Position = UDim2.fromOffset(math.round(aimPosition.X), math.round(aimPosition.Y))
	aimDot.Size = UDim2.fromOffset(zoom * 2, zoom * 2)

	hitbox.Visible = debugVisible
	if debugVisible then
		local bounds = AABB.at(Relics.Forms[player.formId].bounds, position.X, position.Y, player.scale)
		hitbox.Position = UDim2.fromOffset(math.round(bounds.left * zoom), math.round(bounds.top * zoom))
		hitbox.Size = UDim2.fromOffset(math.round((bounds.right - bounds.left) * zoom), math.round((bounds.bottom - bounds.top) * zoom))
	end
	averageDt += (dt - averageDt) * 0.08
	local corrections, ack, seq = prediction.diagnostics()
	hud.draw(player, combat, {
		visible = debugVisible,
		falls = falls,
		fps = 1 / averageDt,
		ping = if debugVisible then localPlayer:GetNetworkPing() * 1000 else 0,
		serverTick = serverTick,
		ack = ack,
		pending = seq - ack,
		corrections = corrections,
		remotes = remoteCount,
	}, canSelect(player))
end)
