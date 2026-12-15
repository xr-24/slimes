--!strict

local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")
local MenuTheme = require("./MenuTheme")

export type PauseCallbacks = {
	onResume: () -> (),
	onChangeCore: () -> (),
	onSwitchTeam: () -> (),
	onSpectate: () -> (),
	onRtv: () -> (),
	onPracticeSetup: () -> (),
	onOptions: () -> (),
	onControls: () -> (),
	onMainMenu: () -> (),
}

local PauseMenu = {}

function PauseMenu.new(parent: Instance, callbacks: PauseCallbacks)
	local root = Instance.new("Frame")
	root.Name = "PauseOverlay"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(10, 16, 22)
	root.BackgroundTransparency = 0.45
	root.BorderSizePixel = 0
	root.ZIndex = 38
	root.Visible = false
	root.Parent = parent

	local panel = MenuTheme.panel(root, "PausePanel", UDim2.fromOffset(320, 448), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	panel.ZIndex = 39

	local title = MenuTheme.label(panel, "Title", "PAUSED", 20, UDim2.fromOffset(22, 16), UDim2.fromOffset(276, 26), Enum.TextXAlignment.Center)
	title.TextColor3 = MenuTheme.Accent
	title.ZIndex = 40

	local buttons: { { key: string, btn: TextButton } } = {}
	local entries = {
		{ key = "Resume", text = "RESUME MATCH", bg = MenuTheme.AccentBg, fn = callbacks.onResume },
		{ key = "Core", text = "CHANGE CORE [B]", bg = MenuTheme.ButtonBg, fn = callbacks.onChangeCore },
		{ key = "Team", text = "SWITCH TEAM [T]", bg = MenuTheme.ButtonBg, fn = callbacks.onSwitchTeam },
		{ key = "Spectate", text = "SPECTATE [G]", bg = MenuTheme.ButtonBg, fn = callbacks.onSpectate },
		{ key = "RTV", text = "VOTE CHANGE MAP (RTV)", bg = MenuTheme.ButtonBg, fn = callbacks.onRtv },
		{ key = "Practice", text = "PRACTICE SETUP", bg = MenuTheme.ButtonBg, fn = callbacks.onPracticeSetup },
		{ key = "Options", text = "OPTIONS", bg = MenuTheme.ButtonBg, fn = callbacks.onOptions },
		{ key = "Controls", text = "CONTROLS", bg = MenuTheme.ButtonBg, fn = callbacks.onControls },
		{ key = "MainMenu", text = "RETURN TO MAIN MENU", bg = MenuTheme.DangerBg, fn = callbacks.onMainMenu },
	}

	for i, entry in entries do
		local btn = MenuTheme.button(panel, entry.key, entry.text, UDim2.fromOffset(22, 54 + (i - 1) * 42), UDim2.fromOffset(276, 34), entry.bg)
		btn.ZIndex = 40
		local fn = entry.fn
		btn.Activated:Connect(function()
			fn()
		end)
		table.insert(buttons, { key = entry.key, btn = btn })
	end

	return {
		setVisible = function(v: boolean, isPractice: boolean?)
			root.Visible = v
			local y = 54
			for _, entry in buttons do
				local show = if entry.key == "Practice" then isPractice == true
					elseif entry.key == "RTV" or entry.key == "Spectate" then not isPractice
					else true
				entry.btn.Visible = show
				if show then
					entry.btn.Position = UDim2.fromOffset(22, y)
					y += 42
				end
			end
			panel.Size = UDim2.fromOffset(320, y + 14)
		end,
		updateLabels = function(controls: Settings.ControlsConfig, isSpectating: boolean)
			for _, entry in buttons do
				if entry.key == "Core" then
					entry.btn.Text = string.format("CHANGE CORE [%s]", string.upper(controls.CoreMenu))
				elseif entry.key == "Team" then
					entry.btn.Text = string.format("SWITCH TEAM [%s]", string.upper(controls.TeamMenu))
				elseif entry.key == "Spectate" then
					entry.btn.Text = string.format("%s [%s]", if isSpectating then "REJOIN MATCH" else "SPECTATE", string.upper(controls.Spectate))
				end
			end
		end,
	}
end

return PauseMenu
