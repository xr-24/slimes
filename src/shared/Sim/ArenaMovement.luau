--!strict

local Config = require("../Config/SimulationConfig")
local Relics = require("../Config/RelicRegistry")
local Arena = require("../Levels/SandboxArenaLevel")
local AABB = require("../Math/AABB")
local PlayerState = require("./PlayerState")
local MovementModel = require("./MovementModel")
local StepPlayer = require("./StepPlayer")
local Collision = require("./WorldCollision")
local Controls = require("./ControlInput")
local VoidRules = require("../Void/VoidRules")

local CombatState = require("./CombatState")
local Weapons = require("../Config/WeaponRegistry")
local Projectile = require("./ProjectileSim")
local ArenaMovement = {}

ArenaMovement.Idle = Controls.Idle

function ArenaMovement.spawn(team: Collision.Team, form: Relics.FormId, spawnOverride: { read x: number, read y: number }?): PlayerState.State
	local location = spawnOverride or Arena.playerSpawns[team]
	local player = StepPlayer(Arena, PlayerState.new(location.x, location.y, team, form), ArenaMovement.Idle)
	if Arena.hill and form == "Base" then
		player.pose, player.poseBlend = "Melt", VoidRules.MaxPoseBlend
	end
	return player
end

-- Void's pose changes after movement in the plugin's passive tick. Melt and Split change the
-- silhouette and hurtbox but never the run speed. Forced devolution locks the full crawl.
local function advancePose(player: PlayerState.State, input: Controls.Input)
	if player.formId ~= "Base" then
		-- Element slimes melt into Void's crawl while drop is held on the ground (visual only).
		player.split = false
		if input.drop and player.grounded then
			player.pose, player.poseBlend = "Melt", math.min(VoidRules.MaxPoseBlend, player.poseBlend + 1)
		else
			player.poseBlend = math.max(0, player.poseBlend - 0.5)
			if player.poseBlend <= 0 then
				player.pose = "Normal"
			end
		end
		return
	end
	if Arena.hill and not player.devolved then
		player.pose, player.poseBlend, player.split = "Melt", VoidRules.MaxPoseBlend, false
		return
	end
	player.pose, player.poseBlend = VoidRules.advancePose(player.pose, player.poseBlend, input.primary, input.alt, player.devolved)
	player.split = not player.devolved and input.primary and player.pose == "Split"
end

function ArenaMovement.sheltered(state: PlayerState.State): boolean
	if Arena.mode ~= "KOTH" and Arena.mode ~= "TDM" then
		return false
	end
	local room = Arena.spawnRooms[state.team]
	return room.right > room.left and room.bottom > room.top and AABB.contains(room, state.x, state.y)
end

function ArenaMovement.combatInput(state: PlayerState.State, input: Controls.Input): Controls.Input
	if ArenaMovement.sheltered(state) then
		return {moveX=input.moveX, jump=input.jump, drop=input.drop, primary=false, alt=false, slot=input.slot}
	end
	return input
end

local Bloom = Weapons.Bloom
local contactTick = Bloom.Windup + Bloom.Extend

-- Keep the click point through the windup. At contact the same two replicated
-- coordinates become the clipped endpoint, so the pull has a fixed anchor.
local function traceVine(team: Collision.Team, x: number, y: number, aimX: number, aimY: number): (number, number, boolean)
	local dx, dy = aimX - x, aimY - y
	local length = math.max(0.001, math.sqrt(dx*dx + dy*dy))
	dx, dy = dx * Bloom.WhipReach / length, dy * Bloom.WhipReach / length
	local hit = Projectile.worldHit(team, x, y, dx, dy, 0)
	return x + dx * (hit or 1), y + dy * (hit or 1), hit ~= nil
end

function ArenaMovement.vine(player: PlayerState.State, kit: CombatState.State, aimX: number, aimY: number)
	local hit
	kit.hookX, kit.hookY, hit = traceVine(player.team, player.x, player.y+6, aimX, aimY)
	kit.motion = if hit then math.ceil(Bloom.WhipReach * 60 / Bloom.Pull) + 15 else 0
end

-- Signed shoulder load, visible fraction and slack are sampled from the same
-- attack clock on the owner and spectators.
function ArenaMovement.vinePose(player: PlayerState.State, kit: CombatState.State): (number, number, number, number, number)
	local tick = Bloom.Delay - kit.flame
	local x, y = kit.hookX, kit.hookY
	if tick < contactTick then
		x, y = traceVine(player.team, player.x, player.y+6, x, y)
		if tick < Bloom.Windup then
			return x, y, -math.sin(tick / Bloom.Windup * math.pi/2), 0, 0
		end
		local u = (tick-Bloom.Windup)/Bloom.Extend
		local reach = u*u*(3-2*u)
		return x, y, 2*reach-1, reach, math.sin(u*math.pi)
	end
	if kit.motion > 0 then return x, y, 1, 1, 0 end
	local u = math.clamp((tick-contactTick)/Bloom.Retract, 0, 1)
	local reach = 1-u*u*(3-2*u)
	return x, y, reach, reach, -0.7*math.sin(u*math.pi)
