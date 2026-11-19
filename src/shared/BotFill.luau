--!strict
-- Bot fill (D96): how many bots a server wants, when the next one joins, and which
-- one leaves. Pure: Config, the time and the counts are passed in, so Lune can test it.

export type State = { lastJoinAt: number, refillAt: number, humans: number }

local BotFill = {}

function BotFill.new(): State
	return { lastJoinAt = -math.huge, refillAt = -math.huge, humans = 0 }
end

-- Bots that fill a server with `humans` players up to `target` robots (none when empty).
function BotFill.wanted(target: number, humans: number): number
	if humans < 1 then
		return 0
	end
	return math.max(0, target - humans)
end

-- One fill step. `staying` = bots not told to leave plus respawns waiting; `leaving` =
-- bots told to leave that are still in. Returns the new state and "add", "remove",
-- "unmark" (keep a leaving bot instead of adding one) or nil. While `frozen` (a boss
-- arena) nothing changes.
function BotFill.decide(cfg: any, s: State, t: number, humans: number, staying: number, leaving: number, target: number, frozen: boolean): (State, string?)
	if frozen then
		return s, nil
	end
	local B = cfg.Bots
	local n: State = { lastJoinAt = s.lastJoinAt, refillAt = s.refillAt, humans = humans }
	if humans < s.humans then
		n.refillAt = t + B.refillDelay -- a quick rejoin shouldn't make bots come and go
	end
	local want = BotFill.wanted(target, humans)
	if staying > want then
		return n, "remove"
	end
	if staying < want and leaving > 0 then
		return n, "unmark" -- no new bot while one on its way out can simply stay
	end
	if staying < want and t >= n.refillAt and t >= n.lastJoinAt + B.joinEvery then
		n.lastJoinAt = t
		return n, "add"
	end
	return n, nil
end

-- The bot to send away: the one longest out of a fight, the lowest level on a tie.
function BotFill.pickLeaver(bots: { { id: number, calmSince: number, level: number } }): number?
	local best: { id: number, calmSince: number, level: number }? = nil
	for _, b in bots do
		if best == nil or b.calmSince < best.calmSince or (b.calmSince == best.calmSince and b.level < best.level) then
			best = b
		end
	end
	return if best then best.id else nil
end

return BotFill
