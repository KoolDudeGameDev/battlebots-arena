-- Class attachment pools (D69, D110): gun robots get guns, melee robots get pure melee
-- gear, special robots (Scorcher, Bomber) get close-range gear. Five to choose from each.
local Chassis = require("../src/shared/Chassis")
local Config = require("../src/shared/Config")
local Upgrades = require("../src/shared/Upgrades")
local OfferGenerator = require("../src/shared/OfferGenerator")

local GUNS = { "wpn_gatling", "wpn_rocket", "wpn_railgun", "wpn_mortar" }
local MELEE = { "wpn_traps", "wpn_shieldgen", "wpn_spikeram", "wpn_sidesaw", "wpn_harpoon" }
local CLOSE = { "wpn_firebomb", "wpn_traps", "wpn_shock", "wpn_shieldgen", "wpn_harpoon" }

local function mountsFor(chassisId: string): { [string]: boolean }
	local b = { stacks = {}, mounts = {}, skill = nil, skillRank = 0, tags = Chassis.byId[chassisId].tags }
	local out = {}
	for _, c in OfferGenerator.eligible(Upgrades, b, Config.MaxLevel) do
		if c.category == "Weapon" then
			out[c.id] = true
		end
	end
	return out
end

return function(test)
	test("melee robots never get guns; gun robots never get melee gear", function()
		local brawler, rookie, bombard = mountsFor("brawler"), mountsFor("rookie"), mountsFor("bombard")
		for _, id in GUNS do
			assert(not brawler[id], "brawler offered " .. id)
			assert(rookie[id] and bombard[id], "gun robots should get " .. id)
		end
		for _, id in MELEE do
			assert(brawler[id], "brawler should get " .. id)
			assert(not rookie[id] and not bombard[id], "gun robot offered " .. id)
		end
		assert(not brawler.wpn_shock, "shock is not melee")
	end)

	test("Scorcher and Bomber get close-range gear: no long-range guns, and no horns that toss robots away (D110)", function()
		for _, robot in { "scorcher", "bomber" } do
			local s = mountsFor(robot)
			for _, id in GUNS do
				assert(not s[id], robot .. " offered " .. id)
			end
			for _, id in CLOSE do
				assert(s[id], robot .. " should get " .. id)
			end
			assert(not s.wpn_spikeram and not s.wpn_sidesaw, robot .. " never rams")
		end
	end)

	test("every robot picks its 3 attachments from 5, and two of them are there from the first card", function()
		for _, c in Chassis.list do
			if not c.comingSoon then
				local n, early = 0, 0
				for id in mountsFor(c.id) do
					n += 1
					early += if Upgrades.byId[id].minLevel <= 2 then 1 else 0
				end
				assert(n == 5, `{c.id} has {n} attachments to choose from`)
				assert(early >= 2, `{c.id} has {early} attachments to choose from at Lv 2: everyone would start with the same one`)
			end
		end
	end)

	test("active mounts have damage and a fire rate; passive ones are flagged (crash fix, D72)", function()
		local Stats = require("../src/shared/Stats")
		for _, key in { "gatling", "rocket", "railgun", "mortar", "shock", "spikeram", "sidesaw", "traps", "shieldgen", "harpoon", "firebomb" } do
			local def = Config.Weapons[key]
			if not def.passive then
				local damage, rate = Stats.weaponAtRank(def, 5)
				assert(type(damage) == "number" and type(rate) == "number" and rate > 0, key .. " needs damage and fireRate")
			end
		end
		assert(Config.Weapons.shieldgen.passive, "Shield Generator never fires")
	end)

	test("every mount card has its numbers in Config.Weapons", function()
		local key = { wpn_gatling = "gatling", wpn_rocket = "rocket", wpn_railgun = "railgun", wpn_shock = "shock", wpn_spikeram = "spikeram", wpn_traps = "traps", wpn_shieldgen = "shieldgen", wpn_sidesaw = "sidesaw", wpn_mortar = "mortar", wpn_harpoon = "harpoon", wpn_firebomb = "firebomb" }
		for _, def in Upgrades.list do
			if def.category == "Weapon" then
				assert(key[def.id] and Config.Weapons[key[def.id]], def.id .. " has no Config.Weapons entry")
			end
		end
	end)
end
