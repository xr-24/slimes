-- Offline client. Coordinates in this file are world pixels (two per art cell).
local Runtime = require("../src/shared/Runtime/WorldRuntime")
local Arena = require("../src/shared/Levels/SandboxArenaLevel")
local Controls = require("../src/shared/Sim/ControlInput")
local CoreSlots = require("../src/shared/Sim/CoreSlots")
local Movement = require("../src/shared/Sim/ArenaMovement")
local Hill = require("../src/shared/Sim/HillMatch")
local Canvas = require("../src/shared/Void/VoidCompositor")
local Art = require("../src/shared/Slimes/AttackRaster")
local HillArt = require("../src/shared/Slimes/HillRaster")
local Rig = require("../src/client/ProceduralElementalRenderer")
local Goo = require("../src/client/GooRenderer")
local Camera = require("../src/client/Camera2D")
local Sheet = require("../src/shared/Maps/PixelSheet")
local Vesper = require("../src/client/VesperData/Manifest")
local Hud = require("./hud")
local viewport = Vector2.new(1280,720)
local canvas = Canvas.new(322,182,1)
local full, clean, paused, stats = true,false,false,false
local world,snapshot,me,seq,epoch,scene
local rigs,impacts,goo
local ox,oy=0,0
local maps={"ctf_vesper","practice_flat","koth_basalt","ctf_vesper"}
local slots,round={},nil
local function updateSlots()
	local current=if snapshot.hill then snapshot.hill.round else 0
	if round~=current then
		round=current
		table.clear(slots)
	end
	CoreSlots.update(slots,me.member)
end
local function sync()
	snapshot=world.snapshot(0)
	for _,actor in snapshot.players do
		if actor.userId==1 then me=actor end
	end
	if me.epoch~=epoch then seq,epoch=me.ack,me.epoch end
	local view=Camera.follow(viewport,Vector2.new(me.state.x,me.state.y),Vector2.new(Arena.width,Arena.height))
	ox,oy=math.round(-view.offset.X/2),math.round(-view.offset.Y/2)
end
local function choose(form,splash)
	world.action(1,(if splash then "Cycle" else "Select")..form,me.epoch)
	sync()
end
local function refresh()
	sync()
	updateSlots()
	if scene==1 and me.state.formId=="Base" and not me.state.devolved and slots[1] then
		choose(slots[1])
	end
end
local function start(index)
	scene=index
	local mode=if index==1 then "FFA" elseif index==3 then "KOTH" else "Practice"
	world=Runtime.new({mode=mode,mapId=maps[index],rotation={maps[index]},
		enemyBots=if index==1 then 5 else nil,
		enableDummies=mode=="Practice",enableMapVote=false,autoBalance=false})
	if index==3 then world.setAutofillTarget(2) end
	world.addPlayer(1,"You","Red")
	rigs,impacts,goo={},{},Goo.new()
	epoch,round=nil,nil
	Hud.reset()
	refresh()
end

local function background()
	local theme=Arena.theme
	rect(0,0,640,360,theme.sky)
	if Arena.id=="ctf_vesper" then
		for _,s in Vesper do
			if not s.image then s.image=Sheet.decode(s) end
			if s.fx==1 then
				blit(s.image,s.w,2*s.x-ox,2*s.y-oy,0,0,s.w,s.h,2)
			else
				local x=math.round(320-s.w+2*s.x-(ox+320-2229)/(s.fx*s.fx))
				local y=math.round(180-s.h+2*s.y-(oy+180-807)/(s.fy*s.fy))
				for col=x%(s.w*2)-s.w*2,639,s.w*2 do
					blit(s.image,s.w,col,y,0,0,s.w,s.h,2)
				end
			end
		end
		return
	end
	if Arena.hill then
		for i=0,math.floor(Arena.width/40)-1 do
			local y=478-(i*Arena.pillarSeed%11)*16
			rect(i*40-ox,y-oy,38,560-y,theme.pillar)
			rect(i*40-ox,y-oy,38,3,theme.pillarCap)
		end
	end
	for _,c in Arena.colliders do
		local b=c.bounds
		local x,y,w,h=b.left-ox,b.top-oy,b.right-b.left,b.bottom-b.top
		if c.kind=="TeamGate" then
			for j=0,h-3,6 do rect(x,y+j,w,3,if c.passTeam=="Red" then 0xe77361 else 0x559ae0) end
		else
			local ledge=c.kind=="OneWay"
			rect(x,y,w,h,if ledge then theme.ledge else theme.solid)
			rect(x,y,w,2,if ledge then theme.ledgeEdge else theme.solidEdge)
		end
	end
end

