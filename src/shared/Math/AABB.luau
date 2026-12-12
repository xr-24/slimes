--!strict

export type Bounds = {
read left: number,
read top: number,
read right: number,
read bottom: number,
}

local AABB = {}

function AABB.fromEdges(left: number, top: number, right: number, bottom: number): Bounds
	return { left = left, top = top, right = right, bottom = bottom }
end

function AABB.at(bounds: Bounds, x: number, y: number, scale: number): Bounds
	return AABB.fromEdges(
		x + bounds.left * scale,
		y + bounds.top * scale,
		x + bounds.right * scale,
		y + bounds.bottom * scale
	)
end

function AABB.overlaps(a: Bounds, b: Bounds): boolean
	return a.left < b.right and a.right > b.left and a.top < b.bottom and a.bottom > b.top
end

function AABB.contains(bounds: Bounds, x: number, y: number): boolean
	return x >= bounds.left and x < bounds.right and y >= bounds.top and y < bounds.bottom
end

return AABB
