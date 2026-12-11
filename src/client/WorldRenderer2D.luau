--!strict

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local Palette = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local Camera2D = require("./Camera2D")

type Tile = {
	view: GuiObject,
	bounds: AABB.Bounds,
}

local WorldRenderer = {}

function WorldRenderer.new(parent: Frame)
	local scene = Instance.new("Frame")
	scene.Name = "World"
	scene.Size = UDim2.fromOffset(0, 0)
	scene.BackgroundTransparency = 1
	scene.Parent = parent

	local tiles: { Tile } = {}
	local function addTile(name: string, bounds: AABB.Bounds, rgb: number, layer: number): Frame
		local tile = Instance.new("Frame")
		tile.Name = name
		tile.BorderSizePixel = 0
		tile.BackgroundColor3 = Color3.fromHex(string.format("%06X", rgb))
		tile.ZIndex = layer
		tile.Parent = scene
		table.insert(tiles, { view = tile, bounds = bounds })
		return tile
	end

	local function addMarker(name: string, label: string, bounds: AABB.Bounds, color: Color3)
		local marker = Instance.new("TextLabel")
		marker.Name = name
		marker.Text = label
		marker.Font = Enum.Font.Code
		marker.TextColor3 = color
		marker.TextScaled = true
		marker.BackgroundTransparency = 1
		marker.ZIndex = 4
		marker.Parent = scene
		table.insert(tiles, { view = marker, bounds = bounds })
	end

	for x = 80, Arena.width - 1, 80 do
		addTile("Grid", AABB.fromEdges(x, 0, x + 1, Arena.height), 0x1C3039, 1)
	end
	for y = 40, Arena.height - 1, 40 do
		addTile("Grid", AABB.fromEdges(0, y, Arena.width, y + 1), 0x1C3039, 1)
	end

	local red, blue = Arena.spawnRooms.Red, Arena.spawnRooms.Blue
	addTile("RedRoom", red, 0x312531, 2)
	addTile("BlueRoom", blue, 0x1E3046, 2)
	addMarker("RedRoomMarker", "RED SPAWN", AABB.fromEdges(12, 462, 160, 471), Color3.fromRGB(241, 166, 150))
	addMarker("BlueRoomMarker", "BLUE SPAWN", AABB.fromEdges(1458, 462, 1588, 471), Color3.fromRGB(143, 204, 251))

	local pit = Arena.killbox
	addTile("Killbox", pit, 0x381F29, 2)
	addTile("KillboxLip", AABB.fromEdges(pit.left, pit.top, pit.right, pit.top + 2), 0xEF7D63, 3)
	for x = pit.left + 4, pit.right - 4, 12 do
		addTile("PitStripe", AABB.fromEdges(x, pit.top + 3, x + 5, pit.bottom), 0x502B34, 3)
	end
	addMarker("KillboxMarker", "KILLBOX", AABB.fromEdges(pit.left, pit.top + 14, pit.right, pit.top + 25), Color3.fromRGB(255, 189, 160))

	for _, collider in Arena.colliders do
		local bounds = collider.bounds
		local color = 0x304653
		local edge = 0x698694
		if collider.kind == "OneWay" then
			color, edge = 0x28535A, 0x66BDB6
		elseif collider.kind == "TeamGate" and collider.passTeam then
			local team = Palette.Embers[collider.passTeam]
			color, edge = team.shade, team.light
		end
		local tile = addTile(collider.id, bounds, color, 3)
		if collider.kind == "TeamGate" then
			tile.BackgroundTransparency = 0.34
		end

		local lip = AABB.fromEdges(bounds.left, bounds.top, bounds.right, bounds.top + 1)
		addTile(collider.id .. "Top", lip, edge, 4)
		if collider.kind == "OneWay" then
			for x = bounds.left + 3, bounds.right - 4, 12 do
				addTile("LedgeDash", AABB.fromEdges(x, bounds.bottom - 3, x + 4, bounds.bottom - 2), edge, 4)
			end
		end
	end

	local lastZoom = 0
	local function draw(view: Camera2D.View)
		local zoom = view.zoom
		scene.Position = UDim2.fromOffset(view.offset.X, view.offset.Y)
		if lastZoom == zoom then
			return
		end
		lastZoom = zoom
		for _, tile in tiles do
			local bounds = tile.bounds
			tile.view.Position = UDim2.fromOffset(bounds.left * zoom, bounds.top * zoom)
			tile.view.Size = UDim2.fromOffset((bounds.right - bounds.left) * zoom, (bounds.bottom - bounds.top) * zoom)
		end
	end

	return { scene = scene, draw = draw }
end

return WorldRenderer