local function render(mx,my,fps)
	local now=snapshot.tick/60
	background()
	Canvas.begin(canvas,ox-ox%2,oy-oy%2)
	if snapshot.hill then HillArt.draw(canvas,snapshot.hill,now) end
	local points,draws={},{}
	for _,a in snapshot.players do points[a.userId]=Vector2.new(a.state.x,a.state.y) end
	for _,a in snapshot.players do
		local id=a.userId
		local p=points[id]
		if p.X<ox-105 or p.X>ox+745 or p.Y<oy-105 or p.Y>oy+465 then
			rigs[id]=nil
			continue
		end
		local rig=rigs[id] or Rig.new(nil,function() return full end)
		rigs[id]=rig
		local link=points[a.combat.link]
		local aim=if id==1 then Vector2.new(mx+ox,my+oy) else Vector2.new(a.aimX,a.aimY)
		if link and a.state.formId=="Water" then aim=link+Vector2.new(0,6) end
		local frame={state=a.state,combat=a.combat,position=p,aim=aim-p,
			target=if link then link+Vector2.new(0,6) else nil,
			trainingTarget=a.kind=="Target",isLocal=id==1,epoch=a.epoch,shake=true,
			reabsorb={ticks=a.reabsorbTicks,sequence=a.reabsorbSequence,dx=a.reabsorbDx,dy=a.reabsorbDy,tier=a.reabsorbTier}}
		rig.drawBehind(frame,1/60,canvas)
		table.insert(draws,{rig=rig,frame=frame})
	end
	goo.push(now,snapshot.goo)
	goo.draw(canvas,now+1/60)
	for _,d in draws do d.rig.drawBody(d.frame,1/60,1,canvas) end
	for _,v in snapshot.projectiles do Art.shot(canvas,v,v.x,v.y,now) end
	for _,v in snapshot.effects do
		if not impacts[v.id] and v.kind~="Mote" and v.kind~="Reflect" and v.kind~="Extinguish" then
			impacts[v.id]={view=v,time=now}
		end
	end
	for id,item in impacts do
		local v=item.view
		local span=Art.duration(v.kind)
		local u=(now-item.time)/span
		if u<1 then Art.impact(canvas,v,u) elseif u>5 then impacts[id]=nil end
	end
	blit(canvas.pixels,322,canvas.originX-ox,canvas.originY-oy,0,0,322,182,2)
	Canvas.finishRegions(canvas)
	if not clean then
		local kills=0
		if scene==1 then
			for _,entry in world.getRoster() do
				if entry.userId==1 then kills=entry.kills end
			end
		end
		Hud.draw(snapshot,me,ox,oy,mx,my,full,stats,fps,slots,kills)
	end
end

start(1)
local cycleHeld=false
return function(keys,taps,mx,my,fps,test)
	local function pressed(k)
		if test==330 or test==347 then return k==83 or k==16 end
		if test==331 then return k==49 end
		if test==372 then return k==40 or k==16 end
		if test==373 then return k==83 end
		return string.byte(taps,k+1)==1
	end
	local function down(k) return string.byte(keys,k+1)==1 or pressed(k) end
	if pressed(112) or pressed(27) then paused=not paused end
	if paused or test==540 then Hud.help() return true end
	if pressed(113) or test==60 or test==180 then full=not full end
	if pressed(114) then stats=not stats end
	if pressed(115) then clean=not clean end
	if pressed(117) or test==541 then start(2)
	elseif pressed(118) or test==721 then start(3)
	elseif pressed(116) then start(1)
	elseif pressed(120) then start(4)
	elseif pressed(82) then start(scene) end
	if test>0 then mx,my=450,224 end
	local canCycle=not me.state.devolved and (not snapshot.hill or snapshot.hill.phase~="Victory")
		and (scene~=3 or Movement.sheltered(me.state) or (me.member and me.member.prime>0))
	local direct=false
	for i,form in slots do
		if pressed(48+i) or (test==50 and i==2) or (test==725 and form=="Water") then
			choose(form)
			direct=true
			break
		end
	end
	-- Releasing Shift first must not turn a swap into a platform drop.
	local downHeld=down(83) or down(40)
	local downPressed=pressed(83) or pressed(40)
	if downPressed then cycleHeld=down(16) and canCycle end
	if not downHeld then cycleHeld=false end
	local drop=downHeld and not cycleHeld
	if not direct and cycleHeld and downPressed then
		local nextForm=CoreSlots.next(slots,me.state.formId)
		if nextForm then choose(nextForm,true) end
	end
	local form=me.state.formId
	local primary,alt,slot=Controls.action(form,down(1) or (test>0 and test%20<14),down(2),down(32),down(16))
	local input={moveX=(if down(68) or test>220 then 1 else 0)-(if down(65) then 1 else 0),
		jump=down(87) or test==10 or test==211 or (test>960 and test%55==1),drop=drop,primary=primary,alt=alt,slot=slot}
	seq+=1
	world.receive(1,{epoch=epoch,inputs={{seq=seq,controls=input,aimX=ox+mx,aimY=oy+my}}})
	world.step()
	refresh()
	if test==90 then
		assert(#slots==3 and me.state.formId==slots[2] and #snapshot.players==6,"Vesper draft")
	end
	if test==330 or test==331 then
		assert(not drop,"Shift+S must not drop")
		assert((me.state.splashSwap==true)==(test==330),"cycle and direct swap visuals")
		assert(snapshot.hill.phase=="Live" and me.state.formId==slots[if test==330 then 3 else 1],"live swap")
	end
	if test==372 then assert(me.state.formId==slots[3] and me.state.splashSwap and not drop,"Shift+Down cycles") end
	if test==373 then assert(me.state.formId==slots[3] and drop,"S drops without switching") end
	if test==720 then assert(me.state.x>200 and Arena.id=="practice_flat" and #slots==7,"flat movement") end
	if test==810 then assert(#snapshot.players==4 and snapshot.hill and me.state.formId=="Water","bot match") end
	if test==1440 then assert(snapshot.hill.phase=="Live","bot match never started") end
	if test==630 then
		-- Exercise the local recovery HUD without mutating the simulation.
		local live=me.state
		me.state=table.clone(live)
		me.state.devolved,me.state.formId,me.state.core,me.state.scale=true,"Base",live.formId,0.5
		local kit=me.combat
		me.combat=table.clone(kit)
		me.combat.hp=31
		render(mx,my,fps)
		me.state,me.combat=live,kit
		return
	end
	render(mx,my,fps)
end
