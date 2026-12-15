--!strict

local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")
local MenuTheme = require("./MenuTheme")

local OptionsMenu = {}

function OptionsMenu.new(
	parent: Instance,
	initialSettings: Settings.SettingsData,
	onSave: (Settings.SettingsData) -> (),
	onBack: () -> ()
)
	local draft = Settings.clone(initialSettings)

	local panel = MenuTheme.panel(parent, "OptionsMenu", UDim2.fromOffset(480, 460), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	panel.ZIndex = 45
	panel.Visible = false

	local header = MenuTheme.label(panel, "Header", "OPTIONS", 20, UDim2.fromOffset(22, 16), UDim2.fromOffset(240, 26))
	header.TextColor3 = MenuTheme.Accent
	header.ZIndex = 46

	local backBtn = MenuTheme.button(panel, "Back", "BACK", UDim2.fromOffset(378, 16), UDim2.fromOffset(80, 28))
	backBtn.ZIndex = 46
	backBtn.Activated:Connect(function()
		onBack()
	end)

	local updaters: { () -> () } = {}

	local function addToggle(y: number, title: string, get: () -> boolean, set: (boolean) -> ())
		local lbl = MenuTheme.label(panel, title .. "Lbl", title, 14, UDim2.fromOffset(22, y + 4), UDim2.fromOffset(280, 24))
		lbl.ZIndex = 46
		local btn = MenuTheme.button(panel, title .. "Btn", "", UDim2.fromOffset(338, y), UDim2.fromOffset(120, 30))
		btn.ZIndex = 46
		local function sync()
			local on = get()
			btn.Text = if on then "ON" else "OFF"
			btn.BackgroundColor3 = if on then MenuTheme.AccentBg else MenuTheme.ButtonBg
		end
		btn.Activated:Connect(function()
			set(not get())
			sync()
			onSave(Settings.clone(draft))
		end)
		table.insert(updaters, sync)
	end

	local function addPct(y: number, title: string, get: () -> number, set: (number) -> ())
		local lbl = MenuTheme.label(panel, title .. "Lbl", title, 14, UDim2.fromOffset(22, y + 4), UDim2.fromOffset(230, 24))
		lbl.ZIndex = 46
		local minus = MenuTheme.button(panel, title .. "Minus", "-", UDim2.fromOffset(278, y), UDim2.fromOffset(34, 30))
		minus.ZIndex = 46
		local val = MenuTheme.label(panel, title .. "Val", "", 14, UDim2.fromOffset(316, y + 4), UDim2.fromOffset(102, 24), Enum.TextXAlignment.Center)
		val.ZIndex = 46
		local plus = MenuTheme.button(panel, title .. "Plus", "+", UDim2.fromOffset(424, y), UDim2.fromOffset(34, 30))
		plus.ZIndex = 46
		local function sync()
			val.Text = tostring(math.round(get() * 100)) .. "%"
		end
		minus.Activated:Connect(function()
			set(math.clamp(math.round((get() - 0.1) * 10) / 10, 0, 1))
			sync()
			onSave(Settings.clone(draft))
		end)
		plus.Activated:Connect(function()
			set(math.clamp(math.round((get() + 0.1) * 10) / 10, 0, 1))
			sync()
			onSave(Settings.clone(draft))
		end)
		table.insert(updaters, sync)
	end

	addToggle(64, "CLIENT PREDICTION", function() return draft.gameplay.enablePrediction end, function(v) draft.gameplay.enablePrediction = v end)
	addToggle(104, "KILL FEED", function() return draft.gameplay.showKillFeed end, function(v) draft.gameplay.showKillFeed = v end)
	addToggle(144, "HUD HINTS", function() return draft.gameplay.showHints end, function(v) draft.gameplay.showHints = v end)
	addToggle(184, "CAMERA SMOOTHING", function() return draft.gameplay.cameraSmoothing end, function(v) draft.gameplay.cameraSmoothing = v end)
	addToggle(224, "SCREEN SHAKE", function() return draft.video.screenShake end, function(v) draft.video.screenShake = v end)
	addToggle(264, "SHOW FPS", function() return draft.video.showFps end, function(v) draft.video.showFps = v end)
	addPct(304, "MASTER VOLUME", function() return draft.audio.masterVolume end, function(v) draft.audio.masterVolume = v end)
	addPct(344, "SFX VOLUME", function() return draft.audio.sfxVolume end, function(v) draft.audio.sfxVolume = v end)

	local resetBtn = MenuTheme.button(panel, "Reset", "RESET DEFAULTS", UDim2.fromOffset(22, 402), UDim2.fromOffset(210, 36), MenuTheme.DangerBg)
	resetBtn.ZIndex = 46
	resetBtn.Activated:Connect(function()
		local def = Settings.defaults()
		draft.gameplay = def.gameplay
		draft.audio = def.audio
		draft.video = def.video
		for _, fn in updaters do
			fn()
		end
		onSave(Settings.clone(draft))
	end)

	local doneBtn = MenuTheme.button(panel, "Done", "DONE", UDim2.fromOffset(248, 402), UDim2.fromOffset(210, 36), MenuTheme.AccentBg)
	doneBtn.ZIndex = 46
	doneBtn.Activated:Connect(function()
		onBack()
	end)

	for _, fn in updaters do
		fn()
	end

	return {
		setVisible = function(v: boolean, latest: Settings.SettingsData?)
			if latest then
				draft = Settings.clone(latest)
				for _, fn in updaters do
					fn()
				end
			end
			panel.Visible = v
		end,
	}
end

return OptionsMenu
