--!strict
-- KOTH landmarks and floating cores on the same two-pixel grid as the players.
local Canvas = require("../Void/VoidCompositor")
local Palette = require("./SlimePalette")
local Arena = require("../Levels/SandboxArenaLevel")
local Match = require("../Sim/HillMatch")
local Relics = require("../Config/RelicRegistry")
local Hill = {}
local rgb = Palette.rgba
local neutral, white, ink = rgb(161,210,190),rgb(255,253,213),rgb(10,19,28)
local function gem(c: Canvas.Compositor,x: number,y: number,form: Relics.FormId,time: number)
	local color = Palette.Elements[form].mid
	local prime = form=="Base"
	local r = if prime then 7 else 5
	local bob = math.round(1.5*math.sin(time*3+x))
	for i=-r,r do
		local w = r-math.abs(i)
		for j=-w,w do
			local shade = if math.abs(j)==w then ink elseif j==0 and i<=0 then white
				elseif j<0 then color else ink
			Canvas.cell(c,x+j,y+i+bob,shade)
		end
	end
	for i=-2,2 do
		Canvas.cell(c,x+i,y+math.abs(i)+bob,color)
		Canvas.cell(c,x+i,y+9, color,0.65)
	end
	for k=0,1 do
		local a = time*2+k*math.pi
		Canvas.cell(c,x+math.round(math.cos(a)*(r+2)),y+bob+math.round(math.sin(a)*3),white)
	end
end

function Hill.draw(c: Canvas.Compositor, v: Match.View, time: number)
	if Arena.mode == "KOTH" then
		local b = Arena.point
		local x0, x1, y = math.floor(b.left / 2), math.floor(b.right / 2), math.floor(b.bottom / 2)
		local barY = math.floor(Arena.upperBarY / 2)
		local rx, ry = math.floor(Arena.ringCenter.x / 2), math.floor(Arena.ringCenter.y / 2)
		local color = if v.owner then Palette.Teams[v.owner].mid else neutral
		local fill = if v.taking then Palette.Teams[v.taking].hot else color
		for i=x0,x1-1 do
			local mark = if i-x0 < (x1-x0)*v.progress/Match.Capture then fill else color
			Canvas.cell(c,i,y-1,mark)
			Canvas.cell(c,i,barY,mark,0.75)
		end
		for _,x in {x0,x1} do
			for j=0,54 do
				Canvas.cell(c,x,y-j-1,color,if j%4==0 then 0.85 else 0.2)
			end
			for j=-4,4 do
				local h = math.abs(j)
				Canvas.cell(c,x+j,y-56-h,color)
				Canvas.cell(c,x+j,y-64+h,color)
			end
		end
		-- A suspended ring fills clockwise as the new team takes the hill.
		for i=0,87 do
			local a = math.pi*2*i/88 - math.pi/2
			local mark = if i<88*v.progress/Match.Capture then fill else color
			Canvas.cell(c,rx+math.round(math.cos(a)*13),ry+math.round(math.sin(a)*13),mark)
		end
		for i=-6,6 do
			local h = math.abs(i)
			Canvas.cell(c,rx+i,ry+h,color)
			Canvas.cell(c,rx+i,ry-h,color)
			if v.contested then Canvas.cell(c,rx+i,ry,white) end
		end
	end
	if Match.active(v) then
		local sites = Arena.sites
		for i,drop in v.drops do
			local site = sites[i] or Match.Sites[i]
			if site and drop.wait == 0 then gem(c, math.floor(site.x / 2), math.floor(site.y / 2), drop.form, time) end
		end
	end
end
return Hill
