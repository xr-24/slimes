--!strict

local Palette = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Weapons = require("@game/ReplicatedStorage/Shared/Config/WeaponRegistry").Embers

local HudController = {}

export type Diagnostics = {
	visible: boolean,
	falls: number,
	serverTick: number,
	ack: number,
	pending: number,
	ping: number,
	fps: number,
	corrections: number,
	remotes: number,
}

local function panel(parent: Frame, name: string): Frame
	local view = Instance.new("Frame")
	view.Name = name
	view.BackgroundColor3 = Color3.fromRGB(17, 27, 36)
	view.BackgroundTransparency = 0.07
	view.BorderSizePixel = 0
	view.ZIndex = 10
	view.Parent = parent
	local border = Instance.new("UIStroke")
	border.Color = Color3.fromRGB(59, 82, 95)
	border.Thickness = 1
	border.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	border.Parent = view
	return view
end

local function text(parent: Frame, name: string, size: number, x: number, y: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Code
	label.TextColor3 = Color3.fromRGB(220, 230, 237)
	label.TextSize = size
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Position = UDim2.fromOffset(x, y)
	label.Size = UDim2.new(1, -x * 2, 0, 20)
	label.ZIndex = 11
	label.Parent = parent
	return label
end

local function meter(parent: Frame, y: number): Frame
	local track = Instance.new("Frame")
	track.BackgroundColor3 = Color3.fromRGB(49, 63, 76)
	track.BorderSizePixel = 0
	track.Position = UDim2.fromOffset(12, y)
	track.Size = UDim2.new(1, -24, 0, 5)
	track.ZIndex = 11
	track.Parent = parent
	local fill = Instance.new("Frame")
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.ZIndex = 12
	fill.Parent = track
	return fill
end

function HudController.new(parent: Frame)
	local status = panel(parent, "MovementStatus")
	status.Position = UDim2.fromOffset(20, 62)
	status.Size = UDim2.fromOffset(233, 77)
	local title = text(status, "Title", 14, 12, 6)
	title.Text = "RELIC ARENA"
	title.TextColor3 = Color3.fromRGB(142, 177, 193)
	local form = text(status, "Form", 19, 12, 27)
	form.Text = "Connecting..."
	local contact = text(status, "Contact", 13, 12, 50)
	contact.Text = "WAITING FOR SERVER"

	local controls = panel(parent, "Controls")
	controls.AnchorPoint = Vector2.new(0.5, 1)
	controls.Position = UDim2.new(0.5, 0, 1, -16)
	controls.Size = UDim2.new(1, -40, 0, 48)
	local width = Instance.new("UISizeConstraint")
	width.MaxSize = Vector2.new(710, 48)
	width.Parent = controls

	local controlsText = text(controls, "Shortcuts", 14, 12, 2)
	controlsText.Text = "A/D Move   W/Space Jump   S Drop   M1 Attack   M2 Burst   Q/1/2 Swap   B/R Relic   T Team   F3"
	controlsText.TextXAlignment = Enum.TextXAlignment.Center
	controlsText.TextWrapped = true
	controlsText.Size = UDim2.new(1, -24, 1, -4)

	local debugPanel = panel(parent, "MovementDebug")
	debugPanel.Position = UDim2.fromOffset(20, 151)
	debugPanel.Size = UDim2.fromOffset(365, 88)
	debugPanel.Visible = false
	local position = text(debugPanel, "Position", 14, 12, 2)
	local velocity = text(debugPanel, "Velocity", 14, 12, 22)
	local timing = text(debugPanel, "Timing", 14, 12, 42)
	local reconcile = text(debugPanel, "Reconciliation", 14, 12, 62)

	local healthPanel = panel(parent, "HealthPanel")
	healthPanel.AnchorPoint = Vector2.new(0, 1)
	healthPanel.Position = UDim2.new(0, 20, 1, -75)
	healthPanel.Size = UDim2.new(0.44, 0, 0, 60)
	local healthLimit = Instance.new("UISizeConstraint")
	healthLimit.MaxSize = Vector2.new(248, 60)
	healthLimit.Parent = healthPanel
	local health = text(healthPanel, "Health", 15, 12, 5)
	local healthFill = meter(healthPanel, 30)
	local ailment = text(healthPanel, "Ailment", 12, 12, 36)

	local kit = panel(parent, "WeaponsPanel")
	kit.AnchorPoint = Vector2.new(1, 1)
	kit.Position = UDim2.new(1, -20, 1, -75)
	kit.Size = UDim2.new(0.46, 0, 0, 76)
	local kitLimit = Instance.new("UISizeConstraint")
	kitLimit.MaxSize = Vector2.new(268, 76)
	kitLimit.Parent = kit
	local selected = text(kit, "Selected", 15, 12, 3)
	local energyFill = meter(kit, 28)
	local burst = text(kit, "Burst", 12, 12, 33)
	local lance = text(kit, "Lance", 12, 12, 51)

	local selector = panel(parent, "RelicSelector")
	selector.AnchorPoint = Vector2.new(0.5, 0.5)
	selector.Position = UDim2.fromScale(0.5, 0.46)
	selector.Size = UDim2.fromOffset(272, 108)
	selector.ZIndex = 15
	selector.Visible = false
	local selectTitle = text(selector, "Title", 14, 16, 11)
	selectTitle.ZIndex = 16
	selectTitle.Text = "CHOOSE RELIC"
	local selectEmbers = Instance.new("TextButton")
	selectEmbers.Name = "SelectEmbers"
	selectEmbers.Position = UDim2.fromOffset(16, 43)
	selectEmbers.Size = UDim2.new(1, -32, 0, 45)
	selectEmbers.BackgroundColor3 = Color3.fromRGB(80, 47, 42)
	selectEmbers.TextColor3 = Color3.fromRGB(255, 218, 180)
	selectEmbers.BorderSizePixel = 0
	selectEmbers.Font = Enum.Font.Code
	selectEmbers.TextSize = 17
	selectEmbers.Text = "Relic of Embers"
	selectEmbers.ZIndex = 17
	selectEmbers.Parent = selector

	local function draw(state: PlayerState.State, combat: CombatState.State, info: Diagnostics, canSelect: boolean)
		form.Text = Relics.Forms[state.formId].displayName
		form.TextColor3 = Color3.fromHex(string.format("%06X", Palette.Embers[state.team].light))
		local movement = if state.groundedOneWay then "LEDGE" elseif state.grounded then "GROUND" else "AIR"
		if state.devolved or (state.formId == "Base" and state.movementScale < 1) then
			movement = "CRAWL"
		end
		if state.split then
			movement = "SPLIT"
		end
		contact.Text = string.format("%s   /   %s", string.upper(state.team), movement)

		local maxHealth = Relics.Forms[state.formId].maxHealth
		local label = if state.devolved then (if combat.hp < maxHealth then "REGEN" else "REFORMING") else "HEALTH"
		health.Text = string.format("%s  %d/%d", label, math.ceil(combat.hp), maxHealth)
		healthFill.Size = UDim2.fromScale(math.clamp(combat.hp / maxHealth, 0, 1), 1)
		healthFill.BackgroundColor3 = if state.devolved then Color3.fromRGB(151, 230, 180) else form.TextColor3
		ailment.Text = if combat.burn > 0 then string.format("AFTERBURN ×%d", combat.burn)
			elseif state.devolved and combat.regenBoost > 0 then "MOTE REGEN BOOST"
			elseif state.devolved then "M1 SPLIT   RECLAIM MOTES"
			elseif canSelect then "B/R RELIC   T TEAM" else ""
		kit.Visible = not state.devolved
		if kit.Visible then
			selected.Text = (if combat.slot == 1 then "FLAME" else "LANCE") .. string.format("   %d/%d", math.floor(combat.energy), Weapons.Energy)
			energyFill.Size = UDim2.fromScale(combat.energy / Weapons.Energy, 1)
			energyFill.BackgroundColor3 = form.TextColor3
			burst.Text = if combat.burst == 0 then "M2  BURST READY" else string.format("M2  BURST %.1fs", combat.burst / 60)
			lance.Text = if combat.reload > 0 then "2   LANCE RELOADING"
				elseif combat.lance > 0 then string.format("2   LANCE %.1fs", combat.lance / 60) else "2   LANCE READY"
		end
		if not canSelect then
			selector.Visible = false
		end

		debugPanel.Visible = info.visible
		if info.visible then
			position.Text = string.format("POS %5.0f %5.0f   AIR JUMPS %d", state.x, state.y, state.airJumpsRemaining)
			velocity.Text = string.format("VEL %5.0f %5.0f   PIT FALLS  %d", state.vx, state.vy, info.falls)
			timing.Text = string.format("TICK %d  PING %.0fms  FPS %.0f", info.serverTick, info.ping, info.fps)
			reconcile.Text = string.format("ACK %d +%d  CORR %d  PEERS %d", info.ack, info.pending, info.corrections, info.remotes)
		end
	end

	return {
		draw = draw,
		toggleSelector = function() selector.Visible = not selector.Visible end,
		closeSelector = function() selector.Visible = false end,
		isSelecting = function() return selector.Visible end,
		connectSelect = function(onSelect: () -> ())
			selectEmbers.Activated:Connect(function()
				selector.Visible = false
				onSelect()
			end)
		end,
	}
end

return HudController
