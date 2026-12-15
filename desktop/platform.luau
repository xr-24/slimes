-- Small presentation adapters for the two client renderers. No engine services.
local loaders, loaded = {}, {}
local function require(path)
	if loaded[path] == nil then loaded[path] = assert(loaders[path],path)() end
	return loaded[path]
end

local Vector2 = {}
local mt = {__index=Vector2}
function Vector2.new(x,y) return setmetatable({X=x,Y=y},mt) end
Vector2.zero = Vector2.new(0,0)
function mt.__add(a,b) return Vector2.new(a.X+b.X,a.Y+b.Y) end
function mt.__sub(a,b) return Vector2.new(a.X-b.X,a.Y-b.Y) end
function mt.__mul(a,b) return Vector2.new(a.X*b,a.Y*b) end
function mt.__div(a,b) return Vector2.new(a.X/b,a.Y/b) end
function Vector2:Lerp(b,u) return self+(b-self)*u end
local Instance = {new=function() return {} end}
local UDim2 = {fromOffset=Vector2.new}
local Color3 = {fromRGB=function() return 0 end}

