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
	local sight = B.sightRange * me.range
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

return BotBrain
