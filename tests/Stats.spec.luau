local Stats = require("../src/shared/Stats")
local Config = require("../src/shared/Config")
local Chassis = require("../src/shared/Chassis")

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

return function(test)
	test("base stats with an empty build at level 0", function()
		local s = Stats.compute(Config, { stacks = {} }, 0)
		assert(s.maxHp == 100 and s.speed == 22 and s.damageMult == 1 and s.scale == 1)
	end)

	test("stacks and reinforce add up", function()
		local s = Stats.compute(Config, { stacks = { stat_hp = 2, stat_damage = 3, fb_reinforce = 1, stat_pickup = 4 } }, 0)
		assert(s.maxHp == 135, "hp " .. s.maxHp)
		assert(near(s.damageMult, 1.32), "dmg " .. s.damageMult)
		assert(s.pickupRadius == 12, "pickup " .. s.pickupRadius)
	end)

	test("pickup reach grows with the body (D109): the same reach past the hull, never less than a Rookie's", function()
		local fresh = Stats.compute(Config, { stacks = {} }, 0)
		assert(fresh.pickupRadius == Config.PickupRadius, "a fresh Rookie keeps today's reach: " .. fresh.pickupRadius)
		local pastHull = fresh.pickupRadius - fresh.hitRadius
		for _, c in Chassis.list do
			if not c.comingSoon then
				for _, level in { 0, 50, 100 } do
					local s = Stats.compute(Config, { stacks = {}, chassis = c }, level)
					assert(near(s.pickupRadius - s.hitRadius, pastHull), `{c.id} at Lv {level} reaches {s.pickupRadius - s.hitRadius} studs past its hull`)
				end
			end
		end
		local core = Stats.compute(Config, { stacks = {}, chassis = Chassis.byId.bomber, small = true }, 0)
		assert(core.hitRadius < fresh.hitRadius and core.pickupRadius == Config.PickupRadius, "the small Bomber doesn't lose reach: " .. core.pickupRadius)
		local carded = Stats.compute(Config, { stacks = { stat_pickup = 4 }, chassis = Chassis.byId.bomber }, 100)
		local plain = Stats.compute(Config, { stacks = {}, chassis = Chassis.byId.bomber }, 100)
		assert(near(carded.pickupRadius, plain.pickupRadius * 2), "the card doubles whatever the body gives")
	end)

	test("levels grow HP, damage and size, and cost speed", function()
		local s = Stats.compute(Config, { stacks = {} }, 100)
		assert(near(s.maxHp, 300), "hp x3 at 100: " .. s.maxHp)
		assert(near(s.damageMult, 1.4), "damage +40%: " .. s.damageMult)
		assert(near(s.speed, 22 * 0.85), "speed -15% from Lv 60 on (D113): " .. s.speed)
		assert(near(s.scale, 1.4), "scale: " .. s.scale)
		local mid = Stats.compute(Config, { stacks = { stat_speed = 6 } }, 40)
		assert(near(mid.speed, 22 * 1.3 * 0.9), "speed stacks and level loss multiply: " .. mid.speed)
	end)

	test("level speed loss has a floor", function()
		local s = Stats.compute(Config, { stacks = {} }, 1000)
		assert(near(s.speed, 22 * Config.LevelGrowth.speedFloor), "floor")
	end)

	test("weapon ranks scale damage and fire rate", function()
		local gun = Config.Weapons.gatling
		local dmg, rate = Stats.weaponAtRank(gun, 5) -- four ranks past the first
		assert(near(dmg, gun.damage * (1 + 4 * gun.damagePerRank)) and near(rate, gun.fireRate * (1 + 4 * gun.fireRatePerRank)), `{dmg} {rate}`)
		assert(Stats.rocketCount(1) == 1 and Stats.rocketCount(3) == 2 and Stats.rocketCount(5) == 3)
	end)

	test("attack range: hammer reaches the far edge of its smash, no primary reaches 0 (D80)", function()
		local s = Stats.compute(Config, { stacks = {} }, 0)
		local w = Config.Weapons.hammer
		assert(w.smashRadius == 8, "bigger smash")
		local r = Stats.attackRange(Config, { kind = "melee", weapon = "hammer" }, s, { stacks = {} })
		assert(near(r, w.reach + w.smashRadius + s.hitRadius), "hammer " .. r)
		assert(Stats.attackRange(Config, nil, s, { stacks = {} }) == 0)
	end)
end
