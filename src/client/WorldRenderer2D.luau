--!strict

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local MapArt = require("./MapArtRenderer")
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
	local created: { Instance } = {}
	local lastZoom = 0
	local builtRevision = -1
	local mountedArtId: string? = nil
	local artMount: { draw: (Camera2D.View) -> (), destroy: () -> () }? = nil
	local function release()
		if artMount then
			artMount.destroy()
		end
		artMount = nil
		mountedArtId = nil
	end
	scene.Destroying:Once(release)

	local function addTile(name: string, bounds: AABB.Bounds, rgb: number, layer: number): Frame
		local tile = Instance.new("Frame")
		tile.Name = name
		tile.BorderSizePixel = 0
		tile.BackgroundColor3 = Color3.fromHex(string.format("%06X", rgb))
		tile.ZIndex = layer
		tile.Parent = scene
		table.insert(tiles, { view = tile, bounds = bounds })
		table.insert(created, tile)
		return tile
	end

	local function rebuild()
		local sgg = Arena.sgg
		local artId: string? = if sgg and sgg.artId then sgg.artId elseif Arena.id == "ctf_vesper" then "ctf_vesper" else nil
		if artMount and mountedArtId == artId then
			builtRevision = Arena.revision
			return
		end
		release()
		for _, item in created do
			item:Destroy()
		end
		table.clear(created)
		table.clear(tiles)
		lastZoom = 0
		builtRevision = Arena.revision

		local theme = Arena.theme
		parent.BackgroundColor3 = Color3.fromHex(string.format("%06X", theme.sky))

		if artId then
			local defaultScale = if sgg and sgg.artScale then sgg.artScale else 2
			local defaultCenter = if sgg and sgg.parallaxCenter then sgg.parallaxCenter
				elseif artId == "ctf_vesper" then { x = 2229, y = 807 } else nil
			artMount = MapArt.mount(scene, parent, artId, defaultScale, defaultCenter)
			if artMount then
				mountedArtId = artId
				return
			end
		end
		if Arena.hill then
			local stepCount = math.max(1, math.floor(Arena.width / 40) - 1)
			local seed = Arena.pillarSeed
			for i = 0, stepCount do
				local x = i * 40
				local top = 478 - (i * seed % 11) * 16
				addTile("Pillar", AABB.fromEdges(x, top, x + 38, 560), theme.pillar, 1)
				addTile("Cap", AABB.fromEdges(x, top, x + 38, top + 3), theme.pillarCap, 1)
			end
			for side = 0, 1 do
				local room = if side == 0 then Arena.spawnRooms.Red else Arena.spawnRooms.Blue
				addTile("Sanctuary", room, if side == 0 then 0x392A32 else 0x20364D, 2)
				local spawn = if side == 0 then Arena.playerSpawns.Red else Arena.playerSpawns.Blue
				local x = spawn.x
				for _, b in { AABB.fromEdges(x - 9, 485, x + 9, 491), AABB.fromEdges(x - 3, 479, x + 3, 497) } do
					addTile("Resupply", b, if side == 0 then 0xDA8070 else 0x68ADE1, 3)
				end
			end
		end

		for _, collider in Arena.colliders do
			local b = collider.bounds
			if collider.id == "ceiling" or b.right <= 0 or b.left >= Arena.width then
				continue
			end
			local ledge, gate = collider.kind == "OneWay", collider.kind == "TeamGate"
			local edge = if gate then (if collider.passTeam == "Red" then 0xFA826A else 0x71BCFF)
				elseif ledge then theme.ledgeEdge else theme.solidEdge
			local tile = addTile(collider.id, b, if gate then edge elseif ledge then theme.ledge else theme.solid, 3)
			if gate then
				tile.BackgroundTransparency = 0.76
				for y = b.top, b.bottom - 3, 9 do
					addTile("Seal", AABB.fromEdges(b.left + 3, y, b.left + 5, y + 4), edge, 4)
				end
			else
				addTile("Surface", AABB.fromEdges(b.left, b.top, b.right, b.top + (if Arena.hill then 2 else 1)), edge, 4)
				if Arena.hill then
					if ledge then
						for x = b.left + 4, b.right - 5, 12 do
							addTile("Drop", AABB.fromEdges(x, b.top + 4, x + 4, b.top + 5), edge, 4)
						end
					else
						addTile("Shadow", AABB.fromEdges(b.left, b.bottom - 4, b.right, b.bottom), theme.shadow, 4)
					end
				end
			end
		end
	end

	rebuild()

	local function draw(view: Camera2D.View)
		if builtRevision ~= Arena.revision then
			rebuild()
		end
		local zoom = view.zoom
		scene.Position = UDim2.fromOffset(view.offset.X, view.offset.Y)
		if artMount then
			artMount.draw(view)
			return
		end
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

	return {
		scene = scene,
		draw = draw,
		rebuild = rebuild,
	}
end

return WorldRenderer
