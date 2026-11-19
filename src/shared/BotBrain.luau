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

-- Tried in order when the way ahead is blocked (degrees off the wanted direction);
-- the last three back out of pockets.
local TURNS = { 0, 30, -30, 60, -60, 90, -90, 135, -135, 180 }

-- The wanted direction, or the first turn off it that is free of cover and lava for
-- probe studs; 0, 0 when every way is blocked. A bot whose centre is already inside
-- cover's padding (it grew a size, or was shoved) takes any way that ends clear of it.
function BotBrain.steer(cfg: any, mq: any, map: any, broken: { [number]: boolean }?, x: number, z: number, r: number, dirX: number, dirZ: number): (number, number)
	local len = math.sqrt(dirX * dirX + dirZ * dirZ)
	if len < 1e-6 then
		return 0, 0
	end
	local ux, uz = dirX / len, dirZ / len
	local probe = cfg.Bots.probe
	local hemmed = mq.inCover(map, x, z, r, broken)
	for _, deg in TURNS do
		local a = math.rad(deg)
		local c, s = math.cos(a), math.sin(a)
		local dx, dz = ux * c - uz * s, ux * s + uz * c
		local ex, ez = x + dx * probe, z + dz * probe
		local free = if hemmed
			then mq.blockedAt(map, x, z, ex, ez, 0, broken) == nil and not mq.inCover(map, ex, ez, r, broken)
			else mq.blockedAt(map, x, z, ex, ez, r, broken) == nil
		if free and not mq.inLava(map, ex, ez) then
			return dx, dz
		end
	end
	return 0, 0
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

	local mx, mz, aim, firing, useSkill, mood = 0, 0, 0, false, false, "roam"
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
			mx, mz = -ux, -uz
		else
			mood = "fight"
			local hold = B.holdRange * me.range
			if me.melee then
				if dist > me.r + target.r + 1 then -- touching: stop, never drive into it
					mx, mz = ux, uz
				end
			elseif dist > hold + B.holdSlack then
				mx, mz = ux, uz
			elseif dist < hold - B.holdSlack then
				mx, mz = -ux, -uz
			else
				local sign = if (math.floor(t / B.strafeEvery) + me.id) % 2 == 0 then 1 else -1
				mx, mz = -uz * sign, ux * sign
			end
		end
	else
		local gx, gz = me.wanderX, me.wanderZ
		local bestD = B.orbSeek ^ 2
		for _, o in orbs do
			local d = dist2(me.x, me.z, o.x, o.z)
			if d <= bestD then
				gx, gz, bestD = o.x, o.z, d
			end
		end
		mx, mz = gx - me.x, gz - me.z
	end

	mx, mz = BotBrain.steer(cfg, mq, map, broken, me.x, me.z, me.r, mx, mz)
	if not target and (mx ~= 0 or mz ~= 0) then
		aim = math.atan2(mz, mx)
	end
	return { moveX = mx, moveZ = mz, aim = aim, firing = firing, useSkill = useSkill, targetId = targetId, mood = mood }
end

return BotBrain
