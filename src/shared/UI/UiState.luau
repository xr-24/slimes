--!strict

-- Pure-Luau port of SGG's Game1.UiState.cs overlay stack:
-- Guarantees unambiguous input gating between Main Menu overlays,
-- in-game Pause/Options/Controls, Core Selector, and active gameplay.

export type SessionMode = "Menu" | "Online" | "Practice"
export type MainOverlay = "None" | "ServerBrowser" | "HostSetup" | "PracticeSetup" | "Options" | "Controls" | "Credits"
export type GameplayOverlay = "None" | "Pause" | "PracticeSetup" | "Options" | "Controls"

local UiState = {}

function UiState.new()
	local sessionMode: SessionMode = "Menu"
	local mainOverlay: MainOverlay = "None"
	local gameplayOverlay: GameplayOverlay = "None"
	local coreSelectOpen = false
	local loadingBlocking = false

	local function setSessionMode(mode: SessionMode)
		sessionMode = mode
		mainOverlay = "None"
		gameplayOverlay = "None"
		coreSelectOpen = false
	end

	local function openMainOverlay(overlay: MainOverlay)
		mainOverlay = overlay
	end

	local function openGameplayOverlay(overlay: GameplayOverlay)
		gameplayOverlay = overlay
		if overlay ~= "None" then
			coreSelectOpen = false
		end
	end

	local function setCoreSelectOpen(open: boolean)
		coreSelectOpen = open
	end

	local function setLoadingBlocking(blocking: boolean)
		loadingBlocking = blocking
	end

	local function isBlockingGameplayInput(): boolean
		if loadingBlocking or sessionMode == "Menu" then
			return true
		end
		return gameplayOverlay ~= "None" or coreSelectOpen
	end

	local function canShowScoreboard(): boolean
		return sessionMode ~= "Menu"
			and not loadingBlocking
			and gameplayOverlay == "None"
			and not coreSelectOpen
	end

	local function shouldShowCrosshair(): boolean
		return sessionMode ~= "Menu"
			and not loadingBlocking
			and gameplayOverlay == "None"
			and not coreSelectOpen
	end

	local function handlePauseKey()
		if loadingBlocking then
			return
		end
		if sessionMode == "Menu" then
			if mainOverlay ~= "None" then
				mainOverlay = "None"
			end
			return
		end
		if coreSelectOpen then
			coreSelectOpen = false
			return
		end
		if gameplayOverlay == "Options" or gameplayOverlay == "Controls" or gameplayOverlay == "PracticeSetup" then
			gameplayOverlay = "Pause"
		elseif gameplayOverlay == "Pause" then
			gameplayOverlay = "None"
		else
			gameplayOverlay = "Pause"
		end
	end

	return {
		sessionMode = function(): SessionMode return sessionMode end,
		mainOverlay = function(): MainOverlay return mainOverlay end,
		gameplayOverlay = function(): GameplayOverlay return gameplayOverlay end,
		isCoreSelectOpen = function(): boolean return coreSelectOpen end,
		setSessionMode = setSessionMode,
		openMainOverlay = openMainOverlay,
		openGameplayOverlay = openGameplayOverlay,
		setCoreSelectOpen = setCoreSelectOpen,
		setLoadingBlocking = setLoadingBlocking,
		isBlockingGameplayInput = isBlockingGameplayInput,
		canShowScoreboard = canShowScoreboard,
		shouldShowCrosshair = shouldShowCrosshair,
		handlePauseKey = handlePauseKey,
	}
end

return UiState
