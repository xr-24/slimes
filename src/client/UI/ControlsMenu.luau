--!strict

local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")
local MenuTheme = require("./MenuTheme")

local ControlsMenu = {}

function ControlsMenu.new(
	parent: Instance,
	initialSettings: Settings.SettingsData,
	beginRebind: ((string) -> ()) -> (),
	onSave: (Settings.SettingsData) -> (),
	onBack: () -> (),
	cancelRebind: (() -> ())?
)
	local draft = Settings.clone(initialSettings)
	local waitingKey: string? = nil

	local panel = MenuTheme.panel(parent, "ControlsMenu", UDim2.fromOffset(480, 470), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	panel.ZIndex = 45
	panel.Visible = false

	local header = MenuTheme.label(panel, "Header", "CONTROLS", 20, UDim2.fromOffset(22, 16), UDim2.fromOffset(240, 26))
	header.TextColor3 = MenuTheme.Accent
	header.ZIndex = 46

	local backBtn = MenuTheme.button(panel, "Back", "BACK", UDim2.fromOffset(378, 16), UDim2.fromOffset(80, 28))
	backBtn.ZIndex = 46
	backBtn.Activated:Connect(function()
		waitingKey = nil
		if cancelRebind then
			cancelRebind()
		end
		onBack()
	end)

	local actions = MenuTheme.label(panel, "FixedActions", "M1  Primary     SPACE  Secondary     M2  Ability / Water Drops",
		13, UDim2.fromOffset(22,48), UDim2.fromOffset(436,24))
	actions.ZIndex = 46
	local list = Instance.new("ScrollingFrame")
	list.Name = "BindList"
	list.Position = UDim2.fromOffset(22, 78)
	list.Size = UDim2.fromOffset(436, 322)
	list.CanvasSize = UDim2.fromOffset(0, #Settings.ControlOrder * 36)
	list.ScrollBarThickness = 5
	list.BackgroundColor3 = MenuTheme.BgDark
	list.BorderSizePixel = 0
	list.ZIndex = 46
	list.Parent = panel

	local rowButtons: { [string]: TextButton } = {}
	local function refresh()
		local c = draft.controls :: { [string]: string }
		for _, entry in Settings.ControlOrder do
			local btn = rowButtons[entry.key]
			if btn then
				if waitingKey == entry.key then
					btn.Text = "PRESS KEY..."
					btn.BackgroundColor3 = MenuTheme.AccentBg
				else
					btn.Text = string.upper(c[entry.key] or "")
					btn.BackgroundColor3 = MenuTheme.ButtonBg
				end
			end
		end
	end

	for i, entry in Settings.ControlOrder do
		local y = (i - 1) * 36 + 4
		local lbl = MenuTheme.label(list, entry.key .. "Lbl", entry.label, 14, UDim2.fromOffset(12, y + 4), UDim2.fromOffset(250, 22))
		lbl.ZIndex = 47
		local btn = MenuTheme.button(list, entry.key .. "Btn", "", UDim2.fromOffset(286, y), UDim2.fromOffset(132, 28))
		btn.ZIndex = 47
		rowButtons[entry.key] = btn
		btn.Activated:Connect(function()
			if waitingKey then
				return
			end
			waitingKey = entry.key
			refresh()
			beginRebind(function(keyName)
				local targetKey = waitingKey
				waitingKey = nil
				if targetKey and keyName ~= "" and keyName ~= "Space" then
					local c = draft.controls :: { [string]: string }
					local prev = c[targetKey]
					for k, existing in c do
						if k ~= targetKey and existing == keyName then
							c[k] = prev
						end
					end
					c[targetKey] = keyName
					onSave(Settings.clone(draft))
				end
				refresh()
			end)
		end)
	end

	local resetBtn = MenuTheme.button(panel, "Reset", "RESET DEFAULTS", UDim2.fromOffset(22, 414), UDim2.fromOffset(210, 36), MenuTheme.DangerBg)
	resetBtn.ZIndex = 46
	resetBtn.Activated:Connect(function()
		draft.controls = Settings.defaults().controls
		waitingKey = nil
		if cancelRebind then
			cancelRebind()
		end
		refresh()
		onSave(Settings.clone(draft))
	end)

	local doneBtn = MenuTheme.button(panel, "Done", "DONE", UDim2.fromOffset(248, 414), UDim2.fromOffset(210, 36), MenuTheme.AccentBg)
	doneBtn.ZIndex = 46
	doneBtn.Activated:Connect(function()
		waitingKey = nil
		if cancelRebind then
			cancelRebind()
		end
		onBack()
	end)

	refresh()

	return {
		setVisible = function(v: boolean, latest: Settings.SettingsData?)
			if latest then
				draft = Settings.clone(latest)
			end
			if not v and cancelRebind then
				cancelRebind()
			end
			waitingKey = nil
			refresh()
			panel.Visible = v
		end,
	}
end

return ControlsMenu
