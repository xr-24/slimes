--!strict
--!native

-- Attack art lives on the same world-aligned pixel grid as the slimes.
local Canvas = require("../Void/VoidCompositor")
local Types = require("../Sim/CombatTypes")
local Collision = require("../Sim/WorldCollision")
local Palette = require("./SlimePalette")
local Config = require("../Config/SimulationConfig")
local Weapons = require("../Config/WeaponRegistry")
local Projectile = require("../Sim/ProjectileSim")
local Raster = {}
local floor, sin, cos, sqrt = math.floor, math.sin, math.cos, math.sqrt
local white = Palette.Ice.glint
local foam = Palette.rgba(106, 230, 246)
local current = Palette.rgba(28, 139, 196)

local function dot(c: Canvas.Compositor, x: number, y: number, color: number, alpha: number?)
	Canvas.cell(c, floor(x / 2), floor(y / 2), color, alpha)
end

local function disc(c: Canvas.Compositor, x: number, y: number, r: number, color: number, alpha: number)
	Canvas.disc(c, x, y, r, color, alpha)
end

local function ring(c: Canvas.Compositor, x: number, y: number, r: number, color: number, alpha: number, phase: number)
	local count = math.ceil(3.2 * r)
	for i = 1, count do
		local a = i * 6.283185 / count + phase
		if phase == 0 or i % 8 < 5 then dot(c,x+cos(a)*r,y+sin(a)*r,color,alpha) end
	end
end

local function quartz(c: Canvas.Compositor, x: number, y: number, dx: number, dy: number, length: number, glow: boolean)
	for i = 0, length do
		local w = math.ceil(3 * (1 - math.abs(i / length - 0.42) * 1.7))
		for k = -w, w do
			local tint = if k == 0 or glow then white elseif k < 0 then Palette.Prism else Palette.Quartz
			dot(c,x+dx*i-dy*k,y+dy*i+dx*k,tint)
		end
	end
end

function Raster.vine(c: Canvas.Compositor, x: number, y: number, tx: number, ty: number, slack: number, reach: number)
	local arc = math.min(14, math.abs(tx-x)*0.18) * slack
	tx, ty = x+(tx-x)*reach, y+(ty-y)*reach-math.abs(arc)
	local dx, dy = tx-x, ty-y
	if dx*dx+dy*dy < 4 then return end
	local len = math.max(1,sqrt(dx*dx+dy*dy))
	-- Thorns and the hook are measured in world pixels, independent of reach.
	local ux, uy = dx/len, dy/len
	local nx, ny = -uy, ux
	local steps = math.min(210, math.ceil(len))
	-- The paired runners stretch taut on contact, then kink as they recoil.
	for layer = 0, 1 do
		for i = 0, steps do
			local f = i/steps
			local wrap = sin(i*0.21-reach*6)*sin(f*math.pi)^0.5
			local bend = sin(f*math.pi)*sin(f*6-reach*5)*math.min(11,len*0.14)*slack
			local offset = bend + (if layer == 0 then -1.9 else 1.9)*wrap
			local px, py = x+dx*f+nx*offset, y+dy*f+ny*offset
			dot(c,px+nx,py+ny,Palette.Briar)
			dot(c,px,py,if layer == 0 then Palette.Moss elseif wrap > 0 then Palette.Leaf else Palette.Fern)
			if layer == 1 and i%18 == 9 then
				local side = if i%36 == 9 then 1 else -1
				for k = 1, 4 do
					dot(c,px+(nx*side-ux)*k,py+(ny*side-uy)*k,if k<4 then Palette.Leaf else Palette.Bud)
				end
			end
		end
	end
	for side = -1, 1, 2 do
		for i = 0, 8 do
			local curl = side*sin(i*0.39)*math.min(4, len*0.16)
			dot(c,tx-ux*i+nx*curl,ty-uy*i+ny*curl,if i>5 then Palette.Bud else Palette.Leaf)
		end
	end
	disc(c,tx,ty,2.6,Palette.Bud,1)
end

local ember = Palette.rgba(246,64,20)
local orange = Palette.rgba(255,143,26)
local gold = Palette.rgba(255,220,80)
local violet = Palette.rgba(130,96,255)
local cyan = Palette.rgba(100,239,255)

