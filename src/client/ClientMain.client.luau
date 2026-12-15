--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Config = require("@game/ReplicatedStorage/Shared/Config/SimulationConfig")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local ClockSync = require("@game/ReplicatedStorage/Shared/Net/ClockSync")
local MapRegistry = require("@game/ReplicatedStorage/Shared/Maps/MapRegistry")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local Settings = require("@game/ReplicatedStorage/Shared/Config/Settings")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local ArenaMovement = require("@game/ReplicatedStorage/Shared/Sim/ArenaMovement")
local Hill = require("@game/ReplicatedStorage/Shared/Sim/HillMatch")
local CoreSlots = require("@game/ReplicatedStorage/Shared/Sim/CoreSlots")
local HillRaster = require("@game/ReplicatedStorage/Shared/Slimes/HillRaster")
local UiState = require("@game/ReplicatedStorage/Shared/UI/UiState")
local LoadingModel = require("@game/ReplicatedStorage/Shared/UI/LoadingScreenModel")

local Camera2D = require("./Camera2D")
local ClientSessionController = require("./ClientSessionController")
local CombatRenderer = require("./CombatRenderer")
local HudController = require("./HudController")
local InputCollector = require("./InputCollector")
local PredictionController = require("./PredictionController")
local ProceduralElementalRenderer = require("./ProceduralElementalRenderer")
local RemoteInterpolator = require("./RemoteInterpolator")
local WorldRenderer = require("./WorldRenderer2D")
local WorldCanvas = require("./WorldCanvas")
local GooRenderer = require("./GooRenderer")
local MapLightingRenderer = require("./MapLightingRenderer")
local MapWeatherRenderer = require("./MapWeatherRenderer")

local LoadingScreen = require("./UI/LoadingScreen")
local MainMenu = require("./UI/MainMenu")
local ServerBrowser = require("./UI/ServerBrowser")
local HostSetupMenu = require("./UI/HostSetupMenu")
local PracticeSetupMenu = require("./UI/PracticeSetupMenu")
local OptionsMenu = require("./UI/OptionsMenu")
local ControlsMenu = require("./UI/ControlsMenu")
local PauseMenu = require("./UI/PauseMenu")

StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Chat, false)
StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)

local isPracticePlace = ReplicatedStorage:FindFirstChild("Practice") ~= nil
Arena.load(if isPracticePlace then MapRegistry.DefaultPracticeId else MapRegistry.DefaultKothId)

local localPlayer = Players.LocalPlayer
local playerDisplayName = localPlayer.DisplayName or localPlayer.Name

local gui = Instance.new("ScreenGui")
gui.Name = "RelicArena"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.None
gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
local PixelUI = require("./UI/PixelUI")
PixelUI.install(gui)
gui.Parent = localPlayer:WaitForChild("PlayerGui")

local viewport = Instance.new("Frame")
viewport.Name = "Viewport"
viewport.Size = UDim2.fromScale(1, 1)
viewport.BackgroundColor3 = Color3.fromRGB(24, 40, 48)
viewport.BorderSizePixel = 0
viewport.ClipsDescendants = true
viewport.ZIndex = -20
viewport.Parent = gui

local markers = require("./SlimeMarkers").new(viewport,localPlayer.UserId)
local world = WorldRenderer.new(viewport)
local bodies = WorldCanvas.new(world.scene)
local gooChunks = GooRenderer.new()
local body = ProceduralElementalRenderer.new(world.scene)
local visuals = CombatRenderer.new(world.scene)
local mapWeather = MapWeatherRenderer.new(viewport)
local mapLighting = MapLightingRenderer.new(viewport, world.scene)
local hud = HudController.new(viewport)
local vignette = require("./DamageVignette")(viewport)

local hitbox = Instance.new("Frame")
hitbox.Name = "PlayerBounds"
hitbox.BackgroundTransparency = 1
hitbox.ZIndex = 8
hitbox.Visible = false
hitbox.Parent = world.scene
local wire = Instance.new("UIStroke")
wire.Thickness = 1
wire.Color = Color3.fromRGB(189, 250, 194)
wire.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
wire.Parent = hitbox

local aimDot = Instance.new("Frame")
aimDot.Name = "AimDirection"
aimDot.BorderSizePixel = 0
aimDot.BackgroundColor3 = Color3.fromRGB(226, 238, 229)
aimDot.ZIndex = 8
aimDot.Parent = world.scene

type Renderer = typeof(ProceduralElementalRenderer.new(world.scene))
type Remote = {
	track: RemoteInterpolator.Track,
	mount: Frame?,
	renderer: Renderer?,
}
type Draw = { renderer: Renderer, frame: ProceduralElementalRenderer.DrawFrame }
local EMPTY_EMITTERS: { MapLightingRenderer.EmitterPoint } = {}
table.freeze(EMPTY_EMITTERS)

local function reabsorbOf(snapshot: Packets.PlayerSnapshot): ProceduralElementalRenderer.Reabsorb?
	if snapshot.reabsorbTicks <= 0 then
		return nil
	end
	return {
		ticks = snapshot.reabsorbTicks,
		sequence = snapshot.reabsorbSequence,
		dx = snapshot.reabsorbDx,
		dy = snapshot.reabsorbDy,
		tier = snapshot.reabsorbTier,
	}
