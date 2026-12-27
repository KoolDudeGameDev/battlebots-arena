-- What each mount does when it fires (D92): pinned from Combat.fireMounts and its
-- helpers before the move. Robot faces +X (facing 0) from the origin unless changed.
local MountFire = require("../src/shared/MountFire")
local Combat2D = require("../src/shared/Combat2D")
local Stats = require("../src/shared/Stats")
local Config = require("../src/shared/Config")

local W = Config.Weapons

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

local function robot(over: { [string]: any }?)
	local r = { x = 0, z = 0, facing = 0, scale = 1, hitRadius = 2, vx = 10, vz = 0, hasRoot = true, rangeMult = 1, shotSpeedMult = 1, damageMult = 1, liveProjectiles = 0 }
	for k, v in over or {} do
		r[k] = v
	end
	return r
end

local function ctx(key: string, targets, over: { [string]: any }?)
	local rank = (over and over.rank) or 1
	local c = {
		robot = (over and over.robot) or robot(),
		def = W[key],
		rank = rank,
		damage = (over and over.damage) or W[key].damage,
		targets = targets,
		arcHalf = math.rad(Config.MountArcDegrees / 2),
		projectileCap = Config.Combat.ProjectileCapPerPlayer,
		rocketCount = Stats.rocketCount(rank),
		geom = Combat2D,
		clear = (over and over.clear) or function()
			return true
		end,
	}
	return c
end

local function bot(x: number, z: number, vx: number?, vz: number?)
	return { x = x, z = z, r = 2, vx = vx or 0, vz = vz or 0, crate = false }
end
local function crate(x: number, z: number)
	return { x = x, z = z, r = 2, vx = 0, vz = 0, crate = true }
end

local function only(actions, kind: string)
	local out = {}
	for _, a in actions do
		if a.kind == kind then
			table.insert(out, a)
		end
	end
	return out
end

