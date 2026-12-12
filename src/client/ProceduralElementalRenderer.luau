--!strict

local AssetService = game:GetService("AssetService")

local PaletteRegistry = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local PlayerState = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local CombatState = require("@game/ReplicatedStorage/Shared/Sim/CombatState")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local ElementalFluid = require("./ElementalFluid")

local SIZE = 64
local IMAGE_SIZE = Vector2.new(SIZE, SIZE)
local ART_ORIGIN = Vector2.new(32, 32)
local FRAME_TIME = 1 / 60

local Renderer = {}

local function rgba(rgb: number): number
	return bit32.bor(
		bit32.rshift(rgb, 16),
		bit32.band(rgb, 0x00FF00),
		bit32.lshift(bit32.band(rgb, 0xFF), 16),
		0xFF000000
	)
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

	local fluid = ElementalFluid.new()

	parent.Destroying:Once(function()
		image.ImageContent = Content.none
		if editable then
			editable:Destroy()
		end
	end)

	local elapsed = 0
	local pendingUpload = false
	local initialized = false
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
			marker.Position = UDim2.fromOffset(math.round(position.X), math.round(feet.Y - (if crawling then 20 else 53) * unit - 6))
			marker.Text = string.format("%s  %d/%d", dummyName or "", math.ceil(combat.hp), Relics.Forms[state.formId].maxHealth)
		end
		if fallback then
			local width = (if crawling then 32 else 23) * unit
			local height = (if crawling then 12 elseif state.formId == "Base" then 32 else 43) * unit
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
		elapsed = math.min(elapsed + dt, 0.1)
		local ticks = math.min(math.floor(elapsed / FRAME_TIME), 6)
		elapsed %= FRAME_TIME
		local pose: ElementalFluid.Pose = {
			embers = state.formId == "Embers",
			crawl = crawling,
			split = state.split,
			grounded = state.grounded,
			vx = state.vx,
			vy = state.vy,
			facing = if aim.X < 0 then -1 else 1,
			fire = combat.flame > 0,
			burst = combat.burst,
		}
		for _ = 1, math.max(ticks, if initialized then 0 else 1) do
			fluid.step(pose)
			pendingUpload = true
			initialized = true
		end
		lastForm, lastTeam = state.formId, state.team
		if upload and (pendingUpload or changed) then
			editable:WritePixelsBuffer(Vector2.zero, IMAGE_SIZE, fluid.rasterize(colors))
			pendingUpload = false
		end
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
