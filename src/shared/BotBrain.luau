--!strict
-- Bot brain (D96): turns what a bot sees into what it does (move, aim, fire, skill)
-- and which card it picks. Pure: Config, MapQuery, the map and every random roll
-- (numbers in [0, 1)) are passed in, so Lune can test it.

-- Another robot as a bot sees it. ally: same side (co-op boss arenas).
export type Seen = { id: number, x: number, z: number, r: number, level: number, human: boolean, ally: boolean }

-- The bot itself. range: its main weapon's reach; skill: its 0.3-0.8 roll.
export type Me = {
	id: number,
	x: number,
	z: number,
	r: number,
	hp: number,
	maxHp: number,
	level: number,
	range: number,
	melee: boolean,
	skill: number,
	skillReady: boolean,
	targetId: number?,
	targetSince: number,
	lastHitById: number?,
	wanderX: number,
	wanderZ: number,
	detour: any, -- how it is going round something (Detour, below)
}

local BotBrain = {}

local function dist2(ax: number, az: number, bx: number, bz: number): number
	return (ax - bx) ^ 2 + (az - bz) ^ 2
end

-- Whom to fight: the nearest enemy in clear sight, keeping the current one for
-- targetHold s. claims[humanId] = other bots already on that human.
function BotBrain.chooseTarget(cfg: any, me: Me, seen: { Seen }, claims: { [number]: number }, t: number, clear: (number, number, number, number) -> boolean): number?
	local B = cfg.Bots
	local sight = math.max(B.sightRange * me.range, B.minSight)
	local best: Seen?, bestD = nil, math.huge
	local current: Seen? = nil
	for _, s in seen do
		if s.ally then
			continue
		end
		local d = dist2(me.x, me.z, s.x, s.z)
		if d > (sight + s.r) ^ 2 then
			continue
		end
		local isCurrent = s.id == me.targetId
		if s.human then
			if (claims[s.id] or 0) >= B.maxOnOneHuman and not isCurrent then
				continue
			end
			if s.level < me.level - B.levelGap and s.id ~= me.lastHitById then
				continue
			end
		end
		if not clear(me.x, me.z, s.x, s.z) then
			continue
		end
		if isCurrent then
			current = s
		end
		if d < bestD then
			best, bestD = s, d
		end
	end
	if current and t - me.targetSince < B.targetHold then
		return current.id
	end
	return if best then best.id else nil
end

-- Which offered card to take: cards that stack on the build weigh cardOwnedWeight.
function BotBrain.pickCard(cfg: any, cards: { { id: string } }, stacks: { [string]: number }, roll: number): number
	local w = cfg.Bots.cardOwnedWeight
	local total = 0
	for _, c in cards do
		total += if (stacks[c.id] or 0) > 0 then w else 1
	end
	local at = roll * total
	local run = 0
	for i, c in cards do
		run += if (stacks[c.id] or 0) > 0 then w else 1
		if at < run then
			return i
		end
	end
	return #cards
end

-- What the bot does this think tick. aim follows math.atan2(dz, dx) (as Bosses.face).
export type Intent = { moveX: number, moveZ: number, aim: number, firing: boolean, useSkill: boolean, targetId: number?, mood: string }

-- Steering (D104). A bot heads straight for its goal until something is in the way, then keeps one
-- hand on it: it follows the edge the same way round until it is closer to the goal than where it
-- met the thing and the way ahead is open. Without that memory it turned left on one tick and right
-- on the next, and shook in front of walls and lava for up to 40 s.

-- How a bot is going round something. side: the way it turned (1 or -1; 0 = heading straight).
-- hit: how far the goal was when it met the thing. head: its last heading. gx, gz: its last goal.
export type Detour = { side: number, hit: number, head: number, gx: number, gz: number }

function BotBrain.newDetour(): Detour
	return { side = 0, hit = 0, head = 0, gx = 0, gz = 0 }
end

BotBrain.EDGE = 4 -- studs from the arena's edge that bots stay off

-- Degrees off the wanted direction tried on meeting something, either way...
local TURNS = { 30, 60, 90, 110, 135, 160, 180 }
-- ...and off the last heading while following it, away from the thing (negative = back toward it).
local FOLLOW = { -45, -30, -15, 0, 15, 30, 45, 60, 90, 120, 150, 180 }

-- Which points a robot of radius r at (x, z) can drive straight to: no cover, lava or arena edge on
-- the way. One already touching cover or lava (it grew a size, or was shoved) may take any way that
-- ends clear of it.
function BotBrain.view(cfg: any, mq: any, map: any, broken: { [number]: boolean }?, x: number, z: number, r: number): (number, number) -> boolean
	local margin = cfg.Bots.lavaMargin
	local edge = (map.half or math.huge) - BotBrain.EDGE + 0.01
	local hemmed, burning = mq.inCover(map, x, z, r, broken), mq.inLava(map, x, z, margin)
	return function(ex: number, ez: number): boolean
		if math.max(math.abs(ex), math.abs(ez)) > edge then
			return false
		elseif mq.blockedAt(map, x, z, ex, ez, if hemmed then 0 else r, broken) or (hemmed and mq.inCover(map, ex, ez, r, broken)) then
			return false
		elseif burning then
			return not mq.inLava(map, ex, ez)
		end
		return not mq.lavaBetween(map, x, z, ex, ez, margin)
	end
end