return function(test)
	-- Guns ----------------------------------------------------------------------

	test("mount fire: a gun shoots the nearest robot in its front arc", function()
		local fired, actions = MountFire.fire("gatling", ctx("gatling", { bot(-8, 0), bot(30, 0), bot(20, 5) }))
		assert(fired and #actions == 1)
		local s = actions[1]
		assert(s.kind == "shot" and near(s.angle, math.atan2(5, 20)), "the robot behind is out of the arc")
		assert(near(s.x, math.cos(s.angle) * 2) and near(s.z, math.sin(s.angle) * 2), "leaves 2 studs out (x scale)")
		assert(s.range == W.gatling.range + 2 and s.speed == W.gatling.speed and s.code == W.gatling.code and s.radius == W.gatling.radius)
	end)

	test("mount fire: a gun prefers a robot it can see over a nearer one behind cover (D105)", function()
		local wall = { clear = function(_, _, x2: number, z2: number)
			return not (x2 == 10 and z2 == 0) -- only the near one is hidden
		end }
		local _, a = MountFire.fire("gatling", ctx("gatling", { bot(10, 0), bot(30, 5) }, wall))
		assert(near(a[1].angle, math.atan2(5, 30)), "it shoots the one it can see")
		local fired, b = MountFire.fire("gatling", ctx("gatling", { bot(10, 0) }, wall))
		assert(fired and near(b[1].angle, 0), "nobody in sight: it still fires at the nearest (breaks Earth Walls)")
		local _, c = MountFire.fire("gatling", ctx("gatling", { bot(30, 5), bot(20, 5), bot(10, 0) }, wall))
		assert(near(c[1].angle, math.atan2(5, 20)), "the nearest of those in sight, in any order")
	end)

	test("mount fire: guns fall back to crates only with no robot, if they target crates", function()
		local _, a = MountFire.fire("gatling", ctx("gatling", { crate(10, 0), bot(30, 0) }))
		assert(near(a[1].angle, 0) and #a == 1, "a robot beats a closer crate")
		local fired, b = MountFire.fire("gatling", ctx("gatling", { crate(10, 3) }))
		assert(fired and near(b[1].angle, math.atan2(3, 10)))
		local railFired = MountFire.fire("railgun", ctx("railgun", { crate(10, 0) }))
		assert(not railFired, "the railgun ignores crates")
	end)

	test("mount fire: nothing in range, or too many shots out, means no shot", function()
		local fired, a = MountFire.fire("gatling", ctx("gatling", { bot(W.gatling.range + 5, 0) }))
		assert(not fired and #a == 0)
		local capped = MountFire.fire("gatling", ctx("gatling", { bot(10, 0) }, { robot = robot({ liveProjectiles = Config.Combat.ProjectileCapPerPlayer }) }))
		assert(not capped)
	end)

	test("mount fire: range and shot speed cards scale guns", function()
		local _, a = MountFire.fire("gatling", ctx("gatling", { bot(W.gatling.range + 5, 0) }, { robot = robot({ rangeMult = 1.5, shotSpeedMult = 2 }) }))
		assert(#a == 1 and a[1].range == W.gatling.range * 1.5 + 2 and a[1].speed == W.gatling.speed * 2)
	end)

	test("mount fire: the Rocket Pod fans out more rockets by rank", function()
		local R = W.rocket
		local _, one = MountFire.fire("rocket", ctx("rocket", { bot(20, 0) }))
		assert(#one == 1 and near(one[1].angle, 0))
		local _, three = MountFire.fire("rocket", ctx("rocket", { bot(20, 0) }, { rank = 5, robot = robot({ damageMult = 1.5 }) }))
		assert(#three == 3)
		assert(near(three[1].angle, -math.rad(R.spreadDegrees)) and near(three[3].angle, math.rad(R.spreadDegrees)))
		local o = three[2].opts
		assert(three[2].speed == R.launchSpeed and three[2].range == R.range and o.accel == R.accel and o.maxSpeed == R.speed)
		assert(near(o.splashDamage, R.splashDamage * 1.5 * (1 + R.damagePerRank * 4)) and o.splashRadius == R.splashRadius and o.knockback == R.knockback)
	end)

	test("mount fire: the railgun's shot pierces", function()
		local _, a = MountFire.fire("railgun", ctx("railgun", { bot(50, 0) }))
		assert(#a == 1 and a[1].opts.pierce == true and type(a[1].opts.hitIds) == "table" and a[1].range == W.railgun.range)
	end)

	-- Lobbed: Mortar and Fire Bomb ------------------------------------------------

	test("mount fire: the Mortar and Fire Bomb land where the robot will be, over any cover (D110)", function()
		for _, key in { "mortar", "firebomb" } do
			local D = W[key]
			local wall = { clear = function(x1: number, z1: number)
				return x1 ~= 0 or z1 ~= 0 -- the thrower sees nothing; the ground round the target is open
			end }
			local fired, a = MountFire.fire(key, ctx(key, { bot(-5, 0), bot(28, 0), bot(20, 4, -6, 10) }, wall))
			assert(fired and #a == 1 and a[1].kind == "lob", key .. " fires over cover")
			assert(near(a[1].x, 20 - 6 * D.airTime) and near(a[1].z, 4 + 10 * D.airTime), key .. " leads the nearest robot in front")
		end
	end)

	test("mount fire: a lob lands on the robot itself when cover stands in its way", function()
		local wall = { clear = function(_x1: number, _z1: number, x2: number)
			return x2 <= 20 -- a wall just past the robot: it can't drive through
		end }
		local _, a = MountFire.fire("mortar", ctx("mortar", { bot(20, 0, 15, 0) }, wall))
		assert(near(a[1].x, 20) and near(a[1].z, 0))
	end)

	test("mount fire: lobs reach their range (Range cards add to it) and leave crates alone", function()
		for _, key in { "mortar", "firebomb" } do
			local far = W[key].range + 5
			assert(not MountFire.fire(key, ctx(key, { bot(far, 0) })), key .. " out of range")
			assert(MountFire.fire(key, ctx(key, { bot(far, 0) }, { robot = robot({ rangeMult = 1.5 }) })), key .. " with Range cards")
			assert(not MountFire.fire(key, ctx(key, { crate(10, 0) })), key .. " at a crate")
		end
	end)

	-- Harpoon ---------------------------------------------------------------------

	test("mount fire: the Harpoon hits the nearest robot in plain sight and drags it to your hull, no further (D110)", function()
		local H = W.harpoon
		local list = { crate(8, 0), bot(-9, 0), bot(30, 0), bot(14, 0) }
		local fired, a = MountFire.fire("harpoon", ctx("harpoon", list, { damage = 12 }))
		assert(fired and #a == 2 and a[1].kind == "chain" and a[1].target == 4, "drawn first, then it lands")
		assert(a[2].kind == "hit" and a[2].target == 4 and a[2].amount == 12 and a[2].knockback == nil)
		assert(near(a[2].pull, math.min(H.pull, 14 - 2 - 2)) and near(a[2].gap, 14 - 2 - 2), "never past the gap between the hulls")
		local _, far = MountFire.fire("harpoon", ctx("harpoon", { bot(30, 0) }))
		assert(near(far[2].pull, H.pull) and near(far[2].gap, 26))
	end)

	test("mount fire: the Harpoon waits: nobody in range, behind cover, or already in reach", function()
		local H = W.harpoon
		assert(not MountFire.fire("harpoon", ctx("harpoon", { bot(H.range + 3, 0) })), "out of range")
		assert(not MountFire.fire("harpoon", ctx("harpoon", { bot(20, 0) }, { clear = function()
			return false
		end })), "a chain can't go through cover")
		assert(not MountFire.fire("harpoon", ctx("harpoon", { bot(4 + H.minGap - 0.5, 0), bot(25, 0) })), "one is in reach already: don't drag in another")
		assert(MountFire.fire("harpoon", ctx("harpoon", { bot(4 + H.minGap + 0.5, 0) })))
	end)

	-- Shock Coil ----------------------------------------------------------------

	test("mount fire: the Shock Coil starts in its arc and chains with falloff", function()
		local S = W.shock
		local list = { bot(10, 0), bot(18, 0), bot(26, 0), bot(34, 0), bot(-5, 0) }
		local fired, a = MountFire.fire("shock", ctx("shock", list, { damage = 20 }))
		assert(fired)
		local hits, beams = only(a, "hit"), only(a, "beam")
		assert(#hits == 1 + S.chains, `{#hits} hits`) -- rank 1: the first bolt plus 2 jumps
		assert(hits[1].target == 1 and hits[1].amount == 20)
		assert(near(hits[2].amount, 20 * S.chainFalloff) and near(hits[3].amount, 20 * S.chainFalloff ^ 2))
		assert(beams[1].first and not beams[2].first and beams[1].x1 == 0 and beams[2].x1 == 10)
		assert(a[1].kind == "beam" and a[2].kind == "hit", "each bolt is drawn, then lands")
		local _, a3 = MountFire.fire("shock", ctx("shock", list, { rank = 3 }))
		assert(#only(a3, "hit") == 2 + S.chains, "one more jump at rank 3")
	end)

	test("mount fire: the Shock Coil needs a target in front to start", function()
		local fired = MountFire.fire("shock", ctx("shock", { bot(-10, 0) }))
		assert(not fired)
	end)

	-- Melee mounts and traps ----------------------------------------------------

	-- Pressed against another robot you barely move, which is when you want them (D110).
	test("mount fire: Minotaur Horns gore robots in front, also when they have stopped you", function()
		local reach = 2 + W.spikeram.reach
		for _, vx in { 10, 0 } do
			local fired, a = MountFire.fire("spikeram", ctx("spikeram", { bot(reach, 0), bot(-reach, 0) }, { robot = robot({ vx = vx }) }))
			assert(fired and #a == 1 and a[1].target == 1 and a[1].knockback == W.spikeram.knockback, `driving at {vx}`)
		end
	end)

	test("mount fire: the horns reach 35 degrees either side, not crates, and need a robot body", function()
		local reach = 2 + W.spikeram.reach
		local function at(deg: number)
			local a = math.rad(deg)
			return { x = math.cos(a) * reach * 0.9, z = math.sin(a) * reach * 0.9, r = 0.05, vx = 0, vz = 0, crate = false }
		end
		local _, a = MountFire.fire("spikeram", ctx("spikeram", { at(30), at(40), crate(2, 0) }))
		assert(#a == 1 and a[1].target == 1, "30 degrees in, 40 out, crates never")
		assert(not MountFire.fire("spikeram", ctx("spikeram", { at(0) }, { robot = robot({ hasRoot = false }) })))
		assert(not MountFire.fire("traps", ctx("traps", {}, { robot = robot({ hasRoot = false }) })))
	end)

	test("mount fire: one shot under the cap still fires; ties go to the first listed", function()
		local fired, a = MountFire.fire("gatling", ctx("gatling", { bot(10, 3), bot(10, -3) }, { robot = robot({ liveProjectiles = Config.Combat.ProjectileCapPerPlayer - 1 }) }))
		assert(fired and near(a[1].angle, math.atan2(3, 10)))
	end)

	test("mount fire: the Shock Coil hits crates, never one target twice, and jumps behind you", function()
		local _, a = MountFire.fire("shock", ctx("shock", { crate(8, 0), bot(1, 0) }, { rank = 5 }))
		local hits = only(a, "hit")
		assert(#hits == 2 and hits[1].target == 2 and hits[2].target == 1, "the nearest first, then the crate; no repeats")
		local _, b = MountFire.fire("shock", ctx("shock", { bot(4, 0), bot(-4, 0) }))
		assert(#only(b, "hit") == 2, "after the first bolt, jumps go any direction")
	end)

	test("mount fire: the Shock Coil goes for robots first, crates only when none is in reach (D110)", function()
		local _, a = MountFire.fire("shock", ctx("shock", { crate(8, 0), bot(20, 0), crate(24, 0), bot(20, 8) }))
		local hits = only(a, "hit")
		assert(hits[1].target == 2, "past the nearer crate, at the robot")
		assert(hits[2].target == 4 and hits[3].target ~= 2, "and on to the next robot, though a crate is nearer")
		local fired, b = MountFire.fire("shock", ctx("shock", { crate(8, 0), bot(W.shock.range + 9, 0) }))
		assert(fired and only(b, "hit")[1].target == 1, "nobody in reach: the crate")
	end)

	test("mount fire: an unknown mount kind is an error, not a silent gatling", function()
		assert(not pcall(MountFire.fire, "laser_cannon", ctx("gatling", {})))
	end)

	test("mount fire: the Vertical Saw grinds robots touching you from any side, not crates", function()
		local reach = 2 + W.sidesaw.reach
		local fired, a = MountFire.fire("sidesaw", ctx("sidesaw", { bot(-(reach + 1), 0), crate(1, 0), bot(0, 20) }))
		assert(fired and #a == 1 and a[1].target == 1 and a[1].knockback == nil)
	end)

	-- Cover and Earth Walls stop melee mounts: nothing on the far side is hit.
	test("mount fire: horns and the Vertical Saw never hit through cover", function()
		local behindCover = function(_x1: number, _z1: number, _x2: number, z2: number): boolean
			return z2 < 0 -- cover sits between the robot and anything at z >= 0
		end
		local reach = 2 + W.spikeram.reach
		local _, a = MountFire.fire("spikeram", ctx("spikeram", { bot(reach * 0.9, 0.5), bot(reach * 0.9, -0.5) }, { clear = behindCover }))
		assert(#a == 1 and a[1].target == 2, "horns: only the robot in clear sight")
		local wall = MountFire.fire("spikeram", ctx("spikeram", { bot(reach * 0.9, 0.5) }, { clear = behindCover }))
		assert(not wall, "horns into a wall alone do nothing")
		local sreach = 2 + W.sidesaw.reach
		local _, s = MountFire.fire("sidesaw", ctx("sidesaw", { bot(0, sreach), bot(0, -sreach) }, { clear = behindCover }))
		assert(#s == 1 and s[1].target == 2, "saw: only the robot in clear sight")
	end)

	test("mount fire: Shock Coil lightning never starts or jumps through cover (D99)", function()
		local behindCover = function(_x1: number, _z1: number, _x2: number, z2: number): boolean
			return z2 < 0 -- cover sits between everything and anything at z >= 0
		end
		local _, a = MountFire.fire("shock", ctx("shock", { bot(4, 1), bot(8, -1) }, { clear = behindCover, rank = 5 }))
		local hits = only(a, "hit")
		assert(#hits == 1 and hits[1].target == 2, "the nearer robot is behind cover: start on the clear one, no jump back")
		assert(not MountFire.fire("shock", ctx("shock", { bot(4, 1) }, { clear = behindCover })), "nothing in clear sight")
	end)

	-- A robot that chases has nobody behind it to step on them (D110).
	test("mount fire: Spike Traps are tossed at a robot in front, where it will be when they land", function()
		local T = W.traps
		local still = robot({ vx = 0, vz = 0 })
		local fired, a = MountFire.fire("traps", ctx("traps", { bot(T.throwRange, 0, 0, 10), crate(5, 0) }, { robot = still }))
		assert(fired and #a == 1 and a[1].kind == "lob", "tossed, even while standing still")
		assert(near(a[1].x, T.throwRange) and near(a[1].z, 10 * T.airTime), "ahead of the way it drives")
		for _, far in { bot(-10, 0), bot(T.throwRange + 2.1, 0), crate(5, 0) } do
			local _, b = MountFire.fire("traps", ctx("traps", { far }))
			assert(#b == 1 and b[1].kind == "trap" and b[1].x < 0, "nobody in front: it still drops behind you (D88)")
			assert(not MountFire.fire("traps", ctx("traps", { far }, { robot = still })), "and not while you stand still")
		end
	end)

	test("mount fire: Spike Traps drop behind the way you move, only while moving", function()
		local T = W.traps
		local fired, a = MountFire.fire("traps", ctx("traps", {}, { robot = robot({ vx = 0, vz = 8, facing = 0 }) }))
		local behind = 2 + T.radius * 0.6
		assert(fired and a[1].kind == "trap" and near(a[1].x, 0) and near(a[1].z, -behind))
		local still = MountFire.fire("traps", ctx("traps", {}, { robot = robot({ vx = 1, vz = 0 }) }))
		assert(not still)
	end)
end
