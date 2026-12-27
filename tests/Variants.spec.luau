-- Rare main-weapon variants (D67, D111): Laser Gun for Rookie, Battle Axe or Sledgehammer for
-- Brawler, Plasma Torch for Scorcher, Siege Cannon for Bombard, Fire Net for Bomber.
local Chassis = require("../src/shared/Chassis")
local Config = require("../src/shared/Config")
local Upgrades = require("../src/shared/Upgrades")
local OfferGenerator = require("../src/shared/OfferGenerator")
local Stats = require("../src/shared/Stats")

local function build(chassisId: string, stacks)
	return { stacks = stacks or {}, mounts = {}, skill = nil, skillRank = 0, tags = Chassis.byId[chassisId].tags }
end

local function offered(b, id: string): boolean
	for _, c in OfferGenerator.eligible(Upgrades, b, Config.MaxLevel) do
		if c.id == id then
			return true
		end
	end
	return false
end

return function(test)
	test("every variant is a rare Epic card that swaps in a real weapon", function()
		local count = 0
		for _, def in Upgrades.list do
			local p = (def :: any).primary
			if p then
				count += 1
				assert(def.rarity == "Epic" and def.max == 1 and def.minLevel >= 10, def.id .. " should be Epic, max 1, Lv 10+")
				assert(Config.Weapons[p.weapon], def.id .. " weapon missing from Config.Weapons")
			end
		end
		assert(count == 6, "laser, axe, hammer, torch, siege cannon and fire net")
	end)

	test("every robot has a rare main weapon of its own (D111)", function()
		local owner = { var_laser = "rookie", var_axe = "brawler", var_hammer = "brawler", var_torch = "scorcher", var_siege = "bombard", var_firenet = "bomber" }
		for id, robot in owner do
			for _, c in Chassis.list do
				if not c.comingSoon then
					assert(offered(build(c.id), id) == (c.id == robot), `{id} belongs to the {robot}, not the {c.id}`)
				end
			end
		end
	end)

	test("a rare main weapon keeps its robot's way of fighting: same kind of attack, or a gun that still fits", function()
		for _, c in Chassis.list do
			for _, def in Upgrades.list do
				local p = (def :: any).primary
				if p and not c.comingSoon and offered(build(c.id), def.id) then
					local kind = (c.primary :: Chassis.Primary).kind
					assert(p.kind == kind or (kind == "projectile" and p.kind == "beam"), `{def.id} turns a {kind} into a {p.kind}`)
				end
			end
		end
	end)

	test("the Plasma Torch reaches further through a narrower flame", function()
		local f, t = Config.Weapons.flamer, Config.Weapons.torch
		assert(t.range > f.range * 1.3 and t.coneDegrees < f.coneDegrees / 2)
		assert(t.fireRate == f.fireRate, "the flame keeps its fixed pace (D71)")
	end)

	test("the Siege Cannon trades the big blast for one hard, fast shell", function()
		local l, s = Config.Weapons.launcher, Config.Weapons.siege
		assert(s.damage > l.damage * 1.5 and s.launchSpeed > l.speed and s.splashRadius < l.splashRadius / 2)
	end)

	test("the Fire Net is the Bomber's net, burning: it still does no damage of its own, and the blast ring stays", function()
		local n, f = Config.Weapons.netgun, Config.Weapons.firenet
		assert(f.damage == 0 and f.burnDps > 0 and f.burnDuration > 0 and f.code ~= n.code)
		for key, v in n do
			assert(key == "code" or f[key] == v, key .. " differs from the plain net")
		end
		local bomber = Chassis.byId.bomber
		local s = Stats.compute(Config, { stacks = {}, chassis = bomber }, 0)
		local plain = Stats.attackRange(Config, bomber.primary, s, { stacks = {} })
		assert(Stats.attackRange(Config, Upgrades.primaryFor({ var_firenet = 1 }), s, { stacks = {} }) == plain)
	end)

	test("the small Bomber always fires its Scrap Cannon, Fire Net or not", function()
		assert((Upgrades.primaryFor({ var_firenet = 1 }) :: any).weapon == "firenet")
		assert(Upgrades.primaryFor({ var_firenet = 1 }, true) == nil, "the small form has its own gun")
	end)

	test("each robot only sees its own variants", function()
		assert(offered(build("rookie"), "var_laser"))
		assert(not offered(build("bombard"), "var_laser"), "laser replaces the blaster, not rockets")
		assert(not offered(build("rookie"), "var_siege"), "the Siege Cannon replaces rockets, not the blaster")
		assert(offered(build("brawler"), "var_axe") and offered(build("brawler"), "var_hammer"))
		assert(not offered(build("rookie"), "var_axe"))
	end)

	test("one variant per life: axe and hammer exclude each other", function()
		assert(not offered(build("brawler", { var_axe = 1 }), "var_hammer"))
		assert(not offered(build("brawler", { var_hammer = 1 }), "var_axe"))
	end)

	test("Ricochet and the laser exclude each other (beams don't bounce)", function()
		assert(not offered(build("rookie", { var_laser = 1 }), "mod_ricochet"))
		assert(not offered(build("rookie", { mod_ricochet = 1 }), "var_laser"))
	end)

	test("Ricochet is Rookie only (rockets splash, they never bounce)", function()
		assert(offered(build("rookie"), "mod_ricochet"))
		assert(not offered(build("bombard"), "mod_ricochet"), "a dead card on Bombard")
	end)

	test("every kind of shot has its own code", function()
		local owner = {}
		for id, w in Config.Weapons do
			if w.code then
				assert(not owner[w.code], `{id} and {owner[w.code]} share code {w.code}`)
				owner[w.code] = id
			end
		end
	end)

	test("a bounced shot has its own code, apart from the gun's orange shot", function()
		local bounce = Config.RicochetBounceCode
		assert(type(bounce) == "number" and bounce ~= Config.RicochetCode)
		for id, w in Config.Weapons do
			assert(w.code ~= bounce and w.code ~= Config.RicochetCode, "code taken by " .. id)
		end
	end)
end