-- The three tongues travel backwards in the direction of the airflow.
-- When hovering, convection turns the whole plume upward.
function Raster.wildfire(c: Canvas.Compositor, _team: Collision.Team, x: number, y: number,
	vx: number, vy: number, t: number, blend: number)
	local colors = Palette.Elements.Magma
	local speed = sqrt(vx*vx+vy*vy)
	local dx,dy = 0,1
	if speed > 1 then dx,dy = vx/speed,vy/speed end
	local length = (24+math.min(speed/18,19))*blend
	local r = 11*blend
	disc(c,x,y,r+5,orange,0.14)
	for layer=0,2 do
		local tint = if layer==0 then ember elseif layer==1 then orange else gold
		for branch=-1,1 do
			local reach = length*(1-0.17*layer)*(1-0.33*math.abs(branch)+0.09*sin(17*t+branch*3))
			for i=floor(reach),1,-1 do
				local u = i/reach
				local wave = sin(i*0.22-t*19+branch*2.1)
				local offset = (branch*(5+3*u)+wave*(1+3*u))*blend
				local w = (1-u*u)*(6.5-1.6*layer+wave)*blend
				disc(c,x-dx*i-dy*offset,y-dy*i+dx*offset-4*u*u,math.max(1,w),tint,1)
			end
		end
	end
	disc(c,x,y,r,ember,1)
	disc(c,x-dx,y-dy,r*0.88,orange,1)
	disc(c,x-3*dx,y-3*dy,r*0.70,gold,1)
	disc(c,x,y,r*0.61,colors.deep,1)
	disc(c,x+dx,y+dy,r*0.48,colors.mid,1)
	disc(c,x+dx*2,y+dy*2,r*0.27,white,1)
end

-- Plasma filaments run from a dense core to moving points on the shell.
-- The two trailing arcs separate and rejoin along the path of the zip.
function Raster.ball(c: Canvas.Compositor, _team: Collision.Team, x: number, y: number,
	vx: number, vy: number, t: number, blend: number)
	local colors = Palette.Elements.Tempest
	local speed = math.max(1,sqrt(vx*vx+vy*vy))
	local dx,dy = vx/speed,vy/speed
	local r = (12+sin(t*32))*blend
	local length = 60*blend
	for i=floor(length),1,-1 do
		local u = i/length
		local pulse = math.abs((u*7-t*6)%2-1)*2-1
		local px,py = x-dx*i,y-dy*i
		if i%3==0 then disc(c,px,py,r*0.7*(1-u),violet,0.24) end
		for side=-1,1,2 do
			local w = (side*7+pulse*5)*sin(u*math.pi)*blend
			dot(c,px-dy*w,py+dx*w,if side==1 then cyan else Palette.Volt,1-u*u)
		end
	end
	disc(c,x,y,r+6,violet,0.19)
	disc(c,x,y,r+2,cyan,1)
	disc(c,x,y,r,colors.deep,1)
	disc(c,x,y,r*0.78,violet,1)
	for k=0,5 do
		local a = k*math.pi/3+t*5
		local tint = if k%2==0 then Palette.Volt else cyan
		for i=1,14 do
			local u = i/14
			local b = a+0.32*sin(u*8+t*21+k)*sin(u*math.pi)
			dot(c,x+cos(b)*u*r,y+sin(b)*u*r,if i<7 then white else tint)
		end
		for i=0,6 do
			local b = a+i*0.11
			dot(c,x+cos(b)*r,y+sin(b)*r,tint)
		end
	end
	for k=0,2 do
		local a = k*2.094-t*6
		for i=0,12 do
			local b = a+i*0.055
			local d = r*(1+0.46*sin(i*math.pi/12)+0.07*sin(i*2.5+t*33))
			dot(c,x+cos(b)*d,y+sin(b)*d,if k==0 then Palette.Volt else cyan,0.85)
		end
	end
	disc(c,x,y,r*0.48,Palette.Volt,1)
	disc(c,x,y,r*0.33,white,1)
end

function Raster.hit(c: Canvas.Compositor, x: number, y: number, u: number)
	for i = 0, 7 do
		local a = i * 0.7854 + 0.28
		for k = 0, 2 do
			local r = 10 + 12*u + k*2
			dot(c,x+cos(a)*r,y+sin(a)*r,if k == 0 then white else Palette.Volt,1-u)
		end
	end
end

-- The warning grows from the cast point to the edges. The active roots
-- intertwine and hook back into the same ground, then recede before expiry.
local function brambles(c: Canvas.Compositor, x: number, y: number, time: number,
	age: number, warning: boolean, colors: Palette.Ramp)
	local rules = Weapons.Bloom
	local r = rules.RootRadius
	local growth = if warning then age/rules.RootDelay else math.clamp(math.min(age/10, (rules.RootLife-age)/18),0,1)
	for i = -r, r, 2 do
		local wave = sin(i*0.2 + time*3)
		if warning then
			if math.abs(i) <= r*growth then
				dot(c,x+i,y-1,Palette.Moss)
				dot(c,x+i,y-3-wave*1.6,Palette.Leaf)
			elseif i%8 == 0 then
				dot(c,x+i,y-1,colors.mid)
			end
		else
			for side = -1, 1, 2 do
				local py = y-(3+side*wave*2.5)*growth
				dot(c,x+i,py,if side<0 then Palette.Fern else Palette.Leaf)
				dot(c,x+i,py+1,Palette.Moss)
			end
		end
	end
	for k = -4, 4 do
		local side = if k%2 == 0 then 1 else -1
		local ox = x+k*11
		local rise = if warning then growth^3*5 else (12+sin(time*4+k*2)*3)*growth
		local tipX, tipY = ox, y-1
		for j = 0, math.ceil(rise) do
			local f = j/math.max(1,rise)
			tipX = ox+side*sin(f*5+time*2+k)*4*growth
			tipY = y-1-j
			dot(c,tipX+side*2,tipY,Palette.Briar)
			dot(c,tipX,tipY,if f>0.6 then Palette.Leaf else Palette.Fern)
		end
		dot(c,tipX,tipY,colors.mid)
		if rise > 5 then
			dot(c,tipX-side*2,tipY-2,Palette.Bud)
			dot(c,tipX-side*4,tipY,Palette.Leaf)
		end
	end
