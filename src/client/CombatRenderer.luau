--!strict

local Types = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Palette = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")

local Compositor = require("@game/ReplicatedStorage/Shared/Void/VoidCompositor")
local Art = require("@game/ReplicatedStorage/Shared/Slimes/AttackRaster")
local CombatRenderer = {}

type Shot = {
	sprite: Frame?,
	position: Vector2,
	previous: Vector2,
	time: number,
	step: number,
	view: Types.ProjectileView,
}

type Effect = {
	view: Types.Effect,
	gui: GuiObject,
	stroke: UIStroke?,
	age: number,
}

local function effectColor(kind: string): Color3
	return Color3.fromHex(string.format("%06X", Palette.effect(kind)))
end

function CombatRenderer.new(parent: Frame)
	local shots: { [number]: Shot } = {}
	local pool: { Frame } = {}
	local effects: { Effect } = {}
	local impacts: { {view: Types.Effect, age: number} } = {}
	local lastEffect = 0
	local lastTime = 0

	local chime = Instance.new("Sound")
	chime.SoundId = "rbxasset://sounds/action_get_up.mp3"
	chime.PlaybackSpeed = 1.65
	chime.Volume = 0.2
	chime.Parent = parent

	local function makeShot(view: Types.ProjectileView): Frame
		local recycled = table.remove(pool)
		local frame = recycled or Instance.new("Frame")
		if not recycled then
			frame.AnchorPoint = Vector2.new(0.5, 0.5)
			frame.BorderSizePixel = 0
			frame.ZIndex = 7
			frame.Parent = parent
		end
		frame.Name = view.kind
		frame.Visible = false
		return frame
	end

	local function push(snapshot: Packets.Snapshot)
		local seen: { [number]: boolean } = {}
		for _, view in snapshot.projectiles do
			seen[view.id] = true
			local pos = Vector2.new(view.x, view.y)
			local shot = shots[view.id]
			if shot then
				shot.previous, shot.position = shot.position, pos
				shot.view = view
				shot.step = math.clamp(snapshot.time - lastTime, 1 / 60, 0.12)
				shot.time = snapshot.time
			else
				shots[view.id] = { sprite = nil, previous = pos, position = pos, time = snapshot.time, step = 0.05, view = view }
			end
		end
		lastTime = snapshot.time
		for id, shot in shots do
			if not seen[id] then
				local fallback = shot.sprite
				if fallback then
					fallback.Visible = false
					if #pool < 96 then
						table.insert(pool, fallback)
					else
						fallback:Destroy()
					end
				end
				shots[id] = nil
			end
		end
		for _, view in snapshot.effects do
			if view.id <= lastEffect then
				continue
			end
			lastEffect = view.id
			if view.kind == "Damage" or view.kind == "Steam" or view.kind == "Shatter" or view.kind == "Splash" or view.kind == "Burst"
				or view.kind == "Bolt" or view.kind == "Shock" or view.kind == "Fracture"
				or view.kind == "Pop" or view.kind == "Wilt" or view.kind == "Fizzle" or view.kind == "Uproot" then
				table.insert(impacts, {view = view, age = 0})
				continue
			end
			if view.kind == "Mote" then continue end
			local item = Instance.new("Frame")
			local curve = Instance.new("UICorner")
			curve.CornerRadius = UDim.new(1, 0)
			curve.Parent = item
			local outline = Instance.new("UIStroke")
			outline.Thickness = 2
			outline.Color = if view.kind == "Extinguish" then Color3.fromRGB(186, 242, 217) else effectColor(view.kind)
			outline.Parent = item
			item.Name = view.kind
			item.AnchorPoint = Vector2.new(0.5, 0.5)
			item.BackgroundTransparency = 1
			item.ZIndex = 9
			item.Parent = parent
			table.insert(effects, { view = view, gui = item, stroke = outline, age = 0 })
		end
	end

	local function draw(zoom: number, now: number, dt: number, cameraOffset: Vector2, viewport: Vector2, comp: Compositor.Compositor?)
		for i = #impacts, 1, -1 do
			local impact = impacts[i]
			local span = Art.duration(impact.view.kind)
			local x = impact.view.x * zoom + cameraOffset.X
			local y = impact.view.y * zoom + cameraOffset.Y
			local pad = zoom*140
			if comp and (impact.view.kind == "Bolt" or (x >= -pad and x <= viewport.X+pad and y >= -pad and y <= viewport.Y+pad)) then
				Art.impact(comp, impact.view, impact.age / span)
			end
			impact.age += dt
			if impact.age >= span then table.remove(impacts, i) end
		end
		for _, shot in shots do
			local p = shot.previous:Lerp(shot.position, math.clamp((now - shot.time) / shot.step, 0, 1))
			local kind = shot.view.kind
			local x, y = math.round(p.X * zoom), math.round(p.Y * zoom)
			local screen = Vector2.new(x, y) + cameraOffset
			local margin = 70 * zoom
			local visible = screen.X >= -margin and screen.X <= viewport.X + margin and screen.Y >= -margin and screen.Y <= viewport.Y + margin
			if comp or not visible then
				local fallback = shot.sprite
				if fallback then fallback.Visible = false end
				if comp and visible then Art.shot(comp, shot.view, p.X, p.Y, now) end
				continue
			end
			-- Allocate GUI fallback sprites only if EditableImage is unavailable.
			local sprite = shot.sprite or makeShot(shot.view)
			shot.sprite = sprite
			sprite.Visible = true
			sprite.Position = UDim2.fromOffset(x, y)
			sprite.BackgroundColor3 = effectColor(shot.view.kind)
			local width, height = 5, 5
			if kind == "Shard" or kind == "Hail" then
				width, height = 10, 3
			elseif kind == "Orb" then
				width, height = 8, 8
			elseif kind == "Drop" then
				width, height = 4, 4
			end
			sprite.Size = UDim2.fromOffset(width * zoom, height * zoom)
			local velocity = shot.position - shot.previous
			sprite.Rotation = if kind == "Shard" or kind == "Hail" then math.deg(math.atan2(velocity.Y, velocity.X)) elseif kind == "Orb" or kind == "Drop" then 45 else 0
		end
		for index = #effects, 1, -1 do
			local effect = effects[index]
			local view, gui = effect.view, effect.gui
			local duration = 0.29
			local t = effect.age / duration
			local pos = Vector2.new(view.x * zoom, view.y * zoom)
			local screen = pos + cameraOffset
			gui.Visible = screen.X >= -80 and screen.X <= viewport.X + 80 and screen.Y >= -80 and screen.Y <= viewport.Y + 80
			if effect.age == 0 and view.kind == "Reform" and gui.Visible then
				chime:Play()
			end
			if view.kind == "Reform" then gui.Visible = false end
			if effect.stroke then
				local diameter = math.round((7 + 35 * t) * zoom)
				gui.Size = UDim2.fromOffset(diameter, diameter)
				effect.stroke.Transparency = math.clamp(t, 0, 1)
			end
			gui.Position = UDim2.fromOffset(math.round(pos.X), math.round(pos.Y))
			effect.age += dt
			if effect.age >= duration then
				gui:Destroy()
				table.remove(effects, index)
			end
		end
	end

	local function clear()
		lastEffect = 0
		lastTime = 0
		for id, shot in shots do
			local fallback = shot.sprite
			if fallback then
				fallback.Visible = false
				if #pool < 96 then
					table.insert(pool, fallback)
				else
					fallback:Destroy()
				end
			end
			shots[id] = nil
		end
		for _, effect in effects do
			effect.gui:Destroy()
		end
		table.clear(effects)
		table.clear(impacts)
	end

	local function setVolume(vol: number)
		chime.Volume = math.clamp(vol, 0, 1) * 0.25
	end

	return { push = push, draw = draw, clear = clear, setVolume = setVolume }
end

return CombatRenderer