end

-- Prediction and damage resolution test the same terrain-clipped segment.
function ArenaMovement.vineHits(player: PlayerState.State, kit: CombatState.State, tx: number, ty: number): boolean
	local x, y = player.x, player.y + 6
	return Projectile.hitTime({left=tx-10, right=tx+10, top=ty-14, bottom=ty+14},
		x, y, kit.hookX-x, kit.hookY-y, 0) ~= nil
		and not Projectile.worldHit(player.team, x, y, tx-x, ty-y, 0)
end

local Embers, Tempest = Weapons.Embers, Weapons.Tempest

function ArenaMovement.endFlight(b: PlayerState.State, kit: CombatState.State)
	kit.motion, kit.lance = 0, Embers.FlightRecharge
	b.vx, b.vy = b.vx * 0.22, b.vy * 0.22
end

function ArenaMovement.flameContact(b: PlayerState.State, target: PlayerState.State, attackerId: number?, targetId: number?): boolean
	if b == target or not Collision.isHostile(Arena.mode, attackerId or 1, b.team, targetId or 2, target.team) then
		return false
	end
	return not ArenaMovement.sheltered(target)
		and AABB.overlaps(PlayerState.bounds(b), PlayerState.bounds(target))
		and not Projectile.worldHit(b.team, b.x, b.y + 9, target.x - b.x, target.y - b.y, 0)
end

-- Motion is the number of transformed ticks including this one. Flight tracks
-- the cursor each tick, while plasma follows jump gravity and horizontal movement input.
local function transform(b: PlayerState.State, kit: CombatState.State, input: Controls.Input,
	aimX: number?, aimY: number?): PlayerState.State?
	local fire = b.formId == "Magma"
	if kit.motion == 0 then
		if fire then
			kit.lance = math.max(0,kit.lance-1)
			if kit.lance>0 or not input.primary or input.slot~=2 or ArenaMovement.sheltered(b) then return nil end
		elseif not input.jump or b.jumpHeld or b.grounded or b.airJumpsRemaining==0 then
			return nil
		end
	end
	local p = table.clone(b)
	if fire then
		local held = input.primary and input.slot == 2 and not ArenaMovement.sheltered(b)
		if kit.motion > 0 then
			if not held or kit.motion == 1 then
				ArenaMovement.endFlight(p,kit)
				return StepPlayer(Arena,p,input,1)
			end
			kit.motion -= 1
		else
			kit.motion = Embers.FlightTicks
		end
		local dx, dy = (aimX or p.x)-p.x, (aimY or p.y+9)-p.y-9
		local multiplier = math.min(1/Config.FixedDt, Embers.FlightSpeed/math.max(0.01,math.sqrt(dx*dx+dy*dy)))
		p.vx, p.vy = dx*multiplier, dy*multiplier
	else
		local lift = MovementModel.jumpVelocity(Relics.Forms.Tempest.jumpStrength)
		local sideSpeed = math.sqrt(Tempest.ZipSpeed^2-lift^2)
		local direction = math.sign(input.moveX)
		if kit.motion == 0 then
			p.airJumpsRemaining -= 1
			kit.motion = Tempest.ZipTicks
			p.vy = lift
			if direction ~= 0 then p.vx = direction*sideSpeed end
		else
			kit.motion -= 1
			if kit.motion == 0 then
				p.vx = math.clamp(p.vx,-sideSpeed*0.4,sideSpeed*0.4)
				return StepPlayer(Arena,p,input,1)
			end
			if direction == 0 then
				p.vx = MovementModel.advanceHorizontal(p.vx,Relics.Forms.Tempest.runPower,1,0,p.movementState)
			else
				p.vx += math.clamp(direction*sideSpeed-p.vx,-sideSpeed/4,sideSpeed/4)
			end
		end
		p.vy = MovementModel.advanceVerticalHalfStep(p.vy,p.movementState)
	end

	local hit = Collision.move(Arena,p.team,PlayerState.bounds(p),p.vx*Config.FixedDt,p.vy*Config.FixedDt,false,p.ignoredOneWay,fire)
	p.x, p.y = p.x+hit.dx, p.y+hit.dy
	p.jumpHeld, p.dropHeld = input.jump,input.drop
	p.ignoredOneWay = nil
	p.grounded = hit.ground ~= nil
	p.groundedOneWay = if hit.ground and hit.ground.kind=="OneWay" then hit.ground.id else nil
	if hit.hitWall then p.vx=0 end
	if hit.hitCeiling or hit.ground then p.vy=0 end
	if hit.ground then p.airJumpsRemaining=Relics.Forms[p.formId].maxAirJumps end
	if fire then
		if ArenaMovement.sheltered(p) then ArenaMovement.endFlight(p,kit) end
	elseif hit.hitCeiling or hit.ground then
		kit.motion=0
		p.vx *= 0.35
	else
		-- Sliding along a wall should never consume the upward impulse.
		p.vy = MovementModel.advanceVerticalHalfStep(p.vy,p.movementState)
	end
	return p