end

local function plant(c: Canvas.Compositor, x: number, y: number, time: number, view: Types.ProjectileView)
	local colors = Palette.effect(view.kind)
	local thorn = view.kind == "Thorn"
	local age = view.age or 0
	local grow = math.min(1,(age+3)/15)
	local phase = time*4+view.id
	local dx, dy = cos(view.angle or 0), sin(view.angle or 0)
	local recoil = if thorn then math.max(0,1-math.abs(age-Weapons.Bloom.Interval)/7) else 0
	local cx = x+sin(phase)*1.5-dx*recoil*4
	local cy = y+8-(14+sin(phase)*1.4)*grow-dy*recoil*4
	for side = -1, 1, 2 do
		for i = 0, 12 do
			local u = i/12
			local px = x+side*i*grow
			local py = y+8-sin(u*math.pi)*4*grow
			dot(c,px,py,Palette.Moss)
			dot(c,px,py-2,if i<9 then Palette.Fern else Palette.Leaf)
			dot(c,x+(cx-x)*u+side*sin(u*5)*3,y+8+(cy-y-8)*u,Palette.Moss)
		end
	end
	if thorn then
		-- Two toothed jaws open around the firing line.
		local gape = 0.33+0.33*recoil+0.10*sin(phase)
		for i = -2, 2 do
			local a = (view.angle or 0)+math.pi+i*0.72
			for j = 4, 12 do
				dot(c,cx+cos(a)*j*grow,cy+sin(a)*j*grow,if j>9 then Palette.Bud else Palette.Fern)
			end
		end
		disc(c,cx,cy,8*grow,Palette.Briar,1)
		for side = -1, 1, 2 do
			for j = -6, 10 do
				local width = side*(4+gape*math.max(0,j)-math.abs(j-2)*0.26)*grow
				local px, py = cx+dx*j*grow-dy*width, cy+dy*j*grow+dx*width
				disc(c,px,py,(if j<6 then 3.4 else 2.2)*grow,if side<0 then colors.mid else colors.deep,1)
			end
			for j = 4, 9, 5 do
				local width = side*(4+gape*j-math.abs(j-2)*0.26)*grow
				local px, py = cx+dx*j*grow-dy*width, cy+dy*j*grow+dx*width
				for k = 1, 4 do
					dot(c,px+dy*side*k,py-dx*side*k,if k<3 then Palette.Bud else white)
				end
			end
		end
		disc(c,cx-dx*2,cy-dy*2,2.5*grow,Palette.Bud,1)
	else
		-- Lily opens in a shallow cup and sheds slow, rising pollen.
		for i = -2, 2 do
			local a = i*(0.65+0.09*sin(phase))
			local px, py = cx+sin(a)*8*grow, cy-cos(a)*6*grow
			disc(c,px,py,4.7*grow,if i%2==0 then Palette.Bud else white,1)
			disc(c,px,py+2,3*grow,colors.hot,1)
			local u = (time*0.84+i*0.2)%1
			local ox, oy = x+i*6+sin(u*5+i)*4,cy-6-u*22
			dot(c,ox,oy,Palette.Bud,1-u)
			if i%2==0 and u<0.6 then
				for sign = -1, 1, 2 do
					dot(c,ox+sign*2,oy,Palette.Leaf,1-u)
					dot(c,ox,oy+sign*2,Palette.Leaf,1-u)
				end
			end
		end
		disc(c,cx,cy,5*grow,colors.mid,1)
		disc(c,cx,cy-1,2.4*grow,white,1)
		for j = -8, 8 do
			dot(c,cx+j*grow,cy+5-math.abs(j)*0.36,Palette.Leaf)
		end
	end
	for i = 1, math.ceil((view.hp or 90)/10) do dot(c,x-10+i*2,y+9,colors.mid) end
end

