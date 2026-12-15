--!strict

local AABB = require("../Math/AABB")
local WorldCollision = require("../Sim/WorldCollision")
local MapTypes = require("./MapTypes")

type Collider = WorldCollision.Collider
type MapDefinition = MapTypes.MapDefinition
type PickupSite = MapTypes.PickupSite

local function collider(
	id: string, kind: WorldCollision.ColliderKind,
	left: number, top: number, right: number, bottom: number,
	passTeam: WorldCollision.Team?
): Collider
	return table.freeze({
		id = id,
		kind = kind,
		bounds = table.freeze(AABB.fromEdges(left, top, right, bottom)),
		passTeam = passTeam,
	})
end

local function mirror(
	list: { Collider }, width: number, id: string, kind: WorldCollision.ColliderKind,
	x0: number, y0: number, x1: number, y1: number
)
	local gate = kind == "TeamGate"
	table.insert(list, collider("west-" .. id, kind, x0, y0, x1, y1, if gate then "Red" else nil))
	table.insert(list, collider("east-" .. id, kind, width - x1, y0, width - x0, y1, if gate then "Blue" else nil))
end

local function buildBoundary(width: number, height: number): { Collider }
	return {
		collider("west-wall", "Solid", -24, -24, 0, height),
		collider("east-wall", "Solid", width, -24, width + 24, height),
		collider("ceiling", "Solid", 0, -24, width, 0),
	}
end

local function site(x: number, y: number, kind: "Side" | "Prime"): PickupSite
	return table.freeze({ x = x, y = y, kind = kind })
end

local basaltTheme: MapTypes.MapTheme = table.freeze({
	sky = 0x182830,
	pillar = 0x1D303A,
	pillarCap = 0x233A43,
	solid = 0x304653,
	solidEdge = 0x698694,
	ledge = 0x355457,
	ledgeEdge = 0x8DBAAF,
	shadow = 0x223642,
})

local canopyTheme: MapTypes.MapTheme = table.freeze({
	sky = 0x162624,
	pillar = 0x1C332F,
	pillarCap = 0x26443D,
	solid = 0x2B4843,
	solidEdge = 0x71A896,
	ledge = 0x365947,
	ledgeEdge = 0x9CD1A9,
	shadow = 0x1E332E,
})

local citadelTheme: MapTypes.MapTheme = table.freeze({
	sky = 0x1D1E2E,
	pillar = 0x26283D,
	pillarCap = 0x343652,
	solid = 0x33374F,
	solidEdge = 0x8489B3,
	ledge = 0x453C5C,
	ledgeEdge = 0xB89EE0,
	shadow = 0x232538,
})

-- 1. Practice Flat Sandbox (exact legacy flat geometry for Phases 1-7)
local flatColliders = buildBoundary(1600, 700)
table.insert(flatColliders, collider("floor", "Solid", 0, 560, 1600, 700))

-- 2. Basalt Spire (exact legacy hill geometry for Phases 8-10)
local basaltColliders = table.clone(flatColliders)
mirror(basaltColliders, 1600, "roof", "Solid", 0, 434, 180, 452)
mirror(basaltColliders, 1600, "gate", "TeamGate", 172, 452, 180, 560)
mirror(basaltColliders, 1600, "rise", "OneWay", 244, 518, 380, 524)
mirror(basaltColliders, 1600, "canopy", "OneWay", 344, 476, 490, 482)
mirror(basaltColliders, 1600, "arch", "Solid", 460, 474, 580, 490)
mirror(basaltColliders, 1600, "cover", "Solid", 402, 528, 439, 560)
mirror(basaltColliders, 1600, "step", "OneWay", 520, 518, 620, 524)
mirror(basaltColliders, 1600, "bank", "Solid", 646, 524, 694, 560)
mirror(basaltColliders, 1600, "branch", "OneWay", 568, 432, 706, 438)
table.insert(basaltColliders, collider("crown", "OneWay", 724, 396, 876, 402))
table.insert(basaltColliders, collider("point", "OneWay", 692, 496, 908, 502))

local spawnRoomsTable: { read [WorldCollision.Team]: AABB.Bounds } = {
	Red = table.freeze(AABB.fromEdges(0, 452, 172, 560)),
	Blue = table.freeze(AABB.fromEdges(1428, 452, 1600, 560)),
}
local sharedSpawnRooms: { read [WorldCollision.Team]: AABB.Bounds } = table.freeze(spawnRoomsTable)

