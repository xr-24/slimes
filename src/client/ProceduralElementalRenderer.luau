--!strict

local AssetService = game:GetService("AssetService")

local PaletteRegistry = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")

local SIZE = 64
local IMAGE_SIZE = Vector2.new(SIZE, SIZE)
local ART_ORIGIN = Vector2.new(32, 32)
local FRAME_TIME = 1 / 60

type Globule = {
	x: number,
	y: number,
	vx: number,
	vy: number,
	width: number,
	height: number,
}

local Renderer = {}

local function rgba(rgb: number): number
	return bit32.bor(
		bit32.rshift(rgb, 16),
		bit32.band(rgb, 0x00FF00),
		bit32.lshift(bit32.band(rgb, 0xFF), 16),
		0xFF000000
	)
end

local function pull(node: Globule, x: number, y: number, width: number, height: number, snap: boolean)
	if snap then
		node.x, node.y = x, y
		node.vx, node.vy = 0, 0
	else
		node.vx = (node.vx + (x - node.x) * 0.32) * 0.69
		node.vy = (node.vy + (y - node.y) * 0.32) * 0.69
		node.x += node.vx
		node.y += node.vy
	end
	node.width, node.height = width, height
end

local function rasterize(nodes: { Globule }, mask: buffer, pixels: buffer, colors: { number }, glow: number)
	buffer.fill(mask, 0, 0)
	buffer.fill(pixels, 0, 0)
	for y = 6, 58 do
		for x = 11, 52 do
			local field = 0
			for _, node in nodes do
				local dx = (x - node.x) / node.width
				local dy = (y - node.y) / node.height
				local weight = math.max(0, 1 - (dx * dx + dy * dy) * 0.42)
				field += weight * weight
			end
			if field >= 0.34 then
				local tone = if field > 1.56 - glow then 5 elseif field > 1.12 then 4 elseif field > 0.68 then 3 else 2
				buffer.writeu8(mask, y * SIZE + x, tone)
			end
		end
	end
	for y = 5, 59 do
		for x = 10, 53 do
			local index = y * SIZE + x
			local tone = buffer.readu8(mask, index)
			if tone == 0 and (
				buffer.readu8(mask, index - 1) ~= 0 or buffer.readu8(mask, index + 1) ~= 0
				or buffer.readu8(mask, index - SIZE) ~= 0 or buffer.readu8(mask, index + SIZE) ~= 0
			) then
				tone = 1
			end
			if tone > 0 then
				buffer.writeu32(pixels, index * 4, colors[tone])
			end
		end
	end
end

