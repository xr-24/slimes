--!strict

local AABB = require("../Math/AABB")
local WorldCollision = require("../Sim/WorldCollision")

export type GameMode = "KOTH" | "TDM" | "FFA" | "Practice"

export type Point2D = {
	read x: number,
	read y: number,
}

export type PickupSite = {
	read x: number,
	read y: number,
	read kind: "Side" | "Prime",
}

export type ExtendedSite = PickupSite & {
	read form: string?,
}

export type SpawnPool = {
	read Red: { read [number]: Point2D },
	read Blue: { read [number]: Point2D },
	read Free: { read [number]: Point2D },
}

export type MapTheme = {
	read sky: number,
	read pillar: number,
	read pillarCap: number,
	read solid: number,
	read solidEdge: number,
	read ledge: number,
	read ledgeEdge: number,
	read shadow: number,
}

export type SggLighting = {
	read preset: string,
	read skyTint: number,
	read groundTint: number,
	read brightness: number,
	read glow: number,
	read effectLights: number,
	read playerLight: number,
	read playerRange: number,
	read effectRange: number,
	read vignette: number,
	read pulse: number,
	read banded: boolean,
	read bandSteps: number,
	read bandPixel: number,
	read skyReach: number,
	read rimLight: number,
	read rimWidth: number,
	read rimWrap: number,
	read rimColorMode: string,
	read rimSource: string,
	read rimCustomColor: number,
	read rimOpacity: number,
	read castShadow: number,
	read shadowDistance: number,
	read bodyShade: number,
	read bodySaturation: number,
	read beamHaze: number,
}

export type SggWeather = {
	read kind: "none" | "rain" | "snow" | "leaves" | "fireflies",
	read intensity: "light" | "medium" | "heavy" | "storm",
	read wind: "calm" | "left" | "right",
	read rainColor: number,
	read fireflyColor: number,
	read fireflyDensity: number,
	read fireflyGlow: number,
	read fireflyStyle: "fireflies" | "subtle",
}

export type SggLight = {
	read id: string,
	read x: number,
	read y: number,
	read color: number,
	read altColor: number,
	read altColor2: number,
	read radius: number,
	read intensity: number,
	read kind: "lamp" | "searchlight" | "laser",
	read flicker: "steady" | "flicker" | "pulse" | "siren",
	read falloff: "map" | "smooth" | "retro",
	read direction: number,
	read spread: number,
	read width: number,
	read haze: number,
	read motion: "none" | "sweep" | "spin",
	read arc: number,
	read speed: number,
	read phase: number,
	read beams: number,
	read fanSpread: number,
	read startOn: boolean,
	read onInput: string,
	read offInput: string,
	read toggleInput: string,
	read followInput: string,
	read colorInput: string,
	read fadeTime: number,
	read damage: boolean,
	read damagePerSecond: number,
	read burn: boolean,
	read damageTeam: string,
	read stopsAtPlayers: boolean,
}

export type SggEntity = {
	read id: string,
	read kind: "Killbox" | "Firebox" | "MedCabinet" | "HealthPack" | "JumpPad" | "Teleport" | "TeleportExit" | "Zipline" | "MovingPlatform" | "Damageable" | "GameplayMessage" | "GameplaySound" | "ScoreTrigger" | "RoundEnd" | "BotSpawn",
	read bounds: AABB.Bounds,
	read startActive: boolean?,
	read team: string?,
	read tag: string?,
	read targetTag: string?,
	read vx: number?,
	read vy: number?,
	read endX: number?,
	read endY: number?,
	read speed: number?,
	read topOffset: number?,
	read leftOffset: number?,
	read upspeed: number?,
	read downspeed: number?,
	read health: number?,
	read blockPlayers: boolean?,
	read logicInput: string?,
	read message: string?,
	read scoreChange: string?,
	read value: number?,
	read winner: string?,
}

export type SggLogicNode = {
	read id: string,
	read logicKey: string,
	read kind: "CpTrigger" | "PlayerTrigger" | "DamageTrigger" | "Gate" | "Not" | "RisingEdge" | "Latch" | "Timer" | "Oscillator" | "RoundEnd",
	read bounds: AABB.Bounds?,
	read extraBounds: { read [number]: AABB.Bounds }?,
	read gateType: ("and" | "or" | "xor")?,
	read inputKey: string?,
	read inputKey1: string?,
	read inputKey2: string?,
	read inputKey3: string?,
	read resetKey: string?,
	read startWhen: string?,
	read endWhen: string?,
	read team: string?,
	read requiredOwner: string?,
	read signalMode: string?,
	read maxFires: number?,
	read nodePriority: number?,
	read countdownSeconds: number?,
	read triggerOnStart: boolean?,
	read delayedTrue: boolean?,
	read delayedFalse: boolean?,
	read trueTime: number?,
	read falseTime: number?,
	read initialValue: boolean?,
	read autostart: boolean?,
	read damageableEntity: string?,
	read triggerBelowThreshold: boolean?,
	read triggerBelowPercent: number?,
	read triggerOnAnyDamage: boolean?,
	read anyDamageCooldown: number?,
	read triggerOnHeal: boolean?,
	read triggerWhenDestroyed: boolean?,
	read winner: string?,
}

export type SggLogicActivator = {
	read id: string,
	read behavior: "enable" | "disable" | "toggle",
	read targetId: string,
	read inputKey: string,
	read activateOnStart: boolean,
}

export type SggMapData = {
	read entities: { read [number]: SggEntity },
	read lights: { read [number]: SggLight },
	read indoorRegions: { read [number]: AABB.Bounds },
	read lighting: SggLighting?,
	read weather: SggWeather?,
	read logicNodes: { read [number]: SggLogicNode },
	read logicActivators: { read [number]: SggLogicActivator },
	read artId: string?,
	read artScale: number?,
	read parallaxCenter: Point2D?,
}

export type MapDefinition = {
	read id: string,
	read code: number,
	read displayName: string,
	read mode: GameMode,
	read author: string,
	read description: string,
	read width: number,
	read height: number,
	read hill: boolean,
	read colliders: { read [number]: WorldCollision.Collider },
	read platforms: { read [number]: WorldCollision.Collider },
	read point: AABB.Bounds,
	read ringCenter: Point2D,
	read upperBarY: number,
	read spawnRooms: { read [WorldCollision.Team]: AABB.Bounds },
	read playerSpawns: { read [WorldCollision.Team]: Point2D },
	read killbox: AABB.Bounds,
	read sites: { read [number]: PickupSite },
	read theme: MapTheme,
	read pillarSeed: number,
}

export type SggMapDefinition = MapDefinition & {
	read spawns: SpawnPool?,
	read supportedModes: { read [number]: GameMode }?,
	read sgg: SggMapData?,
	read worldScale: number?,
}

return table.freeze({})
