--!strict

local UI = require("./UI/PixelUI")
local Palette = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Kits = require("@game/ReplicatedStorage/Shared/Config/WeaponRegistry")
local Hill = require("@game/ReplicatedStorage/Shared/Sim/HillMatch")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Movement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local Players = game:GetService("Players")
local Input = game:GetService("UserInputService")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local Weapons = Kits.Embers

local formColors: { [Relics.FormId]: Color3 } = {}
local formAccents: { [Relics.FormId]: Color3 } = {}
for _, formId in Relics.Selectable do
	local col = Color3.fromHex(string.format("%06X", Palette.forms[formId]))
	formColors[formId] = col
	formAccents[formId] = col:Lerp(Color3.new(1, 1, 1), 0.24)
end
local WHITE_COLOR = Color3.new(1, 1, 1)
local LANCE_HOT_COLOR = Color3.fromHex("FFCD82")
local LANCE_READY_COLOR = Color3.fromHex("78F3D3")
local MUTED_COLOR = Color3.fromHex("B3C8DA")
local LOW_HP_COLOR = Color3.fromHex("FF796B")
local BURN_COLOR = Color3.fromHex("FF986B")

local function resolveKey(name: string): Enum.KeyCode?
	local ok, code = pcall(function()
		return (Enum.KeyCode :: any)[name] :: Enum.KeyCode
	end)
	if ok and typeof(code) == "EnumItem" then
		return code :: Enum.KeyCode
	end
	return nil
end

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
	correctionMag: number?,
	backTimeMs: number?,
	remotes: number,
	frameMs: number?,
	luaMs: number?,
	simMs: number?,
	worldMs: number?,
	bodyMs: number?,
	fxMs: number?,
	uploadMs: number?,
	envMs: number?,
	hudMs: number?,
	uploadW: number?,
	uploadH: number?,
}

local function fade(label: TextLabel, value: number)
	if UI.available then label:SetAttribute("Fade",value) else label.TextTransparency=value end
