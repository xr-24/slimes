--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local WorldCollision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")
local StepPlayer = require("@game/ReplicatedStorage/Shared/Sim/StepPlayer")
local Camera2D = require("./Camera2D")
local HudController = require("./HudController")
local InputCollector = require("./InputCollector")
local ProceduralElementalRenderer = require("./ProceduralElementalRenderer")
local WorldRenderer = require("./WorldRenderer2D")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)

local gui = Instance.new("ScreenGui")
gui.Name = "RelicArena"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.None
gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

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

local idle = table.freeze({ moveX = 0, jump = false, drop = false })
local arenaSize = Vector2.new(Arena.width, Arena.height)
local fixedDt = Config.FixedDt
local crawlScale = 0.8 / Relics.Forms.Base.runPower

local function spawn(team: WorldCollision.Team, form: Relics.FormId): PlayerState.State
	local location = Arena.playerSpawns[team]
	return StepPlayer(Arena, PlayerState.new(location.x, location.y, team, form), idle)
end

local player = spawn("Red", Relics.DefaultRelic)
local previous = player
local accumulator = 0
local debugVisible = false
local falls = 0

local function respawn(team: WorldCollision.Team, form: Relics.FormId)
	player = spawn(team, form)
	previous = player
	accumulator = 0
end

local sampleInput = InputCollector.connect(function(action)
	if action == "Debug" then
		debugVisible = not debugVisible
	elseif action == "Team" then
		respawn(if player.team == "Red" then "Blue" else "Red", player.formId)
	elseif action == "Form" then
		respawn(player.team, if player.formId == "Embers" then "Base" else "Embers")
	else
		respawn(player.team, player.formId)
	end
end)

RunService.PreRender:Connect(function(dt)
	accumulator += math.min(dt, fixedDt * 6)
	while accumulator >= fixedDt do
		accumulator -= fixedDt
		local input = sampleInput()
		previous = player
		player.movementScale = if player.formId == "Base" and input.drop then crawlScale else 1
		player = StepPlayer(Arena, player, input)
		if AABB.overlaps(PlayerState.bounds(player), Arena.killbox) then
			falls += 1
			respawn(player.team, player.formId)
		end
	end

	local alpha = accumulator / fixedDt
	local old = Vector2.new(previous.x, previous.y)
	local position = old:Lerp(Vector2.new(player.x, player.y), alpha)
	local view = Camera2D.follow(viewport.AbsoluteSize, position, arenaSize)
	local aimWorld = Camera2D.screenToWorld(view, UserInputService:GetMouseLocation() - viewport.AbsolutePosition)
	local aim = aimWorld - position
	local zoom = view.zoom
	world.draw(view)
	body.draw(player, position * zoom, zoom, aim, dt)

	local aimPosition = (position + (if aim.Magnitude > 0 then aim.Unit else Vector2.xAxis) * 14) * zoom
	aimDot.Position = UDim2.fromOffset(math.round(aimPosition.X), math.round(aimPosition.Y))
	aimDot.Size = UDim2.fromOffset(zoom * 2, zoom * 2)

	hitbox.Visible = debugVisible
	if debugVisible then
		local bounds = AABB.at(Relics.Forms[player.formId].bounds, position.X, position.Y, player.scale)
		hitbox.Position = UDim2.fromOffset(math.round(bounds.left * zoom), math.round(bounds.top * zoom))
		hitbox.Size = UDim2.fromOffset(math.round((bounds.right - bounds.left) * zoom), math.round((bounds.bottom - bounds.top) * zoom))
	end
	hud.draw(player, debugVisible, falls)
end)

if RunService:IsStudio() then
	local mode = if body.usesEditableImage then "EditableImage" else "fallback silhouette"
	print("Relic Arena movement playtest ready (" .. mode .. ")")
end
