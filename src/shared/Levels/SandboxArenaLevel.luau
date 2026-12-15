--!strict

local MapTypes = require("../Maps/MapTypes")
local MapRegistry = require("../Maps/MapRegistry")
local WorldCollision = require("../Sim/WorldCollision")

type MapDefinition = MapTypes.MapDefinition

local initial = MapRegistry.require(MapRegistry.DefaultPracticeId)

local listeners: { (MapDefinition, number) -> () } = {}

local arena = {
	id = initial.id,
	code = initial.code,
	displayName = initial.displayName,
	mode = initial.mode,
	width = initial.width,
	height = initial.height,
	hill = initial.hill,
	colliders = initial.colliders,
	platforms = initial.platforms,
	point = initial.point,
	ringCenter = initial.ringCenter,
	upperBarY = initial.upperBarY,
	spawnRooms = initial.spawnRooms,
	playerSpawns = initial.playerSpawns,
	spawns = nil :: MapTypes.SpawnPool?,
	killbox = initial.killbox,
	sites = initial.sites,
	theme = initial.theme,
	pillarSeed = initial.pillarSeed,
	sgg = nil :: MapTypes.SggMapData?,
	activeEntities = {} :: { [string]: boolean },
	dynamicColliders = {} :: { WorldCollision.Collider },
	definition = initial,
	revision = 1,
}

local function apply(mapDef: MapDefinition, modeOverride: MapTypes.GameMode?)
	local resolvedMode: MapTypes.GameMode = modeOverride or mapDef.mode
	local ext = mapDef :: MapTypes.SggMapDefinition
	arena.id = mapDef.id
	arena.code = mapDef.code
	arena.displayName = mapDef.displayName
	arena.mode = resolvedMode
	arena.width = mapDef.width
	arena.height = mapDef.height
	arena.hill = if modeOverride ~= nil then (resolvedMode == "KOTH") else mapDef.hill
	arena.colliders = mapDef.colliders
	arena.platforms = mapDef.platforms
	arena.point = mapDef.point
	arena.ringCenter = mapDef.ringCenter
	arena.upperBarY = mapDef.upperBarY
	arena.spawnRooms = mapDef.spawnRooms
	arena.playerSpawns = mapDef.playerSpawns
	arena.spawns = ext.spawns
	arena.killbox = mapDef.killbox
	arena.sites = mapDef.sites
	arena.theme = mapDef.theme
	arena.pillarSeed = mapDef.pillarSeed
	arena.sgg = ext.sgg
	table.clear(arena.activeEntities)
	table.clear(arena.dynamicColliders)
	arena.definition = mapDef
	arena.revision += 1
	for _, cb in listeners do
		cb(mapDef, arena.revision)
	end
end

function arena.load(mapId: string, modeOverride: MapTypes.GameMode?): MapDefinition
	local mapDef = MapRegistry.require(mapId)
	apply(mapDef, modeOverride)
	return mapDef
end

function arena.setMode(mode: MapTypes.GameMode)
	arena.mode = mode
	arena.hill = mode == "KOTH"
end

function arena.configure(playHill: boolean)
	arena.load(if playHill then MapRegistry.DefaultKothId else MapRegistry.DefaultPracticeId)
end

function arena.onChange(cb: (MapDefinition, number) -> ()): () -> ()
	table.insert(listeners, cb)
	return function()
		local index = table.find(listeners, cb)
		if index then
			table.remove(listeners, index)
		end
	end
end

return arena
