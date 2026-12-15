--!strict

local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local MapTypes = require("@game/ReplicatedStorage/Shared/Maps/MapTypes")
local MenuTheme = require("./MenuTheme")

export type PracticeLaunchConfig = {
	mapId: string,
	mode: MapTypes.GameMode,
	friendlyBots: number,
	enemyBots: number,
	enableDummies: boolean,
	team: "Red" | "Blue",
}

local PracticeSetupMenu = {}

function PracticeSetupMenu.new(
	parent: Instance,
	onLaunch: (PracticeLaunchConfig) -> (),
	onBack: () -> ()
)
	local modes: { MapTypes.GameMode } = { "Practice", "KOTH", "TDM", "FFA" }
	local modeIdx = 1
	local maps = MapRegistry.listForMode(modes[modeIdx])
	local mapIdx = 1
	local friendlyBots = 0
	local enemyBots = 2
	local enableDummies = true
	local team: "Red" | "Blue" = "Red"

	local panel = MenuTheme.panel(parent, "PracticeSetup", UDim2.fromOffset(480, 426), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	panel.ZIndex = 40
	panel.Visible = false

	local header = MenuTheme.label(panel, "Header", "PRACTICE SETUP", 20, UDim2.fromOffset(22, 16), UDim2.fromOffset(300, 26))
	header.TextColor3 = MenuTheme.Accent
	header.ZIndex = 41

	local closeBtn = MenuTheme.button(panel, "Back", "BACK", UDim2.fromOffset(378, 16), UDim2.fromOffset(80, 28))
	closeBtn.ZIndex = 41
	closeBtn.Activated:Connect(function()
		onBack()
	end)

	local function makeStepper(y: number, labelText: string, onStep: (number) -> ()): (TextLabel, TextLabel)
		local l = MenuTheme.label(panel, labelText .. "Lbl", labelText, 14, UDim2.fromOffset(22, y + 2), UDim2.fromOffset(170, 28))
		l.ZIndex = 41
		local minus = MenuTheme.button(panel, labelText .. "Minus", "-", UDim2.fromOffset(200, y), UDim2.fromOffset(34, 30))
		minus.ZIndex = 41
		local val = MenuTheme.label(panel, labelText .. "Val", "", 14, UDim2.fromOffset(238, y + 2), UDim2.fromOffset(180, 28), Enum.TextXAlignment.Center)
		val.ZIndex = 41
		local plus = MenuTheme.button(panel, labelText .. "Plus", "+", UDim2.fromOffset(424, y), UDim2.fromOffset(34, 30))
		plus.ZIndex = 41
		minus.Activated:Connect(function() onStep(-1) end)
		plus.Activated:Connect(function() onStep(1) end)
		return val, l
	end

	local modeVal: TextLabel
	local mapVal: TextLabel
	local mapDesc = MenuTheme.label(panel, "MapDesc", "", 12, UDim2.fromOffset(22, 136), UDim2.fromOffset(436, 28))
	mapDesc.TextColor3 = MenuTheme.TextMuted
	mapDesc.TextWrapped = true
	mapDesc.ZIndex = 41

	local friendlyVal: TextLabel
	local friendlyLbl: TextLabel
	local enemyVal: TextLabel
	local enemyLbl: TextLabel
	local dummyVal: TextLabel
	local teamVal: TextLabel

	local function refresh()
		local mode = modes[modeIdx]
		local isFfa = mode == "FFA"
		local m = maps[mapIdx] or maps[1]
		modeVal.Text = mode
		mapVal.Text = string.upper(m.displayName)
		mapDesc.Text = m.description
		friendlyLbl.Text = if isFfa then "EXTRA FFA BOTS" else "FRIENDLY BOTS"
		enemyLbl.Text = if isFfa then "FFA BOTS" else "ENEMY BOTS"
		friendlyVal.Text = tostring(friendlyBots)
		enemyVal.Text = tostring(enemyBots)
		dummyVal.Text = if enableDummies and mode == "Practice" then "ON" elseif mode ~= "Practice" then "N/A" else "OFF"
		teamVal.Text = if isFfa then "N/A (FFA)" else string.upper(team)
	end

	modeVal = makeStepper(60, "MODE", function(d)
		local prevId = maps[mapIdx] and maps[mapIdx].id or nil
		modeIdx = (modeIdx + d - 1) % #modes + 1
		if modes[modeIdx] ~= "FFA" then
			enemyBots = math.min(enemyBots, 6)
		end
		maps = MapRegistry.listForMode(modes[modeIdx])
		mapIdx = 1
		if prevId then
			for i, candidate in maps do
				if candidate.id == prevId then
					mapIdx = i
					break
				end
			end
		end
		refresh()
	end)
	mapVal = makeStepper(100, "MAP", function(d)
		mapIdx = (mapIdx + d - 1) % #maps + 1
		refresh()
	end)
	friendlyVal, friendlyLbl = makeStepper(176, "FRIENDLY BOTS", function(d)
		friendlyBots = math.clamp(friendlyBots + d, 0, 5)
		refresh()
	end)
	enemyVal, enemyLbl = makeStepper(216, "ENEMY BOTS", function(d)
		local cap = if modes[modeIdx] == "FFA" then 8 else 6
		enemyBots = math.clamp(enemyBots + d, 0, cap)
		refresh()
	end)
	dummyVal = makeStepper(256, "PRACTICE DUMMIES", function(_)
		enableDummies = not enableDummies
		refresh()
	end)
	teamVal = makeStepper(296, "STARTING TEAM", function(_)
		if modes[modeIdx] ~= "FFA" then
			team = if team == "Red" then "Blue" else "Red"
			refresh()
		end
	end)

	local launchBtn = MenuTheme.button(panel, "Launch", "LAUNCH PRACTICE", UDim2.fromOffset(22, 356), UDim2.fromOffset(436, 42), MenuTheme.AccentBg)
	launchBtn.ZIndex = 41
	launchBtn.Activated:Connect(function()
		local m = maps[mapIdx] or maps[1]
		onLaunch({
			mapId = m.id,
			mode = modes[modeIdx],
			friendlyBots = friendlyBots,
			enemyBots = enemyBots,
			enableDummies = enableDummies,
			team = team,
		})
	end)

	refresh()

	return {
		setVisible = function(v: boolean)
			panel.Visible = v
			if v then
				refresh()
			end
		end,
		getConfig = function(): PracticeLaunchConfig
			local m = maps[mapIdx] or maps[1]
			return {
				mapId = m.id,
				mode = modes[modeIdx],
				friendlyBots = friendlyBots,
				enemyBots = enemyBots,
				enableDummies = enableDummies,
				team = team,
			}
		end,
	}
end

return PracticeSetupMenu
