--!strict
-- Derives a robot's live stats from its build and level. Pure: Config is passed in.
-- Every level grows HP, damage and size and costs some speed (D26).

export type Stats = {
	maxHp: number,
	maxArmor: number,
	deflectChance: number,
	speed: number,
	damageMult: number,
	fireRateMult: number,
	rangeMult: number,
	shotSpeedMult: number,
	pickupRadius: number,
	scale: number,
	hitRadius: number,
	mass: number,
	firingSpeedMult: number,
	coneMult: number, -- Wider Flames (D71)
}

local Stats = {}

function Stats.compute(config: any, build: any, level: number): Stats
	local s = build.stacks
	local per = config.StatPerStack
	local growth = config.LevelGrowth
	local function n(id: string): number
		return s[id] or 0
	end
	-- build.chassis is the robot row (Chassis.luau); Rookie defaults without one.
	-- build.small switches to the Bomber's small form (D70).
	local c = Stats.form(build)
	local hpGrowth = 1 + growth.hpPerLevel * level
	local hpBase = (c.hp or config.Robot.MaxHp) + n("stat_hp") * per.stat_hp + n("fb_reinforce") * per.fb_reinforce_hp
	local damageBase = (1 + n("stat_damage") * per.stat_damage + n("fb_reinforce") * per.fb_reinforce_damage)
		* (1 + n("stat_overdrive") * per.stat_overdrive)
	local speedLevel = math.max(growth.speedFloor, 1 + growth.speedPerLevel * level)
	local maxArmor, deflect = Stats.armorFor(n("stat_armor"), config.Armor)
	local scale = 1 + level * growth.scalePerLevel
	local hitRadius = config.Robot.HitboxRadius * (c.size or 1) * scale
	-- Pickup reach grows with the body (D109): everyone collects from as far past their hull
	-- as a fresh Rookie. A robot smaller than that keeps the Rookie's reach.
	local pickup = config.PickupRadius + math.max(0, hitRadius - config.Robot.HitboxRadius)
	return {
		maxHp = hpBase * hpGrowth,
		-- Built-in armor grows with level like HP; it never deflects (only plating does).
		maxArmor = (c.armor or 0) * hpGrowth + maxArmor,
		deflectChance = deflect,
		speed = (c.speed or config.Robot.MoveSpeed) * (1 + n("stat_speed") * per.stat_speed) * speedLevel,
		damageMult = damageBase * (1 + growth.damagePerLevel * level),
		fireRateMult = 1 + n("stat_firerate") * per.stat_firerate,
		rangeMult = 1 + n("stat_range") * per.stat_range,
		shotSpeedMult = 1 + n("stat_range") * per.stat_range_shotspeed,
		pickupRadius = pickup * (1 + n("stat_pickup") * per.stat_pickup),
		scale = scale,
		hitRadius = hitRadius,
		mass = c.mass or 1,
		firingSpeedMult = c.firingSpeed or 1,
		coneMult = 1 + n("stat_cone") * per.stat_cone,
	}
end

-- The robot's row with its current form applied: the Bomber's small form
-- overrides speed, size, mass, armor and the primary weapon; everything else stays.
function Stats.form(build: any): any
	local c = build.chassis or {}
	if not (build.small and c.small) then
		return c
	end
	local out = table.clone(c)
	for k, v in c.small do
		out[k] = v
	end
	return out
end

-- The Bomber's blast at its centre (D84): from blast.min at 0 Pressure to blast.max at
-- 100, then Detonate ranks and damage stacks.
function Stats.bombDamage(config: any, pressure: number, rank: number, damageMult: number): number
	local B = config.Bomber.blast
	local p = math.clamp(pressure, 0, 100) / 100
	return (B.min + (B.max - B.min) * p) * (1 + config.Skills.skl_bomb.damagePerRank * (rank - 1)) * damageMult
end

-- Pellets per Scrap Cannon burst: the base plus one per Shrapnel card (D84).
function Stats.pellets(config: any, build: any): number
	return config.Weapons.scrapgun.pellets + (build.stacks.bmb_shrapnel or 0)
