--!strict

local Types = require("@game/ReplicatedStorage/Shared/Sim/CombatTypes")
local Packets = require("@game/ReplicatedStorage/Shared/Net/PacketTypes")
local Palette = require("@game/ReplicatedStorage/Shared/Config/PaletteRegistry")
local Collision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")

local CombatRenderer = {}

type Shot = {
	sprite: Frame,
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

local function teamColor(team: Collision.Team): Color3
	return Color3.fromHex(string.format("%06X", Palette.Embers[team].light))
end

function CombatRenderer.new(parent: Frame)
	local shots: { [number]: Shot } = {}
	local pool: { Frame } = {}
	local effects: { Effect } = {}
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
				shots[view.id] = { sprite = makeShot(view), previous = pos, position = pos, time = snapshot.time, step = 0.05, view = view }
			end
		end
		lastTime = snapshot.time
		for id, shot in shots do
			if not seen[id] then
				shot.sprite.Visible = false
				if #pool < 96 then
					table.insert(pool, shot.sprite)
				else
					shot.sprite:Destroy()
				end
				shots[id] = nil
			end
		end
		for _, view in snapshot.effects do
			if view.id <= lastEffect then
				continue
			end
			lastEffect = view.id
			local item: GuiObject
			local outline: UIStroke? = nil
			if view.kind == "Damage" or view.kind == "Mote" then
				local label = Instance.new("TextLabel")
				label.Font = Enum.Font.Code
				label.TextColor3 = if view.kind == "Mote" then Color3.fromRGB(153, 255, 183) else Color3.fromRGB(255, 227, 160)
				label.TextStrokeTransparency = 0.35
				label.Text = (if view.kind == "Mote" then "+" else "") .. tostring(math.round(view.value))
				label.Size = UDim2.fromOffset(52, 18)
				item = label
			else
				local ring = Instance.new("Frame")
				local curve = Instance.new("UICorner")
				curve.CornerRadius = UDim.new(1, 0)
				curve.Parent = ring
				local stroke = Instance.new("UIStroke")
				stroke.Thickness = 2
				stroke.Color = if view.kind == "Extinguish" then Color3.fromRGB(186, 242, 217) else teamColor(view.team)
				stroke.Parent = ring
				outline = stroke
				item = ring
			end
			item.Name = view.kind
			item.AnchorPoint = Vector2.new(0.5, 0.5)
			item.BackgroundTransparency = 1
			item.ZIndex = 9
			item.Parent = parent
			table.insert(effects, { view = view, gui = item, stroke = outline, age = 0 })
		end
	end

	local function draw(zoom: number, now: number, dt: number, cameraOffset: Vector2, viewport: Vector2)
		for _, shot in shots do
			local p = shot.previous:Lerp(shot.position, math.clamp((now - shot.time) / shot.step, 0, 1))
			local sprite, kind = shot.sprite, shot.view.kind
			local x, y = math.round(p.X * zoom), math.round(p.Y * zoom)
			local screen = Vector2.new(x, y) + cameraOffset
			sprite.Visible = screen.X >= -12 and screen.X <= viewport.X + 12 and screen.Y >= -12 and screen.Y <= viewport.Y + 12
			if not sprite.Visible then
				continue
			end
			sprite.Position = UDim2.fromOffset(x, y)
			sprite.BackgroundColor3 = if kind == "Mote" then Color3.fromRGB(185, 245, 190) else teamColor(shot.view.team)
			local width, height = 5, 5
			if kind == "Lance" then
				width, height = 10, 3
			elseif kind == "Orb" then
				width, height = 8, 8
			elseif kind == "Mote" then
				width, height = 4, 4
			end
			sprite.Size = UDim2.fromOffset(width * zoom, height * zoom)
			local velocity = shot.position - shot.previous
			sprite.Rotation = if kind == "Lance" then math.deg(math.atan2(velocity.Y, velocity.X)) elseif kind == "Orb" or kind == "Mote" then 45 else 0
		end
		for index = #effects, 1, -1 do
			local effect = effects[index]
			local view, gui = effect.view, effect.gui
			local duration = if gui:IsA("TextLabel") then 0.65 else 0.29
			local t = effect.age / duration
			local dx, dy = 0, 0
			if view.kind == "Burst" then
				dx, dy = math.cos(view.value) * 42 * t, math.sin(view.value) * 42 * t
			end
			local pos = Vector2.new((view.x + dx) * zoom, (view.y + dy) * zoom)
			local screen = pos + cameraOffset
			gui.Visible = screen.X >= -80 and screen.X <= viewport.X + 80 and screen.Y >= -80 and screen.Y <= viewport.Y + 80
			if effect.age == 0 and view.kind == "Reform" and gui.Visible then
				chime:Play()
			end
			if gui:IsA("TextLabel") then
				pos -= Vector2.new(0, (14 + 25 * t) * zoom)
				gui.TextSize = 9 + 3 * zoom
				gui.TextTransparency = math.clamp(t * 1.6 - 0.6, 0, 1)
				gui.TextStrokeTransparency = math.min(1, 0.4 + t * 0.6)
			elseif effect.stroke then
				local diameter = math.round((7 + (if view.kind == "Burst" then 70 else 35) * t) * zoom)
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

	return { push = push, draw = draw }
end

return CombatRenderer
