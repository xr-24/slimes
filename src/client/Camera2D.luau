--!strict

export type View = {
	zoom: number,
	offset: Vector2,
}

local Camera2D = {}

function Camera2D.follow(viewport: Vector2, target: Vector2, arenaSize: Vector2): View
	local zoom = if viewport.X >= 640 and viewport.Y >= 400 then 2 else 1
	local scaledSize = arenaSize * zoom
	local wanted = Vector2.new(viewport.X * 0.5, viewport.Y * 0.62) - target * zoom

	local left = if scaledSize.X <= viewport.X
		then (viewport.X - scaledSize.X) * 0.5
		else math.clamp(wanted.X, viewport.X - scaledSize.X, 0)
	local top = if scaledSize.Y <= viewport.Y
		then (viewport.Y - scaledSize.Y) * 0.5
		else math.clamp(wanted.Y, viewport.Y - scaledSize.Y, 0)

	return { zoom = zoom, offset = Vector2.new(math.round(left), math.round(top)) }
end

function Camera2D.screenToWorld(view: View, position: Vector2): Vector2
	return (position - view.offset) / view.zoom
end

return Camera2D