local playerSpawnsTable: { read [WorldCollision.Team]: MapTypes.Point2D } = {
	Red = table.freeze({ x = 84, y = 536 }),
	Blue = table.freeze({ x = 1516, y = 536 }),
}
local sharedPlayerSpawns: { read [WorldCollision.Team]: MapTypes.Point2D } = table.freeze(playerSpawnsTable)

local sharedKillbox = table.freeze(AABB.fromEdges(0, 700, 1600, 724))

local sharedSites: { read [number]: PickupSite } = table.freeze({
	site(482, 454, "Side"),
	site(1118, 454, "Side"),
	site(800, 376, "Prime"),
})

local basaltPlatforms: { read [number]: Collider } = table.freeze(basaltColliders)
local flatPlatforms: { read [number]: Collider } = table.freeze(flatColliders)

local practiceFlat: MapDefinition = table.freeze({
	id = "practice_flat",
	code = 1,
	displayName = "Practice Sandbox",
	mode = "Practice" :: MapTypes.GameMode,
	author = "Relic Arena",
	description = "Open flat floor for movement, Void silhouette, and kit drills.",
	width = 1600,
	height = 700,
	hill = false,
	colliders = flatPlatforms,
	platforms = basaltPlatforms,
	point = table.freeze(AABB.fromEdges(720, 449, 880, 560)),
	ringCenter = table.freeze({ x = 800, y = 448 }),
	upperBarY = 494,
	spawnRooms = sharedSpawnRooms,
	playerSpawns = sharedPlayerSpawns,
	killbox = sharedKillbox,
	sites = sharedSites,
	theme = basaltTheme,
	pillarSeed = 71,
})

local kothBasalt: MapDefinition = table.freeze({
	id = "koth_basalt",
	code = 2,
	displayName = "Basalt Spire",
	mode = "KOTH" :: MapTypes.GameMode,
	author = "Relic Arena",
	description = "Mirrored two-tier hill flanked by side arches and a high Primordial crown.",
	width = 1600,
	height = 700,
	hill = true,
	colliders = basaltPlatforms,
	platforms = basaltPlatforms,
	point = practiceFlat.point,
	ringCenter = practiceFlat.ringCenter,
	upperBarY = practiceFlat.upperBarY,
	spawnRooms = practiceFlat.spawnRooms,
	playerSpawns = practiceFlat.playerSpawns,
	killbox = practiceFlat.killbox,
	sites = practiceFlat.sites,
	theme = basaltTheme,
	pillarSeed = 71,
})

-- 3. Canopy Arch (second mirrored KOTH map with flank bridges, sunken flank pits, and twin high balconies)
local canopyColliders = buildBoundary(1600, 700)
mirror(canopyColliders, 1600, "spawn-floor", "Solid", 0, 560, 480, 700)
mirror(canopyColliders, 1600, "pit-bridge", "OneWay", 480, 560, 620, 566)
table.insert(canopyColliders, collider("mid-floor", "Solid", 620, 560, 980, 700))
mirror(canopyColliders, 1600, "roof", "Solid", 0, 434, 180, 452)
mirror(canopyColliders, 1600, "gate", "TeamGate", 172, 452, 180, 560)
mirror(canopyColliders, 1600, "low-step", "OneWay", 232, 514, 356, 520)
mirror(canopyColliders, 1600, "bunker", "Solid", 392, 522, 444, 560)
mirror(canopyColliders, 1600, "balcony", "OneWay", 336, 468, 496, 474)
mirror(canopyColliders, 1600, "alcove", "Solid", 488, 424, 608, 440)
mirror(canopyColliders, 1600, "mid-ramp", "OneWay", 548, 508, 672, 514)
mirror(canopyColliders, 1600, "pillar-base", "Solid", 652, 516, 692, 560)
mirror(canopyColliders, 1600, "canopy-wing", "OneWay", 584, 448, 708, 454)
table.insert(canopyColliders, collider("point-deck", "OneWay", 704, 492, 896, 498))
table.insert(canopyColliders, collider("high-canopy", "OneWay", 718, 404, 882, 410))

local canopySites: { read [number]: PickupSite } = table.freeze({
	site(548, 404, "Side"),
	site(1052, 404, "Side"),
	site(800, 384, "Prime"),
})

local canopyPlatforms: { read [number]: Collider } = table.freeze(canopyColliders)

