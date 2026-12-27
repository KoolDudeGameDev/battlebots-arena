--!nocheck
-- A robot is worth its price (D27, D113): a dearer robot is a little stronger than a cheaper one,
-- never weaker and never in another league. Bots play normal matches, everyone from level 0, and
-- this rates the robots by who destroyed whom. Run it after changing any robot's numbers or adding
-- a robot (3 minutes, 3 matches at a time):
--   lune run tests/sim/ladder         seeds 1 to 6
--   lune run tests/sim/ladder 7       seeds 7 to 12
-- Exit code 1 = a robot is out of range, or the matches didn't work. Bots aren't people, and one run
-- is off by about 5 points either way: run other seeds before believing a close call.
-- Don't put everyone at one level to save time: in normal matches whoever is ahead gets further
-- ahead, and that is what made the Bombard unbeatable. At equal levels it looked nearly fair.

local process = require("@lune/process")
local stdio = require("@lune/stdio")
local task = require("@lune/task")
local Chassis = require("../../src/shared/Chassis")

local MAPS = { "grassland", "forge_highlands" }
local AIMS = { "bot", "exact" } -- bots miss by up to 12 degrees; lock-on and a phone's auto-aim don't miss
local SEEDS, SECONDS, ROBOTS = 6, 350, 8
local LEAST, MOST = 48, 80 -- % of its fights a robot wins against the price below (2026-12-27: 60 to 73)
local ENOUGH = 100 -- fights each robot needs for a verdict (a normal run gives it 300 or more)

local robots = {}
for _, c in Chassis.list do
	if not c.comingSoon then
		table.insert(robots, c)
	end
end
table.sort(robots, function(a, b)
	return a.price < b.price or (a.price == b.price and a.name < b.name)
end)

-- One match: prints "KILL,<winner>,<loser>" whenever a robot destroys another kind.
local function match(map: string, seed: number, aim: string)
	local Game = require("./Game")
	local g = Game.new({ seed = seed, dt = 1 / 30 })
	local function module(name: string)
		return Game.module(g.server, name)
	end
	local World, Match = module("World"), module("Match")
	if aim == "exact" then
		module("Config").Bots.aimError = { low = 3, high = 1 }
	end
	local spawnBot = Match.spawnBot
	Match.spawnBot = function(name) -- always the robot there are fewest of
		local n = {}
		for _, e in World.entities do
			if e.isBot then
				n[e.chassisId] = (n[e.chassisId] or 0) + 1
			end
		end
		local fewest = robots[1].id
		for _, c in robots do
			fewest = if (n[c.id] or 0) < (n[fewest] or 0) then c.id else fewest
		end
		return spawnBot(name, fewest)
	end
	local onKill = World.hooks.onKill
	World.hooks.onKill = function(victim, killer)
		if victim.isBot and killer and killer.isBot and killer.chassisId ~= victim.chassisId then
			print(`KILL,{killer.chassisId},{victim.chassisId}`)
		end
		return onKill(victim, killer)
	end
	local idle = g:join("Idle", { loadTime = math.huge }) -- bots only play while a human is there
	g:run(3)
	if map ~= "grassland" then
		g:chat(idle, "/map " .. map)
		g:run(2)
	end
	g:chat(idle, "/bots " .. ROBOTS)
	for _ = 1, SECONDS do
		local e = World.byPlayer[idle.player]
		if e then
			e.god, e.protectedUntil = true, math.huge
		end
		g:run(1)
	end
	for _, p in g.server.problems do -- the sandbox only collects them: don't rate a broken game
		if p.kind == "error" or p.kind == "warn" then -- the server catches a bot's error and warns
			error(p.message)
		end
	end
end

if process.args[3] then
	match(process.args[1], tonumber(process.args[2]), process.args[3])
	process.exit(0)
end

local first = tonumber(process.args[1]) or 1
local jobs, wins = {}, {}
for _, a in robots do
	wins[a.id] = {}
	for _, b in robots do
		wins[a.id][b.id] = 0
	end
end
for seed = first, first + SEEDS - 1 do
	for _, map in MAPS do
		for _, aim in AIMS do
			table.insert(jobs, { map, tostring(seed), aim })
		end
	end
end
local at, left, failed = 0, 3, false
for _ = 1, 3 do
	task.spawn(function()
		while at < #jobs do
			at += 1
			local job = jobs[at]
			local ran, r = pcall(process.exec, "lune", { "run", "tests/sim/ladder", table.unpack(job) })
			if not ran or not r.ok then
				failed = true
				stdio.write(`{table.concat(job, " ")} failed:\n{if ran then r.stderr else r}\n`)
			end
			for winner, loser in string.gmatch(if ran then r.stdout else "", "KILL,([%w_]+),([%w_]+)") do
				wins[winner][loser] += 1
			end
		end
		left -= 1
	end)
end
while left > 0 do
	task.wait(0.1)
end

-- One strength per robot that best explains all those fights (Bradley-Terry, like a chess rating):
-- a robot of strength a beats one of strength b in a / (a + b) of their fights.
local strength, fought = {}, {}
for _, c in robots do
	strength[c.id] = 1
end
for _ = 1, 200 do
	for _, a in robots do
		local won, faced = 0, 0
		fought[a.id] = 0
		for _, b in robots do
			if a ~= b then
				local n = wins[a.id][b.id] + wins[b.id][a.id]
				won += wins[a.id][b.id]
				faced += n / (strength[a.id] + strength[b.id])
				fought[a.id] += n
			end
		end
		strength[a.id] = math.max(won, 0.5) / math.max(faced, 1e-9)
	end
end

-- Each robot against the price below its own: the middle of the robots at that price.
print(`How often each robot beats the price below its own (allowed: {LEAST} to {MOST}%):`)
for _, c in robots do
	local below, log, n = nil, 0, 0
	for _, b in robots do -- sorted by price, so the last cheaper ones are the price below
		if b.price < c.price then
			if b.price ~= below then
				below, log, n = b.price, 0, 0
			end
			log += math.log(strength[b.id])
			n += 1
		end
	end
	local share = if below then 100 * strength[c.id] / (strength[c.id] + math.exp(log / n)) else nil
	local verdict = "ok"
	if fought[c.id] < ENOUGH then
		verdict = "FAIL: too few fights to tell"
	elseif share and share < LEAST then
		verdict = "FAIL: weaker than a cheaper robot"
	elseif share and share > MOST then
		verdict = "FAIL: too far above the cheaper one"
	end
	failed = failed or verdict ~= "ok"
	print(string.format("  %-10s %4d coins  %4s  %s (%d fights)", c.name, c.price, if share then string.format("%.0f%%", share) else "-", verdict, fought[c.id]))
end
process.exit(if failed then 1 else 0)
