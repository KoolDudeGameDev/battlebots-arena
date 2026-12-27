--!nocheck
-- Plays the whole game headless and reports what breaks (D103). From the repo folder:
--   lune run tests/sim/run                 every scenario, four at a time
--   lune run tests/sim/run fight           the scenarios whose name starts with "fight"
--   lune run tests/sim/run fight-1 7       one scenario with seed 7
-- Something broke = exit code 1. A problem is a script error, a warning, something the sandbox
-- caught (a bad property, a NaN, an oversized event) or a broken rule from Check.luau.

local process = require("@lune/process")
local roblox = require("@lune/roblox")
local stdio = require("@lune/stdio")
local task = require("@lune/task")
local Engine = require("./Engine")
local Game = require("./Game")
local Brain = require("./Brain")
local Check = require("./Check")
local Chassis = require("../../src/shared/Chassis")
local Config = require("../../src/shared/Config")
local Upgrades = require("../../src/shared/Upgrades")

local WARN_OK = { "broken on purpose", "respawn 1 failed for Ann" } -- warnings a scenario causes on purpose (plain text)

-- Helpers ------------------------------------------------------------------------------------

local function start(opts)
	local g = Game.new(opts)
	g:run(0.1)
	g.check = Check.new(g)
	g.check.everyone = { g.server }
	return g
end