local kothCanopy: MapDefinition = table.freeze({
	id = "koth_canopy",
	code = 3,
	displayName = "Canopy Arch",
	mode = "KOTH" :: MapTypes.GameMode,
	author = "Relic Arena",
	description = "Suspended flank bridges over bottomless pits and elevated side alcoves.",
	width = 1600,
	height = 700,
	hill = true,
	colliders = canopyPlatforms,
	platforms = canopyPlatforms,
	point = table.freeze(AABB.fromEdges(720, 445, 880, 560)),
	ringCenter = table.freeze({ x = 800, y = 444 }),
	upperBarY = 490,
	spawnRooms = sharedSpawnRooms,
	playerSpawns = sharedPlayerSpawns,
	killbox = sharedKillbox,
	sites = canopySites,
	theme = canopyTheme,
	pillarSeed = 53,
})

-- 4. Citadel Vault (third mirrored KOTH map with fortified stepped bastions and central vault)
local citadelColliders = buildBoundary(1600, 700)
table.insert(citadelColliders, collider("floor", "Solid", 0, 560, 1600, 700))
mirror(citadelColliders, 1600, "roof", "Solid", 0, 434, 180, 452)
mirror(citadelColliders, 1600, "gate", "TeamGate", 172, 452, 180, 560)
mirror(citadelColliders, 1600, "rampart", "OneWay", 224, 516, 360, 522)
mirror(citadelColliders, 1600, "bastion", "Solid", 384, 512, 454, 560)
mirror(citadelColliders, 1600, "catwalk", "OneWay", 356, 466, 514, 472)
mirror(citadelColliders, 1600, "parapet", "Solid", 494, 422, 600, 438)
mirror(citadelColliders, 1600, "inner-ledge", "OneWay", 500, 512, 636, 518)
mirror(citadelColliders, 1600, "vault-wall", "Solid", 638, 480, 684, 560)
mirror(citadelColliders, 1600, "vault-step", "OneWay", 590, 444, 692, 450)
table.insert(citadelColliders, collider("vault-bridge", "OneWay", 700, 496, 900, 502))
table.insert(citadelColliders, collider("vault-crown", "OneWay", 732, 392, 868, 398))

local citadelSites: { read [number]: PickupSite } = table.freeze({
	site(546, 402, "Side"),
	site(1054, 402, "Side"),
	site(800, 372, "Prime"),
})

local citadelPlatforms: { read [number]: Collider } = table.freeze(citadelColliders)

local kothCitadel: MapDefinition = table.freeze({
	id = "koth_citadel",
	code = 4,
	displayName = "Citadel Vault",
	mode = "KOTH" :: MapTypes.GameMode,
	author = "Relic Arena",
	description = "Fortified vault walls protect center approaches beneath twin high parapets.",
	width = 1600,
	height = 700,
	hill = true,
	colliders = citadelPlatforms,
	platforms = citadelPlatforms,
	point = table.freeze(AABB.fromEdges(720, 449, 880, 560)),
	ringCenter = table.freeze({ x = 800, y = 448 }),
	upperBarY = 494,
	spawnRooms = sharedSpawnRooms,
	playerSpawns = sharedPlayerSpawns,
	killbox = sharedKillbox,
	sites = citadelSites,
	theme = citadelTheme,
	pillarSeed = 89,
})

-- The SGG package retains CTF. Local Practice uses the exact walkmask at
-- six world units per cell without adding invisible gate or objective solids.
local deck = buildBoundary(4458,1614)
local mask = require("./VesperMask")
for i=1,#mask,4 do
	table.insert(deck,collider("hull-"..i,"Solid",mask[i],mask[i+1],mask[i+2],mask[i+3]))
end
-- Practice-only hatch covers. Down still enters the original service ducts.
local grates = {
	collider("port-grate","OneWay",1356,912,1398,916),
	collider("starboard-grate","OneWay",3090,912,3132,916),
}
for _, grate in grates do table.insert(deck,grate) end
local deckSpawns: {read [WorldCollision.Team]: MapTypes.Point2D} = {
	Red=table.freeze({x=1428,y=888}),Blue=table.freeze({x=3054,y=888}),
}
local deckRooms: {read [WorldCollision.Team]: AABB.Bounds} = {
	Red=table.freeze(AABB.fromEdges(1272,762,1494,912)),
	Blue=table.freeze(AABB.fromEdges(3000,762,3222,912)),
}
local deckSpawnsFree: MapTypes.SpawnPool = {
	Red = {}, Blue = {},
	Free = {
		{x=1428,y=888}, {x=3054,y=888}, {x=930,y=702}, {x=3540,y=702},
		{x=1860,y=720}, {x=2658,y=720}, {x=2220,y=582}, {x=2472,y=1290},
	},
}
local vesper: MapDefinition = table.freeze({
	spawns=deckSpawnsFree,
	id="ctf_vesper", code=5, displayName="Vesper", mode="Practice" :: MapTypes.GameMode,
	author="Slime Arena", description="Explore the alien carrier built on SGG's Conflict walkmask.",
	width=4458, height=1614, hill=false, colliders=table.freeze(deck), platforms=table.freeze(grates),
	point=table.freeze(AABB.fromEdges(2184,520,2274,612)),
	ringCenter=table.freeze({x=2229,y=574}), upperBarY=612,
	spawnRooms=table.freeze(deckRooms), playerSpawns=table.freeze(deckSpawns),
	killbox=table.freeze(AABB.fromEdges(0,1614,4458,1638)),
	sites=table.freeze({site(1026,444,"Side"),site(3540,472,"Side"),site(2220,548,"Prime")}),
	theme=table.freeze({sky=0x121328,pillar=0x312344,pillarCap=0x775766,solid=0x23263A,
		solidEdge=0xFFCD87,ledge=0x333546,ledgeEdge=0x78E5CC,shadow=0x121328}),
	pillarSeed=71,
})