function Raster.shot(c: Canvas.Compositor, view: Types.ProjectileView, x: number, y: number, time: number)
	local colors = Palette.effect(view.kind)
	local dx, dy = cos(view.angle or 0), sin(view.angle or 0)
	local phase = time * 16 + view.id * 2.4
	local kind = view.kind
	local age = view.age or 0
	if kind == "Roots" or kind == "RootMark" then
		brambles(c,x,y,time,age,kind == "RootMark",colors)
	elseif kind == "BoltMark" then
		local u = math.min(1,age / Weapons.Tempest.BoltDelay)
		local r = Weapons.Tempest.BoltRadius
		ring(c,x,y,r,colors.mid,0.8,time*2)
		ring(c,x,y,math.max(2,r*(1-u)),Palette.Volt,1,-time*4)
		for i = -3, 3 do
			dot(c,x+i*2,y,Palette.Volt)
			dot(c,x,y+i*2,Palette.Volt)
		end
	elseif kind == "Bubble" then
		local pips = math.ceil((view.hp or Weapons.Gale.Health)*3/Weapons.Gale.Health)
		local spin = phase*0.29
		local wobble = sin(spin)*(0.85+0.32*(3-pips))
		local rx,ry = 10+wobble,10-wobble
		disc(c,x,y,9,colors.deep,0.45)
		-- Thin glass edge with a fixed sky reflection and a travelling caustic.
		for i=0,39 do
			local a = i*math.pi/20
			local vx,vy = cos(a),sin(a)
			local px,py = x+vx*rx,y+vy*ry
			dot(c,px+vx*2,py+vy*2,colors.rim,0.9)
			dot(c,px,py,if i>=23 and i<=29 then white elseif i<13 then Palette.Mist else colors.mid)
			if cos(a-spin)>0.86 then dot(c,px-vx*2,py-vy*2,Palette.Wind,0.92) end
		end
		-- A coiled gust and three pressure marks along the bottom edge.
		for i=0,16 do
			local a,r = spin-i*0.28,6-i*0.29
			dot(c,x+cos(a)*r,y+sin(a)*r,if i<4 then white else colors.mid,1-i/21)
		end
		for i=-1,1 do
			local py = y+ry-1-2*math.abs(i)
			disc(c,x+4*i,py,2.6,colors.rim,1)
			dot(c,x+4*i,py,if i+2<=pips then white else colors.deep)
		end
	elseif kind == "Seed" then
		for i = 10, 1, -1 do
			local flutter = sin(phase+i*0.5)*i*0.38
			dot(c,x-dx*i-dy*flutter,y-dy*i+dx*flutter,Palette.Leaf,1-i/11)
			dot(c,x-dx*i+dy*flutter,y-dy*i-dx*flutter,Palette.Moss,1-i/11)
		end
		disc(c,x,y,3.5,colors.mid,1)
		disc(c,x+dx*2,y+dy*2,2,Palette.Bud,1)
	elseif kind == "Crystal" then
		-- Grow the wake only as far as the crystal has travelled since launch.
		local length = math.min(72,age*Weapons.Geode.Speed/Config.TickRate)
		for i = floor(length), 7, -2 do
			local u = 1-i/76
			local px,py = x-dx*i,y-dy*i
			local wave = sin(i*0.17+phase)*(9-5*u)
			disc(c,px,py,1+4*u,colors.deep,u*0.8)
			disc(c,px,py,0.8+2*u,colors.hot,u)
			dot(c,px-dy*wave,py+dx*wave,Palette.Prism,u)
			dot(c,px+dy*wave,py-dx*wave,colors.mid,u)
		end
		-- Draw in screen cells so diagonal facets have a continuous dark rim.
		for j=-7,7 do
			for i=-7,7 do
				local a,b = 2*(i*dx+j*dy),2*(j*dx-i*dy)
				local edge = math.abs(a+2)*0.56+math.abs(b)
				if edge <= 8.5 then
					local tint = if edge > 6.5 then colors.rim elseif math.abs(b)<1.5 or a>6 then white
						elseif b<0 then colors.hot elseif a<0 then colors.deep else colors.mid
					dot(c,x+i*2,y+j*2,tint)
				end
			end
		end
	elseif kind == "Spire" or kind == "Fuse" then
		local f = if kind == "Fuse" then math.min(1,age / Weapons.Geode.Fuse) else 0
		local shift = sin(time*57) * f * 3
		if kind == "Fuse" then
			ring(c,x,y,Weapons.Geode.Radius,colors.mid,0.65,time*3)
			disc(c,x,y-1,14+f*6,Palette.Prism,0.15+f*0.36)
		end
		for i = -1, 1 do
			quartz(c,x+shift+i*3,y+6,i*0.5,-1,21-8*math.abs(i),f>0 and sin(time*18)>1-f)
		end
		disc(c,x,y+4,4,colors.mid,1)
	elseif kind == "Thorn" or kind == "Lily" then
		plant(c,x,y,time,view)
	elseif kind == "Flame" then
		local u = math.clamp((view.age or 0) / Weapons.Embers.FlameLife, 0, 1)
		local r = 3 + 5 * u + sin(phase) * 0.8
		local fade = math.min(1, (1 - u) * 5)
		-- A turbulent wake connects packets without hiding their leading edge.
		for i = 4, 1, -1 do
			local offset = sin(phase - i * 0.55) * 0.65 * i
			local px, py = x - dx * 3 * i - dy * offset, y - dy * 3 * i + dx * offset
			disc(c, px, py, r * (1 - i * 0.13), colors.mid, (0.55 - i * 0.09) * fade)
		end
		disc(c, x, y, r + 3, colors.deep, 0.26 * fade)
		disc(c, x, y, r, colors.mid, 0.84 * fade)
		disc(c, x - dx * 2, y - dy * 2, r * (0.75 - u * 0.45), colors.hot, fade)
		dot(c, x - dx * 5 + sin(phase) * 6, y - r - 3, colors.hot, fade)
	elseif kind == "Orb" then
		disc(c, x, y, 5, colors.deep, 1)
		disc(c, x, y, 3.6, colors.mid, 1)
		dot(c, x + cos(phase) * 2, y + sin(phase) * 2, white)
	elseif kind == "Drop" then
		for i = 1, 4 do
			local u = (phase*0.22 + i/4)%1
			local back = 3+u*12
			local side = (if i%2==0 then 1 else -1)*(2+u*4)
			local px,py = x-dx*back-dy*side,y-dy*back+dx*side+5*u*u
			disc(c,px,py,1.8-u,current,1-u)
			dot(c,px,py-1,foam,1-u)
		end
		for i = 1, 5 do dot(c, x - dx*i*2, y - dy*i*2, Palette.Water.caustic, 1 - i / 6) end
		disc(c, x, y, 3.8, current, 1)
		disc(c, x - dx, y - dy, 2.5, foam, 1)
		dot(c, x - 4*dx, y - 4*dy, colors.mid)
		dot(c, x, y - 1, white)
	else
		local length = if kind == "Shard" then 7 else 4
		for i = length, 0, -1 do
			local u = i / length
			local px, py = x - dx*i*1.6, y - dy*i*1.6
			local width = math.sin(u * math.pi) * (if kind == "Shard" then 2.6 else 1.8)
			dot(c, px - dy*width, py + dx*width, colors.mid, 1 - u * 0.5)
			dot(c, px, py, Palette.Ice.light)
			dot(c, px + dy*width, py - dx*width, white)
		end
		dot(c, x, y, white)
	end
