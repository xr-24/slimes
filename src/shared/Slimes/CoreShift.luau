--!strict
--!native
-- Orbit. The wave replaces the old body from the feet up while two
-- depth-tested ribbons cross in front of and behind its silhouette.
local Raster = require("../Void/VoidRaster")
local Palette = require("./SlimePalette")
local Shift = {Duration = 0.5}
local W,H = Raster.CellWidth,Raster.CellHeight
local X,Y = Raster.OriginCellX,Raster.OriginCellY
local sin,cos,abs,round,pi = math.sin,math.cos,math.abs,math.round,math.pi
local read,write = buffer.readu32,buffer.writeu32
local white = Palette.rgba(255,254,236)

export type Transition = {
	source: buffer, depth: buffer, frame: Raster.Canvas, from: string, to: string,
	direction: number, age: number, splash: boolean,
}

function Shift.begin(sprite: Raster.Canvas, from: string, to: string, left: boolean, splash: boolean?): Transition
	local source=buffer.create(buffer.len(sprite.colors))
	buffer.copy(source,0,sprite.colors)
	local frame=table.clone(sprite)
	frame.colors=buffer.create(buffer.len(source))
	frame.minCx,frame.maxCx,frame.minCy,frame.maxCy=0,W-1,0,H-1
	return {source=source,depth=buffer.create(buffer.len(source)),frame=frame,from=from,to=to,direction=if left then -1 else 1,age=0,splash=splash==true}
end

local function smooth(u: number): number
	local v=math.clamp(u,0,1)
	return v*v*(3-2*v)
end

