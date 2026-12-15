--!strict
--!native
local Art = require("./AttackRaster")
local Palette = require("./SlimePalette")
local Raster = require("../Void/VoidRaster")
local Canvas = require("../Void/VoidCompositor")
local Feedback = {}
local motifs: {[string]:string} = {
	Magma="Wildfire", Water="Drop", Ice="Shard", Tempest="Shock",
	Gale="Pop", Geode="Crystal", Bloom="Vine",
}
local sin, abs, floor = math.sin, math.abs, math.floor

-- The edge of the forming body is evaluated in local art cells.
local function edge(form: string, x: number, u: number): number
	local y = 11-34*u
	local wave = sin(u*math.pi)
	if form=="Bloom" then return y+wave*(abs(x)*0.55+4*sin(x*0.7+u*9)) end
	if form=="Water" then return y+wave*(4*sin(x*0.32+u*9)-3*math.cos(x*0.15-u*5)) end
	if form=="Ice" then return y+wave*(abs((x+3)%7-3)*2-3) end
	if form=="Tempest" then return y+wave*((x+floor(u*8))%5*2-4) end
	if form=="Geode" then return y+wave*(abs(x)*0.7-5+floor(x/6)%2*3) end
	if form=="Gale" then return y+wave*6*sin(x*0.18-u*14) end
	return y+wave*(3*sin(x*1.3+u*6)+2*sin(x*0.63-u*8))
end

-- SGG GameplayLocalStatusHudController portrait rumble. Offsets in art cells.
function Feedback.rumble(age: number, damage: number, seed: number): (number,number,number)
	local t = math.clamp(1-age/0.24,0,1)
	local intensity = math.clamp(0.65+damage/75,0.75,1.35)
	local r, phase, k = 2.4*intensity*t*t, age*92, seed*17.31
	return math.round(sin(k+phase)*r), math.round(math.cos(k*0.73+phase*1.37)*r*0.65), math.min(1,0.75*intensity*t)
end

function Feedback.draw(c: Canvas.Compositor, sprite: Raster.Canvas, scratch: buffer, form: string,
	x: number, y: number, opacity: number, u: number, tint: number, dx: number, dy: number)
	if tint<=0 and u>=1 then
		Canvas.body(c,sprite,opacity)
		return
	end
	local p = Palette.Elements[form]
	if u<0.55 then Art.pool(c,form,x,y+24,u/0.55) end
	local original = sprite.colors
	buffer.copy(scratch,0,original)
	for cx=sprite.minCx,sprite.maxCx do
		local threshold = if u<1 then edge(form,cx-Raster.OriginCellX,u) else -100
		for cy=sprite.minCy,sprite.maxCy do
			local offset = (cy*Raster.CellWidth+cx)*4
			local color = buffer.readu32(original,offset)
			if color==0 then continue end
			local depth = cy-Raster.OriginCellY-threshold
			if depth<0 then
				buffer.writeu32(scratch,offset,0)
				continue
			end
			if depth<1.5 then buffer.writeu32(scratch,offset,p.hot) end
			if tint>0 then
				for channel=0,2 do
					local value = buffer.readu8(scratch,offset+channel)
					local target = if channel==0 then 255 else 80
					buffer.writeu8(scratch,offset+channel,math.round(value+(target-value)*tint))
				end
			end
		end
	end
	sprite.colors = scratch
	sprite.baseGx += dx
	sprite.baseGy += dy
	sprite.anchorCellX += dx
	sprite.anchorCellY += dy
	Canvas.body(c,sprite,opacity)
	sprite.baseGx -= dx
	sprite.baseGy -= dy
	sprite.anchorCellX -= dx
	sprite.anchorCellY -= dy
	sprite.colors = original
	local motif = motifs[form]
	if u<1 and motif then
		Art.signature(c,motif,x,y+17-12*u,1-u,true)
	end
end
return Feedback