end

local currentSettings = Settings.defaults()
local uiState = UiState.new()
local loadingScreen = LoadingScreen.new(gui)
local prediction = PredictionController.new()
local clockSync = ClockSync.new()
local remotes: { [number]: Remote } = {}
local rosterNames: { [number]: Packets.RosterEntry } = {}
local falls, serverTick = 0, 0
local localReabsorb: ProceduralElementalRenderer.Reabsorb? = nil
local applyKeyBindings: ((Settings.ControlsConfig) -> ())? = nil
local beginKeyRebind: (((string) -> ()) -> ())? = nil
local cancelKeyRebind: (() -> ())? = nil
local match: Hill.View? = nil
local member: Hill.Member? = nil
local coreSlots: {Relics.FormId} = {}
local slotRound, slotRevision = -1, -1
local latestVoteActive = false
local currentMapRevision = Arena.revision
local isSpectating = false
local spectateTargetId: number? = nil
local smoothCamPos: Vector2? = nil
local shakeMag = 0
local prevPlayerHp: number? = nil
local damageEpoch = -1
local pendingBanner: string? = nil

local function clearRemotes()
	for _, remote in remotes do
		if remote.mount then
			remote.mount:Destroy()
		end
	end
	table.clear(remotes)
end

local function resetSessionVisuals()
	markers.clear()
	visuals.clear()
	bodies.clear()
	body.setVisible(false)
	gooChunks.clear()
	mapLighting.clear()
	mapWeather.clear()
	clearRemotes()
	spectateTargetId = nil
	smoothCamPos = nil
	shakeMag = 0
	prevPlayerHp = nil
	damageEpoch = -1
	vignette.reset()
end

