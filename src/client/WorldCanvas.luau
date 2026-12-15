--!strict

-- One EditableImage for every procedural body and goo effect. Roblox displays one EditableImage
-- update per frame, so compositing everything here gives every body a 60 Hz update.

local AssetService = game:GetService("AssetService")

local Compositor = require("@game/ReplicatedStorage/Shared/Void/VoidCompositor")
local Camera2D = require("./Camera2D")

local MAX_SIZE = 512
local MARGIN = 32

local WorldCanvas = {}

function WorldCanvas.new(parent: Frame)
	local label = Instance.new("ImageLabel")
	label.Name = "ProceduralBodies"
	label.BackgroundTransparency = 1
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	label.ZIndex = 4
	label.Parent = parent

	local image: EditableImage? = nil
	local comp: Compositor.Compositor? = nil
	local width, height = 0, 0
	local originX, originY = 0, 0
	local lastPosX, lastPosY, lastZoom = math.huge, math.huge, -1
	local lastUploadW, lastUploadH = 0, 0
	local failed = false
	local uploadWarned = false

	parent.Destroying:Once(function()
		label.ImageContent = Content.none
		if image then
			image:Destroy()
		end
	end)

	local function ensure(viewWidth: number, viewHeight: number): Compositor.Compositor?
		local wantW = math.min(MAX_SIZE, math.ceil(viewWidth * 0.5) + MARGIN * 2)
		local wantH = math.min(MAX_SIZE, math.ceil(viewHeight * 0.5) + MARGIN * 2)
		if comp and wantW <= width and wantH <= height then
			return comp
		end
		if failed then
			return nil
		end
		local ok, result = pcall(function()
			return AssetService:CreateEditableImage({ Size = Vector2.new(wantW, wantH) })
		end)
		if not ok or not result then
			failed = true
			warn("Relic Arena: EditableImage unavailable, so procedural bodies are hidden.", result)
			return nil
		end
		if image then
			image:Destroy()
		end
		image = result
		label.ImageContent = Content.fromObject(result)
		width, height = wantW, wantH
		comp = Compositor.new(wantW, wantH, 1)
		originX, originY = math.huge, math.huge
		lastPosX, lastPosY, lastZoom = math.huge, math.huge, -1
		return comp
	end

	-- Start a frame for the camera view. The canvas stays anchored in world space and only
	-- re-centers when the view nears an edge.
	local function begin(view: Camera2D.View, viewport: Vector2): Compositor.Compositor?
		if viewport.X <= 0 or viewport.Y <= 0 then
			return nil
		end
		local zoom = view.zoom
		local viewX, viewY = -view.offset.X / zoom, -view.offset.Y / zoom
		local viewW, viewH = viewport.X / zoom, viewport.Y / zoom
		local c = ensure(viewW, viewH)
		if not c then
			return nil
		end
		local worldW = width * 2
		local worldH = height * 2
		if viewX < originX or viewY < originY or viewX + viewW > originX + worldW or viewY + viewH > originY + worldH then
			originX = math.floor((viewX + viewW * 0.5 - worldW * 0.5) * 0.5) * 2
			originY = math.floor((viewY + viewH * 0.5 - worldH * 0.5) * 0.5) * 2
		end
		Compositor.begin(c, originX, originY)
		if originX ~= lastPosX or originY ~= lastPosY or zoom ~= lastZoom then
			label.Position = UDim2.fromOffset(originX * zoom, originY * zoom)
			if zoom ~= lastZoom or lastPosX == math.huge then
				label.Size = UDim2.fromOffset(worldW * zoom, worldH * zoom)
			end
			lastPosX, lastPosY, lastZoom = originX, originY, zoom
		end
		return c
	end

	local function finish()
		local c, target = comp, image
		if not c or not target then
			lastUploadW, lastUploadH = 0, 0
			return
		end
		local rect = Compositor.finish(c)
		if not rect then
			lastUploadW, lastUploadH = 0, 0
			return
		end
		local x0 = math.clamp(math.floor(rect.x0), 0, width - 1)
		local y0 = math.clamp(math.floor(rect.y0), 0, height - 1)
		local x1 = math.clamp(math.floor(rect.x1), 0, width - 1)
		local y1 = math.clamp(math.floor(rect.y1), 0, height - 1)
		if x1 < x0 or y1 < y0 then
			lastUploadW, lastUploadH = 0, 0
			return
		end
		local w = x1 - x0 + 1
		local h = y1 - y0 + 1
		lastUploadW, lastUploadH = w, h
		local safeRect: Compositor.Rect = { x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
		local ok, err = pcall(function()
			target:WritePixelsBuffer(Vector2.new(x0, y0), Vector2.new(w, h), Compositor.extractReusable(c, safeRect))
		end)
		if not ok and not uploadWarned then
			uploadWarned = true
			warn("Relic Arena: WorldCanvas upload failed:", err, x0, y0, w, h)
		end
	end

	local function clear()
		local c, target = comp, image
		if c then
			Compositor.begin(c, 0, 0)
			Compositor.finish(c)
			buffer.fill(c.pixels, 0, 0)
			if target then
				target:WritePixelsBuffer(Vector2.zero, Vector2.new(width, height), c.pixels)
			end
		end
		originX, originY = math.huge, math.huge
		lastPosX, lastPosY, lastZoom = math.huge, math.huge, -1
		lastUploadW, lastUploadH = 0, 0
	end

	return {
		begin = begin,
		finish = finish,
		clear = clear,
		available = function() return not failed end,
		lastUploadSize = function() return lastUploadW, lastUploadH end,
	}
end

return WorldCanvas
