--!strict
local Hill = require("./HillMatch")
local Relics = require("../Config/RelicRegistry")
local Slots = {}

-- Pickups append to the bar. Expired Primordial access removes only temporary slots.
function Slots.update(list: {Relics.FormId}, member: Hill.Member?)
	if member and member.prime<=0 then
		for i=#list,1,-1 do
			if not Hill.owns(member.mask,list[i]) then table.remove(list,i) end
		end
	end
	for _,form in Relics.Selectable do
		if form~="Base" and not table.find(list,form)
			and (not member or member.prime>0 or Hill.owns(member.mask,form)) then
			table.insert(list,form)
		end
	end
end

function Slots.next(list: {Relics.FormId}, current: Relics.FormId): Relics.FormId?
	if #list==0 then return nil end
	local index=table.find(list,current) or 0
	local form=list[index%#list+1]
	return if form~=current then form else nil
end
return Slots
