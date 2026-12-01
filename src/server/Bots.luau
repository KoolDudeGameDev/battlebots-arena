-- Bot fill (D96): while a server has a human, bots fill it to Config.Bots.target
-- robots. This service spawns, thinks for, moves and removes them. When they join and
-- leave is shared/BotFill.luau; what they do is shared/BotBrain.luau (both tested).
-- A bot acts through the same Combat and Match functions the player remotes use.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Remotes = require(Shared.Remotes)
local BotFill = require(Shared.BotFill)
local BotBrain = require(Shared.BotBrain)
local MapQuery = require(Shared.MapQuery)
local Stats = require(Shared.Stats)
local Chassis = require(Shared.Chassis)
local World = require(script.Parent.World)
local Arena = require(script.Parent.Arena)
local Match = require(script.Parent.Match)
local Combat = require(script.Parent.Combat)
local Pickups = require(script.Parent.Pickups)

local B = Config.Bots
local ZONES = { "outer", "middle", "centre" }

local Bots = {}

local rng = Random.new()
local fill = BotFill.new()
local targetOverride: number? = nil -- /bots n
local pending: { number } = {} -- when each queued respawn is due
local reported: { [string]: boolean } = {}

local function now(): number
	return Workspace:GetServerTimeNow()
end

-- The map as a bot's steering sees it: cover plus Earth Walls and Bomber husks (D35),
-- so it turns round them in every mood instead of stopping dead against one.
local SeeWalls: any = table.clone(MapQuery)
function SeeWalls.blockedAt(map: any, x1: number, z1: number, x2: number, z2: number, pad: number, broken: { [number]: boolean }?): (number?, string?)
	local t, kind = MapQuery.blockedAt(map, x1, z1, x2, z2, pad, broken)
	local wall = Combat.wallsAt(x1, z1, x2, z2, pad)
	if wall and (t == nil or wall < t) then
		return wall, "wall"
	end
	return t, kind
end
function SeeWalls.inCover(map: any, x: number, z: number, margin: number, broken: { [number]: boolean }?): boolean
	return MapQuery.inCover(map, x, z, margin, broken) or Combat.inWall(x, z, margin)
end

local function botList(): { World.Entity }
	local out = {}
	for _, e in World.entities do
		if e.isBot and e.bot then
			table.insert(out, e)
		end
	end
	return out
end

-- Last time it dealt or took damage (firing counts as dealing).
local function calmSince(e: World.Entity): number
	return math.max(e.lastDamageAt, e.bot.calmSince, e.bot.lastFiredAt)
end

