--!strict

local LoadingModel = require("../src/shared/UI/LoadingScreenModel")
local MapRegistry = require("../src/shared/Maps/MapRegistry")

local model = LoadingModel.new()
assert(not model.isVisible())
assert(not model.isBlocking())

-- 1. Show context populates map metadata, mode label, and roster truncation.
local bigRoster: { LoadingModel.RosterPlayer } = {}
for i = 1, 12 do
	table.insert(bigRoster, { displayName = "Slime" .. tostring(i), isLocal = i == 1, isBot = i > 4 })
end
model.show({
	mapId = "koth_canopy",
	roomName = "EU-West Public",
	redRoster = bigRoster,
	blueRoster = { { displayName = "Gloop", isLocal = false, isBot = true } },
})
local v1 = model.step(0.1)
assert(v1.visible and v1.blocking and v1.alpha == 1)
assert(v1.mapTitle == "Canopy Arch" and v1.modeLabel == "KING OF THE HILL")
assert(#v1.redRoster == 11 and v1.redRoster[11].displayName == "+2 more")
assert(#v1.blueRoster == 1)
print("PASS LoadingScreenModel formats map metadata and truncates large rosters")

-- 2. Complete -> Linger -> Fade -> Hidden lifecycle.
model.setProgress(0.6, "Syncing snapshots...")
local v2 = model.step(0.1)
assert(v2.statusText == "Syncing snapshots...")
model.completeWithFade()
local v3 = model.step(0.2)
assert(v3.visible and not v3.blocking and v3.alpha == 1 and v3.progress == 1 and v3.statusText == "Ready!")
-- Advance past linger (0.55s total) into fade
local v4 = model.step(0.5)
assert(v4.visible and v4.alpha > 0 and v4.alpha < 1)
-- Advance past fade out (0.35s) -> hidden
local v5 = model.step(0.5)
assert(not v5.visible and not v5.blocking and v5.alpha == 0)
print("PASS LoadingScreenModel linger and fade-out lifecycle")

-- 3. Practice mode labels for all maps.
for _, def in MapRegistry.list() do
	model.show({ mapId = def.id })
	local state = model.step(0)
	assert(state.mapTitle == def.displayName)
	assert(state.modeLabel == (if def.mode == "Practice" then "PRACTICE SANDBOX" else "KING OF THE HILL"))
end
print("PASS LoadingScreenModel covers all registered maps and modes")
print("3 Phase 14 checks passed")
