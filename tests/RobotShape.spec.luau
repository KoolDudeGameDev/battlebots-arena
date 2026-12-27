-- The robots themselves (D100): builds every robot with the game's real RobotBuilder and
-- checks its shape. Nothing floats, flickers or is hidden; wheels stand on the ground;
-- bodies match their hitboxes; weapons end where they hit; proportions follow the real
-- machines they are drawn from (vault 07-robot-art-bible.md has the sources).
local RobotShape = require("./RobotShape")

local Config, Stats, Upgrades = RobotShape.Shared.Config, RobotShape.Shared.Stats, RobotShape.Shared.Upgrades

local FULL = { stat_armor = 5, stat_hp = 8, stat_pickup = 4, stat_speed = 6, stat_damage = 8, stat_range = 6, stat_firerate = 6 }
local function full(extra: { [string]: number }): { [string]: number }
	local t = table.clone(FULL)
	for k, n in extra do
		t[k] = n
	end
	return t
end
-- A fully upgraded robot carrying three rank 5 mounts.
local function maxed(id: string, mounts: { string }, extra: { [string]: number }?)
	local stacks = full(extra or {})
	for _, m in mounts do
		stacks[m] = 5
	end
	return RobotShape.build(id, { label = id .. " maxed", level = 100, skill = if id ~= "bomber" then "skl_flipper" else nil, mounts = mounts, stacks = stacks })
end

local FRESH = {}
for _, id in { "rookie", "bombard", "scorcher", "brawler", "bomber" } do
	table.insert(FRESH, RobotShape.build(id, {}))
end
table.insert(FRESH, RobotShape.build("bomber", { small = true, label = "bomber core" }))

local VARIANTS = {
	RobotShape.build("rookie", { label = "rookie 5 barrels", stacks = { stat_barrels = 4 } }),
	RobotShape.build("rookie", { label = "rookie spreader", stacks = { stat_barrels = 4, mod_spread = 1 } }),
	RobotShape.build("rookie", { label = "laser", stacks = { var_laser = 1 } }),
	RobotShape.build("bombard", { label = "bombard 5 barrels", stacks = { stat_barrels = 4 } }),
	RobotShape.build("brawler", { label = "battle axe", stacks = { var_axe = 1 } }),
	RobotShape.build("brawler", { label = "sledgehammer", stacks = { var_hammer = 1 } }),
	RobotShape.build("scorcher", { label = "plasma torch", stacks = { var_torch = 1 } }),
	RobotShape.build("bombard", { label = "siege cannon", stacks = { var_siege = 1 } }),
	RobotShape.build("bombard", { label = "siege cannon 5 barrels", stacks = { var_siege = 1, stat_barrels = 4 } }),
	RobotShape.build("bomber", { label = "fire net", stacks = { var_firenet = 1 } }),
	RobotShape.build("brawler", { label = "minotaur horns", mounts = { "wpn_spikeram" } }),
}

-- Between them, every attachment on every robot that can carry it.
local MAXED = {
	maxed("rookie", { "wpn_gatling", "wpn_rocket", "wpn_railgun" }, { stat_barrels = 4 }),
	maxed("rookie", { "wpn_mortar", "wpn_gatling", "wpn_shock" }, { stat_barrels = 4 }),
	maxed("bombard", { "wpn_gatling", "wpn_rocket", "wpn_shock" }, { stat_barrels = 4 }),
	maxed("bombard", { "wpn_railgun", "wpn_gatling", "wpn_mortar" }, { stat_barrels = 4, var_siege = 1 }),
	maxed("bombard", { "wpn_railgun", "wpn_rocket", "wpn_mortar" }, { stat_barrels = 4 }),
	maxed("bombard", { "wpn_gatling", "wpn_rocket", "wpn_mortar" }, { stat_barrels = 4 }),
	maxed("scorcher", { "wpn_shock", "wpn_traps", "wpn_shieldgen" }, { stat_cone = 5, stat_overdrive = 4 }),
	maxed("scorcher", { "wpn_firebomb", "wpn_harpoon", "wpn_traps" }, { stat_cone = 5, stat_overdrive = 4, var_torch = 1 }),
	maxed("brawler", { "wpn_spikeram", "wpn_sidesaw", "wpn_shieldgen" }, { stat_overdrive = 4 }),
	maxed("brawler", { "wpn_harpoon", "wpn_traps", "wpn_sidesaw" }, { stat_overdrive = 4 }),
	maxed("bomber", { "wpn_harpoon", "wpn_traps", "wpn_shieldgen" }),
	maxed("bomber", { "wpn_shock", "wpn_firebomb", "wpn_harpoon" }, { var_firenet = 1 }),
}

