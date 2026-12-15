local Atlas = require("../src/client/UI/HudAtlas")
local Sheet = require("../src/shared/Maps/PixelSheet")
local Layout = require("../src/shared/UI/MarkerLayout")
local Relics = require("../src/shared/Config/RelicRegistry")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local pixels=Sheet.decode(Atlas.sheet)
local ink,white,mint,rose,blue,gold=0x0c1020,0xf7f5e8,0x71fadc,0xff897a,0x8dc5ff,0xffc26a
local Hud={}
local trails={}
function Hud.reset() table.clear(trails) end
local function text(x,y,s,color,font,center)
	local glyphs=Atlas.fonts[font or 1].glyphs
	if center then
		local w=0
		for j=1,#s do w+=glyphs[string.byte(s,j)-31][6] end
		x-=math.floor(w/2)
	end
	for j=1,#s do
		local g=glyphs[string.byte(s,j)-31]
		if g[3]>0 then blit(pixels,768,x,y+g[5],g[1],g[2],g[3],g[4],1,color) end
		x+=g[6]
	end
end
local function icon(name,x,y)
	local r=Atlas.sprites[name]
	blit(pixels,768,x,y,r[1],r[2],r[3],r[4],1)
end
local function panel(x,y,w,h)
	rect(x+3,y,w-6,h,ink)
	rect(x,y+3,w,h-6,ink)
	rect(x+4,y+1,w-8,1,0x384563)
end
local function health(a,x,y,color)
	local hp=a.combat.hp
	local cap=Relics.Forms[a.state.formId].maxHealth
	local fill,trail=Layout.gauge(hp,cap,trails[a.userId] or 0,1/60)
	trails[a.userId]=trail
	rect(x,y,72,4,0x392d45)
	rect(x,y,trail,4,white)
	rect(x,y,fill,4,if a.state.devolved then 0xc99fff elseif hp<=cap/4 then gold else color)
	for j=1,3 do rect(x+j*18,y,1,2,ink) end
end
local function marker(a,me,placed,ox,oy)
	local s=a.state
	local x,y=math.round(s.x-ox),math.round(s.y-oy)
	if x<0 or x>640 or y<0 or y>360 then return end
	local you=a==me
	local ally=Arena.mode~="FFA" and s.team==me.state.team
	local color=if you then mint elseif ally then blue else rose
	local box={width=80,height=21}
	Layout.place(box,placed,x,y-(if s.devolved then 11 else 39),640,360)
	table.insert(placed,box)
	local l,b=box.left,box.bottom
	panel(l,b-21,80,21)
	if you and s.devolved then
		text(l+40,b-18,"REFORMING",mint,1,true)
	else
		text(l+4,b-18,if you then "YOU" elseif ally then "ALLY" else "ENEMY",color)
		text(l+54,b-18,tostring(math.ceil(a.combat.hp)),white)
	end
	health(a,l+4,b-7,color)
	if you then
		for i=0,3 do rect(l+36+i,b+i,8-2*i,1,mint) end
		icon("Brackets",x-18,y+math.round(24*s.scale))
	end
end
local function kit(a)
	local f,k=a.state.formId,a.combat
	if f=="Base" then return "PICK A CORE" end
	if f=="Magma" then
		local time=if k.motion>0 then k.motion else k.lance
		return math.floor(k.energy).."   "..(if time>0 then string.format("%.1fs",time/60) else "READY")
	end
	if f=="Ice" then return math.floor(k.energy).."   HAIL "..k.clip end
	if f=="Bloom" then return math.floor(k.energy).." SEEDS" end
	return k.clip.."   "..(if f=="Water" then "DROPS" elseif k.lance>0 then string.format("%.1fs",k.lance/60) else "READY")
end
function Hud.draw(snap,me,ox,oy,mx,my,full,stats,fps,slots,kills)
	local placed={}
	marker(me,me,placed,ox,oy)
	for _,a in snap.players do if a~=me then marker(a,me,placed,ox,oy) end end
	local f=me.state.formId
	panel(8,307,144,45)
	icon(f,12,310)
	if me.state.devolved then
		text(99,325,"Reforming...",mint,2,true)
	else
		text(54,313,string.upper(f),mint,3)
		text(54,332,kit(me),white)
	end
	local width=math.min(90,math.floor(476/#slots))
	for i,form in slots do
		local x=632-(#slots-i+1)*width
		panel(x,318,width-2,34)
		local color=if f==form then mint else white
		if f==form then rect(x+3,318,width-8,2,color) end
		text(x+math.floor(width/2),323,tostring(i),color,1,true)
		text(x+math.floor(width/2),337,string.upper(form),color,1,true)
	end
	if snap.hill then
		local h=snap.hill
		local phase=if h.phase=="Setup" then "SETUP "..math.ceil(h.timer/60) else string.upper(h.phase)
		if Arena.mode=="FFA" then
			local seconds=math.ceil(h.timer/60)
			if h.phase=="Live" then phase=string.format("%d:%02d",math.floor(seconds/60),seconds%60) end
			if h.phase=="Victory" then phase=if kills==h.red then "YOU WIN" else "FINAL" end
			panel(204,8,232,24)
			text(320,15,"YOU "..kills.."    "..phase.."    LEAD "..h.red.."/"..h.blue,white,1,true)
		else
			panel(214,8,212,24)
			text(320,15,math.ceil(h.red/60).."    "..phase.."    "..math.ceil(h.blue/60),gold,2,true)
		end
	end
	if stats then
		panel(444,33,188,22)
		text(451,39,fps.." FPS   /   "..(if full then "60 HZ ALL" else "30 YOU   20 OTHERS"),white)
	end
	-- A clear aperture with stepped tips and a one-pixel aiming point.
	for side=-1,1,2 do
		local x,y=mx+side*7,my+side*7
		rect(x-3,my-2,7,5,ink)
		rect(mx-2,y-3,5,7,ink)
		rect(x-2,my-1,5,3,mint)
		rect(mx-1,y-2,3,5,mint)
		rect(x-2,my,5,1,white)
		rect(mx,y-2,1,5,white)
		rect(x-2*side,my-1,1,3,white)
		rect(mx-1,y-2*side,3,1,white)
	end
	rect(mx-1,my-1,3,3,ink)
	rect(mx,my,1,1,0xffff79)
end
function Hud.help()
	rect(0,0,640,360,0x171c2f)
	panel(75,24,490,312)
	text(320,42,"SLIME ARENA",mint,5,true)
	local lines={
		{"A / D    W    S","Move, jump and drop through platforms"},
		{"MOUSE 1     SPACE","Primary and secondary powers"},
		{"MOUSE 2","Water drops, Gale pop or Ice block"},
		{"BLOOM","Right click for thorns, Shift + RMB for lily"},
		{"1 - 7     SHIFT + S","Pick a core or cycle to the next"},
		{"F5     F6     F7","Vesper FFA, flat practice or 2v2"},
		{"F9     R","Vesper practice or restart scene"},
		{"F2","Switch full and Roblox animation rates"},
		{"F3     F4","Toggle diagnostics or hide the HUD"},
		{"F8     F11","Capture to Pictures or toggle fullscreen"},
	}
	for i,row in lines do
		text(98,65+21*i,row[1],mint)
		text(246,65+21*i,row[2],white)
	end
	text(320,305,"ESC  /  F1     RESUME",gold,2,true)
end
return Hud