local function newWander(e: World.Entity)
	local b = e.bot
	b.wanderX, b.wanderZ = Arena.randomPointInZone(ZONES[e.rng:NextInteger(1, #ZONES)], e.rng, 4)
	b.map = Arena.map()
end

local function spawnOne(t: number)
	local used = {}
	for _, e in World.entities do
		if e.isBot then
			used[e.name] = true
		end
	end
	local free = {}
	for _, n in B.names do
		if not used["[BOT] " .. n] then
			table.insert(free, n)
		end
	end
	local name = if #free > 0 then free[rng:NextInteger(1, #free)] else B.names[rng:NextInteger(1, #B.names)]
	local kinds = {}
	for _, c in Chassis.list do
		if not c.comingSoon then
			table.insert(kinds, c.id)
		end
	end
	local e = Match.spawnBot("[BOT] " .. name, kinds[rng:NextInteger(1, #kinds)])
	e.bot = {
		skill = rng:NextNumber(B.skill.min, B.skill.max),
		targetId = nil,
		targetSince = 0,
		calmSince = t,
		lastFiredAt = -math.huge,
		leavingAt = nil,
		pickAt = nil,
		moveX = 0,
		moveZ = 0,
		pushX = 0,
		pushZ = 0,
		pushUntil = 0,
	}
	newWander(e)
end

-- Joins, leaves and queued respawns.
local function fillTick(t: number)
	local frozen = Arena.isArena()
	if not frozen then
		for i = #pending, 1, -1 do
			if pending[i] <= t then
				table.remove(pending, i)
				spawnOne(t)
			end
		end
	end
	local staying, leaving = #pending, 0
	local bots = botList()
	for _, e in bots do
		if e.bot.leavingAt then
			leaving += 1
		else
			staying += 1
		end
	end
	local act
	fill, act = BotFill.decide(Config, fill, t, #Players:GetPlayers(), staying, leaving, targetOverride or B.target, frozen)
	if act == "add" then
		spawnOne(t)
	elseif act == "unmark" then
		for _, e in bots do
			if e.bot.leavingAt then
				e.bot.leavingAt = nil -- it stays after all
				break
			end
		end
	elseif act == "remove" then
		if #pending > 0 then
			table.remove(pending) -- a respawn that hasn't happened yet goes first
			return
		end
		local rows = {}
		for _, e in bots do
			if not e.bot.leavingAt then
				table.insert(rows, { id = e.id, calmSince = calmSince(e), level = e.level })
			end
		end
		local id = BotFill.pickLeaver(rows)
		local leaver = id and World.entities[id]
		if leaver then
			leaver.bot.leavingAt = t + B.leaveAfter
		end
	end
end

-- One bot's think tick: what it sees, the brain's call, and acting on it.
local function think(e: World.Entity, t: number, bots: { World.Entity })
	local b = e.bot
	local x, z = World.position(e)
	local map, broken = Arena.map(), Arena.broken
	if b.map ~= map or (x - b.wanderX) ^ 2 + (z - b.wanderZ) ^ 2 < 36 then
		newWander(e)
	end
	-- Stuck watchdog: barely moved in stuckEvery s while roaming, so try somewhere else.
	if t >= (b.stuckCheckAt or 0) then
		if b.mood == "roam" and b.stuckX and (x - b.stuckX) ^ 2 + (z - b.stuckZ) ^ 2 < B.stuckMove ^ 2 then
			newWander(e)
		end
		b.stuckX, b.stuckZ, b.stuckCheckAt = x, z, t + B.stuckEvery
	end

	local arena = Arena.isArena()
	local seen = {}
	for _, o in World.entities do
		if o ~= e and o.alive and o.root and t >= o.protectedUntil then
			local ox, oz = World.position(o)
			table.insert(seen, {
				id = o.id,
				x = ox,
				z = oz,
				r = World.hitRadius(o, Config),
				level = o.level,
				human = o.player ~= nil,
				ally = arena and World.isFighter(o), -- boss arenas are co-op
			})
		end
	end
	local claims = {}
	for _, o in bots do
		if o ~= e and o.bot.targetId then
			claims[o.bot.targetId] = (claims[o.bot.targetId] or 0) + 1
		end
	end
	local c = Chassis.byId[e.chassisId]
	local me = {
		id = e.id,
		x = x,
		z = z,
		r = World.hitRadius(e, Config),
		hp = e.condition.hp,
		maxHp = e.stats.maxHp,
		level = e.level,
		range = Match.attackRange(e),
		melee = c ~= nil and table.find(c.tags, "melee_primary") ~= nil,
		skill = b.skill,
		skillReady = e.build.skill ~= nil and t >= e.skillReadyAt,
		targetId = b.targetId,
		targetSince = b.targetSince,
		lastHitById = e.lastDamagerId,
		wanderX = b.wanderX,
		wanderZ = b.wanderZ,
	}
	local function clear(x1: number, z1: number, x2: number, z2: number): boolean
		return not Combat.lineBlocked(x1, z1, x2, z2) -- cover, Earth Walls and husks
	end
	local intent = BotBrain.decide(Config, SeeWalls, map, broken, me, seen, claims, Pickups.orbsNear(x, z, B.orbSeek), t, e.rng:NextNumber(), clear)

	if intent.targetId ~= b.targetId then
		b.targetId, b.targetSince = intent.targetId, t
	end
	e.aim = intent.aim
	Combat.setFiring(e, intent.firing)
	if intent.firing then
		b.lastFiredAt = t
	end
	if intent.useSkill then
		Combat.useSkill(e) -- checks the cooldown itself
	end
	b.moveX, b.moveZ, b.mood = intent.moveX, intent.moveZ, intent.mood
	if intent.mood == "roam" and intent.moveX == 0 and intent.moveZ == 0 then
		newWander(e) -- no way toward this point: pick another
	end

	-- Cards: a moment of "thinking", then a weighted pick.
	if e.offer then
		if not b.pickAt then
			b.pickAt = t + rng:NextNumber(B.cardThink.min, B.cardThink.max)
		elseif t >= b.pickAt then
			b.pickAt = nil
			Match.pickCard(e, BotBrain.pickCard(Config, e.offer.cards, e.build.stacks, e.rng:NextNumber()))
		end
	else
		b.pickAt = nil
	end
end

local function tick(t: number)
	fillTick(t)
	local bots = botList()
	for _, e in bots do
		if not e.alive or not e.root then
			continue
		end
		local b = e.bot
		if b.leavingAt and t >= b.leavingAt and t - calmSince(e) >= B.calmFor and not Arena.isArena() then
			local x, z = World.position(e)
			Remotes.Effect:FireAllClients("death", x, z, 3) -- a small puff, no kill feed
			Match.removeBot(e)
			continue
		end
		local ok, err = pcall(think, e, t, bots)
		if not ok and not reported[tostring(err)] then
			reported[tostring(err)] = true
			warn("[Bots] think error for", e.name, err)
		end
	end
end

-- Moves a bot along its last intent, plus any knockback push. Anchored rig: the
-- server sets the root, the way Bosses moves bosses.
local function move(e: World.Entity, t: number, dt: number)
	local b = e.bot
	local root = e.root
	b.vx, b.vz = 0, 0 -- what Combat reads as its velocity (the anchored root has none)
	if not root or t < e.stunnedUntil then
		return -- flipped: Combat's flip animation owns the root
	end
	local speed = Stats.moveSpeed(e.stats, e.firing) * e.slowFactor
	local dx, dz = b.moveX * speed * dt, b.moveZ * speed * dt
	if t < b.pushUntil then
		local k = dt / B.pushTime
		dx += b.pushX * k
		dz += b.pushZ * k
	end
	if dx == 0 and dz == 0 then
		return
	end
	local p = root.Position
	local half = Arena.half() - 4
	local nx, nz = math.clamp(p.X + dx, -half, half), math.clamp(p.Z + dz, -half, half)
	local map, r = Arena.map(), World.hitRadius(e, Config)
	if MapQuery.inCover(map, nx, nz, r, Arena.broken) and not MapQuery.inCover(map, p.X, p.Z, r, Arena.broken) then
		return -- anchored parts ignore physics, so cover is checked by hand
	end
	if Combat.wallStepBlocked(p.X, p.Z, nx, nz, r) then
		return -- Earth Walls and husks block robots too (D35), even one already touching
	end
	-- Nor robots: never step into one (it would sit inside a bot, or shove a player).
	for _, o in World.entities do
		if o ~= e and o.alive and o.root then
			local ox, oz = World.position(o)
			local reach = (r + World.hitRadius(o, Config)) ^ 2
			local now2, next2 = (p.X - ox) ^ 2 + (p.Z - oz) ^ 2, (nx - ox) ^ 2 + (nz - oz) ^ 2
			if next2 < reach and next2 < now2 then
				return
			end
		end
	end
	b.vx, b.vz = (nx - p.X) / dt, (nz - p.Z) / dt
	local pos = Vector3.new(nx, p.Y, nz)
	local face = if b.moveX ~= 0 or b.moveZ ~= 0 then Vector3.new(b.moveX, 0, b.moveZ) else root.CFrame.LookVector
	root.CFrame = CFrame.lookAt(pos, pos + face)
end

-- Knockback on a bot (Combat.knock): spread over pushTime.
function Bots.pushBot(e: World.Entity, px: number, pz: number)
	local b = e.bot
	if b then
		b.pushX, b.pushZ, b.pushUntil = px, pz, now() + B.pushTime
	end
end

-- Dash and the Bomber core's Boost on a bot (Combat.useSkill): a push of `distance`
-- studs along the way it is driving (or aiming, if standing still).
function Bots.dashBot(e: World.Entity, distance: number)
	local b = e.bot
	if not b then
		return
	end
	local dx, dz = b.moveX, b.moveZ
	if dx == 0 and dz == 0 then
		dx, dz = math.cos(e.aim), math.sin(e.aim)
	end
	Bots.pushBot(e, dx * distance, dz * distance)
end

-- A bot died (Match.onKill). One that wasn't leaving comes back as a fresh bot after
-- the respawn delay; in a boss arena the fill rule refills after the map swap.
function Bots.botDied(e: World.Entity)
	local b = e.bot
	if b and not b.leavingAt and not Arena.isArena() then
		table.insert(pending, now() + Config.Combat.RespawnDelay)
	end
end

-- /bots n: robots to fill to (nil = Config.Bots.target).
function Bots.setTarget(n: number?)
	targetOverride = n
end

function Bots.init()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		local t = now()
		for _, e in World.entities do
			if e.isBot and e.alive and e.bot then
				local ok, err = pcall(move, e, t, dt) -- one bot's error must not freeze the rest
				if not ok and not reported[tostring(err)] then
					reported[tostring(err)] = true
					warn("[Bots] move error for", e.name, err)
				end
			end
		end
		acc += dt
		if acc < B.thinkEvery then
			return
		end
		acc = 0
		local ok, err = pcall(tick, t)
		if not ok and not reported[tostring(err)] then
			reported[tostring(err)] = true
			warn("[Bots] fill error:", err)
		end
	end)
end

return Bots
