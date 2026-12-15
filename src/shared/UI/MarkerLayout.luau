--!strict
local Layout = {}
export type Box = {left:number,bottom:number,width:number,height:number}
local function free(box: Box,placed: {Box}): boolean
	for _,p in placed do
		if box.left < p.left+p.width+3 and box.left+box.width+3 > p.left
			and box.bottom > p.bottom-p.height-2 and box.bottom-box.height < p.bottom+2 then
			return false
		end
	end
	return true
end

-- Prefer a vertical stack, then adjacent positions along the top edge.
function Layout.place(box: Box,placed: {Box},x: number,y: number,width: number,height: number)
	local right = math.max(2,width-box.width-2)
	local left = math.clamp(math.round(x-box.width/2),2,right)
	local bottom = math.clamp(y,box.height+2,math.max(box.height+2,height-2))
	box.left,box.bottom = left,bottom
	while box.bottom>=box.height+2 do
		if free(box,placed) then return end
		box.bottom -= box.height+2
	end
	for i=1,math.ceil(width/(box.width+4)) do
		for sign=-1,1,2 do
			box.left = math.clamp(left+sign*i*(box.width+4),2,right)
			box.bottom=bottom
			if free(box,placed) then return end
		end
	end
	box.left,box.bottom=left,bottom
end
-- The pale portion tracks recent loss while the foreground always shows
-- the latest health. At least one pixel remains for a living crawler.
function Layout.gauge(hp: number, capacity: number, trail: number, dt: number): (number,number)
	local fraction=math.clamp(hp/capacity,0,1)
	local pixels=if hp>0 then math.max(1,math.round(72*fraction)) else 0
	return pixels,math.max(pixels,trail-100*dt)
end
return Layout
