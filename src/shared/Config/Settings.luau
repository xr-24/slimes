--!strict

export type ControlsConfig = {
	MoveLeft: string,
	MoveRight: string,
	Jump: string,
	Drop: string,
	CoreMenu: string,
	TeamMenu: string,
	Spectate: string,
	Scoreboard: string,
	Pause: string,
	Debug: string,
}

export type GameplayConfig = {
	enablePrediction: boolean,
	showKillFeed: boolean,
	showHints: boolean,
	cameraSmoothing: boolean,
}

export type AudioConfig = {
	masterVolume: number,
	sfxVolume: number,
	uiVolume: number,
}

export type VideoConfig = {
	pixelSnap: boolean,
	screenShake: boolean,
	showFps: boolean,
}

export type SettingsData = {
	controls: ControlsConfig,
	gameplay: GameplayConfig,
	audio: AudioConfig,
	video: VideoConfig,
}

local Settings = {}

Settings.ControlOrder = table.freeze({
	{ key = "MoveLeft", label = "Move Left" },
	{ key = "MoveRight", label = "Move Right" },
	{ key = "Jump", label = "Jump" },
	{ key = "Drop", label = "Drop / Shift to cycle" },
	{ key = "CoreMenu", label = "Core Selector" },
	{ key = "TeamMenu", label = "Switch Team" },
	{ key = "Spectate", label = "Toggle Spectate" },
	{ key = "Scoreboard", label = "Scoreboard" },
	{ key = "Pause", label = "Pause Menu" },
	{ key = "Debug", label = "Debug Overlay" },
})

local DEFAULT_CONTROLS: ControlsConfig = {
	MoveLeft = "A",
	MoveRight = "D",
	Jump = "W",
	Drop = "S",
	CoreMenu = "B",
	TeamMenu = "T",
	Spectate = "G",
	Scoreboard = "Tab",
	Pause = "M",
	Debug = "F3",
}

function Settings.defaults(): SettingsData
	return {
		controls = table.clone(DEFAULT_CONTROLS),
		gameplay = {
			enablePrediction = true,
			showKillFeed = true,
			showHints = true,
			cameraSmoothing = true,
		},
		audio = {
			masterVolume = 0.8,
			sfxVolume = 0.8,
			uiVolume = 0.7,
		},
		video = {
			pixelSnap = true,
			screenShake = true,
			showFps = false,
		},
	}
end

local function clampVol(v: unknown, fallback: number): number
	if type(v) ~= "number" or v ~= v then
		return fallback
	end
	return math.clamp(math.round(v * 100) / 100, 0, 1)
end

local function boolOr(v: unknown, fallback: boolean): boolean
	if type(v) == "boolean" then
		return v
	end
	return fallback
end

local function keyOr(v: unknown, fallback: string): string
	if type(v) == "string" and #v > 0 and #v <= 24 then
		return v
	end
	return fallback
end

function Settings.sanitize(raw: unknown): SettingsData
	local out = Settings.defaults()
	if type(raw) ~= "table" then
		return out
	end
	local tbl = raw :: { [string]: unknown }
	if type(tbl.controls) == "table" then
		local c = tbl.controls :: { [string]: unknown }
		local dst = out.controls :: { [string]: string }
		for k, defVal in DEFAULT_CONTROLS :: { [string]: string } do
			local key = keyOr(c[k], defVal)
			-- Migrate legacy Space/W jump bindings. Space is reserved.
			dst[k] = if key == "Space" then defVal else key
		end
	end
	if type(tbl.gameplay) == "table" then
		local g = tbl.gameplay :: { [string]: unknown }
		out.gameplay.enablePrediction = boolOr(g.enablePrediction, out.gameplay.enablePrediction)
		out.gameplay.showKillFeed = boolOr(g.showKillFeed, out.gameplay.showKillFeed)
		out.gameplay.showHints = boolOr(g.showHints, out.gameplay.showHints)
		out.gameplay.cameraSmoothing = boolOr(g.cameraSmoothing, out.gameplay.cameraSmoothing)
	end
	if type(tbl.audio) == "table" then
		local a = tbl.audio :: { [string]: unknown }
		out.audio.masterVolume = clampVol(a.masterVolume, out.audio.masterVolume)
		out.audio.sfxVolume = clampVol(a.sfxVolume, out.audio.sfxVolume)
		out.audio.uiVolume = clampVol(a.uiVolume, out.audio.uiVolume)
	end
	if type(tbl.video) == "table" then
		local v = tbl.video :: { [string]: unknown }
		out.video.pixelSnap = boolOr(v.pixelSnap, out.video.pixelSnap)
		out.video.screenShake = boolOr(v.screenShake, out.video.screenShake)
		out.video.showFps = boolOr(v.showFps, out.video.showFps)
	end
	return out
end

function Settings.clone(data: SettingsData): SettingsData
	return Settings.sanitize(data)
end

return Settings
