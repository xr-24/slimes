--!strict

local Settings = require("../src/shared/Config/Settings")
local UiState = require("../src/shared/UI/UiState")

-- 1. Settings.sanitize clamps invalid volumes, preserves defaults, and keeps valid keybinds.
local def = Settings.defaults()
assert(def.controls.Pause == "M" and def.gameplay.enablePrediction == true)
local cleaned = Settings.sanitize({
	controls = { MoveLeft = "Left", Pause = "", Debug = 123 },
	gameplay = { enablePrediction = false, showHints = "bad" },
	audio = { masterVolume = 5.0, sfxVolume = -2.0 },
	video = { pixelSnap = false },
})
assert(cleaned.controls.MoveLeft == "Left")
assert(cleaned.controls.Pause == "M" and cleaned.controls.Debug == "F3")
assert(cleaned.gameplay.enablePrediction == false and cleaned.gameplay.showHints == true)
assert(cleaned.audio.masterVolume == 1.0 and cleaned.audio.sfxVolume == 0.0)
assert(cleaned.video.pixelSnap == false)
print("PASS Settings defaults and sanitization")

-- 2. UiState overlay stack & input gating.
local ui = UiState.new()
assert(ui.sessionMode() == "Menu" and ui.isBlockingGameplayInput() and not ui.shouldShowCrosshair())
ui.openMainOverlay("PracticeSetup")
assert(ui.mainOverlay() == "PracticeSetup")
ui.handlePauseKey()
assert(ui.mainOverlay() == "None")

ui.setSessionMode("Online")
assert(not ui.isBlockingGameplayInput() and ui.canShowScoreboard() and ui.shouldShowCrosshair())

ui.setCoreSelectOpen(true)
assert(ui.isBlockingGameplayInput() and not ui.canShowScoreboard())
ui.handlePauseKey()
assert(not ui.isCoreSelectOpen() and not ui.isBlockingGameplayInput())

ui.handlePauseKey()
assert(ui.gameplayOverlay() == "Pause" and ui.isBlockingGameplayInput())
ui.openGameplayOverlay("Options")
assert(ui.gameplayOverlay() == "Options")
ui.handlePauseKey()
assert(ui.gameplayOverlay() == "Pause")
ui.handlePauseKey()
assert(ui.gameplayOverlay() == "None" and not ui.isBlockingGameplayInput())

ui.setLoadingBlocking(true)
assert(ui.isBlockingGameplayInput() and not ui.shouldShowCrosshair())
ui.setLoadingBlocking(false)
assert(not ui.isBlockingGameplayInput())
print("PASS UiState overlay stack, escape/pause pop, and gameplay input gating")
print("2 Phase 15 checks passed")
