--!strict
-- All match times are arena ticks. The server owns inventory, capture and pickups.
local Relics = require("../Config/RelicRegistry")
local TeamTypes = require("./WorldCollision")
local Arena = require("../Levels/SandboxArenaLevel")
local MapTypes = require("../Maps/MapTypes")
local AABB = require("../Math/AABB")
local Types = require("./CombatTypes")
type Team = TeamTypes.Team
type Form = Relics.FormId
export type Phase = "Waiting" | "Setup" | "Live" | "Overtime" | "Victory"
export type Pickup = { form: Form, wait: number }
export type View = {
	phase: Phase, round: number, timer: number, red: number, blue: number,
	owner: Team?, taking: Team?, progress: number, contested: boolean, drops: { Pickup },
}
export type Member = { mask: number, prime: number, presence: number }
local Match = {}
Match.Setup = 600
Match.Hold = 5400
Match.Capture = 180
Match.Victory = 480
Match.Prime = 720
Match.Sites = {
	{ x = 482, y = 454 }, { x = 1118, y = 454 }, { x = 800, y = 376 },
}
local offense: { Form } = { "Tempest", "Magma", "Geode" }
local defense: { Form } = { "Ice", "Gale", "Bloom" }
local pool: { Form } = { "Tempest", "Magma", "Geode", "Ice", "Gale", "Bloom" }
local bits: { [Form]: number } = {}
for i, form in Relics.Selectable do
	bits[form] = 2 ^ (i - 1)
end

local function parsePinnedForm(raw: string?): Form?
	if not raw or raw == "" then
		return nil
	end
	local lower = string.lower(raw)
	for _, form in Relics.Selectable do
		if string.lower(form) == lower then
			return form
		end
	end
	return nil
end

function Match.owns(mask: number, form: Form): boolean
	return bit32.btest(mask, bits[form])
end

function Match.draft(): Member
	return { mask = bits[offense[math.random(3)]] + bits[defense[math.random(3)]] + bits.Water, prime = 0, presence = 0 }
end

function Match.buildDrops(primeInitialWait: number?): { Pickup }
	local sites = Arena.sites
	local primeWait = primeInitialWait or 900
	if #sites == 0 then
		local first = math.random(#pool)
		local second = (first + math.random(1, #pool - 1) - 1) % #pool + 1
		return {
			{ form = pool[first], wait = 0 },
			{ form = pool[second], wait = 0 },
			{ form = "Base", wait = primeWait },
		}
	end
	local drops: { Pickup } = {}
	local usedPrev: Form? = nil
	for _, site in sites do
		if site.kind == "Prime" then
			table.insert(drops, { form = "Base" :: Form, wait = primeWait })
		else
			local pinned = parsePinnedForm((site :: MapTypes.ExtendedSite).form)
			if pinned and pinned ~= "Base" then
				table.insert(drops, { form = pinned, wait = 0 })
			else
				local chosen: Form = pool[math.random(#pool)]
				if usedPrev and #pool > 1 and chosen == usedPrev then
					local idx = table.find(pool, chosen) or 1
					chosen = pool[(idx + math.random(1, #pool - 1) - 1) % #pool + 1]
				end
				usedPrev = chosen
				table.insert(drops, { form = chosen, wait = 0 })
			end
		end
	end
	return drops
end

function Match.new(round: number): View
	return {
		round = round,
		phase = if round == 0 then "Waiting" else "Setup",
		timer = Match.Setup,
		red = Match.Hold,
		blue = Match.Hold,
		owner = nil,
		taking = nil,
		progress = 0,
		contested = false,
		drops = Match.buildDrops(900),
	}
end

function Match.active(v: View): boolean
	return v.phase == "Live" or v.phase == "Overtime"
end

function Match.collectDrops(v: View, actors: { [number]: Types.Actor }, members: { [number]: Member }, isFfa: boolean?)
	local sites = Arena.sites
	for i, drop in v.drops do
		local site = sites[i] or Match.Sites[i]
		if not site then
			continue
		end
		if drop.wait > 0 then
			drop.wait -= 1
			if drop.wait > 0 then
				continue
			end
			if drop.form ~= "Base" then
				local pinned = parsePinnedForm((site :: any).form)
				if pinned and pinned ~= "Base" then
					drop.form = pinned
				else
					local offset = table.find(pool, drop.form) or 1
					drop.form = pool[(offset + math.random(1, #pool - 1) - 1) % #pool + 1]
				end
			end
		end
		local winner: number? = nil
		local nearest = math.huge
		for id, member in members do
			local actor = actors[id]
			if not actor then
				continue
			end
			local b = actor.state
			if b.devolved or (b.formId == "Base" and not isFfa) or member.prime > 0 or Match.owns(member.mask, drop.form) then
				continue
			end
			local d = (site.x - b.x) ^ 2 + (site.y - b.y - 6) ^ 2
			if d <= 21 ^ 2 and (d < nearest or (d == nearest and id < (winner or math.huge))) then
				winner, nearest = id, d
			end
		end
		if winner then
			local member = members[winner]
			if drop.form == "Base" then
				member.prime = Match.Prime
				drop.wait = 2700
			else
				member.mask = bit32.bor(member.mask, bits[drop.form])
				drop.wait = 1200
			end
		end
	end
end

-- A lone attacking team builds capture. Both teams stall the bar. Unopposed
-- defenders drain it. An occupied hill keeps the current owner's clock running.
function Match.step(v: View, actors: { [number]: Types.Actor }, members: { [number]: Member })
	if v.phase == "Waiting" then
		return
	end
	if not Match.active(v) then
		v.timer -= 1
		if v.phase == "Setup" and v.timer <= 0 then
			v.phase = "Live"
		end
		return
	end
	local red, blue = false, false
	for id, member in members do
		local b = actors[id].state
		member.prime = math.max(0, member.prime - 1)
		if not b.devolved and b.formId ~= "Base" and AABB.contains(Arena.point, b.x, b.y) then
			member.presence = math.min(65535, member.presence + 1)
			if b.team == "Red" then
				red = true
			else
				blue = true
			end
		end
	end
	Match.collectDrops(v, actors, members, false)
	v.contested = red and blue
	local solo: Team? = if red and not blue then "Red" elseif blue and not red then "Blue" else nil
	if solo and solo ~= v.owner then
		if v.taking and v.taking ~= solo then
			v.progress = math.max(0, v.progress - 2)
		else
			v.taking = solo
			v.progress += 1
			if v.progress >= Match.Capture then
				v.owner, v.progress, v.phase = solo, 0, "Live"
			end
		end
	elseif not v.contested then
		v.progress = math.max(0, v.progress - 2)
	end
	if v.progress == 0 then
		v.taking = nil
	end
	if not v.owner then
		return
	end
	if v.owner == "Red" then
		v.red = math.max(0, v.red - 1)
	else
		v.blue = math.max(0, v.blue - 1)
	end
	if (if v.owner == "Red" then v.red else v.blue) == 0 then
		local challenged = if v.owner == "Red" then blue else red
		if challenged or v.progress > 0 then
			v.phase = "Overtime"
		else
			v.phase, v.timer = "Victory", Match.Victory
		end
	end
end

return Match