end

function ArenaMovement.step(player: PlayerState.State, input: Controls.Input, combat: CombatState.State?, aimX: number?, aimY: number?): (PlayerState.State, boolean)
	local scale = if combat and combat.slow > 0 then 0.97 else 1
	if combat and combat.rooted > 0 then scale *= Weapons.Bloom.RootScale end
	local move = input
	if Arena.hill and player.formId == "Base" and not player.devolved then
		move = {moveX=input.moveX, jump=false, drop=input.drop, primary=false, alt=false, slot=1}
	end
	if combat and combat.motion > 0 and player.formId == "Bloom" then
		combat.motion -= 1
		local dx, dy = combat.hookX - player.x, combat.hookY - player.y - 6
		-- Pull along the floor toward distant ground anchors.
		if player.grounded and dy > 0 then dy = 0 end
		local length = math.sqrt(dx*dx + dy*dy)
		if length > 9 then
			player = table.clone(player)
			if dy < 0 then player.grounded, player.groundedOneWay = false, nil end
			local elapsed = Bloom.Delay - contactTick - combat.flame
			local ramp = math.clamp((elapsed+1)/8, 0, 1)
			local speed = Bloom.Pull * (0.28 + 0.72*ramp) * math.min(1, length/32)
			player.vx, player.vy = dx / length * speed, dy / length * speed
			move = Controls.Idle
		else
			combat.motion = 0
			player = table.clone(player)
			player.vx = 0
		end
	end
	if player.formId == "Ice" then
		if combat and combat.freeze > 0 then
			move = Controls.Idle
		elseif input.primary and input.slot == 1 then
			scale *= Weapons.Ice.MoveScale
		end
	end
	local form = player.formId
	local transformed = if combat and (form=="Magma" or form=="Tempest")
		then transform(player,combat,input,aimX,aimY) else nil
	local nextPlayer = transformed or StepPlayer(Arena, player, move, scale)
	if combat and player.formId == "Bloom" and combat.motion > 0 then
		if (nextPlayer.grounded and player.vy > 0) or (nextPlayer.vx == 0 and math.abs(player.vx) > 1)
			or (nextPlayer.vy == 0 and player.vy < 0) then
			combat.motion = 0
		end
	end
	if Arena.hill and nextPlayer.formId=="Base" and not nextPlayer.devolved then
		local room = Arena.spawnRooms[nextPlayer.team]
		local clamped = math.clamp(nextPlayer.x,room.left+9,room.right-9)
		if clamped ~= nextPlayer.x then nextPlayer.x, nextPlayer.vx = clamped, 0 end
	end
	advancePose(nextPlayer, move)
	nextPlayer.primaryHeld, nextPlayer.altHeld = input.primary, input.alt
	if nextPlayer.knockbackTicks > 0 then
		nextPlayer.knockbackTicks -= 1
		if nextPlayer.knockbackTicks == 0 then
			nextPlayer.movementState = "None"
		end
	end
	if AABB.overlaps(PlayerState.bounds(nextPlayer), Arena.killbox) or nextPlayer.y >= Arena.height then
		return ArenaMovement.spawn(player.team, player.formId), true
	end
	return nextPlayer, false
end

function ArenaMovement.resize(player: PlayerState.State, form: Relics.FormId, scale: number): PlayerState.State?
	local feet = PlayerState.bounds(player).bottom
	local nextPlayer = table.clone(player)
	nextPlayer.formId, nextPlayer.scale = form, scale
	if form ~= player.formId then nextPlayer.bounceY = nil end
	nextPlayer.y = feet - Relics.Forms[form].bounds.bottom * scale
	for _, shift in { 0, -2, 2, -4, 4, -8, 8 } do
		nextPlayer.x = player.x + shift
		local bounds = PlayerState.bounds(nextPlayer)
		local inner = AABB.fromEdges(bounds.left + 1e-7, bounds.top + 1e-7, bounds.right - 1e-7, bounds.bottom - 1e-7)
		local blocked = false
		for _, collider in Collision.inSpan(Arena, inner.left, inner.right) do
			local ext = collider :: Collision.ExtendedCollider
			local ffaPass = Arena.mode == "FFA" and collider.passTeam ~= nil
			if Collision.isActive(Arena, collider)
				and ext.blocksPlayers ~= false
				and collider.kind ~= "OneWay"
				and collider.kind ~= "DirectionalWall"
				and not ffaPass
				and collider.passTeam ~= player.team
				and AABB.overlaps(inner, collider.bounds)
			then
				blocked = true
				break
			end
		end
		if not blocked then
			return nextPlayer
		end
	end
	return nil
end

return ArenaMovement
