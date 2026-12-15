--!strict
-- Single immutable texture for glyphs, HUD chrome and player identification.
local Sheet = require("@game/ReplicatedStorage/Shared/Maps/PixelSheet")
local Atlas = require("./HudAtlas")
local assets = game:GetService("AssetService")
local UI = {}
local ok, texture = pcall(function()
	local s = Atlas.sheet
	local image = assert(assets:CreateEditableImage({Size=Vector2.new(s.w,s.h)}))
	image:WritePixelsBuffer(Vector2.zero,image.Size,Sheet.decode(s))
	return image
end)
if not ok then warn("HUD atlas unavailable, using native text", texture) end
UI.available = ok
local content = if ok then Content.fromObject(texture) else Content.none

function UI.region(label: ImageLabel, key: string)
	local rect = Atlas.sprites[key]
	label.ImageRectOffset = Vector2.new(rect[1],rect[2])
	label.ImageRectSize = Vector2.new(rect[3],rect[4])
end

function UI.image(parent: Instance, key: string, layer: number): ImageLabel
	local label = Instance.new("ImageLabel")
	label.Name = key
	label.BackgroundTransparency = 1
	label.ResampleMode = Enum.ResamplerMode.Pixelated
	label.ImageContent = content
	label.ZIndex = layer
	if key ~= "Glyph" then
		UI.region(label,key)
		label.Size = UDim2.fromOffset(label.ImageRectSize.X,label.ImageRectSize.Y)
	end
	label.Parent = parent
	return label
end

function UI.skin(panel: Frame, key: string)
	if not ok then return end
	panel.BackgroundTransparency = 1
	local border = panel:FindFirstChildOfClass("UIStroke")
	if border then border.Enabled = false end
	local art = UI.image(panel,key,panel.ZIndex)
	art.Size = UDim2.fromScale(1,1)
end

type Text = TextLabel | TextButton
local function bind(label: Text)
	local glyphs: {ImageLabel} = {}
	local queued = false
	local count = 0
	local lastValue: string? = nil
	local lastColor: Color3? = nil
	local lastAlpha = -1
	local lastBoxX, lastBoxY = -1, -1
	local lastSize, lastZ = -1, -1
	local lastAlign: Enum.TextXAlignment? = nil
	local lastWrapped = false
	local lastArcade: any = nil
	local lastFallback = false
	local function hide()
		for i=1,count do glyphs[i].Visible = false end
		count = 0
	end
	local function redraw()
		queued = false
		if not label.Parent or not label.Visible then return end
		local value = label.Text
		local box = label.AbsoluteSize
		local alpha = tonumber(label:GetAttribute("Fade")) or 0
		local color = label.TextColor3
		local size = label.TextSize
		local z = label.ZIndex
		local align = label.TextXAlignment
		local wrapped = label.TextWrapped
		local arcade = label:GetAttribute("Arcade")
		local function saveState(fellBack: boolean)
			lastValue, lastColor, lastAlpha = value, color, alpha
			lastBoxX, lastBoxY, lastSize, lastZ = box.X, box.Y, size, z
			lastAlign, lastWrapped, lastArcade, lastFallback = align, wrapped, arcade, fellBack
		end
		if value == lastValue and color == lastColor and alpha == lastAlpha
			and box.X == lastBoxX and box.Y == lastBoxY and size == lastSize and z == lastZ
			and align == lastAlign and wrapped == lastWrapped and arcade == lastArcade then
			return
		end
		if not lastFallback and count > 0 and value == lastValue
			and box.X == lastBoxX and box.Y == lastBoxY and size == lastSize
			and align == lastAlign and wrapped == lastWrapped and arcade == lastArcade then
			for i = 1, count do
				local tile = glyphs[i]
				if z ~= lastZ then tile.ZIndex = z end
				if alpha ~= lastAlpha then tile.ImageTransparency = alpha end
				if color ~= lastColor then tile.ImageColor3 = color end
			end
			saveState(false)
			return
		end
		local function fallback()
			hide()
			label.TextTransparency = alpha
			saveState(true)
		end
		-- Keep native shaping for player names outside the atlas, wrapped
		-- paragraphs and tabular text that needs fixed character widths.
		if box.X <= 0 or box.Y <= 0 or wrapped or value:find("[^ -~]") then
			fallback()
			return
		end
		local display = arcade or label.Name == "MapTitle"
			or (label.Name == "Title" and size >= 20) or label.Name=="Header"
		local face = if display then (if size>=25 then 6 else 5)
			elseif size>=20 then 4 elseif size>=16 then 3 elseif size>=13 then 2 else 1
		local width = 0
		local font = Atlas.fonts[face]
		while true do
			font = Atlas.fonts[face]
			width = 0
			for j=1,#value do
				local g = font.glyphs[string.byte(value,j)-31]
				if g[6]==0 then
					width=math.huge
					break
				end
				width += g[6]
			end
			if width <= box.X+1 and font.height <= box.Y then break end
			if face == 1 then
				fallback()
				return
			end
			face -= 1
		end
		label.TextTransparency = 1
		local x = if align == Enum.TextXAlignment.Left then 0
			elseif align == Enum.TextXAlignment.Right then box.X-width else (box.X-width)/2
		local y = math.round((box.Y-font.height)/2)
		local used = 0
		for j=1,#value do
			local g = font.glyphs[string.byte(value,j)-31]
			if g[3]>0 then
				used += 1
				local tile = glyphs[used]
				if not tile then
					tile = UI.image(label,"Glyph",z)
					glyphs[used] = tile
				end
				tile.Visible = true
				tile.ZIndex = z
				tile.ImageTransparency = alpha
				tile.ImageColor3 = color
				tile.ImageRectOffset = Vector2.new(g[1],g[2])
				tile.ImageRectSize = Vector2.new(g[3],g[4])
				tile.Size = UDim2.fromOffset(g[3],g[4])
				tile.Position = UDim2.fromOffset(math.round(x),y+g[5])
			end
			x += g[6]
		end
		for j=used+1,count do glyphs[j].Visible=false end
		count = used
		saveState(false)
	end
	local function dirty()
		if not queued then
			queued = true
			task.defer(redraw)
		end
	end
	for _,key in {"Text","TextColor3","TextSize","TextXAlignment","TextWrapped","AbsoluteSize","ZIndex","Visible"} do
		label:GetPropertyChangedSignal(key):Connect(dirty)
	end
	label:GetAttributeChangedSignal("Fade"):Connect(dirty)
	label:GetAttributeChangedSignal("Arcade"):Connect(dirty)
	dirty()
end

function UI.install(gui: ScreenGui)
	if not ok then return end
	gui.DescendantAdded:Connect(function(item)
		if (item:IsA("TextLabel") or item:IsA("TextButton")) and not item:GetAttribute("PixelBound") then
			item:SetAttribute("PixelBound",true)
			bind(item)
		end
	end)
	gui.Destroying:Once(function() texture:Destroy() end)
end
return UI
