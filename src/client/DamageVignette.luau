--!strict
-- SGG Game1.DamageVignetteTexture and GameplayLocalStatusHudController.
-- Bake the 32 masks once, then animate the atlas rect under the HUD.
local Assets = game:GetService("AssetService")
local W,H = 96,64
local function smooth(a: number,b: number,x: number): number
	local u=math.clamp((x-a)/(b-a),0,1)
	return u*u*(3-2*u)
end
local function atlas(): EditableImage
	local stride = W*8
	local pixels = buffer.create(stride*H*4*4)
	for i=0,31 do
		local t=smooth(0,1,i/31)
		local base=(i//8)*H*stride+(i%8)*W
		for y=0,H/2-1 do
			local ny=1-2*y/(H-1)
			for x=0,W/2-1 do
				local nx=1-2*x/(W-1)
				local radial=smooth(0.96-0.28*t,1.40-0.18*t,math.sqrt(nx*nx+ny*ny))
				local edge=smooth(0.86-0.14*t,1,math.max(nx,ny))*(0.20+0.18*t)
				local alpha=math.min(0.46,math.max(radial,edge)^(1.28-0.32*t)*(0.18+0.42*t))
				local color=math.round(128+62*t)+256*math.round(12*t)+65536*math.round(14*t)+16777216*math.round(alpha*255)
				local top,bottom=base+y*stride,base+(H-1-y)*stride
				buffer.writeu32(pixels,(top+x)*4,color)
				buffer.writeu32(pixels,(top+W-1-x)*4,color)
				buffer.writeu32(pixels,(bottom+x)*4,color)
				buffer.writeu32(pixels,(bottom+W-1-x)*4,color)
			end
		end
	end
	local image=assert(Assets:CreateEditableImage({Size=Vector2.new(stride,H*4)}))
	image:WritePixelsBuffer(Vector2.zero,image.Size,pixels)
	return image
end

return function(parent: Frame)
	local label=Instance.new("ImageLabel")
	label.Name="DamageVignette"
	label.Size=UDim2.fromScale(1,1)
	label.BackgroundTransparency=1
	label.ZIndex=9
	label.Visible=false
	label.ImageRectSize=Vector2.new(W,H)
	label.Parent=parent
	local ok,image=pcall(atlas)
	if ok then
		label.ImageContent=Content.fromObject(image)
		label.Destroying:Once(function() image:Destroy() end)
	else
		warn("Damage vignette unavailable",image)
	end
	local flash,level=0,0
	local function reset()
		flash,level=0,0
		label.Visible=false
	end
	local function draw(dt: number, damage: number, ratio: number)
		if not ok then return end
		if damage>0 then
			flash=math.min(0.75,flash+0.26+damage/140)
			level=math.max(level,flash)
		end
		local depth=math.clamp(1-ratio/0.45,0,1)
		local danger=if depth>0 then 1-0.76*(1-depth)^2 else 0
		local target=math.min(1,danger+flash*(1+0.75*depth))
		level+=math.clamp(target-level,-8*dt,8*dt)
		flash=math.max(0,flash-1.6*dt)
		label.Visible=level>0.002
		if not label.Visible then return end
		local index=math.round(level*31)
		label.ImageRectOffset=Vector2.new((index%8)*W,(index//8)*H)
		label.ImageTransparency=1-math.clamp(level,0,1)*0.85
	end
	return {draw=draw,reset=reset}
end
