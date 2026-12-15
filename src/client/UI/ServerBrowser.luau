--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local LobbyTypes = require("@game/ReplicatedStorage/Shared/Lobby/LobbyTypes")
local QuickJoinSelector = require("@game/ReplicatedStorage/Shared/Lobby/QuickJoinSelector")
local MenuTheme = require("./MenuTheme")

export type BrowserCallbacks = {
	onJoinCurrent: (mapId: string, roomName: string) -> (),
	onTeleporting: (mapId: string, roomName: string) -> (),
	onBack: () -> (),
}

local ServerBrowser = {}

function ServerBrowser.new(parent: Instance, callbacks: BrowserCallbacks)
	local entries: { LobbyTypes.ServerEntry } = {}
	local hidePrivate = false
	local statusMsg = ""

	local panel = MenuTheme.panel(parent, "ServerBrowser", UDim2.fromOffset(720, 470), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	panel.ZIndex = 42
	panel.Visible = false

	local title = MenuTheme.label(panel, "Title", "SERVER BROWSER", 20, UDim2.fromOffset(22, 16), UDim2.fromOffset(300, 26))
	title.TextColor3 = MenuTheme.Accent
	title.ZIndex = 43

	local backBtn = MenuTheme.button(panel, "Back", "BACK", UDim2.fromOffset(618, 16), UDim2.fromOffset(80, 28))
	backBtn.ZIndex = 43
	backBtn.Activated:Connect(function()
		callbacks.onBack()
	end)

	local searchBox = MenuTheme.inputBox(panel, "Search", "Filter by room or map...", UDim2.fromOffset(22, 54), UDim2.fromOffset(240, 30))
	searchBox.ZIndex = 43

	local privBtn = MenuTheme.button(panel, "HidePrivate", "SHOW PRIVATE", UDim2.fromOffset(272, 54), UDim2.fromOffset(132, 30))
	privBtn.ZIndex = 43

	local codeBox = MenuTheme.inputBox(panel, "JoinCode", "JOIN CODE", UDim2.fromOffset(416, 54), UDim2.fromOffset(104, 30))
	codeBox.ZIndex = 43
	local codeBtn = MenuTheme.button(panel, "JoinByCode", "CODE", UDim2.fromOffset(526, 54), UDim2.fromOffset(66, 30))
	codeBtn.ZIndex = 43

	local refreshBtn = MenuTheme.button(panel, "Refresh", "REFRESH", UDim2.fromOffset(602, 54), UDim2.fromOffset(96, 30))
	refreshBtn.ZIndex = 43

	local colHdr = MenuTheme.label(panel, "Columns", "ROOM NAME                      MAP                PLAYERS       JOIN", 12, UDim2.fromOffset(28, 94), UDim2.fromOffset(664, 18))
	colHdr.TextColor3 = MenuTheme.TextMuted
	colHdr.ZIndex = 43

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Rows"
	scroll.Position = UDim2.fromOffset(22, 114)
	scroll.Size = UDim2.fromOffset(676, 284)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.ScrollBarThickness = 6
	scroll.BackgroundColor3 = MenuTheme.BgDark
	scroll.BorderSizePixel = 0
	scroll.ZIndex = 43
	scroll.Parent = panel

	local statusLbl = MenuTheme.label(panel, "Status", "", 13, UDim2.fromOffset(22, 416), UDim2.fromOffset(470, 28))
	statusLbl.TextColor3 = MenuTheme.TextMuted
	statusLbl.ZIndex = 43

	local quickBtn = MenuTheme.button(panel, "QuickJoin", "QUICK JOIN", UDim2.fromOffset(518, 412), UDim2.fromOffset(180, 36), MenuTheme.AccentBg)
	quickBtn.ZIndex = 43

	local function getLobbyRemote(): RemoteFunction?
		local folder = ReplicatedStorage:FindFirstChild(Packets.RemoteFolder)
		if not folder then
			return nil
		end
		local r = folder:FindFirstChild(Packets.LobbyRemote)
		if r and r:IsA("RemoteFunction") then
			return r
		end
		return nil
	end

	local function handleJoinResponse(res: unknown): (boolean, string?)
		if type(res) ~= "table" then
			statusLbl.Text = "Server unavailable."
			return false, "Server unavailable."
		end
		local tbl = res :: { [string]: unknown }
		local act = tbl.action
		local mapId = if type(tbl.mapId) == "string" then tbl.mapId else MapRegistry.DefaultKothId
		local roomName = if type(tbl.roomName) == "string" then tbl.roomName else "Slime Arena"
		if act == "JoinCurrent" then
			callbacks.onJoinCurrent(mapId, roomName)
			return true, nil
		elseif act == "Teleporting" then
			callbacks.onTeleporting(mapId, roomName)
			return true, nil
		elseif act == "Error" then
			local errText = tostring(tbl.message or "Failed to join.")
			statusLbl.Text = errText
			return false, errText
		end
		return false, "Unexpected response."
	end

	local function renderRows()
		for _, child in scroll:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local filtered = QuickJoinSelector.filterAndSort(entries, {
			query = searchBox.Text,
			hidePrivate = hidePrivate,
		})
		scroll.CanvasSize = UDim2.fromOffset(0, #filtered * 40)
		if #filtered == 0 then
			statusLbl.Text = if statusMsg ~= "" then statusMsg else "No matching servers."
			return
		end
		statusLbl.Text = statusMsg
		for i, entry in filtered do
			local row = Instance.new("Frame")
			row.Name = "Server_" .. tostring(i)
			row.Position = UDim2.fromOffset(6, (i - 1) * 40 + 4)
			row.Size = UDim2.fromOffset(656, 34)
			row.BackgroundColor3 = if entry.isCurrentServer then Color3.fromRGB(26, 46, 52) else MenuTheme.Bg
			row.BorderSizePixel = 0
			row.ZIndex = 44
			row.Parent = scroll

			local tag = if entry.isCurrentServer then "[HERE] " elseif entry.isPrivate then "[PRIV] " else ""
			local roomText = string.sub(tag .. entry.roomName, 1, 28)
			local mapText = string.sub(MapRegistry.formatDisplayName(entry.mapId), 1, 16)
			local popText = string.format("%d (+%d) / %d", entry.humanCount, entry.botCount, entry.maxPlayers)

			local nameL = MenuTheme.label(row, "Name", roomText, 13, UDim2.fromOffset(8, 7), UDim2.fromOffset(230, 20))
			nameL.ZIndex = 45
			local mapL = MenuTheme.label(row, "Map", mapText, 13, UDim2.fromOffset(244, 7), UDim2.fromOffset(146, 20))
			mapL.TextColor3 = MenuTheme.TextMuted
			mapL.ZIndex = 45
			local popL = MenuTheme.label(row, "Pop", popText, 13, UDim2.fromOffset(396, 7), UDim2.fromOffset(130, 20))
			popL.ZIndex = 45

			local joinBtn = MenuTheme.button(row, "Join", "JOIN", UDim2.fromOffset(546, 3), UDim2.fromOffset(102, 28), MenuTheme.AccentBg)
			joinBtn.ZIndex = 45
			local serverId = entry.serverId
			joinBtn.Activated:Connect(function()
				local r = getLobbyRemote()
				if not r then
					statusLbl.Text = "Lobby service offline."
					return
				end
				statusLbl.Text = "Joining " .. entry.roomName .. "..."
				task.spawn(function()
					local ok, res = pcall(function()
						return r:InvokeServer("JoinServer", serverId)
					end)
					if ok then
						handleJoinResponse(res)
					else
						statusLbl.Text = "Join failed."
					end
				end)
			end)
		end
	end

	local function refresh()
		local r = getLobbyRemote()
		if not r then
			entries = {}
			statusMsg = "Lobby service unavailable in offline Practice build."
			renderRows()
			return
		end
		statusLbl.Text = "Refreshing servers..."
		task.spawn(function()
			local ok, res = pcall(function()
				return r:InvokeServer("ListServers")
			end)
			if ok and type(res) == "table" then
				local tbl = res :: { [string]: unknown }
				entries = if type(tbl.entries) == "table" then tbl.entries :: { LobbyTypes.ServerEntry } else {}
				local code = if type(tbl.currentJoinCode) == "string" then tbl.currentJoinCode else ""
				statusMsg = string.format("%d server(s)  |  Current Code: %s", #entries, code)
			else
				entries = {}
				statusMsg = "Failed to query servers."
			end
			renderRows()
		end)
	end

	searchBox:GetPropertyChangedSignal("Text"):Connect(renderRows)
	privBtn.Activated:Connect(function()
		hidePrivate = not hidePrivate
		privBtn.Text = if hidePrivate then "PUBLIC ONLY" else "SHOW PRIVATE"
		renderRows()
	end)
	refreshBtn.Activated:Connect(refresh)
	codeBtn.Activated:Connect(function()
		local r = getLobbyRemote()
		if not r then
			return
		end
		local code = QuickJoinSelector.normalizeJoinCode(codeBox.Text)
		if code == "" then
			statusLbl.Text = "Enter a join code."
			return
		end
		statusLbl.Text = "Looking up " .. code .. "..."
		task.spawn(function()
			local ok, res = pcall(function()
				return r:InvokeServer("JoinByCode", code)
			end)
			if ok then
				handleJoinResponse(res)
			else
				statusLbl.Text = "Code lookup failed."
			end
		end)
	end)
	quickBtn.Activated:Connect(function()
		local r = getLobbyRemote()
		if not r then
			statusLbl.Text = "Lobby service unavailable."
			return
		end
		statusLbl.Text = "Finding best server..."
		task.spawn(function()
			local ok, res = pcall(function()
				return r:InvokeServer("QuickJoin")
			end)
			if ok then
				handleJoinResponse(res)
			else
				statusLbl.Text = "Quick Join failed."
			end
		end)
	end)

	return {
		setVisible = function(v: boolean)
			panel.Visible = v
			if v then
				refresh()
			end
		end,
		quickJoin = function(): (boolean, string?)
			local r = getLobbyRemote()
			if not r then
				return false, "Lobby service unavailable."
			end
			local ok, res = pcall(function()
				return r:InvokeServer("QuickJoin")
			end)
			if ok then
				return handleJoinResponse(res)
			end
			return false, "Quick Join failed."
		end,
	}
end

return ServerBrowser
