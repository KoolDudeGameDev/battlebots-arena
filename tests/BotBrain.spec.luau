-- Bot brain (D96): who a bot fights, how it picks cards, how it steers and moves.
local Config = require("../src/shared/Config")
local BotBrain = require("../src/shared/BotBrain")
local MapLayouts = require("../src/shared/MapLayouts")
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
		detour = BotBrain.newDetour(),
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

	-- One steering decision at (x, z) toward (gx, gz).
	local function steer(map: any, x: number, z: number, r: number, gx: number, gz: number, detour: any?): (number, number)
		return BotBrain.steer(Config, BotBrain.view(Config, MapQuery, map, nil, x, z, r), x, z, gx, gz, detour or BotBrain.newDetour())
	end

	test("steer goes straight when clear", function()
		local dx, dz = steer(emptyMap(), 0, 0, 2, 50, 0)
		assert(near(dx, 1, 1e-9) and near(dz, 0, 1e-9), `got {dx}, {dz}`)
		dx, dz = steer(emptyMap(), 5, 5, 2, 5, 5)
		assert(dx == 0 and dz == 0, "already there: stand still")
	end)

	test("steer turns around cover", function()
		local map = { boxes = { { id = 1, cx = 6, cz = 0, ux = 1, uz = 0, hu = 1, hv = 3, h = 6 } }, circles = {}, lava = {} }
		local dx, dz = steer(map, 0, 0, 2, 50, 0)
		assert(not (near(dx, 1, 1e-6) and near(dz, 0, 1e-6)), "didn't turn")
		assert(near(dx * dx + dz * dz, 1, 1e-6), "unit length")
		assert(MapQuery.blockedAt(map, 0, 0, dx * 8, dz * 8, 2) == nil, "the new way is clear")
	end)

	test("steer reaches things standing in front of a wall", function()
		local map = { boxes = { { id = 1, cx = 9, cz = 0, ux = 1, uz = 0, hu = 1, hv = 20, h = 6 } }, circles = {}, lava = {} }
		local dx = steer(map, 0, 0, 2, 5, 0) -- the wall starts 3 studs behind the goal
		assert(near(dx, 1, 1e-9), `turned away: {dx}`)
	end)

	test("steer never returns a direction into lava or cover", function()
		local map = { boxes = {}, circles = {}, lava = { { id = 1, cx = 8, cz = 0, ux = 1, uz = 0, hu = 4, hv = 20 } } }
		local dx, dz = steer(map, 0, 0, 2, 50, 0)
		assert(near(dx * dx + dz * dz, 1, 1e-6), "found a way")
		assert(not MapQuery.inLava(map, dx * 8, dz * 8), `steered into lava: {dx}, {dz}`)
		local ringed = { boxes = {}, circles = {}, lava = { { id = 1, cx = 0, cz = 0, ux = 1, uz = 0, hu = 20, hv = 20 } } }
		local sx, sz = steer(ringed, 0, 0, 2, 50, 0)
		assert(sx == 0 and sz == 0, "no way out: stand still")
		local thin = { boxes = {}, circles = {}, lava = { { id = 1, cx = 4, cz = 0, ux = 1, uz = 0, hu = 1, hv = 20 } } }
		local tx = steer(thin, 0, 0, 2, 50, 0)
		assert(tx < 0.5, "a strip thinner than the look-ahead still counts")
	end)

	test("steer gets out of lava and cover it starts in", function()
		-- The bot's centre is 1 stud from the box face, closer than its radius (2).
		local map = { boxes = { { id = 1, cx = 6, cz = 0, ux = 1, uz = 0, hu = 1, hv = 3, h = 6 } }, circles = {}, lava = {} }
		local dx, dz = steer(map, 4, 0, 2, 50, 0)
		assert(dx ~= 0 or dz ~= 0, "stuck next to cover")
		assert(not MapQuery.inCover(map, 4 + dx * 8, dz * 8, 2), "ends clear of the cover")
		local pool = { boxes = {}, circles = {}, lava = { { id = 1, cx = 0, cz = 0, ux = 1, uz = 0, hu = 30, hv = 6 } } }
		local lx, lz = steer(pool, 0, 0, 2, 50, 0)
		assert(math.abs(lz) > 0.7, `stayed in the lava: {lx}, {lz}`)
	end)

	test("steer stays inside the arena", function()
		-- A pier 4 studs from the edge: the gap behind it is outside where bots may go.
		local map = { half = 100, boxes = { { id = 1, cx = 88, cz = 0, ux = 1, uz = 0, hu = 6, hv = 3 } }, circles = {}, lava = {} }
		local dx, dz = steer(map, 95, -14, 3, 95, 40)
		assert(95 + dx * 8 <= 96 + 1e-6 and (dx ~= 0 or dz ~= 0), `headed out of the arena: {dx}, {dz}`)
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
		local dx, dz = steer(map, 0, 0, 2, 50, 0)
		assert(dx < -0.9, `didn't turn back: {dx}, {dz}`)
	end)

	-- Drives a bot the way Bots does: ten decisions a second at 18 studs a second. Returns how it
	-- ended ("there", "late", or "shook": never left a 4-stud circle for 6 s) and where.
	local function drive(map: any, x: number, z: number, gx: number, gz: number, r: number, seconds: number): (string, number, number)
		local detour, ax, az, since = BotBrain.newDetour(), x, z, 0
		for i = 1, seconds * 10 do
			local dx, dz = steer(map, x, z, r, gx, gz, detour)
			local nx, nz = x + dx * 1.8, z + dz * 1.8
			if not (MapQuery.inCover(map, nx, nz, r) and not MapQuery.inCover(map, x, z, r)) then
				x, z = nx, nz
			end
			if (gx - x) ^ 2 + (gz - z) ^ 2 < 36 then
				return "there", x, z
			end
			if (ax - x) ^ 2 + (az - z) ^ 2 > 16 then
				ax, az, since = x, z, i
			elseif i - since >= 60 then
				return "shook", x, z
			end
		end
		return "late", x, z
	end

	test("steer goes round a wall instead of shaking in front of it (D104)", function()
		-- Real cases from the sandbox: each bot shook on the spot for 6 s or more.
		local grass = { boxes = { { id = 7, cx = 156, cz = 0, ux = 1, uz = 0, hu = 2, hv = 11 } }, circles = {}, lava = {} }
		local long = { boxes = { { id = 30, cx = 18, cz = -96, ux = 0, uz = -1, hu = 22, hv = 2 } }, circles = {}, lava = {} }
		local wide = { boxes = { { id = 33, cx = 105, cz = -92, ux = 0, uz = -1, hu = 2, hv = 31 } }, circles = {}, lava = {} }
		-- Two crossed walls, with the goal on the far side of one: the way there leads away from it.
		local cross = { boxes = { { id = 23, cx = -105, cz = -92, ux = -1, uz = 0, hu = 31, hv = 2 }, { id = 24, cx = -92, cz = -105, ux = -1, uz = 0, hu = 2, hv = 31 } }, circles = {}, lava = {} }
		for i, c in { { grass, 163.6, -4.6, 145, -1, 4.05 }, { long, 25.4, -92.4, 9, -88, 4.1 }, { wide, 123, -98.5, 127, -82, 3.02 }, { cross, -99.4, -105.4, -87, -106, 3.48 } } do
			local how, x, z = drive(c[1], c[2], c[3], c[4], c[5], c[6], 20)
			assert(how == "there", `case {i}: {how} at {x}, {z}`)
			local flip = { boxes = {}, circles = {}, lava = {} } -- the same thing upside down
			for _, b in c[1].boxes do
				table.insert(flip.boxes, { id = b.id, cx = b.cx, cz = -b.cz, ux = b.ux, uz = -b.uz, hu = b.hu, hv = b.hv })
			end
			how, x, z = drive(flip, c[2], -c[3], c[4], -c[5], c[6], 20)
			assert(how == "there", `case {i} mirrored: {how} at {x}, {z}`)
		end
	end)

	test("slide: two bots meeting head-on pass each other", function()
		local ax, az = BotBrain.slide(2, 0, 1, 0) -- driving +x into a robot on that side
		local bx, bz = BotBrain.slide(-2, 0, -1, 0) -- and the robot driving the other way
		assert(near(ax, 0, 1e-9) and near(bx, 0, 1e-9) and near(az * az, 4, 1e-9), `got {ax}, {az}`)
		assert(near(az, -bz, 1e-9), "they go opposite ways")
	end)

	test("slide: a glancing touch keeps the part along the other robot's side", function()
		local x, z = BotBrain.slide(3, 4, 1, 0)
		assert(near(x, 0, 1e-9) and near(z, 4, 1e-9), `got {x}, {z}`)
		x, z = BotBrain.slide(-1, 1, 1, 0)
		assert(x == -1 and z == 1, "driving away is left alone")
	end)

	test("steer gets there on every real map (D104)", function()
		-- Drives between points spread evenly over each map. Before D104 one in six never arrived;
		-- on the lava map, half.
		for name, map in MapLayouts do
			local reach, bad, n, k = map.half - 12, {}, 0, 0
			while n < 50 do
				k += 1
				local function at(step: number): number -- an even spread, no random numbers
					return ((k * step) % 1 * 2 - 1) * reach
				end
				local r = ({ 2.1, 3, 3.5, 4.1, 4.7 })[k % 5 + 1]
				local x, z, gx, gz = at(0.8566749), at(0.7338919), at(0.6287067), at(0.5385973)
				if MapQuery.inCover(map, x, z, r + 0.5) or MapQuery.inCover(map, gx, gz, r + 1) or MapQuery.inLava(map, x, z) or MapQuery.inLava(map, gx, gz) then
					continue
				end
				n += 1
				local away = math.sqrt((gx - x) ^ 2 + (gz - z) ^ 2)
				local how, ex, ez = drive(map, x, z, gx, gz, r, math.ceil(away / 18 * 3) + 10)
				if how ~= "there" then
					table.insert(bad, string.format("%s at %.0f,%.0f (%.0f,%.0f to %.0f,%.0f, r %.1f)", how, ex, ez, x, z, gx, gz, r))
				end
			end
			assert(#bad <= 1, `{name}: {#bad} of {n} drives: {table.concat(bad, "; ")}`)
		end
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

	test("decide: an orb behind cover isn't chased (D104)", function()
		local wall = { boxes = { { id = 1, cx = 10, cz = 0, ux = 1, uz = 0, hu = 1, hv = 20 } }, circles = {}, lava = {} }
		local function roam(orbs: { any }): any
			return BotBrain.decide(Config, MapQuery, wall, nil, me({ wanderX = -50, wanderZ = 0 }), {}, {}, orbs, 10, 0.5, always)
		end
		assert(roam({ { x = 18, z = 0 } }).moveX < 0, "went for the orb behind the wall")
		assert(roam({ { x = 18, z = 0 }, { x = 0, z = 30 } }).moveZ > 0.9, "goes for the one it can reach")
		local river = { boxes = {}, circles = {}, lava = { { id = 1, cx = 10, cz = 0, ux = 1, uz = 0, hu = 1, hv = 60 } } }
		local i = BotBrain.decide(Config, MapQuery, river, nil, me({ wanderX = -50, wanderZ = 0 }), {}, {}, { { x = 18, z = 0 } }, 10, 0.5, always)
		assert(i.moveX < 0, "nor one across lava")
	end)
end