-- p: { device, latency, jitter, loss, loadTime, userId, play = Brain options or false }
local function join(g, name: string, p)
	p = p or {}
	local c = g:join(name, p)
	table.insert(g.check.everyone, c)
	if p.play ~= false then
		c.brain = Brain.player(#g.check.everyone * 31 + Engine.seed, p.play)
	end
	return c
end

local function play(g, seconds: number, each)
	g:run(seconds, function()
		g.check:tick()
		if each then
			each()
		end
	end)
end

local function server(g, name: string)
	return Game.module(g.server, name)
end

local function entity(g, client)
	return server(g, "World").byPlayer[client.player]
end

local function expect(g, ok: any, what: string)
	if not ok then
		Engine.report(g.server, "expected", what)
	end
end

local function mapName(g): string
	return g.server.services.Workspace:GetAttribute("Map")
end

local function now(): number
	return Engine.EPOCH + Engine.clock
end

-- Moves a robot by hand.
local function put(e, x: number, z: number)
	e.model:PivotTo(roblox.CFrame.new(x, e.root.Position.Y, z))
	e.lastValidPos = roblox.Vector3.new(x, e.root.Position.Y, z)
end

-- An open spot with nothing solid within r studs, nor in a lane that long towards -Z, away
-- from the bots. (Some maps have no 25-stud circle at all, but plenty of lanes.)
local function openSpot(g, rng, r: number, lane: number?): (number, number)
	local World, Arena, MapQuery, Pickups = server(g, "World"), server(g, "Arena"), server(g, "MapQuery"), server(g, "Pickups")
	local ahead = lane or 0
	for _ = 1, 20000 do
		local half = Arena.half() - math.max(r, ahead) - 6
		local x, z = rng:NextNumber(-half, half), rng:NextNumber(-half, half)
		local free = not MapQuery.inCover(Arena.map(), x, z, r) and not Arena.blockedAt(x, z, x, z - ahead, r)
		for _, c in Pickups.crates do
			local near = math.clamp(z - c.z, 0, ahead) -- the lane's closest point to the crate
			free = free and not (c.alive and (c.x - x) ^ 2 + (c.z - z + near) ^ 2 < (r + c.radius) ^ 2)
		end
		for _, e in World.entities do
			if free and e.isBot and e.alive then
				local ex, ez = World.position(e)
				free = (ex - x) ^ 2 + (ez - z) ^ 2 > (r + 10) ^ 2
			end
		end
		if free then
			return x, z
		end
	end
	error(`no open spot of {r} studs with a lane of {ahead} on this map`)
end

-- Scenarios ----------------------------------------------------------------------------------

local scenarios: { [string]: (seed: number) -> any } = {}

-- People on every kind of device among bots, at good and poor connections.
for i = 1, 3 do
	scenarios["fight-" .. i] = function(seed)
		local g = start({ seed = seed + i, deferred = i == 2, dt = if i == 3 then 1 / 30 else 1 / 60 })
		join(g, "Desk", { device = "pc", latency = 0.03 })
		join(g, "Phone", { device = "phone", latency = 0.08, jitter = 0.02, play = { fidget = true } })
		if i == 3 then
			join(g, "Tablet", { device = "tablet", latency = 0.12, loss = 0.03, play = { fidget = true, cards = 4 } })
		end
		play(g, 60)
		return g
	end
end

-- Joins and leaves at bad moments, over a bad connection, with events arriving in dribs.
scenarios["net"] = function(seed)
	local g = start({ seed = seed, deferred = true, trickle = 3 })
	local rng = Engine.Random.new(seed)
	local n, here, gone = 0, {}, {} -- gone: the ids of players who left and may come back
	join(g, "Stays", { device = "pc", latency = 0.25, jitter = 0.08, loss = 0.1, userId = 500 })
	for _ = 1, 24 do
		n += 1
		-- Some leave while still loading, some mid-fight; every fourth one is a returning player.
		local userId = if n % 4 == 0 and #gone > 0 then table.remove(gone) else 900 + n
		local c = join(g, "Visitor" .. n, { device = ({ "pc", "phone", "tablet" })[n % 3 + 1], latency = rng:NextNumber(0.02, 0.3), jitter = 0.05, loss = 0.1, loadTime = rng:NextNumber(0.5, 5), userId = userId, play = { fidget = true } })
		table.insert(here, { c = c, userId = userId, till = Engine.clock + rng:NextNumber(0.2, 14) })
		play(g, rng:NextNumber(0.5, 3.5))
		for k = #here, 1, -1 do
			if Engine.clock >= here[k].till then
				g:leave(here[k].c)
				table.insert(gone, table.remove(here, k).userId)
			end
		end
	end
	for _, h in here do
		g:leave(h.c)
	end
	play(g, 5)
	expect(g, #g.clients == 1, "only the first player should be left")
	local people = 0
	for _, e in server(g, "World").entities do
		people += if e.player then 1 else 0
	end
	expect(g, people == 1, `{people} player robots left for one player`)
	return g
end

-- Every card on every robot: picked up to its last rank, fired, its skill used, then the next.
for _, c in Chassis.list do
	if not c.comingSoon then
		scenarios["cards-" .. c.id] = function(seed)
			local g = start({ seed = seed, dt = 1 / 30 })
			local a = join(g, "Driver", { device = "pc", play = { cards = false } })
			local b = join(g, "Other", { device = "phone", play = { cards = false } })
			play(g, 3)
			g:chat(a, "/bots 3")
			local Match = server(g, "Match")
			local function fresh(client)
				local e = entity(g, client)
				if not e or not e.alive then
					return nil
				end
				e.god = true
				e.build.stacks, e.build.mounts, e.build.skill, e.build.skillRank, e.skillReadyAt = {}, {}, nil, 0, 0
				expect(g, Match.setChassis(e, c.id), "can't switch to " .. c.id)
				return e
			end
			fresh(b)
			local tried = 0
			for _, def in Upgrades.list do
				local e = fresh(a)
				if not e then
					play(g, 1)
					continue
				end
				for id, n in def.requires or {} do
					for _ = 1, n do
						g:chat(a, "/give " .. id)
					end
				end
				local before = #a.problems
				for _ = 1, math.min(def.max, 5) do
					g:chat(a, "/give " .. def.id)
				end
				if (e.build.stacks[def.id] or 0) == 0 and e.build.skill ~= def.id and def.category ~= "Fallback" then
					continue -- this robot can't have it
				end
				tried += 1
				if tried % 6 == 0 then
					g:chat(a, "/dummy 5")
				end
				play(g, 1.2, function()
					e.skillReadyAt = 0
				end)
				if #a.problems > before then
					a.problems[#a.problems].message ..= `  [first seen with {def.id}]`
				end
			end
			expect(g, tried >= 15, `only {tried} cards could be tried`)
			return g
		end
	end
end

-- Each boss: the warning, its arena, the fight, a win, its biome with hazards, and back.
-- Then once more, lost: everyone falls, and everyone comes back on the grassland.
for key in Config.Bosses.list do
	scenarios["boss-" .. key] = function(seed)
		local g = start({ seed = seed, dt = 1 / 30 })
		local a = join(g, "Desk", { device = "pc" })
		local b = join(g, "Phone", { device = "phone", latency = 0.1, loss = 0.03 })
		play(g, 6)
		g:chat(a, "/lvl 24")
		g:chat(b, "/lvl 12")
		play(g, 8)
		g:chat(a, "/boss " .. key)
		play(g, 1.5)
		expect(g, mapName(g) == Config.Maps.arenaFor[key], `the arena didn't load: {mapName(g)}`)
		local hurt = {}
		play(g, 40, function()
			for _, e in server(g, "World").entities do
				if e.player and e.condition.hp < e.stats.maxHp then
					hurt[e.id] = true
				end
				if e.player and e.alive and e.condition.hp < 30 then
					g:chat(a, "/heal")
					g:chat(b, "/heal")
				end
			end
		end)
		expect(g, next(hurt), "the boss never hurt anyone in 40 s")
		local coins = server(g, "Profiles").data(a.player).coins
		for _ = 1, 40 do -- both players may be down: a boss can only be beaten by someone alive
			g:chat(a, "/killboss")
			g:chat(b, "/killboss")
			play(g, 0.25)
			if g.server.services.Workspace:GetAttribute("MapPhase") ~= "arena" then
				break
			end
		end
		play(g, Config.Maps.victory + 2)
		if mapName(g) == Config.Maps.biomeFor[key] then
			expect(g, server(g, "Profiles").data(a.player).coins > coins, "no coins for beating the boss")
			play(g, 25)
			g:chat(a, "/map grassland")
			play(g, 3)
		else
			expect(g, mapName(g) == "grassland", `after the fight the map is {mapName(g)}`)
		end

		-- Lost.
		local h = start({ seed = seed + 1, dt = 1 / 30 })
		local c = join(h, "Desk", { device = "pc" })
		local d = join(h, "Phone", { device = "phone", latency = 0.1 })
		play(h, 5)
		-- Nobody falls before their time (/hurt gets past this): a robot that a bot destroyed on
		-- the grassland is back at level 0, and still protected when everyone should fall.
		entity(h, c).god, entity(h, d).god = true, true
		h:chat(c, "/lvl 10")
		play(h, 4)
		h:chat(c, "/boss " .. key)
		play(h, 3.8) -- just past the spawn protection
		expect(h, h.server.services.Workspace:GetAttribute("MapPhase") == "arena", "the boss fight was over already")
		h:chat(c, "/hurt 99999")
		h:chat(d, "/hurt 99999")
		play(h, 2.5) -- checked at once: later deaths on the grassland cost levels as usual
		expect(h, mapName(h) == "grassland", `a lost fight should end on the grassland, not {mapName(h)}`)
		for _, p in { c, d } do
			local e = entity(h, p)
			expect(h, e and e.alive, `{p.name} never came back after the lost fight`)
		end
		expect(h, entity(h, c).level >= 10, "a player lost levels in the boss arena")
		play(h, 5)
		for _, m in h.check.everyone do
			table.insert(g.check.everyone, m)
		end
		return g
	end
end

-- Saves: earn, buy, equip, leave, come back, shut down, and a data store that is down.
scenarios["saves"] = function(seed)
	local saves = {}
	local g = start({ seed = seed, studio = false, saves = saves })
	local a = join(g, "Saver", { device = "pc", userId = 77, play = false })
	play(g, 6)
	expect(g, entity(g, a) and entity(g, a).alive, "a new player never spawned")
	server(g, "Profiles").addCoins(a.player, 5000)
	play(g, 1)
	expect(g, Game.module(a, "ClientState").state.coins == 5000, "the client doesn't see its coins")
	Game.key(a, roblox.Enum.KeyCode.G)
	play(g, 0.5)
	local buyable = nil
	for _, c in Chassis.list do
		if not c.comingSoon and c.id ~= Chassis.default then
			buyable = buyable or c
		end
	end
	expect(g, Game.press(a, "Buy for"), "no Buy button in the garage")
	play(g, 1)
	local data = server(g, "Profiles").data(a.player)
	expect(g, data.owned[buyable.id] and data.coins == 5000 - buyable.price, `buying {buyable.id}: {data.coins} coins left`)
	expect(g, Game.press(a, "Equip"), "no Equip button in the garage")
	play(g, 1)
	expect(g, data.equipped == buyable.id, `equipped {data.equipped}`)
	g:leave(a)
	play(g, 3)

	a = join(g, "Saver", { device = "phone", userId = 77 })
	play(g, 6)
	data = server(g, "Profiles").data(a.player)
	expect(g, data and data.owned[buyable.id] and data.equipped == buyable.id and data.coins == 5000 - buyable.price, "the save didn't come back after rejoining")
	expect(g, entity(g, a).chassisId == buyable.id, `spawned as {entity(g, a).chassisId}`)
	server(g, "Profiles").addCoins(a.player, 7)
	expect(g, g:close(), "the server didn't finish saving on shutdown")

	local h = start({ seed = seed + 1, studio = false, saves = saves }) -- another server, later
	local b = join(h, "Saver", { device = "pc", userId = 77 })
	play(h, 8)
	data = server(h, "Profiles").data(b.player)
	expect(h, data and data.coins == 5007 - buyable.price, `coins on the next server: {data and data.coins}`)
	for _, m in h.check.everyone do
		table.insert(g.check.everyone, m)
	end
	return g
end

-- Bots alone on every overworld map: the server only, so it runs fast.
for _, name in { "grassland", "forge_highlands", "inferno_fields", "grinder_scrapyard" } do
	scenarios["bots-" .. name] = function(seed)
		local g = start({ seed = seed, dt = 1 / 30 })
		local c = join(g, "Idle", { loadTime = math.huge, play = false })
		play(g, 2)
		if name ~= "grassland" then
			g:chat(c, "/map " .. name)
			play(g, 2)
		end
		g:chat(c, "/god")
		play(g, 150)
		return g
	end
end

-- Shots are drawn where the gun is: a laser leaves the barrel, a net comes down on what it hits.
-- A slow phone: every robot's part arrives long after its model does (streaming).
scenarios["streaming"] = function(seed)
	local g = start({ seed = seed })
	local slow = join(g, "Slow", { lateRoots = 12, play = false })
	play(g, 30)
	local here = 0
	for _, m in slow.game:GetService("CollectionService"):GetTagged("Robot") do
		here += if m.PrimaryPart then 1 else 0
	end
	expect(g, here > 3, `only {here} robots reached the slow phone`) -- Check looks at their bodies
	return g
end

scenarios["shots"] = function(seed)
	local g = start({ seed = seed })
	local a = join(g, "Ann", { loadTime = math.huge, play = false })
	local p = join(g, "Watcher", { play = false })
	play(g, 5)
	local ann = entity(g, a)
	local World, Match, Combat = server(g, "World"), server(g, "Match"), server(g, "Combat")
	ann.god = true
	local seen = p.services.Workspace
	local function gun()
		for _, m in p.game:GetService("CollectionService"):GetTagged("Robot") do
			if m:GetAttribute("EntityId") == ann.id then
				return m:FindFirstChild("Gun", true)
			end
		end
		return nil
	end
	-- Parts of one colour in the watcher's world, while Ann fires for a while.
	local function watch(color, seconds: number, each: (any) -> ())
		Combat.setFiring(ann, true)
		play(g, seconds, function()
			for _, d in seen:GetDescendants() do
				if d:IsA("BasePart") and d.Color == color and d.CFrame.Y > 0 then
					each(d)
				end
			end
		end)
		Combat.setFiring(ann, false)
	end
	ann.aim = 0
	for _, level in { 1, 60 } do
		Match.setChassis(ann, "rookie")
		g:chat(a, `/lvl {level}`)
		g:chat(a, "/give var_laser")
		play(g, 1)
		local beams, off = 0, 0
		watch(roblox.Color3.fromRGB(255, 50, 70), 0.6, function(d)
			beams += 1
			off = math.max(off, math.abs(d.CFrame.Y - gun().CFrame.Y))
		end)
		expect(g, beams > 0, `the Lv {level} laser was never drawn`)
		expect(g, off < 0.25, `the Lv {level} laser is drawn {string.format("%.2f", off)} studs above or below its gun`)
	end
	Match.setChassis(ann, "bomber")
	play(g, 1)
	local x = World.position(ann)
	local top, low, nets = 0, math.huge, 0
	watch(roblox.Color3.fromRGB(170, 140, 90), 2.5, function(d)
		nets += 1
		local flown = d.CFrame.X - x
		if flown < 9 then
			top = math.max(top, d.CFrame.Y)
		elseif flown > 20 then
			low = math.min(low, d.CFrame.Y)
		end
	end)
	expect(g, nets > 0, "the Bomber's net was never drawn")
	expect(g, top > 4.5, `the net leaves the gun {string.format("%.1f", top)} studs up`)
	expect(g, low < 3.6, `the net flies {string.format("%.1f", low)} studs up: over the robots it catches`)
	return g
end

-- One rule at a time, each set up by hand. Every one of these was broken once (D105).
scenarios["rules"] = function(seed)
	local g = start({ seed = seed })
	local rng = Engine.Random.new(seed)

	-- The first spawn fails once: it is tried again, like every later one.
	local load, broken = Engine.loadCharacter, false
	Engine.loadCharacter = function(player)
		if not broken then
			broken = true
			error("broken on purpose")
		end
		return load(player)
	end
	local a = join(g, "Ann", { loadTime = math.huge, play = false }) -- no client scripts: aims where it is told
	play(g, 4)
	Engine.loadCharacter = load
	local ann = entity(g, a)
	if not (ann and ann.alive) then
		expect(g, false, "a first spawn that failed was never tried again")
		return g
	end
	local b = join(g, "Bob", { loadTime = math.huge, play = false })
	local p = join(g, "Phone", { device = "phone", play = false })
	play(g, 4)
	g:chat(a, "/bots 6")
	play(g, 8)
	local bob, phone = entity(g, b), entity(g, p)
	local World, Match, Combat, Pickups = server(g, "World"), server(g, "Match"), server(g, "Combat"), server(g, "Pickups")
	local function aBot(chassis: string)
		for _, e in World.entities do
			if e.isBot and e.alive and not e.used then
				e.used = true
				Match.setChassis(e, chassis)
				return e
			end
		end
		error("no bot left for this check")
	end

	-- Moved to a new map while still protected from the last one: the flag lasts as long as
	-- the protection (Check compares them).
	Match.placeEveryone(rng)
	play(g, 1.5)
	g:chat(a, "/map inferno_fields") -- it has room for the checks below; the scrapyard has none
	play(g, 3.5)

	-- The Flipper throws a bot back, as it does a player.
	for _, e in { ann, bob, phone } do
		e.god = true
	end
	local x, z = openSpot(g, rng, 24)
	local bot = aBot("rookie")
	bot.god, bot.protectedUntil = true, now()
	put(ann, x, z)
	put(bot, x + 7, z)
	Match.setChassis(ann, "brawler")
	g:chat(a, "/give skl_flipper")
	ann.aim = 0
	Combat.useSkill(ann)
	expect(g, bot.stunnedUntil > now(), "the Flipper didn't flip the bot in front of it")
	play(g, 1.1)
	local thrown = select(1, World.position(bot)) - (x + 7)
	expect(g, thrown > 8, `a flipped bot was thrown {string.format("%.1f", thrown)} studs, not 12`)

	-- A robot flipped in the middle of a hammer swing doesn't finish it.
	x, z = openSpot(g, rng, 24)
	put(ann, x, z)
	g:chat(a, "/give var_hammer")
	World.hooks.spawnDummy(x + 8, z)
	local dummy
	for _, e in World.entities do
		dummy = if e.isDummy then e else dummy
	end
	ann.aim = 0
	play(g, 0.2)
	Combat.setFiring(ann, true)
	play(g, 0.1)
	Combat.setFiring(ann, false)
	ann.stunnedUntil = now() + 1
	ann.model:SetAttribute("Flipped", true)
	local before = dummy.condition.hp
	play(g, 0.6)
	expect(g, dummy.condition.hp == before, "a flipped Brawler's hammer still came down")
	play(g, 0.8)

	-- A blast doesn't shove a robot that is still protected.
	Match.setChassis(ann, "bombard")
	put(bob, x + 8, z + 7)
	bob.protectedUntil, bob.pushGrantAt = now() + 10, -math.huge
	bob.model:SetAttribute("Protected", true)
	Combat.setFiring(ann, true)
	play(g, 1)
	Combat.setFiring(ann, false)
	play(g, 0.5)
	expect(g, dummy.condition.hp < before, "the Bombard missed the dummy")
	expect(g, bob.pushGrantAt == -math.huge, "a blast shoved a protected robot")
	bob.protectedUntil = now()
	Match.removeDummies()

	-- Five rockets at once are one shot: they rock the launcher once, not five times.
	for _ = 1, 4 do
		g:chat(a, "/give stat_barrels")
	end
	put(phone, x - 15, z)
	play(g, 1)
	local shown
	for _, m in p.game:GetService("CollectionService"):GetTagged("Robot") do
		shown = if m:GetAttribute("EntityId") == ann.id then m else shown
	end
	local rocked = 0
	local function watch()
		local lean = shown:FindFirstChild("Lean", true)
		rocked = math.max(rocked, if lean then math.deg(math.acos(math.min(1, lean.CFrame.UpVector.Y))) else 0)
	end
	Combat.setFiring(ann, true)
	play(g, 1.5, watch)
	Combat.setFiring(ann, false)
	expect(g, rocked > 1 and rocked < 8, `a five-barrel volley rocks the Bombard {math.floor(rocked)} degrees`)

	-- Shots nobody was near enough to see don't rock it later, all at once.
	put(phone, if x > 0 then x - 160 else x + 160, z)
	Combat.setFiring(ann, true)
	play(g, 6)
	Combat.setFiring(ann, false)
	play(g, 1)
	put(phone, x - 15, z)
	rocked = 0
	play(g, 0.6, watch)
	expect(g, rocked < 3, `coming near a Bombard that had been firing rocks it {math.floor(rocked)} degrees`)

	-- The front shield stops what comes at the front, wherever the shooter is by then.
	Match.setChassis(bob, "brawler")
	g:chat(b, "/give wpn_shieldgen")
	play(g, 9) -- it charges up, safe from the bots
	bob.god = false
	bob.aim = 0
	local bx, bz = World.position(bob)
	put(ann, bx + 20, bz)
	local guard = bob.condition.guardHp
	expect(g, guard > 20, `the front shield never charged: {guard}`)
	Combat.damage(bob, 5, ann, false, bx - 3.5, bz)
	expect(g, bob.condition.guardHp == guard, "the front shield stopped a shot that hit the back")
	put(ann, bx - 20, bz)
	Combat.damage(bob, 5, ann, false, bx + 3.5, bz)
	expect(g, bob.condition.guardHp < guard, "the front shield let a shot through its front")

	-- Crates never land on a robot (or on each other).
	for _ = 1, 20 do
		World.hooks.spawnDummy(openSpot(g, rng, 4))
	end
	local crushed, stacked = 0, 0
	for _ = 1, 12 do
		Pickups.setMode("overworld")
		for i, c in Pickups.crates do
			for _, e in World.entities do
				if c.alive and e.alive and e.root then
					local ex, ez = World.position(e)
					crushed += if (ex - c.x) ^ 2 + (ez - c.z) ^ 2 < (e.stats.hitRadius + c.radius) ^ 2 then 1 else 0
				end
			end
			for k = i + 1, #Pickups.crates do
				local o = Pickups.crates[k]
				stacked += if c.alive and o.alive and (o.x - c.x) ^ 2 + (o.z - c.z) ^ 2 < (o.radius + c.radius) ^ 2 then 1 else 0
			end
		end
		play(g, 0.2)
	end
	expect(g, crushed == 0, `{crushed} crates landed on a robot`)
	expect(g, stacked == 0, `{stacked} crates landed on another crate`)
	Match.removeDummies()

	-- Nor can a robot be shoved into one.
	local pushed
	for _, e in World.entities do
		pushed = if e.bot and e.alive then e else pushed
	end
	local stunned = pushed.stunnedUntil
	pushed.stunnedUntil = math.huge -- it goes only where it is thrown
	pushed.model:SetAttribute("Flipped", true)
	local crate
	for _, c in Pickups.crates do
		local px = c.x + c.radius + pushed.stats.hitRadius + 1
		if c.alive and not server(g, "Arena").blockedAt(px, c.z, c.x, c.z, pushed.stats.hitRadius) then
			crate = c
			put(pushed, px, c.z)
			break
		end
	end
	World.hooks.pushBot(pushed, -8, 0)
	play(g, 0.5)
	local gap = World.position(pushed) - crate.x - crate.radius - pushed.stats.hitRadius
	expect(g, crate.alive and gap > -0.1 and gap < 0.9, `a robot shoved at a crate from 1 stud away ended {gap} studs from it`)
	pushed.stunnedUntil = stunned
	pushed.model:SetAttribute("Flipped", stunned > now())

	-- Nor does a robot appear inside an Earth Wall or a husk.
	Match.setChassis(ann, "rookie")
	g:chat(a, "/give skl_earthwall")
	play(g, 0.2)
	local spawns = server(g, "Arena").map().spawns
	for i = 2, #spawns do -- a wall on every spawn point but the first
		put(ann, spawns[i].x - Config.Skills.skl_earthwall.distance - 1, spawns[i].z)
		ann.aim, ann.skillReadyAt = 0, 0
		Combat.useSkill(ann)
	end
	put(ann, 0, 0)
	local buried = 0
	for i = 1, 8 do
		local fresh = Match.spawnBot(`Fresh {i}`, "bombard")
		local fx, fz = World.position(fresh)
		buried += if Combat.inWall(fx, fz, fresh.stats.hitRadius) then 1 else 0
		Match.removeBot(fresh)
	end
	expect(g, Combat.inWall(spawns[2].x, spawns[2].z, 1), "the check raised no walls on the spawn points")
	expect(g, buried == 0, `{buried} of 8 robots appeared inside a wall`)

	-- Boss arenas are co-op: a bot's last shots don't hurt its allies once it is gone.
	g:chat(a, "/map arena_forge")
	play(g, 2)
	x, z = openSpot(g, rng, 14)
	bot = aBot("rookie")
	put(bot, x, z)
	put(bob, x + 12, z)
	bob.protectedUntil, bob.god = now(), false
	bob.condition.hp = bob.stats.maxHp
	bob.condition.armor = 0
	bot.nextFire = {}
	local shot = false
	for _ = 1, 300 do -- until a shot leaves straight at Bob (its brain aims elsewhere ten times a second)
		local live = bot.liveProjectiles
		put(bot, x, z)
		bot.aim = 0
		Combat.setFiring(bot, true)
		play(g, 0.01)
		shot = bot.liveProjectiles > live and bot.aim == 0
		if shot then
			break
		end
	end
	expect(g, shot, "the bot never fired at Bob")
	Match.removeBot(bot)
	local hp = bob.condition.hp
	play(g, 1)
	expect(g, bob.condition.hp >= hp, "a removed bot's shot hurt an ally in a boss arena")

	-- Nor does the fire a Fire Bomb leaves, whether its owner is still there or not.
	x, z = openSpot(g, rng, 14)
	bot = aBot("scorcher")
	bot.build.mounts, bot.build.stacks.wpn_firebomb = { "wpn_firebomb" }, 1
	put(bob, x - 40, z)
	for i = 0, 3 do -- one on each side: it throws at whichever it faces
		World.hooks.spawnDummy(x + math.cos(i * math.pi / 2) * 12, z + math.sin(i * math.pi / 2) * 12)
	end
	local fire
	for _ = 1, 60 do
		put(bot, x, z)
		play(g, 0.05)
		fire = g.server.services.Workspace:FindFirstChild("FirePool", true)
		if fire then
			break
		end
	end
	expect(g, fire, "the bot's Fire Bomb never landed")
	if fire then
		put(bob, fire.Position.X, fire.Position.Z)
		hp = bob.condition.hp
		play(g, 1)
		expect(g, bob.condition.hp >= hp, "a Fire Bomb's fire hurts an ally in a boss arena")
		Match.removeBot(bot)
		play(g, 1)
		expect(g, fire.Parent and bob.condition.hp >= hp, "the fire of a bot that has gone hurts an ally in a boss arena")
	end
	Match.removeDummies()

	-- Nor does a phone's auto-aim pick an ally there.
	local screen = Game.module(p, "ClientState")
	screen.camMode, screen.autoFire = "top", true
	x, z = openSpot(g, rng, 20)
	put(phone, x, z)
	put(bob, x + 9, z)
	World.hooks.spawnDummy(x - 25, z)
	play(g, 2)
	expect(g, math.cos(screen.localAim) < -0.5, `the phone aims at {math.floor(math.deg(screen.localAim))} degrees: at its ally, not the target behind it`)
	Match.removeDummies()

	-- Nor a robot behind cover while another is in plain sight, a little further off.
	put(bob, 0, 40)
	put(phone, 66, 0) -- the casting mould stands from x = 70 to 80
	World.hooks.spawnDummy(84, 0)
	World.hooks.spawnDummy(44, 0)
	play(g, 1)
	expect(g, math.cos(screen.localAim) < -0.9, `the phone aims at {math.floor(math.deg(screen.localAim))} degrees: through the cover, not at the target in the open`)
	Match.removeDummies()

	-- Upgrade cards that folded away: a number key opens them again, the next one picks.
	Game.module(p, "Config").TrayCollapseAfter = 0.5
	g:chat(p, "/lvl 5")
	play(g, 2)
	local offered = phone.offer and phone.offer.id
	expect(g, offered ~= nil, "no cards at Lv 5")
	Game.key(p, roblox.Enum.KeyCode.One)
	play(g, 0.4)
	expect(g, phone.offer and phone.offer.id == offered, "a key picked a card nobody could see")
	Game.key(p, roblox.Enum.KeyCode.One)
	play(g, 0.4)
	expect(g, not phone.offer or phone.offer.id ~= offered, "the open cards didn't take a key")

	-- A Bomber that leaves takes its husk along (Check looks for orphans).
	g:chat(a, "/map grassland")
	play(g, 4)
	Match.setChassis(bob, "bomber")
	play(g, 0.5)
	Combat.useSkill(bob)
	play(g, 1.2)
	expect(g, bob.husk ~= nil, "the blast left no husk")
	g:leave(b)
	play(g, 1.5)
	return g
end

-- A server where only Ann's weapons do anything, and a way to give her a robot, cards and a
-- target: for the attachments of D110 and the main weapons of D111, each set up by hand.
local function testStand(seed)
	local g = start({ seed = seed })
	local rng = Engine.Random.new(seed)
	local W = Config.Weapons
	local a = join(g, "Ann", { loadTime = math.huge, play = false })
	local p = join(g, "Watcher", { play = false })
	play(g, 4)
	g:chat(a, "/bots 3")
	play(g, 7)
	local World, Match, Combat = server(g, "World"), server(g, "Match"), server(g, "Combat")
	local ann = entity(g, a)
	ann.god, entity(g, p).god = true, true
	local bot
	for _, e in World.entities do
		if e ~= ann then -- only Ann's weapons do anything here
			e.stunnedUntil = math.huge
			e.model:SetAttribute("Flipped", true)
			bot = if e.isBot then e else bot
		end
	end
	-- Ann in an open spot as this robot with just these cards, facing -Z; a dummy `far` studs ahead.
	local function setUp(chassis: string, cards: { string }, far: number)
		Match.removeDummies()
		Match.setChassis(ann, chassis)
		ann.build.stacks, ann.build.mounts, ann.build.skill, ann.nextFire = {}, {}, nil, {}
		for _, id in cards do
			g:chat(a, "/give " .. id)
		end
		local x, z = openSpot(g, rng, 6, 30)
		put(ann, x, z)
		ann.aim = -math.pi / 2
		play(g, 0.1)
		World.hooks.spawnDummy(x, z - far)
		for _, e in World.entities do
			if e.isDummy then
				return e, x, z
			end
		end
		error("no dummy")
	end
	local function hurt(e): number
		return e.stats.maxHp - e.condition.hp
	end
	local function protect(seconds: number) -- Ann's spawn protection, for this long from now
		ann.protectedUntil = if seconds > 0 then now() + seconds else 0
		ann.model:SetAttribute("Protected", seconds > 0)
	end
	return { protect = protect, g = g, a = a, p = p, ann = ann, bot = bot, setUp = setUp, hurt = hurt, World = World, Match = Match, Combat = Combat, W = W }
end

scenarios["attachments"] = function(seed)
	local s = testStand(seed)
	local g, a, p, ann, bot, setUp, hurt, protect, World, Match, Combat, W = s.g, s.a, s.p, s.ann, s.bot, s.setUp, s.hurt, s.protect, s.World, s.Match, s.Combat, s.W

	-- The Mortar lands over a wall, only after its flight, and never in one place twice too fast.
	local dummy = setUp("rookie", { "wpn_mortar" }, 22)
	ann.build.skill, ann.build.skillRank, ann.skillReadyAt = "skl_earthwall", 1, 0
	Combat.useSkill(ann)
	play(g, W.mortar.airTime - 0.2)
	expect(g, hurt(dummy) == 0, "a mortar shell hurt before it landed")
	play(g, 0.4)
	expect(g, math.abs(hurt(dummy) - W.mortar.damage) < 1, `a mortar shell over an Earth Wall did {hurt(dummy)}, not {W.mortar.damage}`)

	-- A robot thrown or dragged faster than it can drive is about to stop: a lob lands where it is.
	dummy = setUp("rookie", { "wpn_mortar" }, 22)
	dummy.root.AssemblyLinearVelocity = roblox.Vector3.new(60, 0, 0)
	play(g, W.mortar.airTime + 0.2)
	expect(g, hurt(dummy) > 0, "a mortar shell went where a thrown robot would never get to")

	-- A Fire Bomb bursts, then leaves a pool everyone can see, which burns for its life and no longer.
	dummy = setUp("scorcher", { "wpn_firebomb" }, 24)
	play(g, 0.1)
	ann.nextFire.wpn_firebomb = math.huge -- just the one
	expect(g, hurt(dummy) == 0, "a Fire Bomb hurt before it landed")
	play(g, W.firebomb.airTime)
	local function pool(m)
		return m.services.Workspace:FindFirstChild("FirePool", true)
	end
	local tick = W.firebomb.damage * W.firebomb.fire
	expect(g, hurt(dummy) >= W.firebomb.damage and hurt(dummy) <= W.firebomb.damage + tick * 1.1, `the Fire Bomb's burst did {hurt(dummy)}`)
	play(g, 0.5)
	expect(g, pool(g.server) and pool(p), "no fire to see where it burns")
	protect(60) -- as if she had come back to life while it burns
	play(g, W.firebomb.life)
	expect(g, ann.protectedUntil > 0, "the fire you left ended your new spawn protection")
	local total = W.firebomb.damage + tick * W.firebomb.life / W.firebomb.tick
	expect(g, math.abs(hurt(dummy) - total) < tick / 2, `standing in the fire cost {hurt(dummy)}, not {total}`)
	expect(g, not pool(g.server) and not pool(p), "the fire never went out")
	local after = hurt(dummy)
	play(g, 1)
	expect(g, hurt(dummy) <= after, "the fire still hurts after it went out")
	dummy.condition.burnUntil, dummy.condition.burnDps, dummy.condition.burnSourceId = now() + 1.2, 20, ann.id
	play(g, 1.3)
	expect(g, hurt(dummy) > after and ann.protectedUntil > 0, "a robot you set alight ended your new spawn protection")
	protect(0)
	ann.nextFire.wpn_firebomb = 0
	play(g, W.firebomb.airTime + 0.5)
	expect(g, pool(g.server), "the second Fire Bomb never landed")
	bot.condition.burnUntil, bot.condition.burnDps = now() + 60, 0.01
	g:chat(a, "/map forge_highlands")
	play(g, 2)
	expect(g, not pool(g.server), "fire from the old map came along to the new one")
	expect(g, bot.condition.burnUntil <= now(), "a robot still burns from the old map on the new one")
	return g
end

scenarios["traps-harpoon"] = function(seed)
	local s = testStand(seed)
	local g, a, p, ann, bot, setUp, hurt, protect, World, Match, Combat, W = s.g, s.a, s.p, s.ann, s.bot, s.setUp, s.hurt, s.protect, s.World, s.Match, s.Combat, s.W
	local dummy

	-- A Spike Trap is tossed at a robot in front, bites as it lands and pins; out of reach it stays home.
	for _, far in { 20, 40 } do
		dummy = setUp("brawler", { "wpn_traps" }, far)
		ann.nextFire = {} -- being put there counted as driving: she dropped one behind her
		play(g, W.traps.airTime - 0.2)
		expect(g, hurt(dummy) == 0, "a tossed trap bit before it landed")
		protect(60)
		play(g, 0.4)
		expect(g, ann.protectedUntil > 0, "a trap you left ended your new spawn protection")
		protect(0)
		expect(g, math.abs(hurt(dummy) - (if far == 20 then W.traps.damage else 0)) < 1, `a trap for a robot {far} studs ahead did {hurt(dummy)}`)
		expect(g, (dummy.rootedUntil > now()) == (far == 20), `a robot {far} studs ahead: pinned is {dummy.rootedUntil > now()}`)
	end

	-- However many traps bite it, a boss is free most of the time.
	for _, boss in { false, true } do
		dummy = setUp("brawler", { "wpn_traps" }, 20)
		dummy.isBoss = boss
		play(g, W.traps.airTime + 0.3)
		local held, steps = 0, 0
		play(g, 2 * (W.traps.root + W.traps.bossRest), function()
			ann.nextFire = {}
			dummy.condition.hp = dummy.stats.maxHp
			steps += 1
			held += if dummy.rootedUntil > now() then 1 else 0
		end)
		dummy.isBoss = nil
		expect(g, if boss then held / steps < 0.35 else held / steps > 0.9, `traps held a {if boss then "boss" else "robot"} {math.floor(100 * held / steps)}% of the time`)
	end

	-- A small shove right after a big drag doesn't take back the room the anti-cheat gave for it.
	local shoved = entity(g, p)
	local sx, sz = World.position(shoved)
	Combat.knock(shoved, sx - 5, sz, 60)
	local room = shoved.pushRoom
	play(g, 0.1)
	Combat.knock(shoved, sx - 5, sz, 1)
	expect(g, room > 5 and shoved.pushRoom >= room, `a shove left room for {shoved.pushRoom} studs of a {room} stud drag`)
	play(g, 1)

	-- The Harpoon drags a robot in, a heavy one less, one behind a Shield Pulse not at all.
	local dragged = {}
	for _, how in { "rookie", "brawler", "shield" } do
		local _, x, z = setUp("brawler", {}, 26)
		Match.removeDummies()
		Match.setChassis(bot, if how == "shield" then "rookie" else how)
		bot.build.stacks, bot.build.mounts = {}, {}
		bot.shieldUntil = if how == "shield" then now() + 3 else 0
		bot.model:SetAttribute("Shield", how == "shield")
		bot.condition.hp = bot.stats.maxHp
		put(bot, x, z - 26)
		play(g, 0.05)
		g:chat(a, "/give wpn_harpoon")
		play(g, 0.7)
		dragged[how] = select(2, World.position(bot)) - (z - 26)
	end
	expect(g, math.abs(dragged.rookie - W.harpoon.pull) < 1.5, `the Harpoon dragged a Rookie {dragged.rookie} studs`)
	expect(g, dragged.brawler > 4 and dragged.brawler < dragged.rookie - 3, `the Harpoon dragged a Brawler {dragged.brawler} studs`)
	expect(g, math.abs(dragged.shield) < 0.5, `the Harpoon dragged a robot behind its Shield Pulse {dragged.shield} studs`)
	return g
end

scenarios["main-weapons"] = function(seed)
	local s = testStand(seed)
	local g, a, ann, setUp, hurt, World, Match, Combat, W = s.g, s.a, s.ann, s.setUp, s.hurt, s.World, s.Match, s.Combat, s.W
	local dummy

	-- The Plasma Torch reaches where the flamethrower doesn't.
	for _, cards in { {}, { "var_torch" } } do
		dummy = setUp("scorcher", cards, 25)
		Combat.setFiring(ann, true)
		play(g, 0.5)
		Combat.setFiring(ann, false)
		expect(g, (hurt(dummy) > 0) == (#cards == 1), `at 25 studs {if #cards == 1 then "the Plasma Torch" else "the flamethrower"} did {hurt(dummy)}`)
	end

	-- The Siege Cannon's shell lands harder than a whole second of rockets.
	dummy = setUp("bombard", { "var_siege" }, 24)
	Combat.setFiring(ann, true)
	play(g, 0.6)
	Combat.setFiring(ann, false)
	expect(g, math.abs(hurt(dummy) - W.siege.damage) < 1, `one siege shell did {hurt(dummy)}`)

	-- A plain net does no damage; the Fire Net burns what it catches.
	for _, cards in { {}, { "var_firenet" } } do
		dummy = setUp("bomber", cards, 20)
		Combat.setFiring(ann, true)
		play(g, 0.8)
		Combat.setFiring(ann, false)
		play(g, 1)
		expect(g, dummy.netUntil > 0 or dummy.markedUntil > now(), "the net missed")
		expect(g, (hurt(dummy) > 0) == (#cards == 1), `the {if #cards == 1 then "Fire Net" else "net"} did {hurt(dummy)}`)
	end

	-- The small Bomber's ring is its Scrap Cannon's reach, with a Fire Net card or without.
	Match.setSmall(ann, true)
	local ring = ann.model:GetAttribute("AttackRange")
	expect(g, ring < W.scrapgun.range + 6, `the small Bomber's ring is {ring} studs: its gun reaches {W.scrapgun.range}`)
	dummy = select(1, setUp("bomber", { "var_firenet" }, 14))
	Match.setSmall(ann, true)
	Combat.setFiring(ann, true)
	play(g, 0.5)
	Combat.setFiring(ann, false)
	expect(g, hurt(dummy) >= W.scrapgun.damage and dummy.markedUntil == 0, "the small Bomber still fires nets")

	-- The debug line-up builds one robot per look, on every screen.
	Match.setSmall(ann, false)
	g:chat(a, "/give")
	g:chat(a, "/showcase")
	play(g, 1)
	local shown, wearing = 0, {}
	for _, e in World.entities do
		if e.isDummy then
			shown += 1
			for id in e.build.stacks do
				wearing[id] = true
			end
		end
	end
	expect(g, shown >= 17, `/showcase lined up {shown} robots`)
	for _, def in Upgrades.list do
		if def.category == "Weapon" or string.sub(def.id, 1, 4) == "var_" then
			expect(g, wearing[def.id], `/showcase shows no {def.id}`)
		end
	end
	return g
end

-- A full server for four minutes: does anything pile up?
scenarios["crowd"] = function(seed)
	local g = start({ seed = seed, dt = 1 / 30 })
	local a = join(g, "Desk", { device = "pc" })
	play(g, 4)
	g:chat(a, "/bots 20")
	play(g, 240)
	local early, late = g.check.samples[2], g.check.samples[#g.check.samples]
	for _, m in { g.server, a } do
		local x, y = early[m.name], late[m.name]
		print(string.format("  %s: things %d -> %d, connections %d -> %d, timers %d -> %d", m.name, x.things, y.things, x.connections, y.connections, x.timers, y.timers))
		expect(g, y.connections < x.connections * 1.6 + 60, `{m.name}: connections grew from {x.connections} to {y.connections}`)
		expect(g, y.timers < x.timers * 2 + 80, `{m.name}: timers grew from {x.timers} to {y.timers}`)
	end
	return g
end

-- Running them -------------------------------------------------------------------------------

local function one(name: string, seed: number)
	local t0 = os.clock()
	local g = scenarios[name](seed)
	local bad = 0
	for _, m in g.check.everyone do
		for _, p in m.problems do
			local fine = false
			for _, text in WARN_OK do
				fine = fine or p.message:find(text, 1, true) ~= nil
			end
			if not fine then
				bad += 1
				if bad <= 12 then
					print(string.format("  %s [%s x%d, first at %.1f s] %s", m.name, p.kind, p.count, p.at, p.message:sub(1, 300)))
					if p.trace and p.kind ~= "broken" and p.kind ~= "expected" then
						print("      " .. p.trace:sub(1, 700):gsub("\n+", "\n      "))
					end
				end
			end
		end
	end
	print(string.format("%s %s: %d problems, %d kills, %.0f s of game in %.0f s", if bad == 0 then "ok  " else "FAIL", name, bad, #g.check.kills, Engine.clock, os.clock() - t0))
	process.exit(if bad == 0 then 0 else 1)
end

local wanted, seed = process.args[1] or "", tonumber(process.args[2]) or 1
if scenarios[wanted] then
	one(wanted, seed)
end
local names = {}
for name in scenarios do
	if name:sub(1, #wanted) == wanted then
		table.insert(names, name)
	end
end
table.sort(names)
if #names == 0 then
	print("no scenario starts with " .. wanted)
	process.exit(2)
end
local at, failed, left = 0, 0, 4
for _ = 1, 4 do
	task.spawn(function()
		while at < #names do
			at += 1
			local name = names[at]
			local ran, r = pcall(process.exec, "lune", { "run", "tests/sim/run", name, tostring(seed) })
			if not ran then
				r = { ok = false, stdout = "", stderr = tostring(r) }
			end
			stdio.write(r.stdout)
			if not r.ok then
				failed += 1
				if r.stderr ~= "" then
					stdio.write(`FAIL {name}: {r.stderr:sub(1, 1500)}\n`)
				end
			end
		end
		left -= 1
	end)
end
while left > 0 do
	task.wait(0.1)
end
print(string.format("%d scenarios, %d failed", #names, failed))
process.exit(if failed == 0 then 0 else 1)
