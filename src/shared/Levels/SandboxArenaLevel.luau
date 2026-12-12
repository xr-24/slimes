--!strict

local AABB = require("../Math/AABB")
local WorldCollision = require("../Sim/WorldCollision")

local function collider(
	id: string, kind: WorldCollision.ColliderKind,
	left: number, top: number, right: number, bottom: number,
	passTeam: WorldCollision.Team?
): WorldCollision.Collider
	return table.freeze({
		id = id,
		kind = kind,
		bounds = table.freeze(AABB.fromEdges(left, top, right, bottom)),
		passTeam = passTeam,
	})
end

local colliders = {
	collider("west-wall", "Solid", -24, -24, 0, 700),
	collider("east-wall", "Solid", 1600, -24, 1624, 700),
	collider("ceiling", "Solid", 0, -24, 1600, 0),
	collider("west-floor", "Solid", 0, 560, 1180, 586),
	collider("east-floor", "Solid", 1300, 560, 1600, 586),
	collider("pit-west-wall", "Solid", 1156, 586, 1180, 700),
	collider("pit-east-wall", "Solid", 1300, 586, 1324, 700),
	collider("red-gate", "TeamGate", 172, 452, 188, 560, "Red"),
	collider("red-roof", "Solid", 0, 440, 190, 452),
	collider("blue-gate", "TeamGate", 1430, 452, 1446, 560, "Blue"),
	collider("blue-roof", "Solid", 1428, 440, 1600, 452),
	collider("step-sample", "Solid", 244, 555, 280, 560),
	collider("west-approach", "Solid", 320, 520, 498, 560),
	collider("west-ledge", "OneWay", 445, 475, 616, 482),
	collider("center-ledge", "OneWay", 628, 430, 892, 437),
	collider("east-ledge", "OneWay", 903, 475, 1046, 482),
	collider("east-approach", "Solid", 1002, 520, 1148, 560),
	collider("pit-ledge", "OneWay", 1180, 550, 1210, 557),
}

local playerSpawns: { read [WorldCollision.Team]: { read x: number, read y: number } } = {
	Red = table.freeze({ x = 84, y = 536 }),
	Blue = table.freeze({ x = 1516, y = 536 }),
}

local spawnRooms: { read [WorldCollision.Team]: AABB.Bounds } = {
	Red = table.freeze(AABB.fromEdges(0, 452, 172, 560)),
	Blue = table.freeze(AABB.fromEdges(1446, 452, 1600, 560)),
}

return table.freeze({
	width = 1600,
	height = 700,
	colliders = table.freeze(colliders),
	spawnRooms = table.freeze(spawnRooms),
	playerSpawns = table.freeze(playerSpawns),
	killbox = table.freeze(AABB.fromEdges(1180, 625, 1300, 700)),
	dummySpawns = table.freeze({
		Target = table.freeze({ x = 792, y = 406, team = "Blue" }),
		Turret = table.freeze({ x = 1054, y = 496, team = "Blue" }),
		BurningAlly = table.freeze({ x = 372, y = 496, team = "Red" }),
	}),
})