function Shift.sample(t: Transition, live: Raster.Canvas, u: number, grounded: boolean): Raster.Canvas
	if u>=1 then return live end
	local frame=t.frame
	frame.baseGx,frame.baseGy=live.baseGx,live.baseGy
	frame.anchorCellX,frame.anchorCellY=live.anchorCellX,live.anchorCellY
	frame.drawScale=live.drawScale
	local dst=frame.colors
	if u<=0 then
		buffer.copy(dst,0,t.source)
		return frame
	end
	buffer.fill(dst,0,0)
	local zbuf=t.depth
	buffer.fill(zbuf,0,0)
	local a,b=Palette.Elements[t.from],Palette.Elements[t.to]
	local to=t.to
	local floorY=if grounded then 11 else H-Y-1
	local function point(x: number,y: number,color: number,z: number)
		local i=((Y+round(y))*W+X+round(x))*4
		if y<=floorY and i>=0 and i<W*H*4 and abs(x)<X and z+64>=buffer.readf32(zbuf,i) then
			write(dst,i,color)
			buffer.writef32(zbuf,i,z+64)
		end
	end
	-- Samples share depth, so neighbouring droplets fuse and self-occlude.
	local function gel(x: number,y: number,z: number,rx: number,ry: number,p: Palette.Ramp)
		if rx<0.4 or ry<0.4 then return end
		for j=math.ceil(y-ry),math.min(floorY,math.floor(y+ry)) do
			local v=(j-y)/ry
			for i=math.ceil(x-rx),math.floor(x+rx) do
				local h=(i-x)/rx
				local r=1-h*h-v*v
				if r<0 then continue end
				local depth=math.sqrt(r)
				local shade=depth-0.39*h-0.6*v
				local tint=if depth<0.48 then p.rim elseif shade<0.54 then p.deep
					elseif shade<1.07 then p.mid elseif shade<1.20 then p.hot else white
				point(i,j,tint,z+depth*math.min(rx,ry))
			end
		end
	end
	local function fleck(x: number,y: number,p: Palette.Ramp,r: number,angle: number)
		local dx,dy=cos(angle),sin(angle)
		if to=="Ice" or to=="Geode" then
			for k=-round(2*r),round(2*r) do
				point(x+k*dx,y+k*dy,if k<0 then p.hot else p.mid,25)
			end
			point(x,y,white,26)
		elseif to=="Tempest" then
			for k=-1,1 do
				point(x+k,y+2*k,p.mid,25)
				point(x+k,y+2*k-1,p.hot,25)
			end
		elseif to=="Bloom" then
			gel(x,y,25,2*r,1.5*r,p)
			point(x+dx,y+dy,p.mid,28)
			point(x-dx,y-dy,p.hot,28)
		elseif to=="Magma" then
			point(x,y,p.hot,25)
			point(x+dx,y+1,p.mid,25)
			point(x-dx,y-2,p.deep,25)
		else
			gel(x,y,22,1.9*r,1.9*r,p)
			point(x,y-0.5,p.hot,26)
		end
	end
	local foot=if grounded then 11 else 0
	if t.splash then
		-- Scale around the feet on a floor and around the nucleus in the air.
		local function skin(src: buffer,w: number,h: number)
			if w<0.06 or h<0.06 then return end
			for y=-Y,floorY do
				local yy=round((y-foot)/h+foot)+Y
				if yy<0 or yy>=H then continue end
				for x=1-X,X-1 do
					local xx=round(x/w)+X
					if xx<0 or xx>=W then continue end
					local color=read(src,4*(yy*W+xx))
					if color~=0 then point(x,y,color,0) end
				end
			end
		end
		local collapse=smooth(u/0.33)
		local open=smooth((u-0.35)/0.37)
		local spring=sin(pi*smooth((u-0.45)/0.55))
		local weight=collapse*(1-smooth((u-0.42)/0.43))
		skin(t.source,1+0.65*collapse,1-collapse)
		for k=-12,12 do
			local r=weight*(4+1.6*cos(k*0.55+7*u))
			gel(k*1.18*weight,foot-r*0.58,-5,r*1.6,r,if abs(k)<(u-0.23)*50 then b else a)
		end
		skin(live.colors,open*(1-0.23*spring),open*(1+0.29*spring))
		local wave=sin(pi*smooth((u-0.28)/0.37))
		for side=-1,1,2 do
			for k=0,26 do
				local v=k/26
				local r=(3.5-2.4*v)*wave
				gel(side*(4+14*v)*wave,foot-wave*(19*v+3*sin(v*pi)),3,r,r,b)
			end
		end
		for i=0,11 do
			local age=(u-0.28-(i%3)*0.042)/0.61
			if age<=0 or age>=1 then continue end
			local side=if i%2==0 then -1 else 1
			local h=16+(i*13%23)
			local x=side*(4+(16+i*7%17)*age)
			local y=foot-4*h*age*(1-age)
			local size=sin(pi*age)^0.55
			if size>0.32 then fleck(x,y,b,size,side*2.5+age*5) end
		end
		return frame
	end
	-- Keep the body full size. The incoming colour climbs under a pair of
	-- counterposed streamers, with sparks only at the two leading tips.
	local v=smooth((u-0.12)/0.7)
	local edge=15-45*v
	local bounce=sin(2*pi*u)*sin(pi*u)
	-- Sample both rigs at the same elastic scale. A single scan keeps the
	-- edge continuous and leaves the live and interrupted frames untouched.
	local w,h=1+0.2*bounce,1-0.24*bounce
	for y=-Y,floorY do
		local yy=round((y-foot)/h+foot)+Y
		if yy<0 or yy>=H then continue end
		for x=1-X,X-1 do
			local xx=round(x/w)+X
			if xx<0 or xx>=W then continue end
			local index=4*(yy*W+xx)
			local d=y-edge-1.5*sin(0.47*x+9*u)
			local c=read(if d>=0 then live.colors else t.source,index)
			if c~=0 then
				point(x,y,if abs(d)<1.3 then (if d>=0 then b.hot else a.hot) else c,0)
			end
		end
	end
	local pulse=sin(pi*u)^0.75
	for side=-1,1,2 do
		local function path(track: number)
			local q=3.1*pi*track+0.6
			local w=side*(6+10*sin(pi*math.clamp(track,0,1)))
			return t.direction*w*cos(q),11-33*track+1.7*sin(q)*side,side*12*sin(q)
		end
		local head=u*1.23
		for i=0,55 do
			local progress=head-i*0.009
			if progress<0 or progress>1.04 then continue end
			local x,y,z=path(progress)
			local r=pulse*(1-i/58)^0.64*(if side==1 then 3.2 else 2.65)
			local p=if side==1 or progress>0.62 then b else a
			gel(x,y,z,r,r,p)
		end
		for i=1,4 do
			local birth=0.12+i*0.13
			local age=(u-birth)/0.31
			if age<=0 or age>=1 then continue end
			local x,y=path(birth*1.23)
			local dx=if x<0 then -1 else 1
			fleck(x+dx*8*age,y-12*age+5*age*age,b,0.82*sin(pi*age)^0.45,age*3+i)
		end
	end
	return frame
end
return Shift