end

-- Bridge the animated limb to the first replicated flame. Keep this short
-- enough to read as emission even when the stream hits a nearby wall.
function Raster.jet(c: Canvas.Compositor, _team: Collision.Team, x: number, y: number, angle: number, time: number)
	local colors = Palette.Elements.Magma
	local dx, dy = cos(angle), sin(angle)
	for i = 11, 0, -1 do
		local u = i / 11
		local shift = sin(time * 19 - u * 5) * u * 2
		local px, py = x + dx * i * 1.6 - dy * shift, y + dy * i * 1.6 + dx * shift
		disc(c, px, py, 3 + 2 * u, colors.mid, 0.74 - u * 0.39)
		disc(c, px, py, 2.5 - u, colors.hot, 1 - u * 0.7)
	end
end

function Raster.stream(c: Canvas.Compositor, _team: Collision.Team, x: number, y: number, tx: number, ty: number,
	time: number, surge: boolean, draining: boolean?)
	if draining then time = -time end
	local dx, dy = tx - x, ty - y
	local length = math.max(1, sqrt(dx*dx + dy*dy))
	local colors = Palette.Elements.Water
	local steps = math.min(320, math.ceil(length))
	for i = 0, steps do
		local u = i / steps
		local phase = u * length * 0.10 - time * 9
		local bend = sin(u * math.pi) * (5 * sin(phase) + 3 * cos(time * 4))
		local px, py = x + dx*u - bend * dy / length, y + dy*u + bend * dx / length
		local pulse = (u * length - time * 105) % 36
		if i % 2 == 0 then
			disc(c, px, py, if surge then 5 else 3.6, if surge then colors.mid else current, 0.57)
		end
		dot(c, px, py, if pulse < 7 or surge then white else foam)
		if pulse < 1.1 then
			disc(c, px, py, 2.8, if surge then colors.hot else colors.mid, 1)
			dot(c, px, py - 1, white)
		end
	end
	if draining then return end
	for i = 1, 3 do
		local u = (time * 1.6 + i/3) % 1
		local px, py = tx + sin(i * 4 + time * 2) * 10, ty - 26*u
		dot(c, px, py, white, 1 - u)
		dot(c, px + 2, py, colors.hot, 1 - u)
		dot(c, px - 2, py, colors.hot, 1 - u)
		dot(c, px, py + 2, colors.hot, 1 - u)
		dot(c, px, py - 2, colors.hot, 1 - u)
	end
end

function Raster.shield(c: Canvas.Compositor, _team: Collision.Team, x: number, y: number, time: number)
	for i = 0, 55 do
		local a = i * math.pi / 28 + time * 2
		if i % 14 < 10 then
			dot(c, x + 18 * cos(a), y + 22 * sin(a), if i % 14 < 2 then white else Palette.Elements.Water.hot, 0.85)
		end
	end