end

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
	status.Position = UDim2.fromOffset(20,104)
	status.Size = UDim2.fromOffset(233, 77)

	local menuBtn = Instance.new("TextButton")
	menuBtn.Name = "PauseButton"
	menuBtn.Position = UDim2.fromOffset(18, 66)
	menuBtn.Size = UDim2.fromOffset(106, 32)
	menuBtn.BackgroundColor3 = Color3.fromRGB(22, 34, 44)
	menuBtn.TextColor3 = Color3.fromRGB(194, 218, 228)
	menuBtn.BorderSizePixel = 0
	menuBtn.Font = Enum.Font.Code
	menuBtn.TextSize = 13
	menuBtn.Text = "M  MENU"
	menuBtn.ZIndex = 12
	menuBtn.Parent = parent
	local menuStroke = Instance.new("UIStroke")
	menuStroke.Color = Color3.fromRGB(59, 82, 95)
	menuStroke.Thickness = 1
	menuStroke.Parent = menuBtn
	if UI.available then
		menuBtn.BackgroundTransparency = 1
		menuStroke.Enabled = false
		local plate = UI.image(menuBtn,"Pause",11)
		plate.Size = UDim2.fromScale(1,1)
	end
	local title = text(status, "Title", 14, 12, 6)
	title.Text = "SLIME ARENA"
	title.TextColor3 = Color3.fromRGB(142, 177, 193)
	local form = text(status, "Form", 19, 12, 27)
	form.Text = "Connecting..."
	local contact = text(status, "Contact", 13, 12, 50)
	contact.Text = "WAITING FOR SERVER"

	local controls = panel(parent, "Controls")
	controls.Visible = false
	controls.AnchorPoint = Vector2.new(0.5, 1)
	controls.Position = UDim2.new(0.5, 0, 1, -120)
	controls.Size = UDim2.new(1, -40, 0, 48)
	local width = Instance.new("UISizeConstraint")
	width.MaxSize = Vector2.new(710, 48)
	width.Parent = controls

	local controlsText = text(controls, "Shortcuts", 14, 12, 2)
	controlsText.Text = "A/D Move   W Jump   S Melt   M1 Attack/Split   M2 Ability/Melt   SPACE Secondary   B/R Relic   T Team   F3"
	controlsText.TextXAlignment = Enum.TextXAlignment.Center
	controlsText.TextWrapped = true
	controlsText.Size = UDim2.new(1, -24, 1, -4)

	local debugPanel = panel(parent, "MovementDebug")
	debugPanel.Position = UDim2.fromOffset(20,193)
	debugPanel.Size = UDim2.fromOffset(470, 128)
	debugPanel.Visible = false
	local position = text(debugPanel, "Position", 14, 12, 2)
	local velocity = text(debugPanel, "Velocity", 14, 12, 22)
	local timing = text(debugPanel, "Timing", 14, 12, 42)
	local reconcile = text(debugPanel, "Reconciliation", 14, 12, 62)
	local perfA = text(debugPanel, "PerfA", 13, 12, 82)
	local perfB = text(debugPanel, "PerfB", 13, 12, 102)

	local healthPanel = panel(parent, "HealthPanel")
	healthPanel.AnchorPoint = Vector2.new(0, 1)
	healthPanel.Position = UDim2.new(0, 20, 1, -18)
	healthPanel.Size = UDim2.new(0.49, -18, 0, 96)
	local healthLimit = Instance.new("UISizeConstraint")
	healthLimit.MaxSize = Vector2.new(336, 96)
	healthLimit.Parent = healthPanel
	local health = text(healthPanel, "Health", 14, 12, 30)
	local healthFill = meter(healthPanel, 54)
	local ailment = text(healthPanel, "Ailment", 12, 12, 66)

	local kit = panel(parent, "WeaponsPanel")
	kit.AnchorPoint = Vector2.new(1, 1)
	kit.Position = UDim2.new(1, -20, 1, -18)
	kit.Size = UDim2.new(0.49, -18, 0, 96)
	local kitLimit = Instance.new("UISizeConstraint")
	kitLimit.MaxSize = Vector2.new(308, 96)
	kitLimit.Parent = kit
	local selected = text(kit, "Selected", 16, 18, 10)
	local energyFill = meter(kit, 36)
	local burst = text(kit, "Burst", 13, 18, 46)
	local lance = text(kit, "Secondary", 13, 18, 66)

	UI.skin(healthPanel,"Vitals")
	UI.skin(kit,"Kit")
	local portrait = UI.image(healthPanel,"Base",11)
	portrait.Position = UDim2.fromOffset(10,10)
	portrait.Size = UDim2.fromOffset(76,76)
	local lastPortrait = ""
	local coreName = text(healthPanel,"CoreName",17,12,9)
	local function segments(fill: Frame, height: number)
		local track=fill.Parent :: Frame
		track.Size=UDim2.new(1,-36,0,height)
		track.Position=UDim2.fromOffset(18,track.Position.Y.Offset)
		track.BackgroundColor3=Color3.fromHex("354158")
		for i=1,9 do
			local gap=Instance.new("Frame")
			gap.Size=UDim2.new(0,2,1,0)
			gap.Position=UDim2.new(i/10,-1,0,0)
			gap.BackgroundColor3=Color3.fromHex("131D31")
			gap.BorderSizePixel=0
			gap.ZIndex=13
			gap.Parent=track
		end
		local shine=Instance.new("Frame")
		shine.Size=UDim2.new(1,0,0,2)
		shine.BackgroundTransparency=0.55
		shine.BackgroundColor3=Color3.new(1,1,1)
		shine.BorderSizePixel=0
		shine.ZIndex=12
		shine.Parent=fill
	end
	segments(healthFill,10)
	segments(energyFill,7)
	local function layout()
		local compact = parent.AbsoluteSize.X < 660
		portrait.Visible = not compact and UI.available
		local left=if portrait.Visible then 91 else 17
		for _,row in {coreName,health,ailment,healthFill.Parent :: Frame} do
			row.Position=UDim2.fromOffset(left,row.Position.Y.Offset)
			row.Size=UDim2.new(1,-left-17,0,row.Size.Y.Offset)
		end
	end
	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	layout()
	local selector = panel(parent, "RelicSelector")
	selector.AnchorPoint = Vector2.new(0.5, 0.5)
	selector.Position = UDim2.fromScale(0.5, 0.46)
	selector.Size = UDim2.fromOffset(296, 348)
	selector.ZIndex = 15
	selector.Visible = false
	local selectTitle = text(selector, "Title", 14, 16, 11)
	selectTitle.ZIndex = 16
	selectTitle.Text = "CHOOSE CORE"
	selectTitle:SetAttribute("Arcade",true)
	local function option(name: string, label: string, y: number, background: Color3, color: Color3): TextButton
		local button = Instance.new("TextButton")
		button.Name = name
		button.Position = UDim2.fromOffset(16, y)
		button.Size = UDim2.new(1, -32, 0, 34)
		button.BackgroundColor3 = background
		button.TextColor3 = color
		button.BorderSizePixel = 0
		button.Font = Enum.Font.Code
		button.TextSize = 17
		button.Text = label
		button.ZIndex = 17
		button.Parent = selector
		return button
	end
	local choices = {
		{ form = "Base", label = "1  Void (Primordial)", background = Color3.fromRGB(30, 28, 44), color = Color3.fromRGB(205, 200, 232) },
		{ form = "Magma", label = "2  Magma Slime  OFFENSE", background = Color3.fromRGB(80, 47, 42), color = Color3.fromRGB(255, 218, 180) },
		{ form = "Ice", label = "3  Ice Slime  DEFENSE", background = Color3.fromRGB(46, 64, 86), color = Color3.fromRGB(214, 236, 250) },
		{ form = "Water", label = "4  Water Slime  SUPPORT", background = Color3.fromRGB(28, 70, 96), color = Color3.fromRGB(176, 230, 246) },
		{ form = "Tempest", label = "5  Tempest   OFFENSE", background = Color3.fromRGB(73, 62, 39), color = Color3.fromRGB(255, 240, 150) },
		{ form = "Gale", label = "6  Gale      DEFENSE", background = Color3.fromRGB(28, 65, 77), color = Color3.fromRGB(185, 255, 246) },
		{ form = "Geode", label = "7  Geode     OFFENSE", background = Color3.fromRGB(64, 48, 87), color = Color3.fromRGB(225, 192, 255) },
		{ form = "Bloom", label = "8  Bloom     DEFENSE", background = Color3.fromRGB(41, 74, 57), color = Color3.fromRGB(192, 255, 159) },
	}
	local buttons: { { form: Relics.FormId, button: TextButton } } = {}
	for index, choice in choices do
		table.insert(buttons, { form = choice.form :: Relics.FormId,
			button = option("Select" .. choice.form, choice.label, 43 + (index - 1) * 37, choice.background, choice.color) })
	end

	local hill = panel(parent,"Hill")
	hill.Visible = false
	hill.AnchorPoint = Vector2.new(0.5,0)
	hill.Position = UDim2.fromScale(0.5,0.025)
	hill.Size = UDim2.new(0.95,0,0,74)
	local hillLimit=Instance.new("UISizeConstraint")
	hillLimit.MaxSize=Vector2.new(448,74)
	hillLimit.Parent=hill
	UI.skin(hill,"Match")
	local red = text(hill,"Red",19,12,6)
	local blue = text(hill,"Blue",19,12,6)
	blue.TextXAlignment = Enum.TextXAlignment.Right
	red.Size = UDim2.new(0.29,-12,0,20)
	blue.Position = UDim2.new(0.71,0,0,6)
	blue.Size = red.Size
	red.TextColor3 = Color3.fromRGB(255,141,114)
	blue.TextColor3 = Color3.fromRGB(112,210,255)
	local phase = text(hill,"Point",15,0,6)
	phase.TextXAlignment = Enum.TextXAlignment.Center
	phase.Size=UDim2.new(0.42,0,0,20)
	phase.Position=UDim2.new(0.29,0,0,6)
	local cap = meter(hill,32)
	local hint = text(hill,"Hint",14,0,43)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	local scores = panel(parent,"Standings")
	scores.Visible = false
	scores.AnchorPoint = Vector2.new(0.5,0.5)
	scores.Position = UDim2.fromScale(0.5,0.48)
	local roster = text(scores,"Roster",15,14,10)
	roster.TextYAlignment = Enum.TextYAlignment.Top
	roster.Size = UDim2.new(1,-28,1,-20)

	local fpsLabel = Instance.new("TextLabel")
	fpsLabel.Name = "FpsReadout"
	fpsLabel.BackgroundTransparency = 1
	fpsLabel.AnchorPoint = Vector2.new(1, 0)
	fpsLabel.Position = UDim2.new(1, -20, 0, 10)
	fpsLabel.Size = UDim2.fromOffset(96, 18)
	fpsLabel.Font = Enum.Font.Code
	fpsLabel.TextSize = 13
	fpsLabel.TextColor3 = Color3.fromRGB(168, 212, 196)
	fpsLabel.TextXAlignment = Enum.TextXAlignment.Right
	fpsLabel.Text = "FPS 60"
	fpsLabel.Visible = false
	fpsLabel.ZIndex = 12
	fpsLabel.Parent = parent

	local killFeed = Instance.new("Frame")
	killFeed.Name = "KillFeed"
	killFeed.BackgroundTransparency = 1
	killFeed.AnchorPoint = Vector2.new(1, 0)
	killFeed.Position = UDim2.new(1, -20, 0, 32)
	killFeed.Size = UDim2.fromOffset(320, 130)
	killFeed.ZIndex = 12
	killFeed.Parent = parent
	local feedLabels: { TextLabel } = {}
	for i = 1, 5 do
		local row = text(killFeed, "Feed" .. tostring(i), 13, 0, (i - 1) * 22)
		row.Size = UDim2.new(1, 0, 0, 20)
		row.TextXAlignment = Enum.TextXAlignment.Right
		row.Visible = false
		feedLabels[i] = row
	end

	local banner = panel(parent, "Banner")
	banner.Visible = false
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Position = UDim2.new(0.5, 0, 0, 96)
	banner.Size = UDim2.fromOffset(388,44)
	UI.skin(banner,"Notice")
	local bannerText = text(banner, "Text", 21, 14, 8)
	bannerText.Size=UDim2.new(1,-28,0,28)
	bannerText.TextColor3=Color3.fromHex("FFE8A0")
	bannerText:SetAttribute("Arcade",true)
	bannerText.TextXAlignment = Enum.TextXAlignment.Center

	local specBar = panel(parent, "SpectatorBar")
	specBar.Visible = false
	specBar.AnchorPoint = Vector2.new(0.5, 1)
	specBar.Position = UDim2.new(0.5, 0, 1, -78)
	specBar.Size = UDim2.fromOffset(410, 44)
	local specTitle = text(specBar, "Target", 15, 12, 4)
	specTitle.TextXAlignment = Enum.TextXAlignment.Center
	local specHint = text(specBar, "Hint", 12, 12, 22)
	specHint.TextXAlignment = Enum.TextXAlignment.Center
	specHint.Text = "LMB / RMB  CYCLE TARGET    |    G  REJOIN MATCH"

	local votePanel = panel(parent, "MapVotePanel")
	votePanel.Visible = false
	votePanel.AnchorPoint = Vector2.new(0.5, 1)
	votePanel.Position = UDim2.new(0.5, 0, 1, -24)
	votePanel.Size = UDim2.fromOffset(520, 92)
	votePanel.ZIndex = 16
	local voteHeader = text(votePanel, "Header", 14, 14, 6)
	voteHeader.ZIndex = 17
	local voteButtons: { TextButton } = {}
	for i = 1, 3 do
		local b = Instance.new("TextButton")
		b.Name = "VoteOption" .. tostring(i)
		b.Position = UDim2.fromOffset(14 + (i - 1) * 166, 32)
		b.Size = UDim2.fromOffset(158, 48)
		b.BackgroundColor3 = Color3.fromRGB(28, 43, 56)
		b.TextColor3 = Color3.fromRGB(220, 232, 240)
		b.BorderSizePixel = 0
		b.Font = Enum.Font.Code
		b.TextSize = 14
		b.TextWrapped = true
		b.ZIndex = 17
		b.Parent = votePanel
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(70, 98, 114)
		stroke.Thickness = 1
		stroke.Parent = b
		voteButtons[i] = b
	end

	type FeedItem = { text: string, color: Color3, expires: number }
	local feedItems: { FeedItem } = {}
	local rosterMap: { [number]: Packets.RosterEntry } = {}
	local bannerUntil = 0
	local round, mask, noticeUntil, notice = 0, 0, 0, ""
	local showHints, showFps, showKillFeed = true, false, true
	local allowScoreboard = true
	local gameplayVisible = false
	local scoreboardKey: Enum.KeyCode = Enum.KeyCode.Tab
	local scoreboardKeyName = "TAB"
	local coreKeyName = "B"
	local teamKeyName = "T"
	local spectateKeyName = "G"
	local selectorAutoOpenCb: ((boolean) -> ())? = nil

	local function clock(t: number): string
		local seconds = math.ceil(t / 60)
		return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
	end

	local function layoutAllSelectorButtons()
		for index, entry in buttons do
			entry.button.Visible = true
			entry.button.Position = UDim2.fromOffset(16, 43 + (index - 1) * 37)
		end
		selector.Size = UDim2.fromOffset(296, 52 + #buttons * 37)
		selectTitle.Text = string.format("CHOOSE CORE    [%s] CLOSE", coreKeyName)
	end

	local function updateMatch(frame: Packets.Snapshot, row: Packets.PlayerSnapshot, canShowScores: boolean?)
		if canShowScores ~= nil then
			allowScoreboard = canShowScores
		end
		local v = frame.hill
		if not v then
			return
		end
		local isFfa = Arena.mode == "FFA"
		local isTdm = Arena.mode == "TDM"
		local isKoth = Arena.mode == "KOTH"
		hill.Visible = true
		status.Position = UDim2.fromOffset(20,104)
		debugPanel.Position = UDim2.fromOffset(20, status.Position.Y.Offset + 89)
		title.Text = "ROUND " .. v.round .. "   /   " .. scoreboardKeyName .. "  SCORES"
		local owner = string.upper(v.owner or "")
		if isFfa then
			local limit = math.max(1, v.progress)
			red.Text = string.format("LEADER %d/%d", v.red, limit)
			blue.Text = if Hill.active(v) then clock(v.timer) else "FFA"
			fade(red,0)
			fade(blue,0)
			phase.Text = if v.phase == "Setup" then "START IN " .. math.ceil(v.timer / 60)
				elseif v.phase == "Victory" then "ROUND OVER"
				elseif v.phase == "Overtime" then "SUDDEN DEATH"
				else "FREE FOR ALL"
			cap.BackgroundColor3 = Color3.fromRGB(245, 200, 110)
			cap.Size = UDim2.fromScale(math.clamp(v.red / limit, 0, 1), 1)
		elseif isTdm then
			local limit = math.max(1, v.progress)
			red.Text = string.format("RED %d/%d", v.red, limit)
			blue.Text = string.format("%d/%d BLUE", v.blue, limit)
			fade(red,if v.blue > v.red then 0.28 else 0)
			fade(blue,if v.red > v.blue then 0.28 else 0)
			phase.Text = if v.phase == "Setup" then "START IN " .. math.ceil(v.timer / 60)
				elseif v.phase == "Victory" then owner .. " WINS"
				elseif v.phase == "Overtime" then "SUDDEN DEATH"
				else "TDM  " .. clock(v.timer)
			local topScore = math.max(v.red, v.blue)
			cap.BackgroundColor3 = if v.red >= v.blue then red.TextColor3 else blue.TextColor3
			cap.Size = UDim2.fromScale(math.clamp(topScore / limit, 0, 1), 1)
		else
			red.Text, blue.Text = "RED " .. clock(v.red), clock(v.blue) .. " BLUE"
			fade(red,if v.owner == "Blue" then 0.32 else 0)
			fade(blue,if v.owner == "Red" then 0.32 else 0)
			phase.Text = if v.phase == "Setup" then "START IN " .. math.ceil(v.timer / 60)
				elseif v.phase == "Victory" then owner .. " WINS"
				elseif v.phase == "Overtime" then "OVERTIME"
				elseif v.contested then "CONTESTED"
				elseif v.taking then string.upper(v.taking) .. " TAKING"
				elseif v.owner then owner .. " HOLDS" else "TAKE THE HILL"
			cap.BackgroundColor3 = if v.taking == "Red" then red.TextColor3 else blue.TextColor3
			cap.Size = UDim2.fromScale(v.progress / Hill.Capture, 1)
		end

		local m = row.member
		if m then
			local prime = m.prime > 0
			if round ~= v.round then
				local shouldOpen = row.state.formId == "Base" and not row.state.devolved
				selector.Visible = shouldOpen
				if selectorAutoOpenCb then
					selectorAutoOpenCb(shouldOpen)
				end
				round, mask, noticeUntil = v.round, m.mask, 0
			end
			local n = 0
			for _, entry in buttons do
				local owned = Hill.owns(m.mask, entry.form)
				if owned and not Hill.owns(mask, entry.form) then
					notice, noticeUntil = entry.form .. " unlocked  /  Equip at spawn", frame.tick + 210
				end
				entry.button.Visible = entry.form ~= "Base" and (owned or prime)
				if entry.button.Visible then
					entry.button.Position = UDim2.fromOffset(16, 43 + n * 37)
					n += 1
				end
			end
			mask = m.mask
			selector.Size = UDim2.fromOffset(296, 52 + n * 37)
			selectTitle.Text = if prime
				then string.format("PRIMORDIAL    [%s] CLOSE", coreKeyName)
				else string.format("CHOOSE CORE    [%s] CLOSE", coreKeyName)
			local b = row.state
			if showHints then
				local inSpawn = not isFfa and Movement.sheltered(b)
				local objectiveHint = if isKoth
					then "Hold center   /   " .. (if b.x < Arena.point.left then "Hill  >>" elseif b.x > Arena.point.right then "<<  Hill" elseif b.y < Arena.point.top then "[S] Drop down" else "On point")
					elseif isTdm then "Team Deathmatch  /  First to " .. tostring(v.progress) .. " kills"
					else "Free For All  /  First to " .. tostring(v.progress) .. " kills"
				local idleHint = if isKoth
					then string.format("Hold center for 90s    /    [%s] Cores", coreKeyName)
					else string.format("Hunt opponents    /    [%s] Cores", coreKeyName)
				hint.Text = if v.phase == "Victory" then "New draft in " .. math.ceil(v.timer / 60) .. "s"
					elseif b.devolved then "Reform to continue fighting"
					elseif prime then string.format("PRIMORDIAL  %s   [%s] Switch anywhere", clock(m.prime), coreKeyName)
					elseif frame.tick < noticeUntil then notice
					elseif b.formId == "Base" then if selector.Visible then string.format("Enter for offense    /    [%s] Team", teamKeyName) else string.format("[%s] Pick a core", coreKeyName)
					elseif v.phase == "Setup" then idleHint
					elseif inSpawn then string.format("[%s] Cores    [%s] Team    Space for secondary", coreKeyName, teamKeyName)
					else objectiveHint
				if Hill.active(v) and not prime and frame.tick >= noticeUntil and not b.devolved then
					for i, site in Arena.sites do
						local drop = v.drops[i]
						if drop and (site.x - b.x) ^ 2 + (site.y - b.y) ^ 2 < 96 ^ 2 and drop.wait == 0 then
							hint.Text = if drop.form == "Base" then "Primordial  /  Touch to shift anywhere"
								elseif Hill.owns(mask, drop.form) then drop.form .. "  /  Already unlocked"
								else drop.form .. "  /  Touch to unlock"
						end
					end
				end
			else
				hint.Text = ""
			end
		else
			if round ~= v.round then
				round = v.round
			end
			selector.Visible = false
			hint.Text = if showHints then string.format("SPECTATING   /   [%s] REJOIN", spectateKeyName) else ""
		end

		scores.Visible = v.phase == "Victory" or (allowScoreboard and Input:IsKeyDown(scoreboardKey) and not selector.Visible)
		if scores.Visible then
			local colHeader = if isKoth then "ON HILL" else "STATUS"
			local lines = { "TEAM   PLAYER                CORE       K/D   " .. colHeader }
			local function appendRow(teamTag: string, p: Packets.PlayerSnapshot)
				local info = rosterMap[p.userId]
				local plr = Players:GetPlayerByUserId(p.userId)
				local name = if info then info.name elseif plr then plr.Name else tostring(p.userId)
				if p.bot then
					name = "[BOT] " .. name
				end
				local kd = if info then string.format("%d/%d", info.kills, info.devolutions) else "0/0"
				local stats = p.member
				local formText = if p.spectator then "Spectating" elseif p.state.devolved then "Devolved" else p.state.formId
				local tail = if isKoth
					then clock(if stats then math.floor(stats.presence / 60) * 60 else 0)
					elseif p.spectator then "SPEC"
					elseif p.state.devolved then "REFORM"
					else "READY"
				table.insert(lines, string.format("%-6s %-21s %-10s %-5s %s",
					teamTag,
					string.sub(name, 1, 21),
					formText,
					kd,
					tail
				))
			end
			if isFfa then
				local activePlayers: { Packets.PlayerSnapshot } = {}
				for _, p in frame.players do
					if p.kind == "Player" and not p.spectator then
						table.insert(activePlayers, p)
					end
				end
				table.sort(activePlayers, function(a, b)
					local ka = if rosterMap[a.userId] then rosterMap[a.userId].kills else 0
					local kb = if rosterMap[b.userId] then rosterMap[b.userId].kills else 0
					if ka ~= kb then return ka > kb end
					return a.userId < b.userId
				end)
				for _, p in activePlayers do
					appendRow("FFA", p)
				end
			else
				for _, team in { "Red", "Blue" } do
					for _, p in frame.players do
						if p.kind == "Player" and not p.spectator and p.state.team == team then
							appendRow(team, p)
						end
					end
				end
			end
			for _, p in frame.players do
				if p.kind == "Player" and p.spectator then
					appendRow("SPEC", p)
				end
			end
			scores.Size = UDim2.fromOffset(540, 24 + #lines * 18)
			roster.Text = table.concat(lines, "\n")
		end

		local meta = frame.meta
		if meta and meta.voteActive then
			votePanel.Visible = true
			local secs = math.max(0, math.ceil(meta.voteTimer / 60))
			voteHeader.Text = (if meta.voteKind == 2 then "RTV MAP VOTE" else "VOTE NEXT MAP") .. string.format("   (%ds)", secs)
			for i = 1, 3 do
				local code = meta.voteOptions[i] or 0
				local btn = voteButtons[i]
				if meta.voteKind == 2 then
					if i == 1 then
						local mapDef = if code > 0 then MapRegistry.byCode(code) else nil
						local mapName = if mapDef then mapDef.displayName else ""
						btn.Visible = true
						btn.Text = if mapName ~= ""
							then string.format("[1] YES: %s\n%d votes", mapName, meta.voteTallies[1] or 0)
							else string.format("[1] YES\n%d votes", meta.voteTallies[1] or 0)
					elseif i == 2 then
						btn.Visible = true
						btn.Text = string.format("[2] NO\n%d votes", meta.voteTallies[2] or 0)
					else
						btn.Visible = false
					end
				elseif code > 0 then
					local mapDef = MapRegistry.byCode(code)
					local label = if mapDef then mapDef.displayName else ("Map " .. tostring(code))
					btn.Visible = true
					btn.Text = string.format("[%d] %s\n%d votes", i, label, meta.voteTallies[i] or 0)
				else
					btn.Visible = false
				end
			end
		else
			votePanel.Visible = false
		end
	end

	local cachedText: { [TextLabel]: string } = {}
	local cachedTextColor: { [TextLabel]: Color3 } = {}
	local cachedFade: { [TextLabel]: number } = {}
	local cachedRatio: { [Frame]: number } = {}
	local cachedBgColor: { [Frame]: Color3 } = {}
	local function setText(lbl: TextLabel, value: string)
		if cachedText[lbl] ~= value then
			cachedText[lbl] = value
			lbl.Text = value
		end
	end
	local function setTextColor(lbl: TextLabel, value: Color3)
		if cachedTextColor[lbl] ~= value then
			cachedTextColor[lbl] = value
			lbl.TextColor3 = value
		end
	end
	local function setBar(bar: Frame, ratio: number, color: Color3)
		local q = math.clamp(math.round(ratio * 1000), 0, 1000)
		if cachedRatio[bar] ~= q then
			cachedRatio[bar] = q
			bar.Size = UDim2.fromScale(q / 1000, 1)
		end
		if cachedBgColor[bar] ~= color then
			cachedBgColor[bar] = color
			bar.BackgroundColor3 = color
		end
	end
	local function setFade(lbl: TextLabel, value: number)
		local q = math.round(value * 30) / 30
		if cachedFade[lbl] ~= q then
			cachedFade[lbl] = q
			fade(lbl, q)
		end
	end

	local wasDown=false
	local lastDiagAt = -1
	local hadFeedVisible = false
	local function draw(state: PlayerState.State, combat: CombatState.State, info: Diagnostics, canSelect: boolean)
		local core = state.core or state.formId
		if lastPortrait ~= core then
			UI.region(portrait,core)
			lastPortrait=core
		end
		setText(coreName, if state.devolved then "Reforming..." else string.upper(core) .. " SLIME")
		local accent = formAccents[core] or WHITE_COLOR
		setTextColor(coreName, accent)
		setTextColor(lance, if combat.lance>0 then LANCE_HOT_COLOR else LANCE_READY_COLOR)
		setTextColor(burst, MUTED_COLOR)
		status.Visible = info.visible and gameplayVisible
		local now = os.clock()
		if wasDown and not state.devolved and now>=bannerUntil and not specBar.Visible then
			bannerText.Text=string.upper(core).." REFORMED!"
			bannerUntil=now+1.1
		end
		wasDown=state.devolved
		setText(form, if state.devolved then "Reforming..." else Relics.Forms[state.formId].displayName)
		local fColor = formColors[state.formId] or WHITE_COLOR
		setTextColor(form, fColor)
		local movement = if state.groundedOneWay then "LEDGE" elseif state.grounded then "GROUND" else "AIR"
		if state.formId == "Base" and state.pose == "Melt" then
			movement = if state.devolved then "CRAWL -80%" else "MELT"
		elseif state.formId == "Base" and state.pose == "Split" then
			movement = if state.split then "SPLIT -30%" else "SPLIT"
		end
		setText(contact, string.format("%s   /   %s", string.upper(state.team), movement))

		local maxHealth = Relics.Forms[state.formId].maxHealth
		local label = if state.devolved then (if combat.hp < maxHealth then "REGEN" else "REFORMING") else "HEALTH"
		setText(health, string.format("%s  %d/%d", label, math.ceil(combat.hp), maxHealth))
		local hpColor = if combat.hp < maxHealth*0.25 and not state.devolved then LOW_HP_COLOR else accent
		setBar(healthFill, combat.hp / maxHealth, hpColor)
		setTextColor(ailment, if combat.burn>0 then BURN_COLOR else MUTED_COLOR)
		setText(ailment, if combat.shield > 0 then "SURGE   INVULNERABLE"
			elseif combat.burn > 0 then string.format("AFTERBURN  %.1f HP/s", combat.burn)
			elseif combat.regenBoost > 0 then "REABSORBED  +5 HP/s"
			elseif state.devolved then "RECLAIM YOUR GOO TO HEAL"
			elseif not showHints then ""
			elseif state.formId == "Base" then if hill.Visible then string.format("%s / R   CHOOSE CORE", coreKeyName) else "M1 SPLIT   M2 MELT"
			elseif state.formId == "Ice" then "M1 ICICLES    SPACE HAIL"
			elseif state.formId == "Water" then "M1 STREAM   M2 DROPS   W BOUNCE"
			elseif state.formId == "Tempest" then "AIR JUMP   PLASMA ZIP"
			elseif state.formId == "Magma" and combat.motion>0 then "FLY TO CURSOR   RAM TO IGNITE"
			elseif state.formId == "Gale" then "M2   POP ALL BUBBLES"
			elseif state.formId == "Geode" then "PLACE SPIRE ON GROUND"
			elseif state.formId == "Bloom" then "M2   PLANT AT CURSOR"
			elseif canSelect then string.format("%s/R RELIC   %s TEAM", coreKeyName, teamKeyName) else "")
		healthPanel.Visible = gameplayVisible and not specBar.Visible
		kit.Visible = gameplayVisible and not specBar.Visible and state.formId ~= "Base"
		if state.formId == "Ice" then
			setText(selected, string.format("M1  ICICLES   %d/200",combat.energy))
			setBar(energyFill, combat.energy / Kits.Ice.Capacity, fColor)
			setText(burst, if combat.freeze > 0 then string.format("M2  CANCEL BLOCK   %.1fs", combat.freeze / 60)
				elseif combat.recovery > 0 then string.format("M2  BLOCK %.1fs", combat.recovery / 60) else "M2  BLOCK READY")
			setText(lance, if combat.clip == 0 and combat.reload > 0 and combat.lance == 0 then "HAIL RELOADING" else string.format("SPACE HAIL  %d/4",combat.clip))
		elseif state.formId == "Water" then
			setText(selected, if combat.draining then "M1  STREAM   DRAINING" elseif combat.link ~= 0 then "M1  STREAM   HEALING" else "M1  STREAM   AIM TO LINK")
			setBar(energyFill, combat.charge / Kits.Water.Charge, fColor)
			setText(burst, if combat.surge > 0 then string.format("SURGE   %.1fs", combat.surge / 60)
				elseif combat.charge >= Kits.Water.Charge then "SPACE  SURGE READY"
				else string.format("SPACE SURGE  %d%%", math.floor(combat.charge * 100 / Kits.Water.Charge)))
			setText(lance, if combat.clip == 0 and combat.reload > 0 and combat.lance == 0 then "DROPS RELOADING" else string.format("M2 DROPS  %d/40",combat.clip))
		elseif state.formId == "Tempest" or state.formId == "Gale" or state.formId == "Geode" then
			local storm, air = state.formId == "Tempest", state.formId == "Gale"
			local maxAmmo = if storm then Kits.Tempest.Clip elseif air then Kits.Gale.Clip else Kits.Geode.Clip
			local first = if storm then "SHOCK" elseif air then "BUBBLE" else "CRYSTAL"
			local second = if storm then "LIGHTNING" elseif air then "AIRBLAST" else "SPIRE"
			setText(selected, "M1  " .. first)
			setBar(energyFill, combat.clip / maxAmmo, fColor)
			setText(burst, string.format("AMMO  %d/%d", combat.clip, maxAmmo)
				.. (if combat.reload > 0 and combat.flame == 0 then "  REFILL" else ""))
			setText(lance, "SPACE  " .. second .. (if combat.lance > 0 then string.format("  %.1fs", combat.lance / 60) else "  READY"))
		elseif state.formId == "Bloom" then
			setText(selected, "M1 VINE" .. string.format("   %d/%d SEEDS",combat.energy,Kits.Bloom.Capacity))
			setBar(energyFill, combat.energy / Kits.Bloom.Capacity, fColor)
			setText(burst, "M2 THORN 3   SHIFT+M2 LILY 2")
			setText(lance, if combat.lance > 0 then string.format("SPACE ROOTS  %.1fs",combat.lance/60) else "SPACE ROOTS READY")
		elseif kit.Visible then
			local flying = combat.motion > 0
			local fraction = if flying then combat.motion / Weapons.FlightTicks else 1 - combat.lance / Weapons.FlightRecharge
			setText(selected, if flying then "RELEASE SPACE TO LAND" else "HOLD SPACE TO FLY")
			setBar(energyFill, if combat.slot == 1 then combat.energy / Weapons.Energy else fraction, fColor)
			setText(burst, if combat.empty then "RELEASE M1 TO REFILL" else string.format("M1 FLAME    %d/200", math.floor(combat.energy)))
			setText(lance, if flying then string.format("INVULNERABLE   %.1fs", combat.motion/60)
				elseif combat.lance > 0 then string.format("SPACE WILDFIRE   %.1fs",combat.lance/60) else "SPACE WILDFIRE READY")
		end
		if not canSelect then
			selector.Visible = false
		end

		controls.Visible = info.visible
		debugPanel.Visible = info.visible
		local showFpsNow = gameplayVisible and showFps and not info.visible
		fpsLabel.Visible = showFpsNow
		if now - lastDiagAt >= 0.1 then
			lastDiagAt = now
			if showFpsNow then
				setText(fpsLabel, string.format("FPS %d", math.round(info.fps)))
			end
			if info.visible then
				setText(position, string.format("POS %5.0f %5.0f   AIR JUMPS %d", state.x, state.y, state.airJumpsRemaining))
				setText(velocity, string.format("VEL %5.0f %5.0f   RESETS  %d", state.vx, state.vy, info.falls))
				setText(timing, string.format("TICK %d  PING %.0fms  FPS %.0f", info.serverTick, info.ping, info.fps))
				setText(reconcile, string.format("ACK %d +%d  CORR %d (%.1f)  BUF %.0fms  PEERS %d",
					info.ack, info.pending, info.corrections, info.correctionMag or 0, info.backTimeMs or 100, info.remotes))
				setText(perfA, string.format("FRM %4.1fms  LUA %4.1fms  SIM %3.1f  WLD %3.1f  BOD %3.1f",
					info.frameMs or 0, info.luaMs or 0, info.simMs or 0, info.worldMs or 0, info.bodyMs or 0))
				setText(perfB, string.format("FX %3.1f  UPL %3.1f (%dx%d)  ENV %3.1f  HUD %3.1f",
					info.fxMs or 0, info.uploadMs or 0, info.uploadW or 0, info.uploadH or 0, info.envMs or 0, info.hudMs or 0))
			end
		end

		for i = #feedItems, 1, -1 do
			if feedItems[i].expires <= now then
				table.remove(feedItems, i)
			end
		end
		if #feedItems > 0 or hadFeedVisible then
			local anyFeed = false
			for i = 1, 5 do
				local item = if showKillFeed then feedItems[i] else nil
				local row = feedLabels[i]
				if item then
					anyFeed = true
					row.Visible = true
					setText(row, item.text)
					setTextColor(row, item.color)
					setFade(row, math.clamp((now - (item.expires - 1)) / 1, 0, 1))
				else
					row.Visible = false
				end
			end
			hadFeedVisible = anyFeed
		end
		banner.Visible = now < bannerUntil
	end

	return {
		draw = draw,
		updateMatch = updateMatch,
		setRoster = function(entries: { Packets.RosterEntry })
			table.clear(rosterMap)
			for _, e in entries do
				rosterMap[e.userId] = e
			end
		end,
		pushKillFeed = function(ev: Packets.KillFeedPayload)
			local textLine = if ev.attackerName
				then string.format("%s  [%s]  %s", ev.attackerName, ev.source, ev.victimName)
				else string.format("%s fell (%s)", ev.victimName, ev.source)
			local color = if ev.team == "Red" then Color3.fromRGB(255, 166, 145) else Color3.fromRGB(145, 214, 255)
			table.insert(feedItems, 1, { text = textLine, color = color, expires = os.clock() + 6 })
			if #feedItems > 5 then
				table.remove(feedItems)
			end
		end,
		showBanner = function(msg: string, duration: number?)
			bannerText.Text = msg
			bannerUntil = os.clock() + (duration or 3.5)
			banner.Visible = true
		end,
		setSpectating = function(active: boolean, targetName: string?)
			specBar.Visible = active
			if active then
				specTitle.Text = "SPECTATING: " .. (targetName or "ARENA")
			end
		end,
		connectVote = function(onVote: (number) -> ())
			for i, btn in voteButtons do
				btn.Activated:Connect(function()
					onVote(i)
				end)
			end
		end,
		connectMenuButton = function(onMenu: () -> ())
			menuBtn.Activated:Connect(function()
				onMenu()
			end)
		end,
		setGameplayVisible = function(visible: boolean)
			gameplayVisible = visible
			status.Visible = false
			healthPanel.Visible = visible and not specBar.Visible
			menuBtn.Visible = visible
			if not visible then
				banner.Visible = false
				fpsLabel.Visible = false
				kit.Visible = false
				hill.Visible = false
				scores.Visible = false
				selector.Visible = false
				specBar.Visible = false
				votePanel.Visible = false
				debugPanel.Visible = false
				controls.Visible = false
			end
		end,
		resetSession = function(isHill: boolean)
			round, mask, noticeUntil, notice = 0, 0, 0, ""
			bannerUntil = 0
			wasDown = false
			table.clear(feedItems)
			for _, row in feedLabels do
				row.Visible = false
			end
			banner.Visible = false
			hill.Visible = false
			scores.Visible = false
			votePanel.Visible = false
			specBar.Visible = false
			selector.Visible = false
			title.Text = "SLIME ARENA"
			status.Position = UDim2.fromOffset(20,104)
			debugPanel.Position = UDim2.fromOffset(20,193)
			if not isHill then
				layoutAllSelectorButtons()
			end
		end,
		applySettings = function(settings: Settings.SettingsData)
			showHints = settings.gameplay.showHints
			showKillFeed = settings.gameplay.showKillFeed
			showFps = settings.video.showFps
			local c = settings.controls
			scoreboardKey = resolveKey(c.Scoreboard) or Enum.KeyCode.Tab
			scoreboardKeyName = string.upper(c.Scoreboard)
			coreKeyName = string.upper(c.CoreMenu)
			teamKeyName = string.upper(c.TeamMenu)
			spectateKeyName = string.upper(c.Spectate)
			menuBtn.Text = string.format("%s  MENU", string.upper(c.Pause))
			specHint.Text = string.format("LMB / RMB  CYCLE TARGET    |    [%s]  REJOIN MATCH", spectateKeyName)
			controlsText.Text = string.format(
				"%s/%s Move   %s Jump   %s Melt   M1 Attack/Split   M2 Ability/Melt   SPACE Secondary   %s/R Relic   %s Team   %s Spec   %s",
				string.upper(c.MoveLeft),
				string.upper(c.MoveRight),
				string.upper(c.Jump),
				string.upper(c.Drop),
				coreKeyName,
				teamKeyName,
				spectateKeyName,
				string.upper(c.Debug)
			)
		end,
		connectSelectorAutoOpen = function(cb: (boolean) -> ())
			selectorAutoOpenCb = cb
		end,
		setScoreboardAllowed = function(allowed: boolean)
			allowScoreboard = allowed
			if not allowed then
				scores.Visible = false
			end
		end,
		toggleSelector = function() selector.Visible = not selector.Visible end,
		closeSelector = function() selector.Visible = false end,
		isSelecting = function() return selector.Visible end,
		connectSelect = function(onSelect: (Relics.FormId) -> ())
			for _, entry in buttons do
				entry.button.Activated:Connect(function()
					onSelect(entry.form)
				end)
			end
		end,
	}
end

return HudController
