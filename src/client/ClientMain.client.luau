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
local Camera2D = require("./Camera2D")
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
type Draw = { renderer: Renderer, state: PlayerState.State, position: Vector2, aim: Vector2 }

local prediction = PredictionController.new()
local remotes: { [number]: Remote } = {}
local falls, serverTick = 0, 0
local network = NetworkClient.connect(function(frame)
	serverTick = frame.tick
	local seen: { [number]: boolean } = {}
	for _, snapshot in frame.players do
		local id = snapshot.userId
		if id == localPlayer.UserId then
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
local sampleInput = InputCollector.connect(function(action)
	if action == "Debug" then
		debugVisible = not debugVisible
	elseif prediction.epoch() ~= 0 then
		network.sendAction(action, prediction.epoch())
	end
end)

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

local function mountRemote(id: number, remote: Remote): Renderer
	local renderer = remote.renderer
	if renderer then
		return renderer
	end
	local mount = Instance.new("Frame")
	mount.Name = "Remote_" .. tostring(id)
	mount.BackgroundTransparency = 1
	mount.Size = UDim2.fromOffset(0, 0)
	mount.Parent = world.scene
	renderer = ProceduralElementalRenderer.new(mount)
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
		prediction.step(sampleInput(), inputAim)
		inputTicks += 1
	end
	if inputTicks >= Packets.SendInputEveryTicks then
		inputTicks %= Packets.SendInputEveryTicks
		network.sendInputs(prediction.batch())
	end

	local player = prediction.state() or current
	local position = prediction.drawPosition(accumulator / fixedDt, dt)
	local camera = Camera2D.follow(viewport.AbsoluteSize, position, arenaSize)
	view = camera
	world.draw(camera)

	local zoom = camera.zoom
	local aim = Camera2D.screenToWorld(camera, mouse) - position
	local drawings: { Draw } = { { renderer = body, state = player, position = position, aim = aim } }
	local renderTime = Workspace:GetServerTimeNow() - Packets.InterpolationDelay
	local remoteCount = 0
	for id, remote in remotes do
		remoteCount += 1
		local sample, remotePosition, remoteAim = RemoteInterpolator.sample(remote.track, renderTime)
		if visible(remotePosition, camera) then
			local renderer = mountRemote(id, remote)
			renderer.setVisible(true)
			table.insert(drawings, { renderer = renderer, state = sample.state, position = remotePosition, aim = remoteAim - remotePosition })
		elseif remote.renderer then
			remote.renderer.setVisible(false)
		end
	end

	-- Each display frame can present one EditableImage update. Every actor still moves each frame.
	drawTurn = drawTurn % #drawings + 1
	for i, draw in drawings do
		draw.renderer.draw(draw.state, draw.position * zoom, zoom, draw.aim, dt, i == drawTurn)
	end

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
	hud.draw(player, {
		visible = debugVisible,
		falls = falls,
		fps = 1 / averageDt,
		ping = if debugVisible then localPlayer:GetNetworkPing() * 1000 else 0,
		serverTick = serverTick,
		ack = ack,
		pending = seq - ack,
		corrections = corrections,
		remotes = remoteCount,
	})
end)