local kothBloodmoon = require("./Imported/koth_bloodmoon_reborn")
local ctfConflict = require("./Imported/ctf_conflict")
local dkothKulay = require("./Imported/dkoth_kulay")
local cpDocking = require("./Imported/cp_docking_v2")

local allMaps: { MapDefinition } = {
	practiceFlat,
	kothBasalt,
	kothCanopy,
	kothCitadel,
	vesper,
	kothBloodmoon,
	ctfConflict,
	dkothKulay,
	cpDocking,
}

local byId: { [string]: MapDefinition } = {}
local byCode: { [number]: MapDefinition } = {}
for _, mapDef in allMaps do
	byId[mapDef.id] = mapDef
	byCode[mapDef.code] = mapDef
end

local MapRegistry = {}
MapRegistry.DefaultKothId = "koth_basalt"
MapRegistry.DefaultPracticeId = "practice_flat"

function MapRegistry.get(id: string): MapDefinition?
	return byId[id]
end

function MapRegistry.require(id: string): MapDefinition
	local mapDef = byId[id]
	assert(mapDef ~= nil, "Unknown map id: " .. id)
	return mapDef
end

function MapRegistry.byCode(code: number): MapDefinition?
	return byCode[code]
end

function MapRegistry.list(mode: MapTypes.GameMode?): { MapDefinition }
	local out: { MapDefinition } = {}
	for _, mapDef in allMaps do
		if mode == nil or mapDef.mode == mode then
			table.insert(out, mapDef)
		end
	end
	return out
end

function MapRegistry.supportsMode(mapDef: MapDefinition, mode: MapTypes.GameMode): boolean
	if mode == "Practice" or mapDef.mode == mode then
		return true
	end
	local ext = (mapDef :: MapTypes.SggMapDefinition).supportedModes
	if ext then
		return table.find(ext :: { MapTypes.GameMode }, mode) ~= nil
	end
	return mapDef.mode == "KOTH" and (mode == "TDM" or mode == "FFA")
end

function MapRegistry.listForMode(mode: MapTypes.GameMode): { MapDefinition }
	local out: { MapDefinition } = {}
	for _, mapDef in allMaps do
		if MapRegistry.supportsMode(mapDef, mode) then
			table.insert(out, mapDef)
		end
	end
	return out
end

function MapRegistry.kothRotation(): { string }
	local out: { string } = {}
	for _, mapDef in allMaps do
		if mapDef.mode == "KOTH" then
			table.insert(out, mapDef.id)
		end
	end
	return out
end

function MapRegistry.rotationForMode(mode: MapTypes.GameMode): { string }
	if mode == "KOTH" then
		return MapRegistry.kothRotation()
	end
	local out: { string } = {}
	for _, mapDef in allMaps do
		if mapDef.mode ~= "Practice" and MapRegistry.supportsMode(mapDef, mode) then
			table.insert(out, mapDef.id)
		end
	end
	return out
end

function MapRegistry.formatDisplayName(rawId: string): string
	local found = byId[rawId]
	if found then
		return found.displayName
	end
	local cleaned = string.gsub(rawId, "^[a-zA-Z0-9]+_", "")
	local words: { string } = {}
	for word in string.gmatch(cleaned, "[^_%-%s]+") do
		local head = string.upper(string.sub(word, 1, 1))
		local tail = string.lower(string.sub(word, 2))
		table.insert(words, head .. tail)
	end
	return if #words > 0 then table.concat(words, " ") else "Unknown Map"
end

return MapRegistry
