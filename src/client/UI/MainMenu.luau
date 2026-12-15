--!strict

local MenuTheme = require("./MenuTheme")

export type MenuCallbacks = {
	onQuickplay: () -> (),
	onServers: () -> (),
	onHost: () -> (),
	onPractice: () -> (),
	onOptions: () -> (),
	onControls: () -> (),
}

local MainMenu = {}

function MainMenu.new(parent: Instance, playerName: string, callbacks: MenuCallbacks)
	local root = Instance.new("Frame")
	root.Name = "MainMenu"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(16, 26, 34)
	root.BackgroundTransparency = 0.25
	root.BorderSizePixel = 0
	root.ZIndex = 30
	root.Visible = false
	root.Parent = parent

	local sidebar = MenuTheme.panel(root, "Sidebar", UDim2.fromOffset(310, 480), UDim2.new(0, 48, 0.5, 0), Vector2.new(0, 0.5))
	sidebar.ZIndex = 31

	local title = MenuTheme.label(sidebar, "Title", "SLIME ARENA", 26, UDim2.fromOffset(22, 20), UDim2.fromOffset(266, 32))
	title.TextColor3 = MenuTheme.Accent
	title.ZIndex = 32
	local sub = MenuTheme.label(sidebar, "Subtitle", "BATTLE OF THE ALIEN SLIMES", 12, UDim2.fromOffset(22, 54), UDim2.fromOffset(266, 18))
	sub.TextColor3 = MenuTheme.TextMuted
	sub.ZIndex = 32

	local creditsPanel = MenuTheme.panel(root, "Credits", UDim2.fromOffset(390, 294), UDim2.fromScale(0.58, 0.5), Vector2.new(0.5, 0.5))
	creditsPanel.ZIndex = 33
	creditsPanel.Visible = false
	local cTitle = MenuTheme.label(creditsPanel, "Title", "CREDITS & ARCHITECTURE", 16, UDim2.fromOffset(20, 16), UDim2.fromOffset(350, 22))
	cTitle.TextColor3 = MenuTheme.Accent
	cTitle.ZIndex = 34
	local cBody = MenuTheme.label(
		creditsPanel,
		"Body",
		"Slime Arena / Relic Arena\n\nInspired by Gang Garrison 2 & Super Gang Garrison (XR24).\nProcedural slime animation, BotBrain AI and 60 Hz multiplayer simulation.\n\nPixelSplitter by Manfred Klein\nKarmatic Arcade by Vic Fieger.",
		13,
		UDim2.fromOffset(20, 48),
		UDim2.fromOffset(350, 183)
	)
	cBody.TextWrapped = true
	cBody.TextYAlignment = Enum.TextYAlignment.Top
	cBody.ZIndex = 34
	local closeCredits = MenuTheme.button(creditsPanel, "Close", "CLOSE", UDim2.fromOffset(20, 241), UDim2.fromOffset(110, 34))
	closeCredits.ZIndex = 34
	closeCredits.Activated:Connect(function()
		creditsPanel.Visible = false
	end)

	local items = {
		{ name = "Quickplay", text = "QUICKPLAY", bg = MenuTheme.AccentBg, fn = callbacks.onQuickplay },
		{ name = "Servers", text = "SERVER BROWSER", bg = MenuTheme.ButtonBg, fn = callbacks.onServers },
		{ name = "Host", text = "HOST ROOM", bg = MenuTheme.ButtonBg, fn = callbacks.onHost },
		{ name = "Practice", text = "PRACTICE", bg = MenuTheme.ButtonBg, fn = callbacks.onPractice },
		{ name = "Options", text = "OPTIONS", bg = MenuTheme.ButtonBg, fn = callbacks.onOptions },
		{ name = "Controls", text = "CONTROLS", bg = MenuTheme.ButtonBg, fn = callbacks.onControls },
		{
			name = "Credits",
			text = "CREDITS",
			bg = MenuTheme.ButtonBg,
			fn = function()
				creditsPanel.Visible = not creditsPanel.Visible
			end,
		},
	}

	for i, item in items do
		local btn = MenuTheme.button(sidebar, item.name, item.text, UDim2.fromOffset(22, 92 + (i - 1) * 48), UDim2.fromOffset(266, 38), item.bg)
		btn.ZIndex = 32
		btn.Activated:Connect(function()
			if item.name ~= "Credits" then
				creditsPanel.Visible = false
			end
			item.fn()
		end)
	end

	local statusLbl = MenuTheme.label(sidebar, "Status", "PLAYER: " .. playerName, 12, UDim2.fromOffset(22, 444), UDim2.fromOffset(266, 18))
	statusLbl.TextColor3 = MenuTheme.TextMuted
	statusLbl.ZIndex = 32

	local bottomBar = MenuTheme.panel(root, "BottomBar", UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 1, -38))
	bottomBar.ZIndex = 31
	local footer = MenuTheme.label(bottomBar, "Footer", "M1  PRIMARY     /     SPACE  SECONDARY     /     M2  ABILITY     /     W  JUMP", 12, UDim2.fromOffset(24, 9), UDim2.new(1, -48, 0, 20))
	footer.TextColor3 = MenuTheme.TextMuted
	footer.ZIndex = 32

	return {
		setVisible = function(v: boolean)
			root.Visible = v
			if not v then
				creditsPanel.Visible = false
			end
		end,
		setStatus = function(msg: string)
			statusLbl.Text = msg
		end,
	}
end

return MainMenu
