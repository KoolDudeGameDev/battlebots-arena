-- Card texts quote numbers from Config by hand. Every number is worked out here again, so
-- changing one without the other fails (Detonate said 25% HP long after D84 made it 35%).
local Upgrades = require("../src/shared/Upgrades")
local OfferGenerator = require("../src/shared/OfferGenerator")
local Chassis = require("../src/shared/Chassis")
local Config = require("../src/shared/Config")

local function pct(x: number): string
	return math.floor(math.abs(x) * 100 + 0.5) .. "%"
end

local per, W, S, B = Config.StatPerStack, Config.Weapons, Config.Skills, Config.Bomber
local FIRST: { [string]: { string } } = {
	stat_damage = { "+" .. pct(per.stat_damage) },
	stat_firerate = { "+" .. pct(per.stat_firerate) },
	stat_hp = { "+" .. per.stat_hp },
	stat_speed = { "+" .. pct(per.stat_speed) },
	stat_range = { "+" .. pct(per.stat_range), "+" .. pct(per.stat_range_shotspeed) },
	stat_cone = { "+" .. pct(per.stat_cone) },
	stat_overdrive = { "+" .. pct(per.stat_overdrive) },
	stat_pickup = { "+" .. pct(per.stat_pickup) },
	stat_armor = { Config.Armor.firstStack .. " armor", pct(Config.Armor.deflectBase) },
	wpn_traps = { W.traps.root .. " s" },
	wpn_harpoon = { W.harpoon.range .. " studs", W.harpoon.pull .. " studs" },
	wpn_firebomb = { W.firebomb.life .. " s" },
	skl_dash = { S.skl_dash.distance .. " studs", S.skl_dash.cooldown .. " s cooldown" },
	skl_shield = { S.skl_shield.duration .. " s", S.skl_shield.cooldown .. " s cooldown" },
	skl_nullfield = { S.skl_nullfield.duration .. " s", S.skl_nullfield.cooldown .. " s cooldown" },
	skl_flipper = { S.skl_flipper.flipTime .. " s", S.skl_flipper.cooldown .. " s cooldown" },
	skl_bomb = { pct(B.hpAfter) .. " HP" },
	skl_earthwall = { S.skl_earthwall.cooldown .. " s cooldown" },
	mod_ricochet = { pct(Config.Ricochet.damageFactor) },
	mod_spread = { "+" .. pct(Config.Barrels.spreadDamage - 1), "-" .. pct(1 - Config.Barrels.spreadRange) },
	bmb_mesh = { pct(B.cards.meshWiden) },
	bmb_valve = { pct(B.cards.valveDrain), "+" .. B.cards.valveNet },
	bmb_shaped = { "+" .. pct(B.cards.shapedRadius) },
	bmb_hotfuse = { S.skl_bomb.fuse .. " s", B.cards.hotFuse .. " s" },
	bmb_marked = { B.cards.markedExtra .. " s", "+" .. pct(B.cards.markedScrap) },
	fb_reinforce = { "+" .. per.fb_reinforce_hp, "+" .. pct(per.fb_reinforce_damage) },
	fb_cache = { pct(per.fb_cache_fraction) },
}
local RANK: { [string]: { string } } = {
	stat_armor = { "+" .. Config.Armor.perStack, pct(Config.Armor.deflectPerStack) },
	wpn_gatling = { "+" .. pct(W.gatling.damagePerRank), "+" .. pct(W.gatling.fireRatePerRank) },
	wpn_rocket = { "+" .. pct(W.rocket.damagePerRank), "rank 3", "rank 5" },
	wpn_railgun = { "+" .. pct(W.railgun.damagePerRank) },
	wpn_shock = { "+" .. pct(W.shock.damagePerRank), "ranks 3 and 5" },
	wpn_spikeram = { "+" .. pct(W.spikeram.damagePerRank) },
	wpn_sidesaw = { "+" .. pct(W.sidesaw.damagePerRank) },
	wpn_traps = { "+" .. pct(W.traps.damagePerRank), pct(W.traps.fireRatePerRank) },
	wpn_shieldgen = { "+" .. W.shieldgen.hpPerRank },
	wpn_mortar = { "+" .. pct(W.mortar.damagePerRank) },
	wpn_firebomb = { "+" .. pct(W.firebomb.damagePerRank) },
	wpn_harpoon = { "+" .. pct(W.harpoon.damagePerRank), pct(W.harpoon.fireRatePerRank) },
	skl_dash = { -S.skl_dash.cooldownPerRank .. " s" },
	skl_shield = { S.skl_shield.durationPerRank .. " s" },
	skl_nullfield = { S.skl_nullfield.radiusPerRank .. " studs", S.skl_nullfield.durationPerRank .. " s" },
	skl_flipper = { S.skl_flipper.flipTimePerRank .. " s", -S.skl_flipper.cooldownPerRank .. " s" },
	skl_bomb = { "+" .. pct(S.skl_bomb.damagePerRank) },
	skl_earthwall = { "+" .. S.skl_earthwall.hpPerRank .. " HP", S.skl_earthwall.durationPerRank .. " s" },
	bmb_valve = { "+" .. B.cards.valveNet },
}

return function(test)
	test("cards: every number on a card is the one in Config", function()
		for id, parts in FIRST do
			for _, part in parts do
				local text = Upgrades.byId[id].text
				assert(text:find(part, 1, true), `{id} should say "{part}": {text}`)
			end
		end
		for id, parts in RANK do
			for _, part in parts do
				local text = Upgrades.byId[id].rankText or ""
				assert(text:find(part, 1, true), `{id}'s next rank should say "{part}": {text}`)
			end
		end
	end)

	test("cards: a rank-up says what the rank adds, not what the thing is", function()
		local build = { stacks = { wpn_gatling = 1 }, mounts = { "wpn_gatling" }, skill = "skl_dash", skillRank = 1, tags = Chassis.byId.rookie.tags }
		local seen = 0
		for _, c in OfferGenerator.eligible(Upgrades, build, 20) do
			if c.id == "wpn_gatling" or c.id == "skl_dash" then
				seen += 1
				assert(c.kind == "rank" and c.text == Upgrades.byId[c.id].rankText, c.text)
			elseif c.id == "wpn_rocket" then
				assert(c.text == Upgrades.byId[c.id].text, "a new weapon is described")
			end
		end
		assert(seen == 2)
		for _, def in Upgrades.list do
			if def.category == "Weapon" or def.category == "Skill" then
				assert(def.rankText, def.id .. " has ranks but doesn't say what they add")
			end
		end
	end)
end