-- The way to go from (x, z) toward (gx, gz): a unit vector, or 0, 0 when it is there or every way is
-- blocked. open comes from BotBrain.view. detour is the bot's own memory, kept between calls.
function BotBrain.steer(cfg: any, open: (number, number) -> boolean, x: number, z: number, gx: number, gz: number, detour: Detour): (number, number)
	local probe = cfg.Bots.probe
	local dist = math.sqrt((gx - x) ^ 2 + (gz - z) ^ 2)
	if dist < 1e-6 then
		detour.side = 0
		return 0, 0
	end
	if (gx - detour.gx) ^ 2 + (gz - detour.gz) ^ 2 > cfg.Bots.newGoal ^ 2 then
		detour.side = 0 -- somewhere else to go: forget the way round
	end
	detour.gx, detour.gz = gx, gz

	local want = math.atan2(gz - z, gx - x)
	local function free(a: number, reach: number): boolean
		return open(x + math.cos(a) * reach, z + math.sin(a) * reach)
	end
	local function go(a: number, side: number): (number, number)
		detour.head, detour.side = a, side
		return math.cos(a), math.sin(a)
	end

	if detour.side == 0 then
		if free(want, math.min(probe, dist)) then
			return go(want, 0)
		end
		for _, deg in TURNS do -- the smallest turn, either way
			for _, side in { 1, -1 } do
				if free(want + math.rad(deg) * side, probe) then
					detour.hit = dist
					return go(want + math.rad(deg) * side, side)
				end
			end
		end
	else
		if (dist < detour.hit - 1 and free(want, math.min(probe, dist))) or free(want, dist) then
			return go(want, 0)
		end
		for _, deg in FOLLOW do
			local a = detour.head + math.rad(deg) * detour.side
			if free(a, probe) then
				return go(a, detour.side)
			end
		end
	end
	detour.side = 0
	return 0, 0
end

-- A step (dx, dz) that would drive into a robot standing in direction (nx, nz), a unit vector: the
-- part of it that slides past. Head-on it turns aside, always the same way round, so two bots
-- meeting nose to nose pass each other.
function BotBrain.slide(dx: number, dz: number, nx: number, nz: number): (number, number)
	local into = dx * nx + dz * nz
	if into <= 0 then
		return dx, dz
	end
	local sx, sz = dx - into * nx, dz - into * nz
	local len = math.sqrt(dx * dx + dz * dz)
	if sx * sx + sz * sz < (0.3 * len) ^ 2 then
		return -nz * len, nx * len
	end
	return sx, sz
end

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

-- Roam (orbs, then the wander point), fight (hold range or close in) or flee (low HP).
-- roll in [0, 1) spreads the aim error; clear(x1, z1, x2, z2) is line of sight.
function BotBrain.decide(
	cfg: any,
	mq: any,
	map: any,
	broken: { [number]: boolean }?,
	me: Me,
	seen: { Seen },
	claims: { [number]: number },
	orbs: { { x: number, z: number } },
	t: number,
	roll: number,
	clear: (number, number, number, number) -> boolean
): Intent
	local B = cfg.Bots
	local k = math.clamp((me.skill - B.skill.min) / (B.skill.max - B.skill.min), 0, 1)
	local targetId = BotBrain.chooseTarget(cfg, me, seen, claims, t, clear)
	local target: Seen? = nil
	for _, s in seen do
		if s.id == targetId then
			target = s
		end
	end

	local gx, gz = me.x, me.z -- where it wants to be; staying put by default
	local away = B.probe * 2.5 -- moves with no goal of their own aim this far ahead
	local aim, firing, useSkill, mood = 0, false, false, "roam"
	local open = BotBrain.view(cfg, mq, map, broken, me.x, me.z, me.r)
	if target then
		local dx, dz = target.x - me.x, target.z - me.z
		local dist = math.sqrt(dx * dx + dz * dz)
		local ux, uz = if dist > 1e-6 then dx / dist else 1, if dist > 1e-6 then dz / dist else 0
		local since = if targetId == me.targetId then me.targetSince else t -- a new target restarts the clock
		local reacted = t - since >= lerp(B.reaction.low, B.reaction.high, k)
		local inReach = dist <= me.range + target.r
		aim = math.atan2(dz, dx) + math.rad(lerp(B.aimError.low, B.aimError.high, k) * (2 * roll - 1))
		firing = inReach and reacted
		useSkill = me.skillReady and inReach and reacted
		if me.hp / me.maxHp < B.fleeHp then
			mood = "flee"
			gx, gz = me.x - ux * away, me.z - uz * away
		else
			mood = "fight"
			local hold = B.holdRange * me.range
			if me.melee then
				if dist > me.r + target.r + 1 then -- touching: stop, never drive into it
					gx, gz = target.x, target.z
				end
			elseif dist > hold + B.holdSlack then
				gx, gz = target.x, target.z
			elseif dist < hold - B.holdSlack then
				gx, gz = me.x - ux * away, me.z - uz * away
			else
				local sign = if (math.floor(t / B.strafeEvery) + me.id) % 2 == 0 then away else -away
				gx, gz = me.x - uz * sign, me.z + ux * sign
			end
		end
	else
		gx, gz = me.wanderX, me.wanderZ
		local bestD = B.orbSeek ^ 2
		for _, o in orbs do
			local d = dist2(me.x, me.z, o.x, o.z)
			-- Only orbs it can drive straight to: one behind a wall held it there (D104).
			if d <= bestD and open(o.x, o.z) then
				gx, gz, bestD = o.x, o.z, d
			end
		end
	end

	local mx, mz = BotBrain.steer(cfg, open, me.x, me.z, gx, gz, me.detour)
	if not target and (mx ~= 0 or mz ~= 0) then
		aim = math.atan2(mz, mx)
	end
	return { moveX = mx, moveZ = mz, aim = aim, firing = firing, useSkill = useSkill, targetId = targetId, mood = mood }
end

return BotBrain
