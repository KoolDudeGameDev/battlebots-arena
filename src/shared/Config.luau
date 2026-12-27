--!strict
-- Every tuning number from the Phase 1 GDD lives here. All values are provisional
-- until playtesting. Pure data: no requires, so Lune tests can load it directly.

local Config = {}

Config.MaxPlayers = 20 -- also set Max Players in Game Settings (D24)
Config.MaxLevel = 100 -- keep in step with XpCurve.MaxLevel (D26)

-- Arena (studs), sized for 20 players. The centre is (0, 0); the ground top sits at Y = 0.
Config.Arena = {
	HalfSize = 190,
	WallHeight = 8,
	WallThickness = 4,
	-- Zones use Chebyshev distance max(|x|, |z|) from the centre.
	Zones = {
		outer = { min = 135, max = 187 }, -- includes the tall grass by the walls; orbs float above it
		middle = { min = 80, max = 135 },
		centre = { min = 0, max = 80 }, -- the dirt plaza
	},
	-- Cover, spawns and hazards per map: see MapLayouts.luau (generated, D81).
	SpawnMinEnemyDistance = 40,
	SpawnTries = 20,
}

Config.Robot = {
	MaxHp = 100,
	MoveSpeed = 22,
	HitboxRadius = 3,
	HipHeight = 1.2,
	RootSize = { 4, 2, 4 },
	BodyLift = 2.2, -- the floor is this far below the root's centre (HipHeight + half RootSize): a bigger body is raised (scale - 1) * BodyLift so its wheels stay on it
	BarrelLength = 3,
	-- Realistic paint jobs (D77): each player gets one, still easy to tell apart.
	Colors = {
		{ 92, 102, 64 }, -- olive drab
		{ 206, 162, 42 }, -- safety yellow
		{ 168, 84, 42 }, -- rust orange
		{ 54, 76, 108 }, -- navy steel
		{ 176, 150, 108 }, -- desert tan
		{ 142, 48, 40 }, -- brick red
		{ 44, 108, 106 }, -- teal
		{ 200, 196, 184 }, -- off-white
	},
}

Config.Camera = {
	Height = 80,
	Back = 35,
	Fov = 45,
	Lerp = 0.25, -- per frame at 60 fps
	-- Top-down zoom (D82): the camera pulls back as your main weapon's reach grows, so
	-- you can see what you can hit. Height and Back above are the closest it gets (any
	-- reach up to ZoomBaseRange); it never goes past ZoomMax times them.
	ZoomBaseRange = 50,
	ZoomMax = 2.2,
	-- Third-person look up and down (D78): camera elevation above the robot, radians.
	PitchDefault = 0.46,
	PitchMin = 0.08, -- nearly level: look out across the arena
	PitchMax = 1.15, -- nearly overhead
	-- Keeping your own robot in sight (D106). A wall behind you pushes the third-person
	-- camera in front of it, and up, so your robot doesn't fill the view.
	WallGap = 1, -- studs the camera stays off the wall
	WallLift = 5, -- studs higher, at most
	WallEase = 2.5, -- how fast it moves back out (whole distances per second)
	CrownFade = 0.8, -- how see-through a tree crown gets when it hides you
	DashFov = 8, -- degrees wider while you dash
}

