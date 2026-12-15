--!strict
--!native

local AssetService = game:GetService("AssetService")

local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local MapTypes = require("@game/ReplicatedStorage/Shared/Maps/MapTypes")
local ProjectileSim = require("@game/ReplicatedStorage/Shared/Sim/ProjectileSim")
local Camera2D = require("./Camera2D")

local LW = 80
local LH = 45
local PIXELS = LW * LH

export type EmitterPoint = {
	x: number,
	y: number,
	color: number,
	radius: number,
	intensity: number,
}

type CulledLight = {
	px: number,
	py: number,
	pr2: number,
	invPr2: number,
	intensity: number,
	r: number,
	g: number,
	b: number,
	isCone: boolean,
	dirX: number,
	dirY: number,
	cosHalf: number,
	steps: number,
}

local MapLightingRenderer = {}

local function unpackRgb(hex: number): (number, number, number)
	return bit32.band(bit32.rshift(hex, 16), 0xFF),
		bit32.band(bit32.rshift(hex, 8), 0xFF),
		bit32.band(hex, 0xFF)
end

function MapLightingRenderer.new(viewport: Frame, worldScene: Frame)
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(LW, LH) })
	local buf = buffer.create(PIXELS * 4)
	local vigDist: { number } = table.create(PIXELS, 0)
	local litR: { number } = table.create(PIXELS, 0)
	local litG: { number } = table.create(PIXELS, 0)
	local litB: { number } = table.create(PIXELS, 0)
	local bestL: { number } = table.create(PIXELS, 0)
	for py = 0, LH - 1 do
		local vy = (py / LH - 0.5) * 2
		local vy2 = vy * vy
		local rowBase = py * LW
		for px = 0, LW - 1 do
			local vx = (px / LW - 0.5) * 2
			vigDist[rowBase + px + 1] = math.min(1, (vx * vx + vy2) * 0.5)
		end
	end
	local lastDrawAt = -1
	local lastCamX, lastCamY = 0, 0
	local lastRev = -1

	local label = Instance.new("ImageLabel")
	label.Name = "MapLighting"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.ZIndex = 7
	label.Visible = false
	label.ScaleType = Enum.ScaleType.Stretch
	if image then
		label.ImageContent = Content.fromObject(image)
	end
	label.Parent = viewport

	local laserBeams: { Frame } = {}
	local activeCount = 0

	local function ensureLaser(index: number): Frame
		local f = laserBeams[index]
		if not f then
			f = Instance.new("Frame")
			f.Name = "LaserBeam" .. tostring(index)
			f.BorderSizePixel = 0
			f.AnchorPoint = Vector2.new(0, 0.5)
			f.ZIndex = 8
			f.Parent = worldScene
			laserBeams[index] = f
		end
		f.Visible = true
		return f
	end

	local function clear()
		label.Visible = false
		lastDrawAt = -1
		lastRev = -1
		for i = 1, activeCount do
			if laserBeams[i] then
				laserBeams[i].Visible = false
			end
		end
		activeCount = 0
	end

	local function draw(
		view: Camera2D.View,
		now: number,
		playerEmitters: { EmitterPoint },
		effectEmitters: { EmitterPoint }
	)
		local sgg = Arena.sgg
		local cfg: MapTypes.SggLighting? = if sgg then sgg.lighting else nil
		local hasLasers = false
		if sgg then
			for _, l in sgg.lights do
				if l.kind == "laser" and Arena.activeEntities[l.id] ~= false then
					hasLasers = true
					break
				end
			end
		end

		if (not cfg or cfg.preset == "none") and not hasLasers then
			clear()
			return
		end

		local zoom = math.max(0.01, view.zoom)
		local vpSize = viewport.AbsoluteSize
		if vpSize.X < 4 or vpSize.Y < 4 then
			clear()
			return
		end

		local worldLeft = -view.offset.X / zoom
		local worldTop = -view.offset.Y / zoom
		local worldW = vpSize.X / zoom
		local worldH = vpSize.Y / zoom
		local worldRight = worldLeft + worldW
		local worldBottom = worldTop + worldH

		-- Render damaging/active laser beams directly in world space
		local laserUsed = 0
		if sgg and hasLasers then
			for _, l in sgg.lights do
				if l.kind == "laser" and Arena.activeEntities[l.id] ~= false then
					local beams = math.max(1, l.beams)
					local baseAng = math.rad(l.direction)
					if l.motion == "spin" then
						baseAng += now * math.rad(l.speed) + math.rad(l.phase)
					elseif l.motion == "sweep" then
						baseAng += math.sin(now * math.max(0.1, l.speed * 0.1) + math.rad(l.phase)) * math.rad(l.arc * 0.5)
					end
					local halfFan = math.rad(l.fanSpread) * 0.5
					local lr, lg, lb = unpackRgb(l.color)
					local beamColor = Color3.fromRGB(lr, lg, lb)
					for bi = 1, beams do
						local offAng = if beams == 1 then 0 else (-halfFan + (2 * halfFan) * (bi - 1) / (beams - 1))
						local ang = baseAng + offAng
						local dx = math.cos(ang) * l.radius
						local dy = math.sin(ang) * l.radius
						local hitT = ProjectileSim.worldHit("Red", l.x, l.y, dx, dy, 0) or 1
						local lenWorld = l.radius * hitT
						laserUsed += 1
						local frame = ensureLaser(laserUsed)
						frame.Position = UDim2.fromOffset(l.x * zoom, l.y * zoom)
						frame.Size = UDim2.fromOffset(math.max(2, lenWorld * zoom), math.max(2, l.width * zoom))
						frame.Rotation = math.deg(ang)
						frame.BackgroundColor3 = beamColor
						frame.BackgroundTransparency = if l.damage then 0.1 else (1 - math.clamp(l.haze / 100, 0, 1))
					end
				end
			end
		end
		for i = laserUsed + 1, activeCount do
			if laserBeams[i] then
				laserBeams[i].Visible = false
			end
		end
		activeCount = laserUsed

		if not image or not cfg or cfg.preset == "none" then
			label.Visible = false
			return
		end

		label.Visible = true
		label.ResampleMode = if cfg.banded then Enum.ResamplerMode.Pixelated else Enum.ResamplerMode.Default

		if lastRev == Arena.revision
			and lastDrawAt >= 0
			and math.abs(now - lastDrawAt) < 0.05
			and math.abs(worldLeft - lastCamX) < 20
			and math.abs(worldTop - lastCamY) < 20
		then
			return
		end
		lastDrawAt = now
		lastCamX, lastCamY = worldLeft, worldTop
		lastRev = Arena.revision

		local scaleX = LW / worldW
		local scaleY = LH / worldH

		local culled: { CulledLight } = {}
		local count = 0
		local maxLights = 28

		local function pushEmitter(wx: number, wy: number, wr: number, color: number, intensity: number, dirDeg: number, spreadDeg: number, falloffMode: string)
			if count >= maxLights or wr <= 1 or intensity <= 0 then
				return
			end
			if wx + wr < worldLeft or wx - wr > worldRight or wy + wr < worldTop or wy - wr > worldBottom then
				return
			end
			local pr = wr * scaleX
			local lr, lg, lb = unpackRgb(color)
			local isCone = spreadDeg < 355
			local rad = math.rad(dirDeg)
			local steps = 0
			if falloffMode == "retro" or (falloffMode == "map" and cfg.banded) then
				steps = cfg.bandSteps
			end
			count += 1
			culled[count] = {
				px = (wx - worldLeft) * scaleX,
				py = (wy - worldTop) * scaleY,
				pr2 = pr * pr,
				invPr2 = 1 / math.max(1, pr * pr),
				intensity = math.clamp(intensity / 100, 0, 1.5),
				r = lr,
				g = lg,
				b = lb,
				isCone = isCone,
				dirX = math.cos(rad),
				dirY = math.sin(rad),
				cosHalf = math.cos(math.rad(spreadDeg * 0.5)),
				steps = steps,
			}
		end

		if sgg then
			for _, l in sgg.lights do
				if Arena.activeEntities[l.id] == false then
					continue
				end
				if l.kind == "laser" then
					continue
				end
				local mod = 1
				if l.flicker == "flicker" then
					local hash = math.sin(now * 23 + l.x * 0.13) * 0.5 + math.sin(now * 41 + l.y * 0.17) * 0.5
					mod = 0.78 + 0.22 * hash
				elseif l.flicker == "pulse" then
					mod = 0.65 + 0.35 * math.sin(now * 3.5 + l.phase)
				elseif l.flicker == "siren" then
					mod = 1
				end
				local dirDeg = l.direction
				if l.flicker == "siren" or l.motion == "spin" then
					dirDeg += math.deg(now * math.rad(math.max(30, l.speed))) + l.phase
				elseif l.motion == "sweep" then
					dirDeg += math.sin(now * math.max(0.2, l.speed * 0.1) + math.rad(l.phase)) * l.arc * 0.5
				end
				pushEmitter(l.x, l.y, l.radius, l.color, l.intensity * mod, dirDeg, l.spread, l.falloff)
			end
		end

		if cfg.playerLight > 0 then
			local pr = 110 * (cfg.playerRange / 100)
			for _, pe in playerEmitters do
				pushEmitter(pe.x, pe.y, pr, pe.color, cfg.playerLight * pe.intensity, 0, 360, "map")
			end
		end

		if cfg.effectLights > 0 then
			local er = 85 * (cfg.effectRange / 100)
			for _, ee in effectEmitters do
				pushEmitter(ee.x, ee.y, ee.radius * (er / 85), ee.color, cfg.effectLights * ee.intensity, 0, 360, "map")
			end
		end

		local skyR, skyG, skyB = unpackRgb(cfg.skyTint)
		local grdR, grdG, grdB = unpackRgb(cfg.groundTint)
		local pulseOffset = if cfg.pulse > 0 then math.sin(now * 2.1) * (cfg.pulse / 100) * 0.12 else 0
		local baseDark = if cfg.brightness <= 100
			then math.clamp(1 - cfg.brightness / 100 + 0.12 + pulseOffset, 0.08, 0.86)
			else math.clamp(0.32 - (cfg.brightness - 100) / 500 + pulseOffset, 0.12, 0.38)
		local vigStrength = cfg.vignette / 100 * 0.45
		local skyReachFrac = cfg.skyReach / 100

		for py = 0, LH - 1 do
			local wyNorm = math.clamp((worldTop + (py / LH) * worldH) / math.max(1, Arena.height), 0, 1)
			local tintT = if wyNorm <= skyReachFrac then 0 else (wyNorm - skyReachFrac) / math.max(0.05, 1 - skyReachFrac)
			local ambR = skyR + (grdR - skyR) * tintT
			local ambG = skyG + (grdG - skyG) * tintT
			local ambB = skyB + (grdB - skyB) * tintT
			local rowBase = py * LW
			for px = 0, LW - 1 do
				local idx = rowBase + px + 1
				litR[idx] = ambR
				litG[idx] = ambG
				litB[idx] = ambB
				bestL[idx] = 0
			end
		end

		for i = 1, count do
			local cl = culled[i]
			local pr = math.sqrt(cl.pr2)
			local x0 = math.max(0, math.floor(cl.px - pr))
			local x1 = math.min(LW - 1, math.ceil(cl.px + pr))
			local y0 = math.max(0, math.floor(cl.py - pr))
			local y1 = math.min(LH - 1, math.ceil(cl.py + pr))
			for py = y0, y1 do
				local dy = py - cl.py
				local dy2 = dy * dy
				local rowBase = py * LW
				for px = x0, x1 do
					local dx = px - cl.px
					local d2 = dx * dx + dy2
					if d2 < cl.pr2 then
						local fall = 1 - d2 * cl.invPr2
						if cl.isCone and d2 > 0.25 then
							local invD = 1 / math.sqrt(d2)
							local dot = (dx * cl.dirX + dy * cl.dirY) * invD
							if dot < cl.cosHalf then
								fall = 0
							else
								fall *= math.clamp((dot - cl.cosHalf) / math.max(0.05, 1 - cl.cosHalf), 0, 1)
							end
						end
						if cl.steps > 0 and fall > 0 then
							fall = math.floor(fall * cl.steps) / cl.steps
						end
						local strength = fall * cl.intensity
						local idx = rowBase + px + 1
						if strength > bestL[idx] then
							local mix = math.min(1, strength * 0.75)
							local curR, curG, curB = litR[idx], litG[idx], litB[idx]
							litR[idx] = curR + (cl.r - curR) * mix
							litG[idx] = curG + (cl.g - curG) * mix
							litB[idx] = curB + (cl.b - curB) * mix
							bestL[idx] = strength
						end
					end
				end
			end
		end

		for idx = 0, PIXELS - 1 do
			local arrIdx = idx + 1
			local dark = math.min(0.92, baseDark + vigDist[arrIdx] * vigStrength)
			local alpha = math.clamp(dark * (1 - math.min(0.95, bestL[arrIdx])), 0, 0.94)
			local rByte = math.clamp(math.floor(litR[arrIdx] * 0.55), 0, 255)
			local gByte = math.clamp(math.floor(litG[arrIdx] * 0.55), 0, 255)
			local bByte = math.clamp(math.floor(litB[arrIdx] * 0.55), 0, 255)
			local aByte = math.clamp(math.floor(alpha * 255), 0, 255)
			local packed = rByte + gByte * 256 + bByte * 65536 + aByte * 16777216
			buffer.writeu32(buf, idx * 4, packed)
		end

		image:WritePixelsBuffer(Vector2.zero, Vector2.new(LW, LH), buf)
	end

	return {
		draw = draw,
		clear = clear,
		destroy = function()
			clear()
			label:Destroy()
			for _, f in laserBeams do
				f:Destroy()
			end
			table.clear(laserBeams)
			if image then
				image:Destroy()
			end
		end,
	}
end

return MapLightingRenderer
