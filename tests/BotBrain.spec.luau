-- Bot brain (D96): who a bot fights, how it picks cards, how it steers and moves.
local Config = require("../src/shared/Config")
local BotBrain = require("../src/shared/BotBrain")
local MapQuery = require("../src/shared/MapQuery")

local function always(): boolean
	return true
end

local function me(o: { [string]: any }?): any
	local m = {
		id = 100,
		x = 0,
		z = 0,
		r = 2,
		hp = 100,
		maxHp = 100,
		level = 0,
		range = 40, -- sight 52
		melee = false,
		skill = 0.5,
		skillReady = false,
		targetId = nil,
		targetSince = 0,
		lastHitById = nil,
		wanderX = 0,
		wanderZ = 0,
	}
	for k, v in o or {} do
		m[k] = v
	end
	return m
end

local function robot(id: number, x: number, z: number, o: { [string]: any }?): any
	local s = { id = id, x = x, z = z, r = 2, level = 0, human = false, ally = false }
	for k, v in o or {} do
		s[k] = v
	end
	return s
end

return function(test)
	test("target: the nearest enemy it can see clearly", function()
		local seen = { robot(1, 30, 0), robot(2, 20, 0) }
		local clear = function(_, _, x2: number, _): boolean
			return x2 ~= 20 -- cover hides robot 2
		end
		assert(BotBrain.chooseTarget(Config, me(), seen, {}, 10, clear) == 1)
	end)

	test("target: allies are never targets", function()
		assert(BotBrain.chooseTarget(Config, me(), { robot(1, 10, 0, { ally = true }), robot(2, 40, 0) }, {}, 10, always) == 2)
		assert(BotBrain.chooseTarget(Config, me(), { robot(1, 10, 0, { ally = true }) }, {}, 10, always) == nil)
	end)

	test("target: out of sight is ignored", function()
		assert(BotBrain.chooseTarget(Config, me(), { robot(1, 60, 0) }, {}, 10, always) == nil)
	end)

	test("target: two bots on one human is the limit", function()
		local h = robot(7, 20, 0, { human = true })
		assert(BotBrain.chooseTarget(Config, me(), { h }, { [7] = 2 }, 10, always) == nil)
		assert(BotBrain.chooseTarget(Config, me({ targetId = 7, targetSince = 9 }), { h }, { [7] = 2 }, 10, always) == 7, "keeps a target it already has")
	end)

	test("target: no picking on new players", function()
		local m = me({ level = 15 })
		assert(BotBrain.chooseTarget(Config, m, { robot(7, 20, 0, { human = true, level = 4 }) }, {}, 10, always) == nil)
		assert(BotBrain.chooseTarget(Config, m, { robot(7, 20, 0, { human = true, level = 5 }) }, {}, 10, always) == 7)
		local hit = me({ level = 15, lastHitById = 7 })
		assert(BotBrain.chooseTarget(Config, hit, { robot(7, 20, 0, { human = true, level = 4 }) }, {}, 10, always) == 7, "fights back")
	end)

	test("target: keeps its target for targetHold", function()
		local seen = { robot(1, 40, 0), robot(2, 10, 0) }
		assert(BotBrain.chooseTarget(Config, me({ targetId = 1, targetSince = 9 }), seen, {}, 10, always) == 1)
		assert(BotBrain.chooseTarget(Config, me({ targetId = 1, targetSince = 7 }), seen, {}, 10, always) == 2)
	end)

	test("target: melee robots still see a fight coming (minSight)", function()
		assert(BotBrain.chooseTarget(Config, me({ range = 8, melee = true }), { robot(1, 30, 0) }, {}, 10, always) == 1)
	end)

	test("pickCard prefers cards the build already has", function()
		local cards = { { id = "a" }, { id = "b" }, { id = "c" } } -- weights 1, 3, 1
		local stacks = { b = 1 }
		assert(BotBrain.pickCard(Config, cards, stacks, 0.1) == 1)
		assert(BotBrain.pickCard(Config, cards, stacks, 0.3) == 2)
		assert(BotBrain.pickCard(Config, cards, stacks, 0.79) == 2)
		assert(BotBrain.pickCard(Config, cards, stacks, 0.81) == 3)
		for _, roll in { 0, 0.5, 0.999 } do
			assert(BotBrain.pickCard(Config, { { id = "x" } }, {}, roll) == 1)
		end
	end)

	-- Steering and decide ------------------------------------------------------

	local function emptyMap(): any
		return { boxes = {}, circles = {}, lava = {} }
	end

	local function near(a: number, b: number, eps: number): boolean
		return math.abs(a - b) <= eps
	end

	test("steer goes straight when clear", function()
		local dx, dz = BotBrain.steer(Config, MapQuery, emptyMap(), nil, 0, 0, 2, 1, 0)
		assert(near(dx, 1, 1e-9) and near(dz, 0, 1e-9), `got {dx}, {dz}`)
	end)

	test("steer turns around cover", function()
		local map = { boxes = { { id = 1, cx = 6, cz = 0, ux = 1, uz = 0, hu = 1, hv = 3, h = 6 } }, circles = {}, lava = {} }
		local dx, dz = BotBrain.steer(Config, MapQuery, map, nil, 0, 0, 2, 1, 0)
		assert(not (near(dx, 1, 1e-6) and near(dz, 0, 1e-6)), "didn't turn")
		assert(near(dx * dx + dz * dz, 1, 1e-6), "unit length")
		assert(MapQuery.blockedAt(map, 0, 0, dx * 8, dz * 8, 2) == nil, "the new way is clear")
	end)

	test("steer never returns a direction into lava or cover", function()
		local map = { boxes = {}, circles = {}, lava = { { id = 1, cx = 8, cz = 0, ux = 1, uz = 0, hu = 4, hv = 20 } } }
		local dx, dz = BotBrain.steer(Config, MapQuery, map, nil, 0, 0, 2, 1, 0)
		assert(near(dx * dx + dz * dz, 1, 1e-6), "found a way")
		assert(not MapQuery.inLava(map, dx * 8, dz * 8), `steered into lava: {dx}, {dz}`)
		local ringed = { boxes = {}, circles = {}, lava = { { id = 1, cx = 0, cz = 0, ux = 1, uz = 0, hu = 20, hv = 20 } } }
		local sx, sz = BotBrain.steer(Config, MapQuery, ringed, nil, 0, 0, 2, 1, 0)
		assert(sx == 0 and sz == 0, "no way out: stand still")
	end)

	test("steer gets out when it starts inside cover's padding", function()
		-- The bot's centre is 1 stud from the box face, closer than its radius (2).
		local map = { boxes = { { id = 1, cx = 6, cz = 0, ux = 1, uz = 0, hu = 1, hv = 3, h = 6 } }, circles = {}, lava = {} }
		local dx, dz = BotBrain.steer(Config, MapQuery, map, nil, 4, 0, 2, 1, 0)
		assert(dx ~= 0 or dz ~= 0, "stuck next to cover")
		assert(not MapQuery.inCover(map, 4 + dx * 8, dz * 8, 2), "ends clear of the cover")
	end)

	test("steer backs out of a pocket", function()
		-- Walls ahead and on both sides; only the way back is open.
		local map = {
			boxes = {
				{ id = 1, cx = 6, cz = 0, ux = 1, uz = 0, hu = 1, hv = 10, h = 6 },
				{ id = 2, cx = 0, cz = 6, ux = 1, uz = 0, hu = 7, hv = 1, h = 6 },
				{ id = 3, cx = 0, cz = -6, ux = 1, uz = 0, hu = 7, hv = 1, h = 6 },
			},
			circles = {},
			lava = {},
		}
		local dx, dz = BotBrain.steer(Config, MapQuery, map, nil, 0, 0, 2, 1, 0)
		assert(dx < -0.9, `didn't turn back: {dx}, {dz}`)
	end)

	local function decide(m: any, seen: { any }, orbs: { any }?, roll: number?): any
		return BotBrain.decide(Config, MapQuery, emptyMap(), nil, m, seen, {}, orbs or {}, 10, roll or 0.5, always)
	end

	test("decide: low HP flees", function()
		local i = decide(me({ hp = 20 }), { robot(1, 30, 0) })
		assert(i.mood == "flee" and i.moveX < 0, `{i.mood} {i.moveX}`)
	end)

	test("decide: ranged holds its distance", function()
		local m = me({ range = 50 }) -- holds 35 +- 4
		assert(decide(m, { robot(1, 20, 0) }).moveX < 0, "backs off")
		assert(decide(m, { robot(1, 60, 0) }).moveX > 0, "closes in")
		local i = decide(m, { robot(1, 35, 0) })
		assert(i.mood == "fight" and math.abs(i.moveZ) > math.abs(i.moveX), "strafes")
	end)

	test("decide: melee closes in", function()
		local i = decide(me({ melee = true, range = 8 }), { robot(1, 20, 0) })
		assert(i.moveX > 0 and i.firing == false)
		local j = decide(me({ melee = true, range = 8, targetId = 1, targetSince = 9 }), { robot(1, 9, 0) })
		assert(j.firing == true, "in reach")
		local k = decide(me({ melee = true, range = 8, targetId = 1, targetSince = 9 }), { robot(1, 4, 0) })
		assert(k.moveX == 0 and k.moveZ == 0 and k.firing, "touching: stops pushing but keeps hitting")
	end)

	test("decide: reaction time gates firing", function()
		local fresh = decide(me({ skill = 0.3, targetId = 1, targetSince = 10 }), { robot(1, 20, 0) })
		assert(fresh.firing == false, "too soon")
		local ready = decide(me({ skill = 0.3, targetId = 1, targetSince = 9 }), { robot(1, 20, 0) })
		assert(ready.firing == true)
		local switched = decide(me({ skill = 0.8, targetId = 5, targetSince = 0 }), { robot(1, 20, 0) })
		assert(switched.targetId == 1 and switched.firing == false, "a new target restarts the clock")
	end)

	test("decide: aim error follows skill", function()
		local good = decide(me({ skill = 0.8 }), { robot(1, 20, 0) }, nil, 1)
		assert(near(good.aim, math.rad(4), 1e-6), "best aim " .. good.aim)
		local poor = decide(me({ skill = 0.3 }), { robot(1, 20, 0) }, nil, 0)
		assert(near(poor.aim, -math.rad(12), 1e-6), "worst aim " .. poor.aim)
	end)

	test("decide: skill fires when ready and close", function()
		local m = { targetId = 1, targetSince = 9, skillReady = true }
		assert(decide(me(m), { robot(1, 20, 0) }).useSkill == true)
		m.skillReady = false
		assert(decide(me(m), { robot(1, 20, 0) }).useSkill == false)
	end)

	test("decide: roam goes for orbs, then the wander point", function()
		local i = decide(me(), {}, { { x = 10, z = 0 } })
		assert(i.mood == "roam" and i.moveX > 0 and i.firing == false)
		local j = decide(me({ wanderX = 0, wanderZ = -50 }), {})
		assert(j.moveZ < 0)
	end)
end