end

-- Each family has its own silhouette outside the victim's outline.
-- u runs outward on contact and inward as the body coalesces.
function Raster.signature(c: Canvas.Compositor, kind: string, x: number, y: number, u: number, reform: boolean?)
	local p = Palette.effect(kind)
	local fade = if reform then math.min(1,(1-u)*5,u*6) else math.min(1,(1-u)*2.4)
	local r = if reform then 7+24*u else 17+23*math.sqrt(u)
	-- Launch from above the feet, so the lower arc stays out of the deck.
	y -= if reform then 15*u else 6
	if not reform and kind=="Afterburn" then r *= 0.65 end
	local turn = if reform then u*2.4 else 0
	if not reform and u < 0.22 then
		disc(c,x,y,8-20*u,p.hot,0.78-3*u)
	end
	if kind=="Flame" or kind=="Wildfire" or kind=="Afterburn" then
		local count = if kind=="Wildfire" then 9 elseif kind=="Afterburn" then 3 else 5
		for i=1,count do
			local a=i*6.28/count+turn
			local px,py=x+cos(a)*r,y+sin(a)*r*0.56-u*15
			for j=0,5 do
				local fx=px+sin(5*u+i+j*0.6)*j*0.7
				dot(c,fx,py-j*2,p.mid,fade)
				if j<3 then dot(c,fx+2,py-j*2,p.hot,fade) end
			end
		end
	elseif kind=="Shard" or kind=="Hail" then
		for i=1,6 do
			local a=i*math.pi/3+turn
			for j=0,7 do
				local d=r-j*1.4
				local px,py=x+cos(a)*d,y+sin(a)*d
				dot(c,px,py,p.hot,fade)
				if j==3 then
					for k=-1,1,2 do dot(c,px+cos(a+k)*4,py+sin(a+k)*4,p.mid,fade) end
				end
			end
			if kind=="Hail" then disc(c,x+cos(a)*r,y+sin(a)*r,3,p.mid,fade) end
		end
	elseif kind=="Stream" then
		for i=1,4 do
			local a = i*math.pi/2+u*1.6
			local radius = 27-16*u
			local px,py = x+cos(a)*radius,y+sin(a)*radius*0.8
			disc(c,px,py,2.4,current,fade)
			dot(c,px,py-1,foam,fade)
		end
	elseif kind=="Drop" then
		for i=1,7 do
			local a=i*6.28/7+turn
			local px,py=x+cos(a)*r,y+sin(a)*r-32*u*(1-u)
			disc(c,px,py,3.7,p.deep,fade)
			disc(c,px,py-1,2.7,p.mid,fade)
			dot(c,px-1,py-2,p.hot,fade)
		end
	elseif kind=="Shock" or kind=="Bolt" then
		for i=1,if kind=="Bolt" then 7 else 4 do
			local a=i*2.4+turn
			for j=0,11 do
				local d=r-j*1.15
				local z=math.abs((j+floor(u*5))%6-3)*2-3
				local px,py=x+cos(a)*d-sin(a)*z,y+sin(a)*d+cos(a)*z
				dot(c,px+2,py+2,p.deep,fade)
				dot(c,px,py,p.mid,fade)
				dot(c,px,py-2,p.hot,fade)
			end
		end
	elseif kind=="Pop" or kind=="Burst" then
		for i=1,3 do
			for j=0,19 do
				local a=i*2.094+u*4+j*0.076
				local d=r-j*0.26
				local px,py=x+cos(a)*d,y+sin(a)*d*(if kind=="Burst" then 0.56 else 1)
				dot(c,px,py,p.hot,fade)
				if j<12 then dot(c,px+cos(a)*2,py+sin(a)*2,p.mid,fade) end
			end
		end
	elseif kind=="Crystal" or kind=="Spire" then
		for i=1,6 do
			local a=i*1.047+turn
			local dx,dy=cos(a),sin(a)
			if kind=="Spire" then
				dx,dy=(i-3.5)*0.33,-0.95+0.24*math.abs(i-3.5)
			end
			quartz(c,x+dx*r*0.65,y+dy*r*0.65,dx,dy,math.max(1,math.floor(13*fade)),u<0.1)
		end
	elseif kind=="Vine" or kind=="Seed" then
		for i=1,5 do
			local a=i*1.257+turn+u
			local px,py=x+r*cos(a),y+r*sin(a)
			for j=-4,4 do
				local fx,fy=px+cos(a)*j*1.6,py+sin(a)*j*1.6
				disc(c,fx,fy,(5-math.abs(j))*0.84,if kind=="Seed" then Palette.Bud else Palette.Fern,fade)
				dot(c,fx,fy,Palette.Leaf,fade)
			end
		end
		if kind=="Vine" then ring(c,x,y,r*0.77,Palette.Leaf,fade,0.4+u*4) end
	end