-- Robot presentation (D78). Cosmetic only: the server never reads these.
Config.Presentation = {
	-- How fast each hull turns toward where it drives (radians per second): light
	-- robots snap round, heavy ones swing.
	turnRate = { rookie = 10, bombard = 4.5, scorcher = 8, brawler = 6.5, bomber = 3.5, bomberSmall = 12 },
	swivelDegrees = 90, -- turrets and mounted weapons swivel this far either side of the hull's front (a 180-degree arc)
	reverseDot = -0.3, -- driving this far away from the aim backs the hull up instead of turning it round
	-- Weapon kick per shot: studs back along the barrel, degrees of muzzle climb, seconds
	-- to settle, and how hard the shot rocks the whole body (degrees per second).
	recoil = {
		rookie = { slide = 0.35, climb = 2, settle = 0.12, rock = 16 },
		bombard = { slide = 0.6, climb = 7, settle = 0.45, rock = 75 },
		siege = { slide = 1.1, climb = 4, settle = 0.7, rock = 110 }, -- its Siege Cannon
		bomber = { slide = 0.4, climb = 10, settle = 0.6, rock = 65 },
		default = { slide = 0.2, climb = 1, settle = 0.1, rock = 0 },
	},
	-- Suspension (D102): how far each body leans when it speeds up, brakes or turns
	-- (degrees), how fast it rocks (hz) and how soon it settles (damping, 1 = no rocking).
	-- The Bomber balances on two wheels, so it tips into the drive instead of squatting.
	suspension = {
		rookie = { pitch = 5, roll = 5, hz = 2.6, damping = 0.4 },
		bombard = { pitch = 3.5, roll = 2.5, hz = 1.7, damping = 0.5 },
		scorcher = { pitch = 5.5, roll = 4, hz = 2.4, damping = 0.45 },
		brawler = { pitch = 2, roll = 2, hz = 2.2, damping = 0.6 },
		bomber = { pitch = -8, roll = 2, hz = 1.2, damping = 0.35 },
		bomberSmall = { pitch = -12, roll = 5, hz = 3, damping = 0.35 },
	},
	-- Animation timing (D94, RobotMotion): saw spin-up, Scorcher heat, hammer smash,
	-- Flipper kick, Null Field opening.
	motion = {
		sawAttackSpin = 32, -- radians per second while attacking
		sawIdleSpin = 3,
		sawEase = 4, -- how fast it spins up or down (per second)
		heatUp = 1.2, -- heat per second while firing (0-1)
		heatDown = 0.5,
		smashRestDegrees = 100, -- held upright in front at rest
		smashLiftDegrees = 130, -- lifted back before the slam
		smashLiftTime = 0.1, -- seconds into the smash: fully lifted
		smashSlamTime = 0.2, -- on the ground (the server's windup)
		smashHoldTime = 0.35, -- starts rising back
		smashRestTime = 0.85, -- back at rest
		flipDegrees = 70,
		flipUpTime = 0.1,
		flipDownTime = 0.5,
		fieldOpenTime = 0.3,
		sideSawSpin = 25, -- the Vertical Saw, radians per second, always
		gatlingSpin = 30, -- the Gatling's barrels while it fires
		aimEase = 15, -- how fast other robots' turrets follow their broadcast aim
		mountEase = 14, -- how fast a mount swings to its target
		mountKickTime = 0.15, -- seconds a mount's recoil takes to settle
		mountKickDistance = 0.3, -- studs a mount kicks back per shot
		-- Driving (D102, RobotDrive)
		glideMax = 0.15, -- seconds: a longer gap between server updates means the bot had stopped
		leanFull = 14, -- studs/s gained lately that lean the body all the way
		leanLag = 4, -- how fast a robot gets used to its new speed (per second)
		hitRock = 55, -- how hard a hit jolts the body (degrees per second)
		steerDegrees = 18, -- front wheels at full lock (more would cut into the hull)
		steerFrom = 2, -- studs/s below which they straighten up
		spadeDegrees = 35, -- how far the Bombard lifts its spade to drive
		spadeEase = 8,
		whip = { pitch = 26, roll = 26, hz = 2.4, damping = 0.12 }, -- whip aerials sway far and ring on
		dustFrom = 7, -- studs/s before dust and tyre marks show
		streakFrom = 40, -- studs/s that count as a dash: a light streak trails behind
		detailDistance = 130, -- studs from you: past it wheels stop turning and small parts aren't drawn
	},
	smokeBelow = 0.35, -- HP fraction where a damaged robot starts to smoke
	sparksBelow = 0.15, -- and where it also throws sparks
}

Config.Combat = {
	ProjectileCapPerPlayer = 60,
	KillCreditWindow = 10,
	SpawnProtection = 3, -- ends early once you damage a robot
	RespawnDelay = 3,
	ShieldSplashFactor = 0.5,
	SplashEdge = 0.4, -- splash damage at the blast edge, as a fraction of the centre (D45)
	BurnTick = 0.5, -- burn damage lands in chunks, not every frame
}

-- Extra barrels and the Spreader Choke (projectile robots only).
Config.Barrels = {
	max = 5, -- 1 base + 4 Extra Barrel stacks
	damageFactor = { 1, 0.8, 0.7, 0.6, 0.55 }, -- per bullet, by barrel count (5 barrels = 2.75x total)
	gap = 0.9, -- studs between parallel bullets
	spreadDegrees = 12, -- Spreader Choke: angle between neighbouring barrels
	spreadDamage = 1.25,
	spreadRange = 0.7,
}

-- Underdog bonus (D53): +1.5% damage per level you are below your target,
-- up to +60% (reached at a 40-level gap). Set perLevel = 0 to switch it off.
Config.Underdog = { perLevel = 0.015, cap = 0.6 }

-- Shooting while moving costs accuracy (kiting).
Config.Accuracy = {
	baseDegrees = 1, -- random deviation when standing still
	movingDegrees = 8, -- added at full speed
}

-- code = the small number sent over the network for each projectile kind.
Config.Weapons = {
	blaster = {
		code = 1,
		damage = 12,
		fireRate = 4,
		speed = 120,
		range = 45,
		radius = 0.5,
	},
	-- Bombard's primary (D44, D45): rockets launch slow and accelerate.
	launcher = {
		code = 7, -- its own look: twice the Rocket Pod's size (D80)
		-- D113: 45 -> 34 and 32 -> 25, and a smaller blast (it had 33 times the Rookie's kills per
		-- death). It is still out of the D66 duels.
		damage = 34,
		splashDamage = 25,
		splashRadius = 16, -- was 24 (D80)
		fireRate = 1.2,
		launchSpeed = 40,
		speed = 110, -- top speed
		accel = 160,
		range = 55,
		radius = 1.4, -- doubled with the splash (D80)
		knockback = 6, -- studs of push on a scale-1 robot at the blast centre
	},
	-- Rare variants (D67, D111). The laser is a hitscan beam: damage per tick, 10 ticks/s
	-- (70 DPS vs the blaster's 48), stopped by the first robot or cover.
	laser = { damage = 7, fireRate = 10, range = 45 },
	axe = { damage = 42, fireRate = 1.8, reach = 7, arcDegrees = 360, knockback = 3 }, -- full 360 sweep round the robot (D71); at 38 it was worse than the saw it replaces (D111)
	-- Overhead 180-degree smash (D71): an area of smashRadius centred `reach` studs
	-- beyond your hitbox, in the aim direction, landing `windup` s after the swing starts.
	hammer = { damage = 80, fireRate = 0.8, reach = 4, smashRadius = 8, knockback = 12, windup = 0.2 },
	torch = { damagePerTick = 4.2, fireRate = 10, range = 26, coneDegrees = 18, burnDps = 8, burnDuration = 3 }, -- Scorcher's Plasma Torch: a long, thin flame
	-- Bombard's Siege Cannon: one hard shell at full speed, instead of the rocket's big blast.
	siege = { code = 10, damage = 95, splashDamage = 30, splashRadius = 7, fireRate = 0.7, launchSpeed = 150, speed = 150, accel = 0, range = 75, radius = 1, knockback = 10 },
	buzzsaw = { damage = 26, fireRate = 2.5, reach = 5.5, arcDegrees = 100, knockback = 2 },
	flamer = { damagePerTick = 3.8, fireRate = 10, range = 16, coneDegrees = 50, burnDps = 8, burnDuration = 3 },
	gatling = {
		code = 2,
		damage = 7,
		fireRate = 6,
		speed = 140,
		range = 55,
		radius = 0.4,
		damagePerRank = 0.15,
		fireRatePerRank = 0.10,
		targetsCrates = true,
	},
	rocket = {
		code = 3,
		damage = 30,
		splashDamage = 18,
		splashRadius = 8,
		fireRate = 0.8,
		launchSpeed = 35,
		speed = 90, -- top speed
		accel = 140,
		range = 60,
		radius = 0.7,
		damagePerRank = 0.20,
		spreadDegrees = 8,
		targetsCrates = false,
		knockback = 8,
	},
	-- New mounts (Phase 3b)
	railgun = {
		code = 5,
		damage = 45,
		fireRate = 0.6,
		speed = 220,
		range = 110,
		radius = 0.4,
		damagePerRank = 0.20,
		pierce = true, -- passes through robots, hitting each once
		targetsCrates = false,
	},
	-- The attachments of D110 start soft and grow 35-40% a rank. At full strength from rank 1,
	-- at Lv 2, they halved the life of a young Rookie and made the Bomber unbeatable.
	shock = {
		damage = 15, -- mostly one robot at a time: in a fight the jumps rarely find a second (D110)
		fireRate = 1.0,
		range = 42, -- past the distance gun robots fight at, or it never fires (D110)
		chainRange = 10,
		chains = 2, -- extra jumps; +1 at ranks 3 and 5
		chainFalloff = 0.6,
		damagePerRank = 0.35,
		targetsCrates = true,
	},
	-- Mortar (D110): lobs a shell over cover at where its target is heading. It lands
	-- airTime s later, on a warning circle.
	mortar = { damage = 38, fireRate = 0.5, range = 65, airTime = 1.1, splashRadius = 10, knockback = 8, damagePerRank = 0.35 },
	-- Fire Bomb (D110): lobbed the same way. It bursts and leaves a pool of fire for `life` s:
	-- every `tick` s, enemy robots in it take `fire` of the burst's damage.
	firebomb = { damage = 30, splashRadius = 7, fire = 0.3, tick = 0.5, life = 4, fireRate = 0.33, range = 32, airTime = 0.8, damagePerRank = 0.35 },
	-- Harpoon (D110): spears the nearest robot in plain sight and drags it `pull` studs
	-- towards you (heavy robots less), never past your hull. It waits while one is within minGap.
	harpoon = { damage = 15, fireRate = 0.25, range = 36, pull = 16, minGap = 5, damagePerRank = 0.35, fireRatePerRank = 0.15 },
	-- Minotaur Horns (the old Spike Ram): gore and toss robots you drive into.
	spikeram = {
		damage = 40, -- one real hit per toss (D110): the toss ends the contact, so quick small hits never landed
		fireRate = 0.65,
		reach = 3.5, -- studs beyond the hitbox, in front
		arcDegrees = 70, -- the horns' reach is this wide in front (35 each side)
		damagePerRank = 0.4,
		knockback = 18, -- a real toss (D72)
	},
	-- Bomber's net gun (D70, D84): no damage. A robot it hits is marked for markDuration s
	-- and drives at netSlow for netDuration s, then can't be slowed again for `immunity` s
	-- (it can still be marked). Bosses only slow to bossSlow.
	-- The net opens in flight (D72): radius grows from `radius` by openPerStud per stud flown, up to openRadius.
	netgun = { code = 6, damage = 0, fireRate = 0.9, speed = 70, range = 32, radius = 1.5, openRadius = 4.5, openPerStud = 0.3, netDuration = 1.6, netSlow = 0.55, immunity = 2, markDuration = 6, bossSlow = 0.8 },
	-- The Bomber core's Scrap Cannon (D84): a short burst of pellets, stronger on marked robots.
	scrapgun = { code = 8, damage = 7, fireRate = 1.6, speed = 120, range = 16, radius = 0.45, pellets = 3, spreadDegrees = 10, markedBonus = 0.5 },
	-- Melee mounts (D69)
	sidesaw = { damage = 15, fireRate = 4, reach = 2.5, damagePerRank = 0.4 }, -- grinds every robot touching you, any side: the blade stands on your back (D71)
	traps = {
		damage = 42,
		fireRate = 0.2, -- one trap every 5 s: dropped behind you while you drive (D88)...
		fireRatePerRank = 0.15,
		damagePerRank = 0.35,
		minSpeed = 4, -- studs/s: with nobody in front, standing still drops nothing
		throwRange = 26, -- ...or tossed at a robot this close in front (D110),
		airTime = 0.7, -- landing this much later, and it bites at once
		bossRest = 4, -- a boss that tore free can't be pinned again for this long, however many robots toss
		maxTraps = 3, -- the oldest goes when you drop a 4th
		radius = 4.5,
		armDelay = 0.5,
		life = 20,
		root = 1.0, -- seconds the robot that steps on it cannot drive
	},
	shieldgen = { passive = true, hp = 60, hpPerRank = 30, arcDegrees = 120, regenDelay = 4, regenPerSecond = 0.25 }, -- front shield, blocks direct hits; never fires
}
-- The Bomber's Fire Net (D111): the same net, and whoever it catches burns.
local firenet = table.clone(Config.Weapons.netgun) :: any
firenet.code, firenet.burnDps, firenet.burnDuration = 11, 20, 3
Config.Weapons.firenet = firenet
Config.RicochetCode = 4 -- a Blaster shot with Ricochet (orange), leaving the gun
Config.RicochetBounceCode = 9 -- the same shot after it bounces: starts where it hit, not at the gun
Config.Ricochet = { range = 20, damageFactor = 0.5 }

Config.Skills = {
	skl_dash = { distance = 20, duration = 0.2, cooldown = 6, cooldownPerRank = -1 },
	skl_shield = { duration = 1.5, durationPerRank = 0.5, cooldown = 12 },
	-- Flipper (D72): flips every robot in front into the air; they can't drive or attack
	-- for flipTime (+ per rank) and are thrown back, flipHeight studs up for flipAirTime s (D80).
	skl_flipper = { reach = 6, arcDegrees = 150, flipHeight = 12, flipAirTime = 1.0, flipTime = 1.2, flipTimePerRank = 0.3, knockback = 12, cooldown = 10, cooldownPerRank = -1 },
	-- Bomber's built-in skill (D70): only in big form. Splash damage with falloff.
	-- Detonate (D80): the blast fills the drawn attack ring (Stats.attackRange); damage at the
	-- ring's edge is `edge` of the centre damage.
	-- fuse (D83): seconds of glowing, beeping warning between pressing Space and the blast.
	-- If the Bomber dies during the fuse there is no blast. Damage comes from Pressure
	-- (Config.Bomber.blast, Stats.bombDamage, D84).
	skl_bomb = { cooldown = 2, edge = 0.5, damagePerRank = 0.5, knockback = 16, fuse = 0.8 }, -- a rank was +25% until D113: late in a life the Bomber lost to the cheaper Bombard
	-- Null Field (D68): a big bubble around you; enemy shots inside crawl (dodgeable)
	-- and enemy robots inside drive at half speed. Beams, flames and melee are not slowed.
	skl_nullfield = { radius = 18, radiusPerRank = 4, duration = 3, durationPerRank = 1, cooldown = 15, projectileSlow = 0.25, robotSlow = 0.5 },
	-- Anti-bullying wall (D35, D42): blocks every robot and bullet, from both sides.
	skl_earthwall = {
		cooldown = 14,
		duration = 3,
		durationPerRank = 1.5,
		hp = 250,
		hpPerRank = 100,
		width = 16,
		widthPerRank = 4,
		height = 8,
		heightPerRank = 2,
		thickness = 2,
		distance = 5, -- studs in front of the robot (times its scale)
	},
}

Config.MountSockets = { "MountLeft", "MountRight", "MountBack" }
-- Mounted guns only fire at targets within this arc in front of the hull (D82): the
-- same 180 degrees their swivels can turn (Presentation.swivelDegrees either side).
Config.MountArcDegrees = 180
Config.MountRankScale = 0.08 -- weapons grow 8% per rank (D36, D100: 15% made them bigger than the turret)
Config.MountSignatureScale = 1.12 -- and the highest-ranked one is this much bigger again

-- Coins (Phase 4a, D38, D73; more since D82). Map coins top up to mapMax, one every
-- mapEvery[1]-[2] s. One chest at a time (shoot it open) drops pieces[1]-[2]
-- coins worth `value` each, then the next appears respawn[1]-[2] s later.
Config.Coins = {
	code = 9, -- pickup kind code (after the pods)
	value = 5,
	mapMax = 6,
	mapEvery = { 20, 35 },
	zones = { "outer", "middle", "centre" },
	chest = { hp = 200, size = 5, radius = 3.2, pieces = { 5, 10 }, respawn = { 120, 180 }, zones = { "middle", "centre" } },
}

-- Bot fill (D96): while a server has a human, bots fill it to `target` robots. They
-- join one every joinEvery s, refill refillDelay s after a human leaves, and a bot
-- told to leave goes at its next death or warps out after leaveAfter s once it has
-- been calmFor s out of a fight. Brain: low/high are the values at the lowest and
-- highest skill roll; ranges are fractions of the robot's attack range.
Config.Bots = {
	target = 8,
	joinEvery = 2,
	leaveAfter = 60,
	calmFor = 5,
	refillDelay = 15,
	thinkEvery = 0.1,
	skill = { min = 0.3, max = 0.8 },
	aimError = { low = 12, high = 4 }, -- degrees either side
	reaction = { low = 0.6, high = 0.25 }, -- s on a new target before it fires
	fleeHp = 0.3,
	holdRange = 0.7, -- ranged robots keep this fraction of their range
	holdSlack = 4, -- studs either side of the hold distance before moving
	sightRange = 1.3, -- sees enemies within this fraction of its range...
	minSight = 50, -- ...but never less than this many studs (melee reach is short)
	maxOnOneHuman = 2,
	levelGap = 10, -- never starts a fight with a human more levels below than this
	targetHold = 2, -- s before it may switch to a nearer target
	cardThink = { min = 1, max = 3 },
	cardOwnedWeight = 3, -- cards that stack on the build are this much likelier
	probe = 8, -- studs ahead it checks for cover and lava
	lavaMargin = 2, -- studs it keeps between its centre and lava
	newGoal = 10, -- a goal that jumps more than this many studs is a new one: it forgets the way round
	orbSeek = 60, -- studs it will go for an XP orb while roaming
	strafeEvery = 3, -- s between strafe direction changes
	pushTime = 0.25, -- s a knockback push is spread over
	stuckEvery = 3, -- s between stuck checks while roaming...
	stuckMove = 2, -- ...moving less than this many studs picks a new wander point
	names = { "Rivet", "Sprocket", "Bolt-7", "Gizmo", "Torque", "Piston", "Cog", "Ratchet", "Servo", "Widget", "Flux", "Clank", "Dynamo", "Gearbox", "Spanner", "Volt" },
}

-- Bosses (Phase 4b, D39, D74). One at a time, every every[1]-[2] s while at least
-- minPlayers are in, after a `warning`. Everyone who hit it gets the same reward;
-- more scatters on the ground. Its hazard then runs for hazardDuration s.
-- HP and damage grow with the players' levels (D82): HazardTiming.bossHp, bossDamageMult.
Config.Bosses = {
	minPlayers = 2,
	every = { 420, 600 },
	warning = 20,
	despawnAfter = 240,
	hpBase = 4000,
	hpPerPlayer = 1500,
	hpPerLevel = 250,
	damagePerLevel = 0.01, -- +1% boss damage per average player level
	reward = { coins = 100, xp = 600, scatterCoins = 12, scatterOrbs = 10, scatterOrbValue = 30 },
	hazardDuration = 360,
	lootSpread = { 10, 32 }, -- studs from the boss: coins and orbs scatter this far (D83)
	-- Touching a boss (D83): robots are shoved out of it and take this much damage per
	-- contactEvery s (times the level multiplier), so nobody can drive through one.
	contactEvery = 0.5,
	contactPush = 14,
	chaseRange = 160, -- it hunts the nearest robot within this; otherwise walks towards the centre
	idleRange = 25, -- and waits there, this close to the middle
	list = {
		inferno = {
			name = "Inferno Giant",
			chassis = "scorcher",
			color = { 150, 58, 34 }, -- burnt orange
			scale = 3,
			speed = 9,
			hazard = "vents",
			-- A long cone of fire for 1 s that sets robots burning.
			-- windup (D83): red warning circles on the ground for this long before the fire.
			attack = { kind = "flame", every = 2.2, windup = 0.8, duration = 1, range = 34, coneDegrees = 70, damage = 36, burnDps = 12, burnDuration = 3 }, -- D82: harder
			contactDamage = 12,
		},
		forge = {
			name = "Forge Titan",
			chassis = "brawler",
			stacks = { var_hammer = 1 },
			color = { 120, 125, 135 },
			scale = 3.2,
			speed = 8,
			hazard = "hammers",
			-- A red warning circle, then the hammer lands on it.
			attack = { kind = "smash", every = 2.5, windup = 0.8, reach = 6, radius = 16, damage = 60, knockback = 20 }, -- radius 12 -> 16 (D80); harder (D82)
			contactDamage = 15,
		},
		grinder = {
			name = "Grinder",
			chassis = "brawler",
			mounts = { "wpn_sidesaw", "wpn_sidesaw" }, -- one saw each side; its drums are the front (bosses never fire mounts)
			color = { 196, 152, 40 }, -- worn industrial yellow
			scale = 2.8,
			speed = 10,
			hazard = "saws",
			-- Charges at a robot with its saws spinning, hurting everything it hits.
			-- A charge hits each robot every hitEvery s while it stays in the way (D83, was once).
			attack = { kind = "charge", every = 4, duration = 1.2, speedMult = 3.5, damage = 45, knockback = 18, hitEvery = 0.35 }, -- D82: harder
			contactDamage = 25, -- its saws grind whatever touches it
		},
	},
}

-- Maps (D79, D81, 09-environment-bible.md). Boss fights happen in the boss's own
-- arena; a win leaves its biome on the overworld for Bosses.hazardDuration s.
-- Timings: fade out, swap, fade in; victory window; revert warning before going home.
-- Colours are { r, g, b } (0-255) so Lune can load this file; Color3 is built where used.
local function rgb(r: number, g: number, b: number): { number }
	return { r, g, b }
end
local function hex(h: number): { number }
	return rgb(bit32.rshift(h, 16), bit32.band(bit32.rshift(h, 8), 255), bit32.band(h, 255))
end
Config.Maps = {
	fade = 0.5,
	victory = 6,
	revertWarning = 20,
	arenaFor = { forge = "arena_forge", inferno = "arena_inferno", grinder = "arena_grinder" },
	biomeFor = { forge = "forge_highlands", inferno = "inferno_fields", grinder = "grinder_scrapyard" },
	-- Lava (Q3): damage over time while inside, plus burning and a slow.
	lava = { dps = 30, burnDps = 8, burnDuration = 2, slow = 0.6 },
	-- Dying in a boss arena (Q2): keep your level, lose this share of the XP to your next level.
	arenaDeath = { respawn = 5, xpLoss = 0.25 },
	-- Arena health pads: a Health Pod reappears on each pad every `every` s.
	pads = { every = 30 },
	-- The colour each map fades through when you arrive (bible section 12).
	fadeColor = {
		grassland = hex(0x3C5A28), forge_highlands = hex(0x5A3010), inferno_fields = hex(0x5A1408),
		grinder_scrapyard = hex(0x4A3A10), arena_forge = hex(0x5A3010), arena_inferno = hex(0x5A1408), arena_grinder = hex(0x4A3A10),
	},
	-- The dust robots kick up on each map's floor (D102).
	dust = {
		grassland = hex(0xA8966E), forge_highlands = hex(0xB8AE9C), inferno_fields = hex(0x6A615C),
		grinder_scrapyard = hex(0x9C9184), arena_forge = hex(0x6E6660), arena_inferno = hex(0x5E5450), arena_grinder = hex(0x96918A),
	},
	-- Lighting per map (bible section 10). Grassland keeps its current values.
	lighting = {
		grassland = { clock = 14.5, brightness = 2.4, ambient = rgb(135, 140, 150), atmosphere = { density = 0.3, offset = 0.2, color = rgb(205, 200, 185), decay = rgb(110, 130, 160), glare = 0.15, haze = 1.4 }, cc = { brightness = 0.02, contrast = 0.06, saturation = 0.12, tint = hex(0xFFFFFF) }, bloom = { intensity = 0.5, size = 24, threshold = 1.6 }, sunRays = 0.06 },
		-- D82: brighter than the bible's first values. Gregory's Studio test found the Forge
		-- Foundry (midnight) and the dusk maps too dark to read; each map keeps its own
		-- colour of light, but every one is now afternoon-bright.
		-- D106: the sun sets at 18:00, so at 17:24-17:48 it never cleared the walls and every
		-- robot was lit flat. No map is later than 17:00 now; thicker haze keeps the dusk colours.
		forge_highlands = { clock = 16.2, brightness = 2.5, ambient = hex(0x9A9084), atmosphere = { density = 0.3, offset = 0.1, color = hex(0xC8B8A0), decay = hex(0x7A6A58), glare = 0.2, haze = 1.4 }, cc = { brightness = 0.02, contrast = 0.08, saturation = 0.05, tint = hex(0xFFF0DC) }, bloom = { intensity = 0.6, size = 24, threshold = 1.3 }, sunRays = 0.10 },
		inferno_fields = { clock = 17.0, brightness = 2.5, ambient = hex(0xA87A66), atmosphere = { density = 0.3, offset = 0.1, color = hex(0xB0704A), decay = hex(0x6A2A14), glare = 0.2, haze = 1.2 }, cc = { brightness = 0.05, contrast = 0.08, saturation = 0.15, tint = hex(0xFFE6D2) }, bloom = { intensity = 0.7, size = 26, threshold = 1.2 }, sunRays = 0.05 },
		grinder_scrapyard = { clock = 16.4, brightness = 2.2, ambient = hex(0x8E9094), atmosphere = { density = 0.3, offset = 0.1, color = hex(0x9A9080), decay = hex(0x4A4A50), glare = 0, haze = 1.7 }, cc = { brightness = 0.03, contrast = 0.1, saturation = -0.05, tint = hex(0xFFF4E6) }, bloom = { intensity = 0.6, size = 24, threshold = 1.2 }, sunRays = 0.04 },
		arena_forge = { clock = 15, brightness = 1.8, ambient = hex(0xA88060), atmosphere = { density = 0.32, offset = 0, color = hex(0x9A5A30), decay = hex(0x4A2410), glare = 0, haze = 1.2 }, cc = { brightness = 0.04, contrast = 0.1, saturation = 0.1, tint = hex(0xFFE2C4) }, bloom = { intensity = 0.8, size = 28, threshold = 1.1 }, sunRays = 0 },
		arena_inferno = { clock = 15.5, brightness = 2.4, ambient = hex(0xA0604A), atmosphere = { density = 0.34, offset = 0.05, color = hex(0xA04820), decay = hex(0x501808), glare = 0.3, haze = 2.2 }, cc = { brightness = 0.04, contrast = 0.1, saturation = 0.2, tint = hex(0xFFD8C0) }, bloom = { intensity = 0.9, size = 28, threshold = 1.1 }, sunRays = 0 },
		arena_grinder = { clock = 15.5, brightness = 2.0, ambient = hex(0x94969C), atmosphere = { density = 0.3, offset = 0, color = hex(0x8A8A80), decay = hex(0x404448), glare = 0, haze = 1.7 }, cc = { brightness = 0.03, contrast = 0.12, saturation = -0.05, tint = hex(0xFFF2DC) }, bloom = { intensity = 0.6, size = 24, threshold = 1.2 }, sunRays = 0 },
	},
}

-- Arena hazards a boss leaves behind (D39). Cycles repeat; each spot starts at its
-- own offset so they don't all fire together. Since D81 their positions come from
-- the map (MapLayouts vents, hammers, saws); ring, side and reach below are unused.
Config.Hazards = {
	vents = {
		name = "Flame Vents",
		-- glow = the red warning on the ground before the fire (1.5 s since D82)
		cycle = { { name = "idle", seconds = 2.5 }, { name = "glow", seconds = 1.5 }, { name = "flame", seconds = 2 } },
		radius = 4,
		dps = 20,
		ring = 100, -- 8 vents on this ring, between the walls
	},
	hammers = {
		name = "Edge Hammers",
		cycle = { { name = "raise", seconds = 4 }, { name = "shake", seconds = 1 }, { name = "slam", seconds = 0.6 } },
		radius = 7,
		damage = 40,
		knockback = 15,
		ring = 168, -- 8 hammers near the edge
	},
	saws = {
		name = "Floor Saws",
		radius = 2.5,
		speed = 18,
		damage = 25,
		hitEvery = 0.5,
		knockback = 8,
		-- 4 straight tracks across the middle ring: from (-reach, side) to (reach, side), turned 4 ways.
		side = 110,
		reach = 70,
	},
}

-- Bomber forms (D70): HP left after detonating (fraction of max, if higher), and the
-- HP fraction that rebuilds the bombs and makes it big again. The small form heals
-- smallRegenPerSecond of max HP per second (D80, D113), instead of the auto heal (D97).
-- D84 redesign (11-bomber-redesign.md):
--   pressure: fills from damage the big shell absorbs and robots it nets; drains after a lull.
--   blast: centre damage from min (0 Pressure) to max (100); marked robots take more and
--     are knocked down; bosses take bossFactor of it and are never knocked down.
--   plating: the big shell takes this much less splash damage.
--   husk: the empty shell left by the blast (blocks shots and robots) for `life` s.
--   reclaim: park the core on its husk for `hold` s to be big again (reset by damage).
--   boost: the core's Space, a short dash.
Config.Bomber = {
	hpAfter = 0.35,
	rebuildAt = 0.6,
	smallRegenPerSecond = 0.015, -- D113: hpAfter to rebuildAt in about 17 s (was 3%, D98)
	pressure = { perDamage = 1 / 3, perNet = 10, drain = 3, drainDelay = 5 },
	blast = { min = 150, max = 400, markedBonus = 0.3, knockdown = 0.6, bossFactor = 0.6 },
	plating = 0.15,
	husk = { hpFraction = 0.25, life = 25 },
	reclaim = { hold = 1.5, reach = 2.5 },
	boost = { distance = 14, cooldown = 5 },
	-- Bomber-only cards (D84)
	cards = { meshWiden = 0.25, valveDrain = 0.5, valveNet = 5, shapedRadius = 0.12, hotFuse = 0.55, markedExtra = 3, markedScrap = 0.25 },
}

-- Auto heal (D97, replaces D33's "health never regenerates"): a player's or bot's robot
-- heals once it has taken no damage for healDelay s. The small Bomber keeps its own heal (D80).
Config.Health = {
	healDelay = 4, -- seconds since the last hit that reached armor or health
	healPerSecond = 0.01, -- fraction of max HP
}

-- Armor comes only from the Armor Plating card (and built-in chassis armor).
Config.Armor = {
	firstStack = 30,
	perStack = 20,
	deflectBase = 0.10,
	deflectPerStack = 0.05,
	deflectCap = 0.30,
	regenDelay = 4.5, -- seconds without taking damage (D80)
	regenDelayByChassis = { brawler = 8 }, -- D83: the Brawler must stay out of the fight longer
	regenPerSecond = 0.10, -- fraction of max armor (D80)
	tempDeflect = 0.10, -- deflect chance of Armor Pod armor without plating
}

-- Booster pods on the map (D34, D41). count = how many exist at once.
Config.Pods = {
	health = { code = 5, zones = { "outer", "middle" }, count = 10, every = 6, heal = 0.15 },
	regen = { code = 6, zones = { "middle" }, count = 2, every = 45, heal = 0.30, duration = 8 },
	armor = { code = 7, zones = { "centre" }, count = 1, every = 60, tempArmor = 50, duration = 20 },
	-- Flat +60 max HP for 30 s: a big boost at Lv 0 (100 HP), a small one at Lv 100 (300 HP).
	fortify = { code = 8, zones = { "middle", "centre" }, count = 2, every = 40, bonusHp = 60, duration = 30 },
}

-- Automatic growth on every level (D26): heavier and harder-hitting, but slower.
Config.LevelGrowth = {
	hpPerLevel = 0.02, -- x3 max HP at Lv 100
	damagePerLevel = 0.004, -- +40% damage at Lv 100
	speedPerLevel = -0.0025, -- -15% speed from Lv 60 on
	speedFloor = 0.85, -- 0.75 until D113: above Lv 60 a slow Brawler or Scorcher was shot before it arrived
	scalePerLevel = 0.004, -- +40% size at Lv 100 (a bigger target)
}

-- What one stack of each stat upgrade adds.
Config.StatPerStack = {
	stat_damage = 0.10,
	stat_firerate = 0.10,
	stat_hp = 15,
	stat_speed = 0.05,
	stat_range = 0.08,
	stat_range_shotspeed = 0.04,
	stat_cone = 0.16, -- Wider Flames: 8 degrees a card on the flamethrower (D71), 3 on the Plasma Torch
	stat_overdrive = 0.4, -- Overdrive (D110, D113): on top of the Damage cards, like Extra Barrel for guns
	stat_pickup = 0.25,
	fb_reinforce_hp = 5,
	fb_reinforce_damage = 0.02,
	fb_cache_fraction = 0.30,
}

-- XP sources
Config.Orbs = {
	small = { value = 2, size = 1.0, heal = 1 },
	medium = { value = 8, size = 1.5, heal = 3 },
	core = { value = 30, size = 2.0, heal = 8 }, -- purple, so it never reads as a gold coin
	death = { value = 0, size = 1.6, heal = 10 }, -- value set at spill time
}
Config.OrbTargets = {
	outer = { small = 170 },
	middle = { small = 130, medium = 48 },
	centre = { small = 40, medium = 50, core = 16 }, -- bigger plaza, richer centre
}
Config.OrbRefillPerSecond = 2 -- per zone
Config.OrbCellSize = 20
Config.PickupRadius = 6
Config.PickupInterval = 0.1

Config.Crates = {
	small = {
		hp = 40,
		size = 4,
		radius = 2.6,
		count = 19,
		zones = { "outer", "middle" },
		respawn = 20,
		drops = { small = 4, medium = 1 },
	},
	large = {
		hp = 250,
		size = 7,
		radius = 4.2,
		count = 5,
		zones = { "centre" },
		respawn = 45,
		drops = { core = 2, medium = 4 },
	},
}

Config.Death = {
	SpillFraction = 0.4,
	KillShare = 0.25,
	KillMinimum = 20,
	DeathOrbDespawn = 60,
	ComebackMultiplier = 2.5,
	ComebackTargetFraction = 0.5,
}

-- Level-band colours for the "Lv N" tag (RGB 0-255).
Config.LevelBands = {
	{ min = 0, color = { 170, 170, 170 } },
	{ min = 20, color = { 90, 200, 110 } },
	{ min = 40, color = { 80, 150, 255 } },
	{ min = 60, color = { 180, 100, 255 } },
	{ min = 80, color = { 255, 140, 60 } },
	{ min = 100, color = { 255, 200, 60 } },
}

Config.RarityColors = {
	Common = { 200, 200, 200 },
	Rare = { 70, 150, 255 },
	Epic = { 190, 90, 255 },
	Fallback = { 120, 200, 140 },
}

-- Remote budgets: tokens per second (burst = 2x).
Config.RateLimits = {
	AimUpdate = 30,
	SetFiring = 10,
	UseSkill = 5,
	PickUpgrade = 10,
	ClientReady = 1,
	BuyRobot = 2,
	EquipRobot = 2,
}

Config.AntiCheat = {
	Interval = 0.2,
	Tolerance = 1.5,
	Slack = 2,
	DashWindow = 0.6,
	PushWindow = 0.8, -- s after a knockback in which Guard allows for it
}

Config.TrayCollapseAfter = 10

-- Debug commands run in Studio for everyone, and in live servers for these UserIds only.
Config.DebugUserIds = {} :: { number }

return Config
