--!strict

local AssetService = game:GetService("AssetService")

local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local PixelSheet = require("@game/ReplicatedStorage/Shared/Maps/PixelSheet")
local MapArtRegistry = require("./MapArt/Registry")
local Camera = require("./Camera2D")

type Plane = {
	sheet: PixelSheet.ArtSheet,
	label: ImageLabel,
	copies: { ImageLabel },
	lastX: number,
	lastY: number,
	lastRepeat: number,
	lastCount: number,
}

local MapArtRenderer = {}

function MapArtRenderer.mount(
	scene: Frame,
	viewport: Frame,
	artId: string,
	defaultScale: number?,
	defaultCenter: { read x: number, read y: number }?
): { draw: (Camera.View) -> (), destroy: () -> () }?
	local manifest = MapArtRegistry.get(artId)
	if not manifest then
		return nil
	end

	local planes: { Plane } = {}
	local images: { EditableImage } = {}
	local function destroy()
		for _, plane in planes do
			for _, copy in plane.copies do
				copy:Destroy()
			end
			plane.label:Destroy()
		end
		for _, image in images do
			image:Destroy()
		end
		table.clear(planes)
		table.clear(images)
	end

	local ok, err = pcall(function()
		local parallaxOrder = 0
		for i, sheet in manifest do
			local size = Vector2.new(sheet.w, sheet.h)
			local image = assert(AssetService:CreateEditableImage({ Size = size }), "Insufficient image memory")
			table.insert(images, image)
			image:WritePixelsBuffer(Vector2.zero, size, PixelSheet.decode(sheet))
			local label = Instance.new("ImageLabel")
			label.Name = artId .. "_" .. tostring(i)
			label.BackgroundTransparency = 1
			label.ResampleMode = Enum.ResamplerMode.Pixelated
			label.ImageContent = Content.fromObject(image)
			local isFg = sheet.layer == "fg"
			if isFg then
				label.ZIndex = 5
			elseif sheet.fx == 1 then
				label.ZIndex = 3
			else
				parallaxOrder += 1
				label.ZIndex = -16 + parallaxOrder
			end
			if sheet.opacity then
				label.ImageTransparency = 1 - math.clamp(sheet.opacity, 0, 1)
			end
			label.Parent = scene
			local copies: { ImageLabel } = {}
			if sheet.fx ~= 1 and not isFg then
				for _ = 1, 2 do
					local copy = label:Clone()
					copy.ImageContent = label.ImageContent
					copy.Visible = false
					copy.Parent = scene
					table.insert(copies, copy)
				end
			end
			table.insert(planes, {
				sheet = sheet,
				label = label,
				copies = copies,
				lastX = math.huge,
				lastY = math.huge,
				lastRepeat = 0,
				lastCount = -1,
			})
		end
	end)

	if not ok then
		destroy()
		warn("Map art unavailable for " .. artId .. ", falling back to collision tiles.", err)
		return nil
	end

	local centerPt = defaultCenter or { x = Arena.width * 0.5, y = Arena.height * 0.5 }
	local previousOffset, previousSize, previousZoom = Vector2.zero, Vector2.zero, 0

	local function draw(view: Camera.View)
		local baseScale = defaultScale or 2
		local size = viewport.AbsoluteSize
		if previousOffset == view.offset and previousSize == size and previousZoom == view.zoom then
			return
		end
		local resized = previousZoom ~= view.zoom
		previousOffset, previousSize, previousZoom = view.offset, size, view.zoom

		for _, plane in planes do
			local s, l = plane.sheet, plane.label
			local sggExt = s :: any
			local pxScale: number = if type(sggExt.pxScale) == "number" then sggExt.pxScale else baseScale
			local scale = pxScale * view.zoom
			if s.fx == 1 or s.layer == "fg" then
				local tileW = s.w * scale
				local tileH = s.h * scale
				-- Vesper's packer stores deck offsets in texture pixels.
				local unit = if artId == "ctf_vesper" then scale else view.zoom
				local tileLeft = s.x * unit + view.offset.X
				local tileTop = s.y * unit + view.offset.Y
				local isVis = tileLeft + tileW >= -2 and tileLeft <= size.X + 2 and tileTop + tileH >= -2 and tileTop <= size.Y + 2
				if l.Visible ~= isVis then
					l.Visible = isVis
				end
				if resized then
					l.Size = UDim2.fromOffset(math.max(1, math.ceil(tileW)), math.max(1, math.ceil(tileH)))
					l.Position = UDim2.fromOffset(math.floor(s.x * unit), math.floor(s.y * unit))
				end
				continue
			end

			local repeatWidth = math.max(1, math.round(s.w * scale))
			if resized then
				l.Size = UDim2.fromOffset(repeatWidth, math.max(1, math.round(s.h * scale)))
			end

			local x: number
			local y: number
			if s.layer == "parallax" then
				local scaledW = s.w * scale
				local scaledH = s.h * scale
				local viewX = -view.offset.X
				local viewY = -view.offset.Y
				local xOrigin = viewX + size.X * 0.5 - scaledW * 0.5
				local yOrigin = viewY + size.Y * 0.5 - scaledH * 0.5
				local xParallax = if math.abs(s.fx) > 0.0001 then xOrigin / (s.fx * s.fx) else 0
				local yParallax = if math.abs(s.fy) > 0.0001 then yOrigin / (s.fy * s.fy) else 0
				x = xOrigin - xParallax
				y = yOrigin - yParallax
			else
				local center = (size * 0.5 - view.offset) / scale
				local halfW = s.w * 0.5
				local halfH = s.h * 0.5
				x = (center.X - halfW + s.x - (center.X - centerPt.x / pxScale) / (s.fx * s.fx)) * scale
				y = (center.Y - halfH + s.y - (center.Y - centerPt.y / pxScale) / (s.fy * s.fy)) * scale
			end

			x -= math.ceil((x + view.offset.X) / repeatWidth) * repeatWidth
			x, y = math.round(x), math.round(y)
			local n = math.max(0, math.ceil((size.X - view.offset.X - x) / repeatWidth) - 1)
			if not resized and x == plane.lastX and y == plane.lastY and repeatWidth == plane.lastRepeat and n == plane.lastCount then
				continue
			end
			plane.lastX = x
			plane.lastY = y
			plane.lastRepeat = repeatWidth
			plane.lastCount = n
			l.Position = UDim2.fromOffset(x, y)
			for i = 1, n do
				local clone = plane.copies[i]
				if not clone then
					clone = l:Clone()
					clone.ImageContent = l.ImageContent
					clone.Parent = scene
					plane.copies[i] = clone
				end
				if resized or not clone.Visible then
					clone.Size = l.Size
				end
				clone.Position = UDim2.fromOffset(x + i * repeatWidth, y)
				clone.Visible = true
			end
			for i = n + 1, #plane.copies do
				plane.copies[i].Visible = false
			end
		end
	end

	return {
		destroy = destroy,
		draw = draw,
	}
end

return MapArtRenderer
