--!strict

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

ReplicatedFirst:RemoveDefaultLoadingScreen()

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local gui = Instance.new("ScreenGui")
gui.Name = "RelicArenaBootLoading"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.DisplayOrder = 200
gui.Parent = playerGui

local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(14, 22, 29)
backdrop.BorderSizePixel = 0
backdrop.Parent = gui

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.AnchorPoint = Vector2.new(0.5, 0.5)
title.Position = UDim2.fromScale(0.5, 0.46)
title.Size = UDim2.fromOffset(520, 40)
title.Font = Enum.Font.Code
title.TextSize = 28
title.TextColor3 = Color3.fromRGB(232, 240, 246)
title.Text = "RELIC ARENA"
title.Parent = backdrop

local subtitle = Instance.new("TextLabel")
subtitle.BackgroundTransparency = 1
subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
subtitle.Position = UDim2.fromScale(0.5, 0.52)
subtitle.Size = UDim2.fromOffset(520, 24)
subtitle.Font = Enum.Font.Code
subtitle.TextSize = 15
subtitle.TextColor3 = Color3.fromRGB(154, 184, 198)
subtitle.Text = "Initializing Arena..."
subtitle.Parent = backdrop

local ok, teleportData = pcall(function()
	return TeleportService:GetLocalPlayerTeleportData()
end)
if ok and type(teleportData) == "table" then
	local roomName = (teleportData :: { [string]: unknown }).roomName
	if type(roomName) == "string" and roomName ~= "" then
		subtitle.Text = "Joining " .. roomName .. "..."
	end
end

local started = os.clock()
while ReplicatedStorage:GetAttribute("RelicArenaClientReady") ~= true and os.clock() - started < 8 do
	task.wait(0.05)
end
gui:Destroy()