function Renderer.new(parent: Frame, dummyName: string?)
	local image = Instance.new("ImageLabel")
	image.Name = "ElementalSprite"
	image.BackgroundTransparency = 1
	image.ResampleMode = Enum.ResamplerMode.Pixelated
	image.ZIndex = 6
	image.Parent = parent

	local spark = Instance.new("Frame")
	spark.Name = "Afterburn"
	spark.Visible = false
	spark.BorderSizePixel = 0
	spark.BackgroundColor3 = Color3.fromRGB(255, 164, 84)
	spark.Rotation = 45
	spark.ZIndex = 7
	spark.Parent = parent

	local marker: TextLabel? = nil
	if dummyName then
		local label = Instance.new("TextLabel")
		label.Name = "DummyLabel"
		label.Font = Enum.Font.Code
		label.BackgroundTransparency = 1
		label.TextStrokeTransparency = 0.35
		label.TextColor3 = Color3.fromRGB(221, 232, 235)
		label.TextSize = 12
		label.AnchorPoint = Vector2.new(0.5, 1)
		label.Size = UDim2.fromOffset(165, 16)
		label.ZIndex = 8
		label.Parent = parent
		marker = label
	end

	local ok, result = pcall(function()
		return AssetService:CreateEditableImage({ Size = IMAGE_SIZE })
	end)
	local editable = if ok then result else nil

	local fallback: Frame? = nil
	if editable then
		image.ImageContent = Content.fromObject(editable)
	else
		local silhouette = Instance.new("Frame")
		silhouette.Name = "ElementalFallback"
		silhouette.BorderSizePixel = 0
		silhouette.ZIndex = 6
		silhouette.Parent = parent
		local outline = Instance.new("UIStroke")
		outline.Thickness = 2
		outline.Color = Color3.fromRGB(27, 24, 35)
		outline.Parent = silhouette
		fallback = silhouette
		warn("Relic Arena: EditableImage unavailable. Using the team-color silhouette.")
	end

	local mask = buffer.create(SIZE * SIZE)
	local pixels = buffer.create(SIZE * SIZE * 4)
	local nodes: { Globule } = {}
	for index = 1, 5 do
		nodes[index] = { x = 0, y = 0, vx = 0, vy = 0, width = 1, height = 1 }
	end

	parent.Destroying:Once(function()
		image.ImageContent = Content.none
		if editable then
			editable:Destroy()
		end
	end)

	local clock = 0
	local elapsed = 0
	local squash = 0
	local grounded = false
	local lastForm: string? = nil
	local lastTeam: string? = nil
	local colors = table.create(5, 0)
	local sparkTime = 0

	local function draw(
		state: PlayerState.State,
		combat: CombatState.State,
		position: Vector2,
		zoom: number,
		aim: Vector2,
		dt: number,
		upload: boolean
	)
		local palette = PaletteRegistry[state.formId][state.team]
		local crawling = state.formId == "Base" and (state.devolved or state.movementScale < 1)
		local unit = state.scale * zoom
		local feet = position + Vector2.new(0, 24 * unit)
		sparkTime += dt
		spark.Visible = combat.burn > 0
		if spark.Visible then
			spark.Position = UDim2.fromOffset(math.round(position.X + math.sin(sparkTime * 16) * 8 * unit),
				math.round(feet.Y - (31 + math.sin(sparkTime * 23) * 5) * unit))
			spark.Size = UDim2.fromOffset(3 * zoom, 3 * zoom)
		end
		if marker then
			marker.Position = UDim2.fromOffset(math.round(position.X), math.round(feet.Y - 42 * unit - 6))
			marker.Text = string.format("%s  %d/%d", dummyName or "", math.ceil(combat.hp), Relics.Forms[state.formId].maxHealth)
		end
		if fallback then
			local width = (if crawling then 21 else 15) * unit
			local height = (if crawling then 9 elseif state.formId == "Base" then 22 else 32) * unit
			fallback.Position = UDim2.fromOffset(math.round(feet.X - width * 0.5), math.round(feet.Y - height))
			fallback.Size = UDim2.fromOffset(math.round(width), math.round(height))
			fallback.BackgroundColor3 = Color3.fromHex(string.format("%06X", palette.body))
			return
		end
		if not editable then
			return
		end

		local origin = position - ART_ORIGIN * unit
		image.Position = UDim2.fromOffset(math.round(origin.X), math.round(origin.Y))
		image.Size = UDim2.fromOffset(math.round(SIZE * unit), math.round(SIZE * unit))

		local changed = lastForm ~= state.formId or lastTeam ~= state.team
		if changed then
			colors[1] = rgba(palette.rim)
			colors[2] = rgba(palette.shade)
			colors[3] = rgba(palette.body)
			colors[4] = rgba(palette.light)
			colors[5] = rgba(palette.core)
		end
		if state.grounded and not grounded and not changed then
			squash = 1
		end
		grounded = state.grounded
		elapsed = math.min(elapsed + dt, 0.1)
		if not upload or (elapsed < FRAME_TIME and not changed) then
			return
		end

		local ticks = math.min(math.floor(elapsed / FRAME_TIME), 6)
		elapsed %= FRAME_TIME
		local lean = math.clamp(state.vx / 85, -2.8, 2.8)
		local facing = if aim.X < 0 then -1 else 1
		local lift = math.clamp(-state.vy / 180, -1.4, 1.7)
		for index = 1, math.max(ticks, 1) do
			local snap = changed and index == 1
			clock += FRAME_TIME
			squash *= 0.84
			local flicker = math.sin(clock * 26)
			local bob = math.sin(clock * 5)
			if state.formId == "Embers" then
				pull(nodes[1], 32, 49 + squash, 6.1 + squash, 6.1 - squash, snap)
				pull(nodes[2], 32 + lean, 41 + squash, 6.5 + squash, 9.4 + lift, snap)
				pull(nodes[3], 32 + lean * 1.6, 31 - lift + squash, 5.4, 8 + flicker, snap)
				pull(nodes[4], 28 + lean * 1.8, 26 + flicker * 2, 2.1, 5, snap)
				pull(nodes[5], 36 + lean * 1.6, 27 - flicker * 2, 2.7, 5.6, snap)
			elseif crawling and state.split then
				pull(nodes[1], 32, 52, 9, 3, snap)
				pull(nodes[2], 25, 49 + bob, 4.3, 5.2, snap)
				pull(nodes[3], 39, 49 - bob, 4.3, 5.2, snap)
				pull(nodes[4], 22, 53, 4.8, 2.5, snap)
				pull(nodes[5], 42, 53, 4.8, 2.5, snap)
			elseif crawling then
				pull(nodes[1], 32, 51, 8.3, 4.5, snap)
				pull(nodes[2], 32 + facing * 5, 50, 5.6, 4.6 + bob, snap)
				pull(nodes[3], 32 + facing * 8, 50, 3.9, 3.3, snap)
				pull(nodes[4], 32 - facing * 6, 53, 4.8, 2.7, snap)
				pull(nodes[5], 32 - facing * 11, 53, 2.6, 1.5, snap)
			else
				pull(nodes[1], 32, 49 + squash, 7 + squash, 6 - squash, snap)
				pull(nodes[2], 32 + lean, 43 + squash, 7.3 + squash, 7.5 + lift, snap)
				pull(nodes[3], 32 + lean + facing * 2.5, 35 + bob + squash, 5.4, 6.4 + lift, snap)
				pull(nodes[4], 28 - lean, 47 - bob, 4, 4.4, snap)
				pull(nodes[5], 32 - lean * 2 - facing * 5, 51 + bob, 2.7, 2.2, snap)
			end
		end
		lastForm, lastTeam = state.formId, state.team
		rasterize(nodes, mask, pixels, colors, if combat.flame > 0 then 0.32 else 0)
		editable:WritePixelsBuffer(Vector2.zero, IMAGE_SIZE, pixels)
	end

	return {
		draw = draw,
		usesEditableImage = editable ~= nil,
		setVisible = function(visible: boolean)
			image.Visible = visible and editable ~= nil
			if fallback then
				fallback.Visible = visible
			end
			if marker then
				marker.Visible = visible
			end
			if not visible then
				spark.Visible = false
			end
		end,
	}
end

return Renderer
