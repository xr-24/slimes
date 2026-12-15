--!strict
local UI = require("./UI/PixelUI")
local Collision = require("@game/ReplicatedStorage/Shared/Sim/WorldCollision")
local Arena = require("@game/ReplicatedStorage/Shared/Levels/SandboxArenaLevel")
local State = require("@game/ReplicatedStorage/Shared/Sim/PlayerState")
local Camera = require("./Camera2D")
local Relics = require("@game/ReplicatedStorage/Shared/Config/RelicRegistry")
local Layout = require("@game/ReplicatedStorage/Shared/UI/MarkerLayout")
local Markers = {}
type Mark = {
	tag: GuiObject, line: Frame, fill: ImageLabel, damage: Frame, number: TextLabel,
	lastCore: string, trail: number, down: boolean, x: number, y: number, box: Layout.Box, role: string, id: number,
	active: boolean, staleTime: number, lastHpText: number, lastPixels: number, lastDamageW: number}
local colors = {Watching=Color3.fromHex("FFCF73"),You=Color3.fromHex("65FBD6"),["Enemy Slime"]=Color3.fromHex("FF786E"),["Ally Slime"]=Color3.fromHex("7AD7FF")}
function Markers.new(parent: Frame, userId: number)
	local layer=Instance.new("Frame")
	layer.Name="Identification"
	layer.BackgroundTransparency=1
	layer.Size=UDim2.fromScale(1,1)
	layer.Parent=parent
	local brackets=UI.image(layer,"Brackets",8)
	brackets.AnchorPoint=Vector2.new(0.5,1)
	brackets.Visible=false
	local tracked=false
	local elapsed=0
	local pool: {[number]: Mark}={}
	local visible: {Mark}={}
	local placed: {Layout.Box}={}
	local function make(id: number,role: string): Mark
		local tag: GuiObject
		if UI.available then
			tag=UI.image(layer,role,9)
		else
			local text=Instance.new("TextLabel")
			text.Text=role
			text.Font=Enum.Font.Code
			text.TextSize=14
			text.TextColor3=colors[role]
			text.BackgroundColor3=Color3.fromHex("10192C")
			text.BorderSizePixel=0
			text.Size=UDim2.fromOffset(116,35)
			text.TextYAlignment=Enum.TextYAlignment.Top
			text.ZIndex=9
			text.Parent=layer
			tag=text
		end
		if role=="You" then
			local label=Instance.new("TextLabel")
			label.Name="Reforming"
			label.Size=UDim2.fromOffset(108,16)
			label.Position=UDim2.fromOffset(4,2)
			label.BackgroundColor3=Color3.fromHex("10192C")
			label.BorderSizePixel=0
			label.Font=Enum.Font.Code
			label.TextSize=14
			label.TextColor3=colors.You
			label.Text="REFORMING"
			label.Visible=false
			label.ZIndex=10
			label.Parent=tag
		end
		local damage=Instance.new("Frame")
		damage.Name="RecentLoss"
		damage.Position=UDim2.fromOffset(8,21)
		damage.BackgroundColor3=Color3.fromHex("FFF2DA")
		damage.BorderSizePixel=0
		damage.ZIndex=9
		damage.Parent=tag
		local fill=UI.image(tag,"Health",9)
		fill.Position=damage.Position
		fill.BorderSizePixel=0
		local number=Instance.new("TextLabel")
		number.Name="CurrentHP"
		number.Text=""
		number.Font=Enum.Font.Code
		number.TextSize=12
		number.TextColor3=Color3.fromHex("F8F6E9")
		number.Size=UDim2.fromOffset(28,14)
		number.Position=UDim2.fromOffset(84,17)
		number.BackgroundTransparency=1
		number.ZIndex=9
		number.Parent=tag
		local line=Instance.new("Frame")
		line.BackgroundColor3=colors[role]
		line.BorderSizePixel=0
		line.ZIndex=8
		line.AnchorPoint=Vector2.new(0.5,0.5)
		line.Parent=layer
		return {fill=fill,damage=damage,number=number,trail=0,lastCore="",down=false,id=id,tag=tag,line=line,role=role,x=0,y=0,box={left=0,bottom=0,width=tag.Size.X.Offset,height=tag.Size.Y.Offset},active=false,staleTime=0,lastHpText=-1,lastPixels=-1,lastDamageW=-1}
	end
	local function begin(dt: number)
		elapsed=dt
		tracked=false
		table.clear(visible)
		table.clear(placed)
		for _,m in pool do
			m.active=false
		end
	end
	local function add(id: number, state: State.State, hp: number, pos: Vector2, view: Camera.View, team: Collision.Team, spectator: boolean, following: number?)
		local p=pos*view.zoom+view.offset
		local size=parent.AbsoluteSize
		if p.X < 0 or p.X > size.X or p.Y < -24*view.zoom or p.Y > size.Y then return end
		local role = if spectator and id==following then "Watching"
			elseif id==userId then "You"
			elseif Collision.isHostile(Arena.mode,userId,team,id,state.team) then "Enemy Slime" else "Ally Slime"
		local m=pool[id]
		if m and m.role~=role then
			m.tag:Destroy()
			m.line:Destroy()
			pool[id]=nil
			m=nil
		end
		if not m then
			m=make(id,role)
			pool[id]=m
		end
		assert(m)
		m.active=true
		m.staleTime=0
		if not m.tag.Visible then
			m.tag.Visible=true
		end
		local capacity=Relics.Forms[state.formId].maxHealth
		if m.lastCore~=state.formId or m.down~=state.devolved then
			m.trail=0
			m.lastCore,m.down=state.formId,state.devolved
			if role=="You" then
				m.number.Visible=not state.devolved
				local label=m.tag:FindFirstChild("Reforming") :: TextLabel
				label.Visible=state.devolved
			end
			m.lastPixels=-1
			UI.region(m.fill,if state.devolved then "Recovery" else "Health")
		end
		local pixels,trail=Layout.gauge(hp,capacity,m.trail,elapsed)
		m.trail=trail
		local damageW=math.round(trail)
		if damageW~=m.lastDamageW then
			m.lastDamageW=damageW
			m.damage.Size=UDim2.fromOffset(damageW,7)
		end
		local tint=if state.devolved then Color3.fromHex("CBA3FF")
			elseif hp<=capacity*0.25 then Color3.fromHex("FFCB56") else colors[role]
		m.fill.ImageColor3=tint
		local fillVisible=pixels>0
		if m.fill.Visible~=fillVisible then
			m.fill.Visible=fillVisible
		end
		if pixels~=m.lastPixels then
			m.lastPixels=pixels
			m.fill.ImageRectSize=Vector2.new(math.max(1,pixels),7)
			m.fill.Size=UDim2.fromOffset(pixels,7)
		end
		if not UI.available then
			m.fill.BackgroundTransparency=0
			m.fill.BackgroundColor3=tint
		end
		local hpInt=math.max(0,math.ceil(hp))
		if hpInt~=m.lastHpText then
			m.lastHpText=hpInt
			m.number.Text=tostring(hpInt)
		end
		m.number.TextColor3=if hp<=capacity*0.25 or state.devolved then tint else Color3.fromHex("F8F6E9")
		if role=="You" then
			tracked=true
			local scale=math.max(0.55,state.scale)*view.zoom
			brackets.Size=UDim2.fromOffset(math.round(36*scale),math.round(8*scale))
			brackets.Position=UDim2.fromOffset(math.round(p.X),math.round(p.Y+24*state.scale*view.zoom))
		end
		local head = if state.devolved then -8 elseif state.pose=="Melt" then 3 else 26
		m.x=math.round(p.X)
		m.y=math.round(p.Y-head*state.scale*view.zoom-4)
		table.insert(visible,m)
	end
	local function finish()
		-- Local tag wins its natural position. Stack other nearby tags and
		-- draw a short leader to the correct body when displaced.
		table.sort(visible,function(a: Mark,b: Mark)
			if a.id==userId or b.id==userId then return a.id==userId and b.id~=userId end
			return a.id<b.id
		end)
		brackets.Visible=tracked and UI.available
		local size=parent.AbsoluteSize
		for _,m in visible do
			Layout.place(m.box,placed,m.x,m.y,size.X,size.Y)
			table.insert(placed,m.box)
			local w,h,left,bottom=m.box.width,m.box.height,m.box.left,m.box.bottom
			m.tag.Position=UDim2.fromOffset(left,bottom-h)
			local dx,dy=m.x-left-w/2,m.y-bottom
			local len=math.sqrt(dx*dx+dy*dy)
			m.line.Visible=len>4 and dy>=0
			if m.line.Visible then
				m.line.Size=UDim2.fromOffset(2,len)
				m.line.Position=UDim2.fromOffset(m.x-dx/2,m.y-dy/2)
				m.line.Rotation=-math.deg(math.atan2(dx,dy))
			end
		end
		for id,m in pool do
			if not m.active then
				if m.tag.Visible then
					m.tag.Visible=false
				end
				if m.line.Visible then
					m.line.Visible=false
				end
				m.staleTime+=elapsed
				if m.staleTime>5 then
					m.tag:Destroy()
					m.line:Destroy()
					pool[id]=nil
				end
			end
		end
	end
	local function clear()
		brackets.Visible=false
		for _,m in pool do
			m.tag:Destroy()
			m.line:Destroy()
		end
		table.clear(pool)
		begin(0)
	end
	return {begin=begin,add=add,finish=finish,clear=clear}
end
return Markers
