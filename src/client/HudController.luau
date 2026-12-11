--!strict

local Palette = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")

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
	controlsText.Text = "A/D Move   W/Space Jump   S Drop/Crawl   B Form   T Team   R Reset   F3 Debug"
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

	local function draw(state: PlayerState.State, info: Diagnostics)
		form.Text = Relics.Forms[state.formId].displayName
		form.TextColor3 = Color3.fromHex(string.format("%06X", Palette.Embers[state.team].light))
		local movement = if state.groundedOneWay then "LEDGE" elseif state.grounded then "GROUND" else "AIR"
		if state.formId == "Base" and state.movementScale < 1 then
			movement = "CRAWL"
		end
		contact.Text = string.format("%s   /   %s", string.upper(state.team), movement)

		debugPanel.Visible = info.visible
		if info.visible then
			position.Text = string.format("POS %5.0f %5.0f   AIR JUMPS %d", state.x, state.y, state.airJumpsRemaining)
			velocity.Text = string.format("VEL %5.0f %5.0f   PIT FALLS  %d", state.vx, state.vy, info.falls)
			timing.Text = string.format("TICK %d  PING %.0fms  FPS %.0f", info.serverTick, info.ping, info.fps)
			reconcile.Text = string.format("ACK %d +%d  CORR %d  PEERS %d", info.ack, info.pending, info.corrections, info.remotes)
		end
	end

	return { draw = draw }
end

return HudController
