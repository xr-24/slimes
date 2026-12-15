--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local MapTypes = require("@game/ReplicatedStorage/Shared/Maps/MapTypes")
local LobbyTypes = require("@game/ReplicatedStorage/Shared/Lobby/LobbyTypes")
local MenuTheme = require("./MenuTheme")

export type HostCallbacks = {
	onJoinCurrent: (mapId: string, roomName: string, bannerMsg: string?) -> (),
	onTeleporting: (mapId: string, roomName: string) -> (),
	onBack: () -> (),
}

local HostSetupMenu = {}

function HostSetupMenu.new(parent: Instance, defaultPlayerName: string, callbacks: HostCallbacks)
	local hostModes: { MapTypes.GameMode } = { "KOTH", "TDM", "FFA" }
	local modeIdx = 1
	local maps = MapRegistry.listForMode(hostModes[modeIdx])
	local mapIdx = 1
	local maxPlayersOpts = { 4, 6, 8, 12, 16 }
	local maxIdx = 3 -- 8
	local autofill = 3
	local roundsPerMap = 1
	local useRotation = true
	local isPrivate = false

	local panel = MenuTheme.panel(parent, "HostSetup", UDim2.fromOffset(480, 476), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	panel.ZIndex = 42
	panel.Visible = false

	local title = MenuTheme.label(panel, "Title", "HOST ROOM", 20, UDim2.fromOffset(22, 16), UDim2.fromOffset(240, 26))
	title.TextColor3 = MenuTheme.Accent
	title.ZIndex = 43

	local backBtn = MenuTheme.button(panel, "Back", "BACK", UDim2.fromOffset(378, 16), UDim2.fromOffset(80, 28))
	backBtn.ZIndex = 43
	backBtn.Activated:Connect(function()
		callbacks.onBack()
	end)

	local nameLbl = MenuTheme.label(panel, "NameLbl", "ROOM NAME", 14, UDim2.fromOffset(22, 62), UDim2.fromOffset(150, 26))
	nameLbl.ZIndex = 43
	local nameBox = MenuTheme.inputBox(panel, "RoomName", "Enter room name...", UDim2.fromOffset(180, 60), UDim2.fromOffset(278, 30))
	nameBox.Text = defaultPlayerName .. "'s Arena"
	nameBox.ZIndex = 43

	local function makeStepper(y: number, labelText: string, onStep: (number) -> ()): TextLabel
		local l = MenuTheme.label(panel, labelText .. "Lbl", labelText, 14, UDim2.fromOffset(22, y + 2), UDim2.fromOffset(200, 28))
		l.ZIndex = 43
		local minus = MenuTheme.button(panel, labelText .. "Minus", "-", UDim2.fromOffset(238, y), UDim2.fromOffset(34, 30))
		minus.ZIndex = 43
		local val = MenuTheme.label(panel, labelText .. "Val", "", 14, UDim2.fromOffset(276, y + 2), UDim2.fromOffset(142, 28), Enum.TextXAlignment.Center)
		val.ZIndex = 43
		local plus = MenuTheme.button(panel, labelText .. "Plus", "+", UDim2.fromOffset(424, y), UDim2.fromOffset(34, 30))
		plus.ZIndex = 43
		minus.Activated:Connect(function() onStep(-1) end)
		plus.Activated:Connect(function() onStep(1) end)
		return val
	end

	local modeVal: TextLabel
	local mapVal: TextLabel
	local rotVal: TextLabel
	local maxVal: TextLabel
	local botVal: TextLabel
	local roundVal: TextLabel
	local privVal: TextLabel

	local function refresh()
		local m = maps[mapIdx] or maps[1]
		modeVal.Text = hostModes[modeIdx]
		mapVal.Text = string.upper(m.displayName)
		rotVal.Text = if useRotation then "ON" else "OFF"
		maxVal.Text = tostring(maxPlayersOpts[maxIdx])
		botVal.Text = if autofill == 0 then "OFF" else string.format("%dv%d", autofill, autofill)
		roundVal.Text = tostring(roundsPerMap)
		privVal.Text = if isPrivate then "PRIVATE" else "PUBLIC"
	end

	modeVal = makeStepper(102, "GAME MODE", function(d)
		local prevId = maps[mapIdx] and maps[mapIdx].id or nil
		modeIdx = (modeIdx + d - 1) % #hostModes + 1
		maps = MapRegistry.listForMode(hostModes[modeIdx])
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
	mapVal = makeStepper(142, "STARTING MAP", function(d)
		mapIdx = (mapIdx + d - 1) % #maps + 1
		refresh()
	end)
	rotVal = makeStepper(182, "MAP ROTATION", function(_)
		useRotation = not useRotation
		refresh()
	end)
	maxVal = makeStepper(222, "MAX PLAYERS", function(d)
		maxIdx = math.clamp(maxIdx + d, 1, #maxPlayersOpts)
		refresh()
	end)
	botVal = makeStepper(262, "BOT AUTOFILL", function(d)
		autofill = math.clamp(autofill + d, 0, 5)
		refresh()
	end)
	roundVal = makeStepper(302, "ROUNDS PER MAP", function(d)
		roundsPerMap = math.clamp(roundsPerMap + d, 1, 5)
		refresh()
	end)
	privVal = makeStepper(342, "VISIBILITY", function(_)
		isPrivate = not isPrivate
		refresh()
	end)

	local statusLbl = MenuTheme.label(panel, "Status", "", 13, UDim2.fromOffset(22, 384), UDim2.fromOffset(436, 20))
	statusLbl.TextColor3 = MenuTheme.TextMuted
	statusLbl.ZIndex = 43

	local createBtn = MenuTheme.button(panel, "Create", "CREATE & LAUNCH ROOM", UDim2.fromOffset(22, 414), UDim2.fromOffset(436, 42), MenuTheme.AccentBg)
	createBtn.ZIndex = 43
	createBtn.Activated:Connect(function()
		local folder = ReplicatedStorage:FindFirstChild(Packets.RemoteFolder)
		local remote = if folder then folder:FindFirstChild(Packets.LobbyRemote) else nil
		if not remote or not remote:IsA("RemoteFunction") then
			statusLbl.Text = "Lobby service unavailable."
			return
		end
		local selectedMap = maps[mapIdx] or maps[1]
		local cfg: LobbyTypes.HostRoomConfig = {
			roomName = nameBox.Text,
			mapId = selectedMap.id,
			mode = hostModes[modeIdx],
			useRotation = useRotation,
			maxPlayers = maxPlayersOpts[maxIdx],
			autofillBots = autofill,
			isPrivate = isPrivate,
			roundsPerMap = roundsPerMap,
		}
		statusLbl.Text = "Reserving room..."
		task.spawn(function()
			local ok, res = pcall(function()
				return remote:InvokeServer("HostRoom", cfg)
			end)
			if not ok or type(res) ~= "table" then
				statusLbl.Text = "Failed to host room."
				return
			end
			local tbl = res :: { [string]: unknown }
			local act = tbl.action
			local mapId = if type(tbl.mapId) == "string" then tbl.mapId else cfg.mapId
			local roomName = if type(tbl.roomName) == "string" then tbl.roomName else cfg.roomName
			local code = if type(tbl.joinCode) == "string" then tbl.joinCode else ""
			if act == "Teleporting" then
				callbacks.onTeleporting(mapId, roomName)
			elseif act == "JoinCurrent" then
				local banner = if code ~= "" then ("HOSTED: " .. roomName .. "  |  CODE: " .. code) else nil
				callbacks.onJoinCurrent(mapId, roomName, banner)
			else
				statusLbl.Text = tostring(tbl.message or "Could not create room.")
			end
		end)
	end)

	refresh()

	return {
		setVisible = function(v: boolean)
			panel.Visible = v
			if v then
				refresh()
			end
		end,
	}
end

return HostSetupMenu