end

-- The crawl pools under the emerging rig and is pulled into its center.
function Raster.pool(c: Canvas.Compositor, form: string, x: number, feet: number, u: number)
	local p = Palette.Elements[form]
	local width = 19*(1-u)
	for i=-math.floor(width/2),math.floor(width/2) do
		local d = i*2/width
		local h = math.floor((1-d*d)*(5+4*u+sin(i*0.63+u*6)))
		for j=0,h do
			dot(c,x+i*2,feet-2-2*j,if j==h then p.hot elseif j>h/2 then p.mid else p.deep,1-u*u)
		end
	end
end

function Raster.duration(kind: Types.EffectKind): number
	if kind == "Uproot" then return 0.49 end
	if kind == "Pop" then return 0.32 end
	if kind == "Damage" then return 0.31 end
	if kind == "Burst" or kind == "Fizzle" then return 0.24 end
	return 0.18
end

-- Two hooked shoots close over the lower body. The tips keep flexing
-- while the victim walks, leaving the eyes and aim direction clear.
function Raster.grasp(c: Canvas.Compositor, x: number, y: number, t: number, growth: number, scale: number)
	local reach = growth*scale
	for side=-1,1,2 do
		local flex = sin(t*8+side)*2
		-- The outer fingers rise first and hook back toward the ankles.
		for j=0,19 do
			local a = j*0.15
			local px = x+side*(15+6*sin(a)+flex-0.27*j)*scale
			local py = y-(2+0.9*j+8*math.max(0,sin(a*1.7-2)))*reach
			disc(c,px,py,3-j*0.07,Palette.Briar,growth)
			dot(c,px,py-1,if j>14 then Palette.Bud else Palette.Leaf,growth)
		end
		for i=0,26 do
			local u = i/26
			local px = x+side*(22-33*u+4*sin(u*6.28)+flex*u)*scale
			local py = y-(2+u*10+side*3*u+3*math.max(0,sin((u-0.55)*7)))*reach
			disc(c,px,py,3.7-1.6*u,Palette.Briar,growth)
			disc(c,px,py-0.7,2.4-1.2*u,Palette.Fern,growth)
			dot(c,px,py-2,if i>20 then Palette.Bud else Palette.Leaf,growth)
			if i==6 or i==18 then
				for j=1,6 do
					local w = if i==6 then side else -side
					disc(c,px+w*j,py-j*reach,2.4-j*0.22,Palette.Leaf,growth)
				end
			end
		end
	end
end

local function uproot(c: Canvas.Compositor, v: Types.Effect, u: number)
	local thorn = v.value==1
	local fade = math.min(1,(1-u)*3)
	local x,y = v.x,v.y-5
	local lift = u*(1-u)
	-- The stem recoils into the soil as the paired jaws tumble apart.
	for side=-1,1,2 do
		for j=0,12 do
			local px = x+side*(j+sin(j*0.45+u*9)*3)*(1-u)
			local py = y+14-(13-j)*(1-u)^4
			dot(c,px,py,Palette.Moss,fade)
			dot(c,px,py-2,Palette.Leaf,fade)
		end
		local a = side*(u*4.7+0.25)
		local cx,cy = x+side*(3+26*u),y+17*u-88*lift
		for j=-7,7 do
			local w = side*(4-j*j*0.08)
			local px,py = cx+cos(a)*w-sin(a)*j,cy+sin(a)*w+cos(a)*j
			disc(c,px,py,3,Palette.Briar,fade)
			disc(c,px,py-1,2,if thorn then Palette.Leaf else Palette.Bud,fade)
			if thorn and j%5==0 then dot(c,px-side*cos(a)*4,py-side*sin(a)*4,white,fade) end
		end
	end
	if u<0.23 then disc(c,x,y,11*(1-u/0.23),Palette.Bud,1-u/0.23) end
	for i=1,11 do
		local a = i*2.4+v.id
		local px = x+cos(a)*(5+31*u)+sin(a+u*11)*u*5
		local py = y+16*u-(56+sin(a)*49)*lift
		local tilt = a+u*8
		for j=-2,2 do
			dot(c,px+j*cos(tilt),py+j*sin(tilt),if j<0 then Palette.Fern elseif i%3==0 then Palette.Bud else Palette.Leaf,fade)
		end
	end
end

