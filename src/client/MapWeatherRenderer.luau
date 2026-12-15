--!strict

local AABB = require("@game/ReplicatedStorage/Shared/Math/AABB")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local MapTypes = require("@game/ReplicatedStorage/Shared/Maps/MapTypes")
local Camera2D = require("./Camera2D")

type Drop = {
	frame: Frame,
	wx: number,
	wy: number,
	vx: number,
	vy: number,
	phase: number,
	visible: boolean,
}

local MapWeatherRenderer = {}

local function hexToColor(hex: number): Color3
	return Color3.fromHex(string.format("%06X", hex))
end

local function isIndoor(x: number, y: number, regions: { read [number]: AABB.Bounds }): boolean
	for _, r in regions do
		if AABB.contains(r, x, y) then
			return true
		end
	end
	return false
end

function MapWeatherRenderer.new(viewport: Frame)
	local container = Instance.new("Frame")
	container.Name = "MapWeather"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.BorderSizePixel = 0
	container.ZIndex = 6
	container.Visible = false
	container.Parent = viewport

	local pool: { Drop } = {}
	local activeKind = "none"
	local activeRevision = -1

	local function resetPool(w: MapTypes.SggWeather?)
		for _, p in pool do
			p.frame:Destroy()
		end
		table.clear(pool)
		if not w or w.kind == "none" then
			container.Visible = false
			activeKind = "none"
			return
		end

		activeKind = w.kind
		container.Visible = true
		local countMul = if w.intensity == "light" then 24 elseif w.intensity == "heavy" then 56 elseif w.intensity == "storm" then 72 else 40
		if w.kind == "fireflies" then
			countMul = math.clamp(math.round(w.fireflyDensity * 0.55), 14, 56)
		end

		local windX = if w.wind == "left" then -140 elseif w.wind == "right" then 140 else 0
		if w.kind == "rain" then
			windX -= 45
		end
		local color = if w.kind == "rain"
			then hexToColor(w.rainColor)
			elseif w.kind == "fireflies" then hexToColor(w.fireflyColor)
			elseif w.kind == "leaves" then Color3.fromRGB(204, 118, 66)
			else Color3.fromRGB(236, 244, 255)

		for i = 1, countMul do
			local f = Instance.new("Frame")
			f.BorderSizePixel = 0
			f.BackgroundColor3 = color
			f.ZIndex = 6
			if w.kind == "rain" then
				f.Size = UDim2.fromOffset(2, 11)
				f.BackgroundTransparency = 0.25
			elseif w.kind == "fireflies" then
				f.Size = UDim2.fromOffset(4, 4)
				f.BackgroundTransparency = 0.1
			else
				f.Size = UDim2.fromOffset(3, 3)
				f.BackgroundTransparency = 0.15
			end
			f.Parent = container
			local vy = if w.kind == "rain" then 520 + (i % 5) * 45
				elseif w.kind == "snow" then 55 + (i % 4) * 14
				elseif w.kind == "leaves" then 45 + (i % 5) * 12
				else ((i % 3) - 1) * 14
			table.insert(pool, {
				frame = f,
				wx = ((i * 197) % 1600),
				wy = ((i * 113) % 900),
				vx = windX + ((i % 7) - 3) * 10,
				vy = vy,
				phase = i * 0.73,
				visible = true,
			})
		end
	end

	local function draw(view: Camera2D.View, dt: number, now: number)
		local sgg = Arena.sgg
		local weather: MapTypes.SggWeather? = if sgg then sgg.weather else nil
		if activeRevision ~= Arena.revision or (weather and weather.kind or "none") ~= activeKind then
			activeRevision = Arena.revision
			resetPool(weather)
		end
		if not weather or weather.kind == "none" or #pool == 0 then
			return
		end

		local vpSize = viewport.AbsoluteSize
		local zoom = math.max(0.01, view.zoom)
		local worldLeft = -view.offset.X / zoom
		local worldTop = -view.offset.Y / zoom
		local worldW = math.max(200, vpSize.X / zoom)
		local worldH = math.max(200, vpSize.Y / zoom)
		local regions = if sgg then sgg.indoorRegions else {}
		local hasRegions = #regions > 0
		local isFireflies = weather.kind == "fireflies"

		for _, drop in pool do
			drop.wx = (drop.wx + drop.vx * dt) % worldW
			drop.wy = (drop.wy + drop.vy * dt) % worldH
			local nextVisible = true
			if hasRegions then
				local gx = worldLeft + drop.wx
				local gy = worldTop + drop.wy
				nextVisible = not isIndoor(gx, gy, regions)
			end
			if nextVisible ~= drop.visible then
				drop.visible = nextVisible
				drop.frame.Visible = nextVisible
			end
			if nextVisible then
				drop.frame.Position = UDim2.fromOffset(drop.wx * zoom, drop.wy * zoom)
				if isFireflies then
					local pulse = 0.5 + 0.5 * math.sin(now * 3.2 + drop.phase)
					drop.frame.BackgroundTransparency = 0.1 + 0.75 * (1 - pulse)
				end
			end
		end
	end

	return {
		draw = draw,
		clear = function()
			resetPool(nil)
		end,
		destroy = function()
			resetPool(nil)
			container:Destroy()
		end,
	}
end

return MapWeatherRenderer