end

-- Body and hitbox size multiplier for the robot type and form.
function Stats.bodySize(build: any): number
	return Stats.form(build).size or 1
end

-- Walk speed right now: ranged robots are slowed by recoil while firing.
function Stats.moveSpeed(stats: Stats, firing: boolean): number
	return stats.speed * (if firing then stats.firingSpeedMult else 1)
end

-- Visual size steps every 5 levels, so the robot is rebuilt 20 times per life,
-- not 100 (and never resized physically, which caused the level-up glitch).
function Stats.visualScale(config: any, level: number): number
	local step = math.floor(level / 5) * 5
	return 1 + step * config.LevelGrowth.scalePerLevel
end

-- Underdog bonus: a lower-level robot hits a higher-level one harder, so a
-- fresh player can still take down a Lv 100 (D53).
function Stats.underdogFactor(config: any, attackerLevel: number, targetLevel: number): number
	local gap = targetLevel - attackerLevel
	if gap <= 0 then
		return 1
	end
	local u = config.Underdog
	return 1 + math.min(u.cap, gap * u.perLevel)
end

-- How far the main weapon reaches from the robot's centre: the faint ring drawn
-- around every robot, and the Bomber's blast radius (D80). `primary` is the live
-- primary (a variant card's, else the robot's own); build.stacks reads Spread Shot.
function Stats.attackRange(config: any, primary: any, stats: Stats, build: any): number
	if not primary then
		return 0
	end
	local w = config.Weapons[primary.weapon]
	if primary.kind == "melee" then
		-- Sledgehammer: the far edge of its smash area (D71).
		return (w.reach + (w.smashRadius or 0)) * stats.scale * stats.rangeMult + stats.hitRadius
	end
	local spread = (build.stacks.mod_spread or 0) > 0 and primary.kind ~= "cone"
	local reach = (1.2 + config.Robot.BarrelLength) * stats.scale
	local range = w.range * stats.rangeMult * (if spread then config.Barrels.spreadRange else 1)
		+ (if primary.kind == "cone" then stats.hitRadius else reach)
	if primary.kind == "net" then -- the Bomber's ring is its blast: Shaped Charge widens it (D84)
		range *= 1 + (build.stacks.bmb_shaped or 0) * config.Bomber.cards.shapedRadius
	end
	return range
end

-- Damage per bullet for n barrels, before global stats.
function Stats.barrelFactor(config: any, barrels: number): number
	local f = config.Barrels.damageFactor
	return f[math.clamp(barrels, 1, #f)]
end

-- Random aim deviation (degrees) for a robot moving at speedFraction of its top speed.
function Stats.inaccuracy(config: any, speedFraction: number): number
	return config.Accuracy.baseDegrees + config.Accuracy.movingDegrees * math.clamp(speedFraction, 0, 1)
end

-- Armor and deflect chance from the number of Armor Plating stacks (D33).
function Stats.armorFor(stacks: number, cfg: any): (number, number)
	if stacks <= 0 then
		return 0, 0
	end
	local maxArmor = cfg.firstStack + cfg.perStack * (stacks - 1)
	local deflect = math.min(cfg.deflectCap, cfg.deflectBase + cfg.deflectPerStack * (stacks - 1))
	return maxArmor, deflect
end

-- Damage and fire rate of a mounted weapon at a given rank, before global stats.
function Stats.weaponAtRank(weapon: any, rank: number): (number, number)
	local damage = weapon.damage * (1 + (weapon.damagePerRank or 0) * (rank - 1))
	local fireRate = weapon.fireRate * (1 + (weapon.fireRatePerRank or 0) * (rank - 1))
	return damage, fireRate
end

-- Rocket Pod fires 1 rocket, 2 from rank 3, 3 at rank 5.
function Stats.rocketCount(rank: number): number
	if rank >= 5 then
		return 3
	elseif rank >= 3 then
		return 2
	end
	return 1
end

return Stats