local BOSSES = {}
for key, def in Config.Bosses.list do
	local stacks = table.clone(def.stacks or {})
	for _, m in def.mounts or {} do
		stacks[m] = 3
	end
	table.insert(BOSSES, RobotShape.build(def.chassis, { label = def.name, boss = key, scale = def.scale, stacks = stacks, mounts = def.mounts }))
end

local ALL = {}
for _, group in { FRESH, VARIANTS, MAXED, BOSSES } do
	table.move(group, 1, #group, #ALL + 1, ALL)
end

-- Parts that hang in the air on purpose, and parts another upgrade may stand on.
local LOOSE = { GuardShield = true }
local MAY_HIDE = { EngineFin = true, SideTooth = true, SawTooth = true } -- a mount stands on the fins; teeth spin past
-- Weapons reach past the hitbox by design; everything else is body.
local WEAPON = {}
for _, name in {
	"Barrel", "Coil", "Muzzle", "Sleeve", "Bore", "CoolingRing", "Mantlet", "LaserRod", "LaserProng", "LaserLens", "Scope", "ScopeLens",
	"ScrapBarrel", "ScrapBand", "NozzleBarrel", "Shroud", "HeatBand", "Bell", "BellLip", "Throat", "NozzleTip", "Igniter", "Pod", "PodFront", "LaunchTube", "RocketBody", "RocketNose", "AmmoDrum",
	"Saw", "SawTooth", "SawSlot", "SawRing", "SawHub", "SawArm", "SawBridge", "Swing", "AxeHaft", "AxeHead", "AxeBlade", "AxeFlare", "AxeEdge", "AxePick",
	"SmashHub", "SmashHubHaft", "SmashHubCollar", "SmashHubHead", "SmashHubFace", "Horn", "HornPoint", "FlipperPlate", "FlipperRam",
	"GatlingSpin", "GatlingBarrel", "BarrelClamp", "Rail", "RailCoil", "RailBracket", "GuardShield",
	"HarpoonShaft", "HarpoonPoint", "HarpoonBarb", "TorchBarrel", "TorchCoil", "TorchTip", "TorchThroat",
	"SiegeBarrel", "SiegeSleeve", "SiegeBrake", "SiegeBore",
} do
	WEAPON[name] = true
end

local function list(names: { string }): string
	return table.concat(names, ", ")
end

local function near(got: number, want: number, slack: number, what: string)
	assert(math.abs(got - want) <= slack, string.format("%s: %.2f, want %.2f give or take %.2f", what, got, want, slack))
end

return function(test)
	test("robot shape: nothing floats, flickers or hides, on any robot or boss", function()
		for _, r in ALL do
			local loose = RobotShape.floating(r, LOOSE)
			assert(#loose == 0, `{r.label}: floating {list(loose)}`)
			local flicker, buried = RobotShape.surfaces(r)
			assert(#flicker == 0, `{r.label}: flickering faces {list(flicker)}`)
			local hidden = {}
			for _, s in buried do
				if not MAY_HIDE[s.name] then
					table.insert(hidden, s.name)
				end
			end
			assert(#hidden == 0, `{r.label}: nobody can see {list(hidden)}`)
		end
	end)

	test("robot shape: running gear stands on the ground and nothing sinks into it", function()
		local GEAR = { Wheel = true, Lug = true, Track = true, SideSkirt = true }
		for _, r in ALL do
			local lo = RobotShape.bounds(r, function(s)
				return GEAR[s.name] == true
			end)
			assert(lo.y > -0.03 * r.scale and lo.y < 0.15 * r.scale, string.format("%s: running gear at %.2f", r.label, lo.y))
			local lowest = RobotShape.bounds(r, function(s)
				return not string.find(s.name, "^SmashHub") -- the hammer is drawn at the moment it lands
			end)
			assert(lowest.y > -0.03 * r.scale, string.format("%s: something is %.2f under the floor", r.label, -lowest.y))
		end
	end)

	test("robot shape: a body fills its hitbox and overhangs it only a little", function()
		for _, r in ALL do
			local lo, hi = RobotShape.bounds(r, function(s)
				return not WEAPON[s.name]
			end)
			local reach = math.max(-lo.x, hi.x, -lo.z, hi.z)
			local slack = if #r.build.mounts > 0 and not r.build.boss then 0.9 else 0.55 -- side mounts stick out
			assert(reach <= r.hitRadius + slack * r.scale, string.format("%s: body reaches %.2f, hitbox %.2f", r.label, reach, r.hitRadius))
			assert(reach >= r.hitRadius * 0.7, string.format("%s: body only reaches %.2f in a %.2f hitbox", r.label, reach, r.hitRadius))
		end
	end)

	test("robot shape: melee weapons end where they hit", function()
		for label, names in { brawler = { "Saw", "SawTooth" }, ["battle axe"] = { "AxeHead", "AxeBlade", "AxeFlare", "AxeEdge" } } do
			for _, r in ALL do
				if r.label == label then
					local primary = Upgrades.primaryFor(r.build.stacks) or r.build.chassis.primary
					local range = Stats.attackRange(Config, primary, Stats.compute(Config, r.build, 0), r.build)
					local tip = RobotShape.radius(r, function(s)
						return table.find(names, s.name) ~= nil
					end)
					near(tip, range, 0.15, label .. " reach")
				end
			end
		end
		-- Hammers: the middle of the head lands on the middle of the hit.
		for _, r in ALL do
			local head = RobotShape.find(r, "SmashHubHead")[1]
			if head then
				local want = r.hitRadius + Config.Weapons.hammer.reach
				if r.build.boss then
					want = r.hitRadius + Config.Bosses.list[r.build.boss].attack.reach
				end
				near(-head.pos.z, want, 0.1, r.label .. " lands at")
			end
		end
		-- Horns: the points end where they gore, at every rank.
		for _, r in ALL do
			if #RobotShape.find(r, "HornPoint") > 0 then
				local lo = RobotShape.bounds(r, function(s)
					return s.name == "HornPoint"
				end)
				local studs = r.scale / Stats.bodySize(r.build) -- the reach grows with level only
				near(-lo.z, r.hitRadius + Config.Weapons.spikeram.reach * studs, 0.15 * r.scale, r.label .. " horns end at")
			end
		end
		-- The Vertical Saw stands on the back, so it grinds only what touches the hull.
		assert(Config.Weapons.sidesaw.reach <= 2.5, "the Vertical Saw reaches past what it touches")
	end)

	test("robot shape: every attachment, rare main weapon and Overdrive shows on the robot (D110, D111)", function()
		local function parts(r): { [string]: number }
			local n = {}
			for _, s in r.solids do
				local key = s.name .. " " .. s.paint
				n[key] = (n[key] or 0) + 1
			end
			return n
		end
		local function added(plain, with): number
			local more, before = 0, parts(plain)
			for key, n in parts(with) do
				more += math.max(0, n - (before[key] or 0))
			end
			return more
		end
		for _, plain in FRESH do
			local c, small = plain.build.chassis, plain.build.small
			for _, u in Upgrades.list do
				local fits = false
				for _, tag in u.requiresAnyTag or { u.requiresTag or "" } do
					fits = fits or table.find(c.tags, tag) ~= nil
				end
				if not fits then
					continue
				end
				if u.category == "Weapon" then
					local one = RobotShape.build(plain.id, { small = small, mounts = { u.id } })
					assert(added(plain, one) >= 4, `{plain.label}: {u.name} adds {added(plain, one)} parts`)
					local five = RobotShape.build(plain.id, { small = small, mounts = { u.id }, stacks = { [u.id] = 5 } })
					assert(added(plain, five) >= added(plain, one) and five.solids[#five.solids].half ~= one.solids[#one.solids].half, `{plain.label}: {u.name} looks the same at rank 5`)
				elseif u.primary and not small then
					local r = RobotShape.build(plain.id, { stacks = { [u.id] = 1 } })
					assert(added(plain, r) >= 3, `{plain.label}: {u.name} looks like its old weapon`)
				elseif u.primary then -- the Bomber's core keeps its own gun, whatever net the shell had
					local r = RobotShape.build(plain.id, { small = true, stacks = { [u.id] = 1 } })
					assert(added(plain, r) == 0, `{plain.label}: {u.name} shows on the core`)
				elseif u.id == "stat_overdrive" then
					local one = RobotShape.build(plain.id, { stacks = { stat_overdrive = 1 } })
					local four = RobotShape.build(plain.id, { stacks = { stat_overdrive = 4 } })
					assert(added(plain, one) >= 2 and added(one, four) >= 2, `{plain.label}: Overdrive does not show`)
				end
			end
		end
	end)

	test("robot shape: an attachment that fires has a muzzle its shots leave from (D82)", function()
		for _, id in { "wpn_gatling", "wpn_rocket", "wpn_railgun", "wpn_shock", "wpn_mortar", "wpn_firebomb", "wpn_harpoon", "wpn_traps" } do
			local r = RobotShape.build("scorcher", { mounts = { id } })
			local at = nil
			for _, d in r.body:GetDescendants() do
				if d.Name == "Muzzle" and d:IsA("Attachment") then
					assert(d.Parent.Name == "Swivel" and d.Parent:GetAttribute("Mount") == id, `{id}: its swivel is not marked`)
					at = d.Position
				end
			end
			assert(at, `{id} has no muzzle`)
			-- On the weapon, not in the air: some part of the robot is right there.
			local swivel = r.body:FindFirstChild("Swivel", true)
			local world = swivel.CFrame * at
			local tip = { shape = "Ball", pos = vector.create(world.X, world.Y, world.Z), x = vector.create(1, 0, 0), y = vector.create(0, 1, 0), z = vector.create(0, 0, 1), half = vector.create(0.05, 0.05, 0.05), radius = 0.05 }
			local touches = false
			for _, s in r.solids do
				touches = touches or RobotShape.near(tip :: any, s, 0.35 * r.scale)
			end
			assert(touches, `{id}: its muzzle hangs in the air`)
		end
	end)

	test("robot shape: barrels and tubes sit exactly as far apart as the shots they fire", function()
		for _, pick in { { "rookie 5 barrels", "Muzzle" }, { "bombard 5 barrels", "RocketNose" }, { "siege cannon 5 barrels", "SiegeBarrel" } } do
			for _, r in ALL do
				if r.label == pick[1] then
					local xs = {}
					for _, s in RobotShape.find(r, pick[2]) do
						table.insert(xs, s.pos.x)
					end
					table.sort(xs)
					assert(#xs == 5, `{pick[1]}: {#xs} {pick[2]}`)
					for i = 2, 5 do
						near(xs[i] - xs[i - 1], Config.Barrels.gap, 0.001, pick[1] .. " spacing")
					end
				end
			end
		end
	end)

	test("robot shape: the parts budget holds (D100: 70 fresh, 140 maxed, 90 for a boss)", function()
		for _, pick in { { FRESH, 70 }, { MAXED, 140 }, { BOSSES, 90 } } do
			for _, r in pick[1] :: { any } do
				assert(#r.solids <= pick[2] :: number, `{r.label}: {#r.solids} parts, budget {pick[2]}`)
			end
		end
	end)

	test("robot shape: proportions follow the real machines", function()
		local bombard, scorcher, hammer = FRESH[2], FRESH[3], VARIANTS[6]
		local function size(r, name: string): (number, number, number)
			local lo, hi = RobotShape.bounds(r, function(s)
				return s.name == name
			end)
			return hi.x - lo.x, hi.y - lo.y, hi.z - lo.z
		end
		-- M1 Abrams: a turret ring 59% and a track 17% of the hull's width.
		local width = size(bombard, "Wheel")
		near(size(bombard, "TurretRing") / width, 0.55, 0.08, "turret ring over hull width")
		near(RobotShape.find(bombard, "Track")[1].half.x * 2 / width, 0.17, 0.03, "track over hull width")
		-- M270: a launch pod 1.46 times as wide as it is tall.
		local pod = RobotShape.find(bombard, "Pod")[1]
		near(pod.half.x / pod.half.y, 1.46, 0.02, "launch pod width over height")
		-- Propane bottles: about 2.2 times as long as they are wide.
		local tank, ends = RobotShape.find(scorcher, "FuelTank")[1], RobotShape.find(scorcher, "TankEnd")[1]
		near((tank.half.x + ends.radius) / tank.radius, 2.2, 0.1, "fuel tank length over width")
		-- A 20 lb sledgehammer: the head is about 3.2 times as long as its face is wide.
		local head = RobotShape.find(hammer, "SmashHubHead")[1]
		near(head.half.x / head.radius, 2.9, 0.4, "hammer head length over width")
	end)
end
