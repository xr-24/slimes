-- Offline look development. Input and output use the same art cells as CoreShift.
local Palette=require("../../src/shared/Slimes/SlimePalette")
local Raster=require("../../src/shared/Void/VoidRaster")
local Shift={}
local W,H=Raster.CellWidth,Raster.CellHeight
local X,Y=Raster.OriginCellX,Raster.OriginCellY
local sin,cos,pi,abs,round=math.sin,math.cos,math.pi,math.abs,math.round
local white=Palette.rgba(255,254,236)
local function ease(t)
	t=math.clamp(t,0,1)
	return t*t*(3-2*t)
end

function Shift.sample(kind,source,live,from,to,u,grounded)
	if u==0 then return source end
	if u>=1 then return live end
	local a,b=Palette.Elements[from],Palette.Elements[to]
	local dst=buffer.create(W*H*4)
	local zbuf=buffer.create(W*H*4)
	local floorY=if grounded then 11 else H-Y-1
	local function point(x,y,color,z)
		local i=((Y+round(y))*W+X+round(x))*4
		if y<=floorY and i>=0 and i<W*H*4 and abs(x)<X and z+64>=buffer.readf32(zbuf,i) then
			buffer.writeu32(dst,i,color)
			buffer.writef32(zbuf,i,z+64)
		end
	end
	-- Samples share depth, so neighbouring droplets fuse and self-occlude.
	local function gel(x,y,z,rx,ry,p)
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
	local function skin(src,w,h,base,top,edge,p)
		if w<0.06 or h<0.06 then return end
		for y=-Y,floorY do
			local yy=round((y-base)/h+base)+Y
			if yy<0 or yy>=H then continue end
			for x=-X,X-1 do
				local xx=round(x/w)+X
				if xx<0 or xx>=W then continue end
				local c=buffer.readu32(src,4*(yy*W+xx))
				if c==0 then continue end
				local d=(y-edge-1.5*sin(0.47*x+9*u))*(if top then -1 else 1)
				if d>=0 then point(x,y,if d<1.3 then p.hot else c,0) end
			end
		end
	end

	local function fleck(x,y,p,r,angle)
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
	if kind==1 then
		-- The body itself splits into two wet strands. The nucleus rides the splice.
		local fold=ease(u/0.36)
		local rise=ease((u-0.48)/0.44)
		local bloom=sin(pi*ease((u-0.62)/0.38))
		local weight=fold*(1-rise)
		local gate=11-34*ease((u-0.09)/0.66)
		skin(source,1-0.6*fold,1-0.94*fold,foot,false,-38,a)
		skin(live,rise-0.08*bloom,rise+0.15*bloom,foot,false,-38,b)
		for side=-1,1,2 do
			for k=0,72 do
				local v=k/72
				local q=side*pi*0.5+v*2.42*pi-9*u
				local belly=sin(v*pi)^0.58
				local r=(1.75+0.97*belly)*math.sqrt(weight)
				local x=cos(q)*(2.8+6.4*belly)*weight
				local y=foot-(foot+6)*weight+(0.5-v)*32*weight
				local p=if y+side*11>gate then b else a
				gel(x,y,sin(q)*5,r,r,p)
			end
		end
		local cy=foot-(foot+5)*weight
		local p=if u<0.44 then a else b
		gel(0,cy,9,4.25*weight,4.25*weight,p)
		if weight>0.45 then
			for j=-2,2 do for i=-2,2 do
				if abs(i)+abs(j)<=2 then point(i,cy+j,if abs(i)+abs(j)==2 then p.rim else white,18) end
			end end
		end
	elseif kind==2 then
		-- Keep the body full size. The incoming colour climbs under a pair of
		-- counterposed streamers, with sparks only at the two leading tips.
		local v=ease((u-0.12)/0.7)
		local edge=15-45*v
		local bounce=sin(2*pi*u)*sin(pi*u)
		skin(source,1+0.2*bounce,1-0.24*bounce,foot,true,edge,a)
		skin(live,1+0.2*bounce,1-0.24*bounce,foot,false,edge,b)
		local pulse=sin(pi*u)^0.75
		for side=-1,1,2 do
			local function path(t)
				local q=3.1*pi*t+0.6
				local w=side*(6+10*sin(pi*math.clamp(t,0,1)))
				return w*cos(q),11-33*t+1.7*sin(q)*side,side*12*sin(q)
			end
			local head=u*1.23
			for i=0,55 do
				local t=head-i*0.009
				if t<0 or t>1.04 then continue end
				local x,y,z=path(t)
				local r=pulse*(1-i/58)^0.64*(if side==1 then 3.2 else 2.65)
				local p=if side==1 or t>0.62 then b else a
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
	else
		-- Compress to a pool, then recoil upward. Every seed has a fixed ballistic path.
		local collapse=ease(u/0.33)
		local open=ease((u-0.35)/0.37)
		local spring=sin(pi*ease((u-0.45)/0.55))
		local weight=collapse*(1-ease((u-0.42)/0.43))
		skin(source,1+0.65*collapse,1-collapse,foot,false,-38,a)
		for k=-12,12 do
			local r=weight*(4+1.6*cos(k*0.55+7*u))
			gel(k*1.18*weight,foot-r*0.58,-5,r*1.6,r,if abs(k)<(u-0.23)*50 then b else a)
		end
		skin(live,open*(1-0.23*spring),open*(1+0.29*spring),foot,false,-38,b)
		local wave=sin(pi*ease((u-0.28)/0.37))
		for side=-1,1,2 do
			for k=0,26 do
				local v=k/26
				local r=(3.5-2.4*v)*wave
				gel(side*(4+14*v)*wave,foot-wave*(19*v+3*sin(v*pi)),3,r,r,b)
			end
		end
		for i=0,11 do
			local t=(u-0.28-(i%3)*0.042)/0.61
			if t<=0 or t>=1 then continue end
			local side=if i%2==0 then -1 else 1
			local h=16+(i*13%23)
			local x=side*(4+(16+i*7%17)*t)
			local y=foot-4*h*t*(1-t)
			local size=sin(pi*t)^0.55
			if size>0.32 then fleck(x,y,b,size,side*2.5+t*5) end
		end
	end
	return dst
end
return Shift