local function rupture(c: Canvas.Compositor, v: Types.Effect, u: number)
	local x,y = v.x,v.y
	local safe = v.kind=="Fizzle"
	local fade = 1-u*u
	local r = if safe then 10*(1-u) else 8+(v.value-8)*(1-(1-u)^3)
	if safe then
		ring(c,x,y,r,Palette.Mist,fade,0)
	else
		if u<0.32 then disc(c,x,y,11+u*36,Palette.Wind,0.85-u*2.6) end
		ring(c,x,y,r,Palette.Mist,(1-u)*0.82,u*0.3)
	end
	-- The film tears into curved strips, with little pockets of air
	-- peeling off their tips. A shot-down bubble collapses in place.
	for i=1,6 do
		local a = i*math.pi/3+v.id+u*0.9
		local d = r*(0.91+0.08*sin(i*7))
		local steps = if safe then 4 else 17
		for j=0,steps do
			local q = j/steps
			local b = a-q*(0.85-0.44*u)
			local radius = d*(1-q*q*0.49)
			local px,py = x+cos(b)*radius,y+sin(b)*radius
			if j<steps*0.6 then dot(c,px-2*cos(b),py-2*sin(b),Palette.Mist,fade) end
			dot(c,px,py,Palette.Wind,fade*(1-q))
		end
		local outward = if safe then 7+u*9 else d*0.76
		local px,py = x+cos(a-0.3)*outward,y+sin(a-0.3)*outward-10*u
		ring(c,px,py,(if safe then 2 else 4)*(1-u),Palette.Mist,fade,0)
		dot(c,px-1,py-1,white,fade)
	end
end

function Raster.impact(c: Canvas.Compositor, view: Types.Effect, u: number)
	if view.kind == "Damage" then
		Raster.signature(c,Types.Hits[view.value] or "",view.x,view.y,u)
		return
	end
	local colors = Palette.effect(view.kind)
	if view.kind == "Splash" then
		for i=-3,3 do
			local a = view.value + math.pi + i*0.48
			local travel = (if i%2==0 then 25 else 16)*u
			local px = view.x + cos(a)*travel
			local py = view.y + sin(a)*travel - 38*u*(1-u)
			disc(c,px,py,2.6-1.5*u,current,1-u*u)
			dot(c,px,py-1,foam,1-u*u)
		end
		return
	end
	if view.kind == "Bolt" or view.kind == "Shock" then
		local bolt = view.kind == "Bolt"
		local count = if bolt then 1 else 5
		for k = 1, count do
			local a = if bolt then -math.pi/2 else view.value+(k-3)*Weapons.Tempest.HalfAngle/2
			local length = if bolt then math.max(0,math.ceil(view.y-c.originY)) else Weapons.Tempest.Reach
			if not bolt then
				length *= Projectile.worldHit(view.team, view.x, view.y, cos(a)*length, sin(a)*length, 1) or 1
			end
			local dx, dy = cos(a), sin(a)
			for i = 0, length do
				local zig = (sin(i*0.27+k*31+floor(u*4))+sin(i*0.09+k))*math.min(4,i*0.3,(length-i)*0.18)
				local px, py = view.x+dx*i-dy*zig, view.y+dy*i+dx*zig
				dot(c,px+1,py+1,Palette.Volt,1-u)
				dot(c,px,py,white,1-u)
			end
		end
		if bolt then ring(c,view.x,view.y,view.value*sqrt(u),Palette.Volt,1-u,0) end
		return
	elseif view.kind == "Uproot" then
		uproot(c,view,u)
		return
	elseif view.kind == "Pop" or view.kind == "Fizzle" then
		rupture(c,view,u)
		return
	elseif view.kind == "Fracture" then
		local r = view.value * sqrt(u)
		ring(c,view.x,view.y,r,Palette.Prism,1-u,u)
		for i = 1, 10 do
			local dx, dy = cos(i*2.4), sin(i*2.4)
			local d = r*(0.5+0.05*i)
			if u<0.72 then quartz(c,view.x+dx*d,view.y+dy*d,dx,dy,6,false)
			else dot(c,view.x+dx*d,view.y+dy*d,white,1-u) end
		end
		return
	elseif view.kind == "Burst" then
		local reach = Weapons.Gale.BurstOrigin + Weapons.Gale.BurstRight
		local dx, dy = cos(view.value), sin(view.value)
		for layer = 0, 1 do
			local progress = math.clamp(u * 1.25 - layer * 0.2, 0, 1)
			if progress == 0 then continue end
			for i = -24, 24 do
				local along = 15 + (reach - 15) * (1 - (1 - progress)^2) - i*i * 0.028
				local across = i * math.sqrt(progress)
				local px = view.x + dx * along - dy * across
				local py = view.y + dy * along + dx * across
				dot(c, px, py, if layer == 0 then white else colors.hot, 1 - progress)
				if i % 4 == 0 then dot(c, px - dx * 5, py - dy * 5, colors.mid, 1 - progress) end
			end
		end
		return
	end
	for i = 0, 6 do
		local a = view.value + i * 2.4 + view.id
		local r = u * (10 + i * 2)
		local px, py = view.x + cos(a)*r, view.y + sin(a)*r + 10*u*u
		local cold = view.kind == "Shatter"
		dot(c, px, py, if view.kind == "Wilt" then Palette.Leaf elseif cold then Palette.Ice.light else colors.hot, 1 - u)
		if view.kind == "Shatter" then dot(c, px - cos(a)*2, py - sin(a)*2, white, 1 - u) end
	end
end

return Raster
