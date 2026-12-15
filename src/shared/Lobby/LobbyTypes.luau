--!strict

local MapTypes = require("../Maps/MapTypes")

export type ServerEntry = {
	serverId: string,
	accessCode: string?,
	roomName: string,
	hostName: string,
	mapId: string,
	mode: MapTypes.GameMode,
	humanCount: number,
	botCount: number,
	maxPlayers: number,
	isPrivate: boolean,
	joinCode: string,
	updatedAt: number,
	isCurrentServer: boolean?,
	isStudioMock: boolean?,
}

export type HostRoomConfig = {
	roomName: string,
	mapId: string,
	mode: MapTypes.GameMode?,
	useRotation: boolean,
	maxPlayers: number,
	autofillBots: number,
	isPrivate: boolean,
	roundsPerMap: number,
}

export type BrowserFilter = {
	query: string?,
	mode: MapTypes.GameMode?,
	hidePrivate: boolean?,
	hideFull: boolean?,
	hideEmpty: boolean?,
}

return table.freeze({})
