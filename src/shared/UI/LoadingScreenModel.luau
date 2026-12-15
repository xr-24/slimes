--!strict

-- Pure-Luau port of SGG's MatchLoadingScreenFormatter.cs + LoadingOverlayState:
-- Manages match loading screen metadata, roster formatting, synthetic progress,
-- linger duration, and smooth fade-out alpha.

local MapTypes = require("../Maps/MapTypes")
local MapRegistry = require("../Maps/MapRegistry")

export type RosterPlayer = {
	displayName: string,
	isLocal: boolean,
	isBot: boolean,
}

export type ShowContext = {
	mapId: string,
	roomName: string?,
	statusText: string?,
	progress: number?,
	redRoster: { RosterPlayer }?,
	blueRoster: { RosterPlayer }?,
}

export type ViewState = {
	visible: boolean,
	blocking: boolean,
	alpha: number,
	progress: number,
	mapId: string,
	mapTitle: string,
	modeLabel: string,
	roomName: string,
	tipText: string,
	statusText: string,
	theme: MapTypes.MapTheme,
	redRoster: { RosterPlayer },
	blueRoster: { RosterPlayer },
}

local MAX_ROSTER_ROWS = 10

local LoadingScreenModel = {}
LoadingScreenModel.DefaultLingerSeconds = 0.55
LoadingScreenModel.DefaultFadeOutSeconds = 0.35

function LoadingScreenModel.modeLabel(mode: MapTypes.GameMode): string
	if mode == "Practice" then
		return "PRACTICE SANDBOX"
	end
	return "KING OF THE HILL"
end

function LoadingScreenModel.tipForMode(mode: MapTypes.GameMode): string
	if mode == "Practice" then
		return "Tip: Press [B] anywhere to test any elemental core, Split (M1), or Melt (M2)."
	end
	return "Tip: Claim side gems to expand your hand, or recover your goo after lethal hits to reform."
end

local function trimRoster(list: { RosterPlayer }?): { RosterPlayer }
	local out: { RosterPlayer } = {}
	if not list then
		return out
	end
	local limit = math.min(#list, MAX_ROSTER_ROWS)
	for i = 1, limit do
		table.insert(out, list[i])
	end
	if #list > MAX_ROSTER_ROWS then
		table.insert(out, {
			displayName = "+" .. tostring(#list - MAX_ROSTER_ROWS) .. " more",
			isLocal = false,
			isBot = false,
		})
	end
	return out
end

function LoadingScreenModel.new()
	local defaultMap = MapRegistry.require(MapRegistry.DefaultKothId)
	local visible = false
	local fading = false
	local lingerRemaining = 0
	local fadeRemaining = 0
	local alpha = 0
	local targetProgress = 0
	local syntheticProgress = 0
	local currentMap = defaultMap
	local roomName = "Slime Arena"
	local statusText = "Connecting..."
	local redRoster: { RosterPlayer } = {}
	local blueRoster: { RosterPlayer } = {}

	local function show(ctx: ShowContext)
		currentMap = MapRegistry.get(ctx.mapId) or defaultMap
		visible = true
		fading = false
		lingerRemaining = 0
		fadeRemaining = 0
		alpha = 1
		targetProgress = math.clamp(ctx.progress or 0.18, 0, 1)
		syntheticProgress = targetProgress
		roomName = ctx.roomName or "Slime Arena"
		statusText = ctx.statusText or ("Loading " .. currentMap.displayName .. "...")
		redRoster = trimRoster(ctx.redRoster)
		blueRoster = trimRoster(ctx.blueRoster)
	end

	local function setProgress(progress: number, message: string?)
		targetProgress = math.clamp(progress, 0, 1)
		if message and message ~= "" then
			statusText = message
		end
	end

	local function setRoster(red: { RosterPlayer }, blue: { RosterPlayer })
		redRoster = trimRoster(red)
		blueRoster = trimRoster(blue)
	end

	local function completeWithFade()
		if not visible then
			return
		end
		targetProgress = 1
		syntheticProgress = 1
		statusText = "Ready!"
		fading = true
		lingerRemaining = LoadingScreenModel.DefaultLingerSeconds
		fadeRemaining = LoadingScreenModel.DefaultFadeOutSeconds
	end

	local function hide()
		visible = false
		fading = false
		lingerRemaining = 0
		fadeRemaining = 0
		alpha = 0
	end

	local function step(dt: number): ViewState
		if visible then
			if not fading then
				targetProgress = math.min(0.92, targetProgress + dt * 0.14)
				syntheticProgress += (targetProgress - syntheticProgress) * math.min(1, dt * 8)
				alpha = 1
			else
				local remDt = dt
				if lingerRemaining > 0 then
					local used = math.min(remDt, lingerRemaining)
					lingerRemaining -= used
					remDt -= used
					alpha = 1
				end
				if lingerRemaining <= 0 and remDt > 0 and fadeRemaining > 0 then
					fadeRemaining = math.max(0, fadeRemaining - remDt)
					alpha = fadeRemaining / LoadingScreenModel.DefaultFadeOutSeconds
					if fadeRemaining <= 0 then
						hide()
					end
				elseif lingerRemaining <= 0 and fadeRemaining <= 0 then
					hide()
				end
			end
		end

		return {
			visible = visible,
			blocking = visible and not fading,
			alpha = alpha,
			progress = syntheticProgress,
			mapId = currentMap.id,
			mapTitle = currentMap.displayName,
			modeLabel = LoadingScreenModel.modeLabel(currentMap.mode),
			roomName = roomName,
			tipText = LoadingScreenModel.tipForMode(currentMap.mode),
			statusText = statusText,
			theme = currentMap.theme,
			redRoster = redRoster,
			blueRoster = blueRoster,
		}
	end

	return {
		show = show,
		setProgress = setProgress,
		setRoster = setRoster,
		completeWithFade = completeWithFade,
		hide = hide,
		step = step,
		isVisible = function(): boolean return visible end,
		isBlocking = function(): boolean return visible and not fading end,
	}
end

return LoadingScreenModel