local function getSpectateTargetName(targetId: number?): string
	if not targetId then
		return "ARENA"
	end
	local info = rosterNames[targetId]
	if info then
		return if info.isBot then ("[BOT] " .. info.name) else info.name
	end
	local plr = Players:GetPlayerByUserId(targetId)
	if plr then
		return plr.DisplayName or plr.Name
	end
	local remote = remotes[targetId]
	if remote and #remote.track > 0 then
		local snap = remote.track[#remote.track].player
		return if snap.bot then ("[BOT] " .. tostring(targetId)) else tostring(targetId)
	end
	return "PLAYER " .. tostring(targetId)
end

local function cycleSpectateTarget(stepDir: number)
	local ids: { number } = {}
	for id, remote in remotes do
		if #remote.track > 0 then
			local latest = remote.track[#remote.track].player
			if latest.kind == "Player" and not latest.spectator then
				table.insert(ids, id)
			end
		end
	end
	table.sort(ids)
	if #ids == 0 then
		spectateTargetId = nil
		smoothCamPos = nil
		hud.setSpectating(true, "ARENA")
		return
	end
	local currentIdx = 0
	if spectateTargetId then
		local found = table.find(ids, spectateTargetId)
		if found then
			currentIdx = found
		end
	end
	local nextIdx = (currentIdx + stepDir) % (#ids + 1)
	spectateTargetId = if nextIdx == 0 then nil else ids[nextIdx]
	smoothCamPos = nil
	hud.setSpectating(true, getSpectateTargetName(spectateTargetId))
end

local function buildLoadingRosters(playersList: { Packets.PlayerSnapshot }): ({ LoadingModel.RosterPlayer }, { LoadingModel.RosterPlayer })
	local red: { LoadingModel.RosterPlayer } = {}
	local blue: { LoadingModel.RosterPlayer } = {}
	for _, p in playersList do
		if not p.spectator then
			local info = rosterNames[p.userId]
			local item: LoadingModel.RosterPlayer = {
				displayName = if info then info.name else tostring(p.userId),
				isLocal = p.userId == localPlayer.UserId,
				isBot = p.bot == true,
			}
			if p.state.team == "Red" then
				table.insert(red, item)
			else
				table.insert(blue, item)
			end
		end
	end
	return red, blue
end

local session: typeof(ClientSessionController.new((nil :: any) :: ClientSessionController.SessionCallbacks))
local syncUiVisibility: () -> ()

session = ClientSessionController.new({
	onSnapshot = function(frame)
		ClockSync.observeSnapshot(clockSync, Workspace:GetServerTimeNow(), frame.time)
		serverTick = frame.tick
		match = frame.hill
		latestVoteActive = frame.meta ~= nil and frame.meta.voteActive

		if frame.meta then
			local meta = frame.meta
			local mapDef = MapRegistry.byCode(meta.mapCode)
			local isLocalPractice = session.kind() == "Practice"
			local needsArenaLoad = mapDef ~= nil and (mapDef.id ~= Arena.id or meta.mode ~= Arena.mode)
			local revChanged = if isLocalPractice then false else (meta.mapRevision ~= currentMapRevision)
			if mapDef and (needsArenaLoad or revChanged) then
				if needsArenaLoad then
					Arena.load(mapDef.id, meta.mode)
				end
				currentMapRevision = if isLocalPractice then Arena.revision else meta.mapRevision
				world.rebuild()
				prediction.reset()
				ClockSync.reset(clockSync)
				ClockSync.observeSnapshot(clockSync, Workspace:GetServerTimeNow(), frame.time)
				resetSessionVisuals()
				hud.resetSession(Arena.mode ~= "Practice")
			elseif isLocalPractice and Arena.revision ~= currentMapRevision then
				currentMapRevision = Arena.revision
				world.rebuild()
				prediction.reset()
				resetSessionVisuals()
				hud.resetSession(Arena.mode ~= "Practice")
			end
		end

		if loadingScreen.isBlocking() then
			local red, blue = buildLoadingRosters(frame.players)
			loadingScreen.setRoster(red, blue)
			loadingScreen.completeWithFade()
			if pendingBanner then
				hud.showBanner(pendingBanner, 5)
				pendingBanner = nil
			end
		end

		visuals.push(frame)
		gooChunks.push(frame.time, frame.goo)
		local seen: { [number]: boolean } = {}
		for _, snapshot in frame.players do
			local id = snapshot.userId
			if id == localPlayer.UserId then
				isSpectating = snapshot.spectator == true
				local v = frame.hill
				local rev = if frame.meta then frame.meta.mapRevision else nil
				prediction.accept(snapshot, frame.players, v ~= nil and not Hill.active(v), rev)
				member = snapshot.member
				local round = if v then v.round else 0
				if slotRound ~= round or slotRevision ~= (rev or -1) then
					table.clear(coreSlots)
					slotRound, slotRevision = round, rev or -1
				end
				CoreSlots.update(coreSlots,member)
				hud.updateMatch(frame, snapshot, uiState.canShowScoreboard())
				if isSpectating then
					local targetId = spectateTargetId
					if targetId and not remotes[targetId] then
						spectateTargetId = nil
					end
					hud.setSpectating(true, getSpectateTargetName(spectateTargetId))
				else
					spectateTargetId = nil
					hud.setSpectating(false, nil)
				end
				falls = snapshot.falls
				localReabsorb = reabsorbOf(snapshot)
			elseif not snapshot.spectator then
				seen[id] = true
				local remote = remotes[id]
				if not remote then
					local created: Remote = { track = {} }
					remotes[id] = created
					remote = created
				end
				RemoteInterpolator.push(remote.track, frame.time, snapshot)
			end
		end
		for id, remote in remotes do
			if not seen[id] then
				if remote.mount then
					remote.mount:Destroy()
				end
				remotes[id] = nil
			end
		end
	end,
	onControl = function(msg)
		if msg.kind == "Roster" then
			table.clear(rosterNames)
			for _, e in msg.entries do
				rosterNames[e.userId] = e
			end
			hud.setRoster(msg.entries)
		elseif msg.kind == "KillFeed" then
			if currentSettings.gameplay.showKillFeed then
				hud.pushKillFeed(msg.event)
			end
		elseif msg.kind == "Banner" then
			hud.showBanner(msg.text)
		elseif msg.kind == "MapChange" then
			if uiState.sessionMode() ~= "Menu" then
				loadingScreen.show({
					mapId = msg.mapId,
					roomName = if uiState.sessionMode() == "Practice" then "Practice" else "Live Match",
					statusText = "Switching to " .. msg.displayName .. "...",
					progress = 0.45,
				})
				uiState.setLoadingBlocking(true)
			end
		end
	end,
})

local pauseMenu: typeof(PauseMenu.new(gui, (nil :: any)))

local function applySettings(updated: Settings.SettingsData)
	currentSettings = Settings.sanitize(updated)
	prediction.setEnabled(currentSettings.gameplay.enablePrediction)
	if applyKeyBindings then
		applyKeyBindings(currentSettings.controls)
	end
	hud.applySettings(currentSettings)
	visuals.setVolume(currentSettings.audio.masterVolume * currentSettings.audio.sfxVolume)
	if pauseMenu then
		pauseMenu.updateLabels(currentSettings.controls, isSpectating)
	end
end

local function saveSettings(updated: Settings.SettingsData)
	applySettings(updated)
	task.spawn(function()
		local folder = ReplicatedStorage:FindFirstChild(Packets.RemoteFolder)
		local remote = if folder then folder:FindFirstChild(Packets.SettingsRemote) else nil
		if remote and remote:IsA("RemoteFunction") then
			pcall(function()
				remote:InvokeServer("Save", currentSettings)
			end)
		end
	end)
end

local function enterOnline(mapId: string, roomName: string, bannerMsg: string?)
	pendingBanner = bannerMsg
	loadingScreen.show({
		mapId = mapId,
		roomName = roomName,
		statusText = "Joining " .. roomName .. "...",
		progress = 0.25,
	})
	uiState.setSessionMode("Online")
	uiState.setLoadingBlocking(true)
	prediction.reset()
	ClockSync.reset(clockSync)
	resetSessionVisuals()
	isSpectating = false
	match = nil
	member = nil
	hud.resetSession(Arena.hill)
	syncUiVisibility()
	session.joinOnline()
end

local function enterPractice(cfg: PracticeSetupMenu.PracticeLaunchConfig)
	loadingScreen.show({
		mapId = cfg.mapId,
		roomName = "Local Practice",
		statusText = "Starting Practice...",
		progress = 0.35,
	})
	uiState.setSessionMode("Practice")
	uiState.setLoadingBlocking(true)
	prediction.reset()
	ClockSync.reset(clockSync)
	resetSessionVisuals()
	isSpectating = false
	match = nil
	member = nil
	Arena.load(cfg.mapId, cfg.mode)
	currentMapRevision = Arena.revision
	world.rebuild()
	hud.resetSession(Arena.mode ~= "Practice")
	syncUiVisibility()
	session.startPractice({
		mapId = cfg.mapId,
		mode = cfg.mode,
		friendlyBots = cfg.friendlyBots,
		enemyBots = cfg.enemyBots,
		enableDummies = cfg.enableDummies,
		team = cfg.team,
	})
end

local function returnToMainMenu()
	session.disconnect()
	prediction.reset()
	ClockSync.reset(clockSync)
	resetSessionVisuals()
	isSpectating = false
	match = nil
	member = nil
	latestVoteActive = false
	Arena.load(MapRegistry.DefaultKothId)
	currentMapRevision = Arena.revision
	world.rebuild()
	hud.resetSession(Arena.hill)
	uiState.setSessionMode("Menu")
	uiState.setLoadingBlocking(false)
	loadingScreen.hide()
	syncUiVisibility()
end

local mainMenu: typeof(MainMenu.new(gui, playerDisplayName, (nil :: any)))
local serverBrowser: typeof(ServerBrowser.new(gui, (nil :: any)))
local hostSetup: typeof(HostSetupMenu.new(gui, playerDisplayName, (nil :: any)))
local practiceSetup: typeof(PracticeSetupMenu.new(gui, (nil :: any), (nil :: any)))
local optionsMenu: typeof(OptionsMenu.new(gui, currentSettings, (nil :: any), (nil :: any)))
local controlsMenu: typeof(ControlsMenu.new(gui, currentSettings, (nil :: any), (nil :: any), (nil :: any)))
syncUiVisibility = function()
	local sMode = uiState.sessionMode()
	local mOv = uiState.mainOverlay()
	local gOv = uiState.gameplayOverlay()
	local inMenu = sMode == "Menu"

	mainMenu.setVisible(inMenu and mOv == "None")
	if inMenu and mOv == "None" then
		mainMenu.setStatus("PLAYER: " .. playerDisplayName)
	end
	serverBrowser.setVisible(inMenu and mOv == "ServerBrowser")
	hostSetup.setVisible(inMenu and mOv == "HostSetup")
	practiceSetup.setVisible((inMenu and mOv == "PracticeSetup") or (not inMenu and gOv == "PracticeSetup"))
	optionsMenu.setVisible((inMenu and mOv == "Options") or (not inMenu and gOv == "Options"), currentSettings)
	controlsMenu.setVisible((inMenu and mOv == "Controls") or (not inMenu and gOv == "Controls"), currentSettings)
	pauseMenu.setVisible(not inMenu and gOv == "Pause", sMode == "Practice")
	pauseMenu.updateLabels(currentSettings.controls, isSpectating)
	hud.setScoreboardAllowed(uiState.canShowScoreboard())
	hud.setGameplayVisible(not inMenu)
end

mainMenu = MainMenu.new(gui, playerDisplayName, {
	onQuickplay = function()
		mainMenu.setStatus("Finding best server...")
		task.spawn(function()
			local okJoin, errMsg = serverBrowser.quickJoin()
			if not okJoin then
				if errMsg == "Lobby service unavailable." then
					enterOnline(MapRegistry.DefaultKothId, "Local Arena")
				elseif errMsg then
					mainMenu.setStatus(errMsg)
				end
			end
		end)
	end,
	onServers = function()
		uiState.openMainOverlay("ServerBrowser")
		syncUiVisibility()
	end,
	onHost = function()
		uiState.openMainOverlay("HostSetup")
		syncUiVisibility()
	end,
	onPractice = function()
		uiState.openMainOverlay("PracticeSetup")
		syncUiVisibility()
	end,
	onOptions = function()
		uiState.openMainOverlay("Options")
		syncUiVisibility()
	end,
	onControls = function()
		uiState.openMainOverlay("Controls")
		syncUiVisibility()
	end,
})

serverBrowser = ServerBrowser.new(gui, {
	onJoinCurrent = function(mapId, roomName)
		enterOnline(mapId, roomName)
	end,
	onTeleporting = function(mapId, roomName)
		loadingScreen.show({
			mapId = mapId,
			roomName = roomName,
			statusText = "Teleporting to " .. roomName .. "...",
			progress = 0.5,
		})
		uiState.setLoadingBlocking(true)
	end,
	onBack = function()
		uiState.openMainOverlay("None")
		syncUiVisibility()
	end,
})

hostSetup = HostSetupMenu.new(gui, playerDisplayName, {
	onJoinCurrent = function(mapId, roomName, bannerMsg)
		enterOnline(mapId, roomName, bannerMsg)
	end,
	onTeleporting = function(mapId, roomName)
		loadingScreen.show({
			mapId = mapId,
			roomName = roomName,
			statusText = "Launching " .. roomName .. "...",
			progress = 0.5,
		})
		uiState.setLoadingBlocking(true)
	end,
	onBack = function()
		uiState.openMainOverlay("None")
		syncUiVisibility()
	end,
})

practiceSetup = PracticeSetupMenu.new(gui, function(cfg)
	enterPractice(cfg)
end, function()
	if uiState.sessionMode() == "Menu" then
		uiState.openMainOverlay("None")
	else
		uiState.openGameplayOverlay("Pause")
	end
	syncUiVisibility()
end)

optionsMenu = OptionsMenu.new(gui, currentSettings, saveSettings, function()
	if uiState.sessionMode() == "Menu" then
		uiState.openMainOverlay("None")
	else
		uiState.openGameplayOverlay("Pause")
	end
	syncUiVisibility()
end)

controlsMenu = ControlsMenu.new(gui, currentSettings, function(cb)
	if beginKeyRebind then
		beginKeyRebind(cb)
	else
		cb("")
	end
end, saveSettings, function()
	if uiState.sessionMode() == "Menu" then
		uiState.openMainOverlay("None")
	else
		uiState.openGameplayOverlay("Pause")
	end
	syncUiVisibility()
end, function()
	if cancelKeyRebind then
		cancelKeyRebind()
	end
end)

pauseMenu = PauseMenu.new(gui, {
	onResume = function()
		uiState.openGameplayOverlay("None")
		syncUiVisibility()
	end,
	onChangeCore = function()
		uiState.openGameplayOverlay("None")
		local p = prediction.state()
		if p and not p.devolved then
			hud.toggleSelector()
			uiState.setCoreSelectOpen(hud.isSelecting())
		end
		syncUiVisibility()
	end,
	onSwitchTeam = function()
		uiState.openGameplayOverlay("None")
		session.sendAction("Team", prediction.epoch())
		syncUiVisibility()
	end,
	onSpectate = function()
		uiState.openGameplayOverlay("None")
		session.sendAction("Spectate", prediction.epoch())
		syncUiVisibility()
	end,
	onRtv = function()
		uiState.openGameplayOverlay("None")
		session.sendAction("RTV", prediction.epoch())
		syncUiVisibility()
	end,
	onPracticeSetup = function()
		uiState.openGameplayOverlay("PracticeSetup")
		syncUiVisibility()
	end,
	onOptions = function()
		uiState.openGameplayOverlay("Options")
		syncUiVisibility()
	end,
	onControls = function()
		uiState.openGameplayOverlay("Controls")
		syncUiVisibility()
	end,
	onMainMenu = returnToMainMenu,
})

hud.connectMenuButton(function()
	uiState.handlePauseKey()
	syncUiVisibility()
end)

hud.connectVote(function(choice)
	session.sendAction("Vote" .. tostring(choice), prediction.epoch())
end)

local debugVisible = false
local function canSelect(state: PlayerState.State): boolean
	local v, m = match, member
	local inMatch = Arena.mode == "KOTH" or Arena.mode == "TDM" or Arena.mode == "FFA"
	local ffaPick = Arena.mode == "FFA"
	return not isSpectating
		and not state.devolved
		and (not v or v.phase ~= "Victory")
		and (not inMatch or ArenaMovement.sheltered(state) or ffaPick or (m ~= nil and m.prime > 0))
end

local function selectRelic(form: Relics.FormId)
	local m = member
	local inMatch = Arena.mode == "KOTH" or Arena.mode == "TDM" or Arena.mode == "FFA"
	if inMatch and m and (form == "Base" or (m.prime <= 0 and not Hill.owns(m.mask, form))) then
		return
	end
	local player = prediction.state()
	if player and canSelect(player) then
		hud.closeSelector()
		uiState.setCoreSelectOpen(false)
		session.sendAction("Select" .. form, prediction.epoch())
	end
end

local sampleInput, applyFn, rebindFn, cancelRebindFn = InputCollector.connect(function(action)
	if action == "Pause" then
		uiState.handlePauseKey()
		if not uiState.isCoreSelectOpen() then
			hud.closeSelector()
		end
		syncUiVisibility()
		return
	elseif action == "Debug" then
		debugVisible = not debugVisible
		return
	end

	if uiState.sessionMode() == "Menu" then
		return
	end

	if latestVoteActive and (action == "Pick1" or action == "Pick2" or action == "Pick3") then
		local idx = tonumber(string.sub(action, 5))
		if idx then
			session.sendAction("Vote" .. tostring(idx), prediction.epoch())
		end
		return
	end

	local player = prediction.state()
	if action == "Spectate" then
		session.sendAction("Spectate", prediction.epoch())
	elseif player and canSelect(player) then
		if action == "Team" then
			session.sendAction("Team", prediction.epoch())
		elseif action == "Form" then
			hud.toggleSelector()
			uiState.setCoreSelectOpen(hud.isSelecting())
			hud.setScoreboardAllowed(uiState.canShowScoreboard())
		elseif action == "Confirm" and hud.isSelecting() then
			local m = member
			selectRelic(
				if not m or Hill.owns(m.mask, "Magma") then "Magma"
				elseif Hill.owns(m.mask, "Tempest") then "Tempest"
				else "Geode"
			)
		elseif (hud.isSelecting() or Arena.mode=="FFA") and string.sub(action, 1, 4) == "Pick" then
			local index = tonumber(string.sub(action, 5))
			local choices = if hud.isSelecting() then Relics.Selectable else coreSlots
			local form = if index then choices[index] else nil
			if form then
				selectRelic(form)
			end
		end
	end
end, function()
	return uiState.isBlockingGameplayInput()
end, function()
	return uiState.sessionMode() == "Menu" or uiState.gameplayOverlay() ~= "None" or loadingScreen.isBlocking()
end, function()
	local player=prediction.state()
	if not player or not canSelect(player) or uiState.isBlockingGameplayInput() then return false end
	local form=CoreSlots.next(coreSlots,player.formId)
	if not form then return false end
	session.sendAction("Cycle"..form,prediction.epoch())
	return true
end)

applyKeyBindings = applyFn
beginKeyRebind = rebindFn
cancelKeyRebind = cancelRebindFn
hud.connectSelect(selectRelic)
hud.connectSelectorAutoOpen(function(open)
	uiState.setCoreSelectOpen(open)
	hud.setScoreboardAllowed(uiState.canShowScoreboard())
end)
applySettings(currentSettings)

UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not isSpectating or uiState.isBlockingGameplayInput() or UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		cycleSpectateTarget(1)
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		cycleSpectateTarget(-1)
	end
end)

-- Load saved settings asynchronously
task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild(Packets.RemoteFolder, 5)
	local remote = if folder then folder:WaitForChild(Packets.SettingsRemote, 5) else nil
	if remote and remote:IsA("RemoteFunction") then
		local ok, res = pcall(function()
			return remote:InvokeServer("Load")
		end)
		if ok and res ~= nil then
			applySettings(Settings.sanitize(res))
		end
	end
end)

-- Boot mode selection: Practice build auto-joins, TeleportData auto-joins, else MainMenu
if isPracticePlace then
	uiState.setSessionMode("Online")
	syncUiVisibility()
	session.joinOnline()
else
	local okTp, tpData = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	if okTp and type(tpData) == "table" and (tpData :: { [string]: unknown }).autoJoin == true then
		local tbl = tpData :: { [string]: unknown }
		local mapId = if type(tbl.mapId) == "string" then tbl.mapId else MapRegistry.DefaultKothId
		local roomName = if type(tbl.roomName) == "string" then tbl.roomName else "Relic Arena"
		enterOnline(mapId, roomName)
	else
		uiState.setSessionMode("Menu")
		syncUiVisibility()
	end
end

ReplicatedStorage:SetAttribute("RelicArenaClientReady", true)

local fixedDt = Config.FixedDt
local accumulator, inputTicks = 0, 0
local averageDt = fixedDt
local view: Camera2D.View? = nil
local frameDrawings: { Draw } = {}
local framePositions: { [number]: Vector2 } = {}
local lastAimZoom = -1
local emaLua, emaSim, emaWorld, emaBody, emaFx, emaUpload, emaEnv, emaHud = 0, 0, 0, 0, 0, 0, 0, 0

local function visible(position: Vector2, camera: Camera2D.View): boolean
	local screen = position * camera.zoom + camera.offset
	local size = viewport.AbsoluteSize
	local padding = 36 * camera.zoom
	return screen.X >= -padding and screen.Y >= -padding and screen.X <= size.X + padding and screen.Y <= size.Y + padding
end

local function mountRemote(id: number, remote: Remote): Renderer
	local renderer = remote.renderer
	if renderer then
		return renderer
	end
	local mount = Instance.new("Frame")
	mount.Name = "Remote_" .. tostring(id)
	mount.BackgroundTransparency = 1
	mount.Size = UDim2.fromOffset(0, 0)
	mount.Parent = world.scene
	renderer = ProceduralElementalRenderer.new(mount)
	remote.mount = mount
	remote.renderer = renderer
	return renderer
end

RunService.PreRender:Connect(function(dt)
	local tFrameStart = os.clock()
	loadingScreen.step(dt)
	uiState.setLoadingBlocking(loadingScreen.isBlocking())

	local arenaSize = Vector2.new(Arena.width, Arena.height)
	if uiState.sessionMode() == "Menu" then
		local t = os.clock()
		local panX = Arena.width * 0.5 + math.sin(t * 0.25) * 260
		local panY = Arena.height * 0.72
		local menuCamera = Camera2D.follow(viewport.AbsoluteSize, Vector2.new(panX, panY), arenaSize)
		world.draw(menuCamera)
		mapWeather.draw(menuCamera, dt, t)
		mapLighting.draw(menuCamera, t, EMPTY_EMITTERS, EMPTY_EMITTERS)
		aimDot.Visible = false
		hitbox.Visible = false
		return
	end

	local tSim0 = os.clock()
	session.stepPractice(dt)
	-- The HUD can dismiss a selector on its own (e.g. devolution).
	-- A hidden selector must never retain the movement input lock.
	if uiState.isCoreSelectOpen() and not hud.isSelecting() then
		uiState.setCoreSelectOpen(false)
		hud.setScoreboardAllowed(uiState.canShowScoreboard())
	end

	local current = prediction.state()
	if not current then
		aimDot.Visible = false
		hitbox.Visible = false
		return
	end

	local mouse = UserInputService:GetMouseLocation() - viewport.AbsolutePosition
	local inputView = view or Camera2D.follow(viewport.AbsoluteSize, Vector2.new(current.x, current.y), arenaSize)
	local inputAim = Camera2D.screenToWorld(inputView, mouse)

	accumulator += math.min(dt, fixedDt * 4)
	while accumulator >= fixedDt do
		accumulator -= fixedDt
		local input, click = sampleInput(current.formId)
		local aim = if click then Camera2D.screenToWorld(inputView, click - viewport.AbsolutePosition) else inputAim
		local v = match
		if not v or Hill.active(v) then
			prediction.step(
				if hud.isSelecting() or uiState.isBlockingGameplayInput() then ArenaMovement.Idle else input,
				Vector2.new(math.round(aim.X), math.round(aim.Y))
			)
			inputTicks += 1
		end
	end
	if inputTicks >= Packets.SendInputEveryTicks then
		inputTicks %= Packets.SendInputEveryTicks
		session.sendInputs(prediction.batch())
	end

	local player = prediction.state() or current
	local combat = prediction.combat()
	if not combat then
		return
	end
	local now = Workspace:GetServerTimeNow()
	local renderTime = ClockSync.renderTime(clockSync, now)
	local position = prediction.drawPosition(accumulator / fixedDt, dt)
	local simMs = (os.clock() - tSim0) * 1000

	if isSpectating then
		vignette.reset()
		prevPlayerHp = nil
	else
		if damageEpoch ~= prediction.epoch() then
			prevPlayerHp = nil
			damageEpoch = prediction.epoch()
			vignette.reset()
		end
		local damage = math.max(0,(prevPlayerHp or combat.hp)-combat.hp)
		if currentSettings.video.screenShake and damage > 1 then
			shakeMag = math.min(3, shakeMag + (if player.devolved then 2 else 1))
		end
		local hpRatio = if player.devolved then 0.45 else combat.hp / Relics.Forms[player.formId].maxHealth
		vignette.draw(dt, damage, hpRatio)
		prevPlayerHp = combat.hp
	end

	local markerTeam = player.team
	local camTarget = position
	if isSpectating then
		local targetId = spectateTargetId
		local targetRemote = if targetId then remotes[targetId] else nil
		if targetRemote then
			local followed, targetPos = RemoteInterpolator.sample(targetRemote.track, renderTime)
			markerTeam = followed.state.team
			camTarget = targetPos
			hud.setSpectating(true, getSpectateTargetName(spectateTargetId))
		else
			spectateTargetId = nil
			camTarget = Vector2.new(Arena.width * 0.5, Arena.height * 0.7)
			hud.setSpectating(true, "ARENA")
		end
	end

	if currentSettings.gameplay.cameraSmoothing then
		if not smoothCamPos then
			smoothCamPos = camTarget
		else
			smoothCamPos = smoothCamPos:Lerp(camTarget, 1 - math.exp(-18 * dt))
		end
	else
		smoothCamPos = camTarget
	end

	local camPos = smoothCamPos :: Vector2
	if currentSettings.video.screenShake and shakeMag > 0.05 then
		local phase = os.clock() * 48
		camPos += Vector2.new(math.sin(phase) * shakeMag, math.cos(phase * 1.37) * shakeMag)
		shakeMag *= math.exp(-14 * dt)
	else
		shakeMag = 0
	end

	local tWld0 = os.clock()
	local camera = Camera2D.follow(viewport.AbsoluteSize, camPos, arenaSize)
	view = camera
	world.draw(camera)

	local zoom = camera.zoom
	local aim = Camera2D.screenToWorld(camera, mouse) - position
	markers.begin(dt)
	table.clear(frameDrawings)
	local drawings = frameDrawings
	if not isSpectating then
		table.insert(drawings, {
			renderer = body,
			frame = {
				state = player,
				combat = combat,
				position = position,
				aim = aim,
				reabsorb = localReabsorb,
				isLocal = true,
				epoch = prediction.epoch(), shake = currentSettings.video.screenShake,
			},
		})
	end
	body.setVisible(not isSpectating)
	if not isSpectating then markers.add(localPlayer.UserId,player,combat.hp,position,camera,player.team,false,nil) end

	table.clear(framePositions)
	local positions = framePositions
	positions[localPlayer.UserId] = position
	local remoteCount = 0
	for id, remote in remotes do
		local sample, remotePosition, remoteAim = RemoteInterpolator.sample(remote.track, renderTime)
		positions[id] = remotePosition
		remoteCount += if sample.kind == "Player" then 1 else 0
		if visible(remotePosition, camera) then
			markers.add(id,sample.state,sample.combat.hp,remotePosition,camera,markerTeam,isSpectating,spectateTargetId)
			local renderer = mountRemote(id, remote)
			renderer.setVisible(true)
			table.insert(drawings, {
				renderer = renderer,
				frame = {
					state = sample.state,
					combat = sample.combat,
					position = remotePosition,
					aim = remoteAim - remotePosition,
					trainingTarget = sample.kind == "Target",
					isLocal = false,
					epoch = sample.epoch, shake = currentSettings.video.screenShake,
					reabsorb = reabsorbOf(sample),
				},
			})
		elseif remote.renderer then
			remote.renderer.setVisible(false)
		end
	end

	markers.finish()
	local worldMs = (os.clock() - tWld0) * 1000
	local tBod0 = os.clock()
	local comp = bodies.begin(camera, viewport.AbsoluteSize)
	local v = match
	if comp and v then
		HillRaster.draw(comp, v, now)
	end
	for _, draw in drawings do
		local target = if draw.frame.combat.link ~= 0 then positions[draw.frame.combat.link] else nil
		if target and draw.frame.state.formId == "Water" then
			draw.frame.target = target + Vector2.new(0, 6)
			draw.frame.aim = target - draw.frame.position
		end
		draw.renderer.drawBehind(draw.frame, dt, comp)
	end
	if comp then
		gooChunks.draw(comp, now)
	end
	for _, draw in drawings do
		draw.renderer.drawBody(draw.frame, dt, zoom, comp)
	end
	local bodyMs = (os.clock() - tBod0) * 1000
	local tFx0 = os.clock()
	visuals.draw(zoom, now, dt, camera.offset, viewport.AbsoluteSize, comp)
	local fxMs = (os.clock() - tFx0) * 1000
	local tUpl0 = os.clock()
	bodies.finish()
	local uploadMs = (os.clock() - tUpl0) * 1000

	local tEnv0 = os.clock()
	mapWeather.draw(camera, dt, now)
	if Arena.sgg and Arena.sgg.lighting then
		local playerEmitters: { MapLightingRenderer.EmitterPoint } = {}
		for _, draw in drawings do
			local ds = draw.frame.state
			if not ds.devolved then
				table.insert(playerEmitters, {
					x = draw.frame.position.X,
					y = draw.frame.position.Y,
					color = if ds.team == "Red" then 0xFF9C78 else 0x7EC8FF,
					radius = 110,
					intensity = 1,
				})
			end
		end
		mapLighting.draw(camera, now, playerEmitters, EMPTY_EMITTERS)
	else
		mapLighting.draw(camera, now, EMPTY_EMITTERS, EMPTY_EMITTERS)
	end

	local showCrosshair = uiState.shouldShowCrosshair() and not isSpectating
	aimDot.Visible = showCrosshair
	if showCrosshair then
		local aimPosition = (position + (if aim.Magnitude > 0 then aim.Unit else Vector2.xAxis) * 14) * zoom
		aimDot.Position = UDim2.fromOffset(math.round(aimPosition.X), math.round(aimPosition.Y))
		if zoom ~= lastAimZoom then
			lastAimZoom = zoom
			aimDot.Size = UDim2.fromOffset(zoom * 2, zoom * 2)
		end
	end

	hitbox.Visible = debugVisible and not isSpectating
	if hitbox.Visible then
		local bounds = AABB.at(Relics.Forms[player.formId].bounds, position.X, position.Y, player.scale)
		hitbox.Position = UDim2.fromOffset(math.round(bounds.left * zoom), math.round(bounds.top * zoom))
		hitbox.Size = UDim2.fromOffset(math.round((bounds.right - bounds.left) * zoom), math.round((bounds.bottom - bounds.top) * zoom))
	end
	local envMs = (os.clock() - tEnv0) * 1000
	averageDt += (dt - averageDt) * 0.08
	emaSim += (simMs - emaSim) * 0.12
	emaWorld += (worldMs - emaWorld) * 0.12
	emaBody += (bodyMs - emaBody) * 0.12
	emaFx += (fxMs - emaFx) * 0.12
	emaUpload += (uploadMs - emaUpload) * 0.12
	emaEnv += (envMs - emaEnv) * 0.12
	local upW, upH = bodies.lastUploadSize()
	local corrections, ack, seq, corrMag = prediction.diagnostics()
	local tHud0 = os.clock()
	hud.draw(player, combat, {
		visible = debugVisible,
		falls = falls,
		fps = 1 / averageDt,
		ping = if debugVisible then localPlayer:GetNetworkPing() * 1000 else 0,
		serverTick = serverTick,
		ack = ack,
		pending = seq - ack,
		corrections = corrections,
		correctionMag = corrMag,
		backTimeMs = clockSync.remoteBackTime * 1000,
		remotes = remoteCount,
		frameMs = averageDt * 1000,
		luaMs = emaLua,
		simMs = emaSim,
		worldMs = emaWorld,
		bodyMs = emaBody,
		fxMs = emaFx,
		uploadMs = emaUpload,
		envMs = emaEnv,
		hudMs = emaHud,
		uploadW = upW,
		uploadH = upH,
	}, canSelect(player))
	local tEnd = os.clock()
	emaHud += ((tEnd - tHud0) * 1000 - emaHud) * 0.12
	emaLua += ((tEnd - tFrameStart) * 1000 - emaLua) * 0.12
end)
