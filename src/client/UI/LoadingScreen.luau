--!strict

local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local LoadingModel = require("@game/ReplicatedStorage/Shared/UI/LoadingScreenModel")

local LoadingScreen = {}

local function hex(rgb: number): Color3
	return Color3.fromHex(string.format("%06X", rgb))
end

local function makeLabel(parent: Instance, name: string, size: number, x: number, y: number, w: number, h: number): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.Code
	l.TextColor3 = Color3.fromRGB(224, 234, 240)
	l.TextSize = size
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Position = UDim2.fromOffset(x, y)
	l.Size = UDim2.fromOffset(w, h)
	l.Parent = parent
	return l
end

function LoadingScreen.new(parentGui: ScreenGui)
	local model = LoadingModel.new()

	local root = Instance.new("CanvasGroup")
	root.Name = "LoadingOverlay"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(14, 22, 29)
	root.BorderSizePixel = 0
	root.ZIndex = 100
	root.Visible = false
	root.Parent = parentGui

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(720, 460)
	card.BackgroundColor3 = Color3.fromRGB(18, 28, 37)
	card.BorderSizePixel = 0
	card.Parent = root
	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = Color3.fromRGB(70, 96, 112)
	cardStroke.Thickness = 1
	cardStroke.Parent = card

	local modeBadge = makeLabel(card, "ModeBadge", 13, 24, 18, 320, 18)
	modeBadge.TextColor3 = Color3.fromRGB(142, 186, 204)
	local roomLabel = makeLabel(card, "RoomLabel", 13, 356, 18, 340, 18)
	roomLabel.TextXAlignment = Enum.TextXAlignment.Right
	roomLabel.TextColor3 = Color3.fromRGB(154, 174, 188)

	local mapTitle = makeLabel(card, "MapTitle", 28, 24, 38, 672, 34)
	mapTitle.TextColor3 = Color3.fromRGB(242, 248, 252)

	local previewBox = Instance.new("Frame")
	previewBox.Name = "MapPreview"
	previewBox.Position = UDim2.fromOffset(24, 82)
	previewBox.Size = UDim2.fromOffset(672, 168)
	previewBox.BackgroundColor3 = Color3.fromRGB(22, 36, 44)
	previewBox.BorderSizePixel = 0
	previewBox.ClipsDescendants = true
	previewBox.Parent = card
	local previewStroke = Instance.new("UIStroke")
	previewStroke.Color = Color3.fromRGB(56, 78, 92)
	previewStroke.Thickness = 1
	previewStroke.Parent = previewBox

	local rosterArea = Instance.new("Frame")
	rosterArea.Name = "Roster"
	rosterArea.BackgroundTransparency = 1
	rosterArea.Position = UDim2.fromOffset(24, 262)
	rosterArea.Size = UDim2.fromOffset(672, 128)
	rosterArea.Parent = card

	local redHeader = makeLabel(rosterArea, "RedHeader", 14, 0, 0, 320, 20)
	redHeader.Text = "RED TEAM"
	redHeader.TextColor3 = Color3.fromRGB(255, 141, 114)
	local redBody = makeLabel(rosterArea, "RedList", 13, 0, 22, 320, 104)
	redBody.TextYAlignment = Enum.TextYAlignment.Top

	local blueHeader = makeLabel(rosterArea, "BlueHeader", 14, 352, 0, 320, 20)
	blueHeader.Text = "BLUE TEAM"
	blueHeader.TextColor3 = Color3.fromRGB(112, 210, 255)
	blueHeader.TextXAlignment = Enum.TextXAlignment.Right
	local blueBody = makeLabel(rosterArea, "BlueList", 13, 352, 22, 320, 104)
	blueBody.TextYAlignment = Enum.TextYAlignment.Top
	blueBody.TextXAlignment = Enum.TextXAlignment.Right

	local tipLabel = makeLabel(card, "Tip", 12, 24, 396, 672, 18)
	tipLabel.TextColor3 = Color3.fromRGB(168, 190, 204)

	local statusLabel = makeLabel(card, "Status", 13, 24, 418, 420, 18)
	local barTrack = Instance.new("Frame")
	barTrack.Name = "ProgressTrack"
	barTrack.Position = UDim2.fromOffset(24, 439)
	barTrack.Size = UDim2.fromOffset(672, 7)
	barTrack.BackgroundColor3 = Color3.fromRGB(40, 54, 66)
	barTrack.BorderSizePixel = 0
	barTrack.Parent = card
	local barFill = Instance.new("Frame")
	barFill.Name = "Fill"
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = Color3.fromRGB(122, 214, 186)
	barFill.BorderSizePixel = 0
	barFill.Parent = barTrack

	local lastBuiltMapId = ""
	local function rebuildPreview(mapId: string)
		if lastBuiltMapId == mapId then
			return
		end
		lastBuiltMapId = mapId
		for _, child in previewBox:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local mapDef = MapRegistry.get(mapId)
		if not mapDef then
			return
		end
		previewBox.BackgroundColor3 = hex(mapDef.theme.sky)
		local pw, ph = 672, 168
		local sx, sy = pw / mapDef.width, ph / mapDef.height

		if mapDef.hill then
			for _, side in { "Red", "Blue" } :: { "Red" | "Blue" } do
				local r = mapDef.spawnRooms[side]
				local f = Instance.new("Frame")
				f.BorderSizePixel = 0
				f.BackgroundColor3 = if side == "Red" then Color3.fromRGB(96, 52, 58) else Color3.fromRGB(40, 74, 104)
				f.Position = UDim2.fromOffset(math.round(r.left * sx), math.round(r.top * sy))
				f.Size = UDim2.fromOffset(math.max(2, math.round((r.right - r.left) * sx)), math.max(2, math.round((r.bottom - r.top) * sy)))
				f.Parent = previewBox
			end
			local pt = mapDef.point
			local hillMarker = Instance.new("Frame")
			hillMarker.BorderSizePixel = 0
			hillMarker.BackgroundColor3 = Color3.fromRGB(161, 210, 190)
			hillMarker.BackgroundTransparency = 0.65
			hillMarker.Position = UDim2.fromOffset(math.round(pt.left * sx), math.round(pt.top * sy))
			hillMarker.Size = UDim2.fromOffset(math.max(4, math.round((pt.right - pt.left) * sx)), math.max(4, math.round((pt.bottom - pt.top) * sy)))
			hillMarker.Parent = previewBox
		end

		for _, c in mapDef.colliders do
			local b = c.bounds
			if c.id == "ceiling" or b.right <= 0 or b.left >= mapDef.width then
				continue
			end
			local tile = Instance.new("Frame")
			tile.BorderSizePixel = 0
			tile.Position = UDim2.fromOffset(math.round(b.left * sx), math.round(b.top * sy))
			tile.Size = UDim2.fromOffset(
				math.max(1, math.round((b.right - b.left) * sx)),
				math.max(2, math.round((b.bottom - b.top) * sy))
			)
			if c.kind == "TeamGate" then
				tile.BackgroundColor3 = if c.passTeam == "Red" then Color3.fromRGB(250, 130, 106) else Color3.fromRGB(113, 188, 255)
				tile.BackgroundTransparency = 0.45
			elseif c.kind == "OneWay" then
				tile.BackgroundColor3 = hex(mapDef.theme.ledgeEdge)
			else
				tile.BackgroundColor3 = hex(mapDef.theme.solid)
			end
			tile.Parent = previewBox
		end
	end

	local function formatNames(entries: { LoadingModel.RosterPlayer }): string
		if #entries == 0 then
			return "Waiting for players..."
		end
		local lines: { string } = {}
		for _, e in entries do
			local tag = if e.isBot then "[BOT] " elseif e.isLocal then "> " else ""
			table.insert(lines, tag .. e.displayName)
		end
		return table.concat(lines, "\n")
	end

	local function step(dt: number)
		local view = model.step(dt)
		root.Visible = view.visible
		if not view.visible then
			return
		end
		root.GroupTransparency = 1 - view.alpha
		root.BackgroundColor3 = hex(view.theme.sky)
		mapTitle.Text = string.upper(view.mapTitle)
		modeBadge.Text = view.modeLabel
		roomLabel.Text = view.roomName
		tipLabel.Text = view.tipText
		statusLabel.Text = view.statusText
		barFill.Size = UDim2.fromScale(view.progress, 1)
		redBody.Text = formatNames(view.redRoster)
		blueBody.Text = formatNames(view.blueRoster)
		rebuildPreview(view.mapId)
	end

	return {
		show = function(ctx: LoadingModel.ShowContext)
			model.show(ctx)
			step(0)
		end,
		setProgress = model.setProgress,
		setRoster = model.setRoster,
		completeWithFade = model.completeWithFade,
		hide = function()
			model.hide()
			root.Visible = false
		end,
		step = step,
		isVisible = model.isVisible,
		isBlocking = model.isBlocking,
	}
end

return LoadingScreen
