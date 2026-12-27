-- Builds a robot's visible body from primitives, on each client (D101). The server sends
-- only the robot's Look; Robots.luau calls dress whenever it changes. Everything here hangs
-- off the invisible HumanoidRootPart in a cosmetic "Body" folder.
--
-- Art direction (D78, D100, vault 07-robot-art-bible.md): every robot has its own body,
-- locomotion and silhouette, so five black silhouettes still read at a glance.
--   Rookie   compact scout buggy on 4 knobbly wheels, a round sensor dome, one long blaster, a whip antenna
--   Bombard  low hull between two exposed tracks, a box launcher tilted up, a recoil spade behind
--   Scorcher hot-rod wedge rising to the back, big rear slicks, twin raked exhaust stacks, a flared nozzle
--   Bomber   a round naval-mine body with detonator horns between two giant wheels; after it
--            blows, a small smooth ball with a burning fuse and a whip aerial
--   Brawler  wide flat slab with sloped armour, a front plow and a toothed saw disc
-- Shared language: a cyan sensor visor on every robot, gunmetal frames, brushed steel
-- moving parts, hazard yellow on dangerous edges, Neon only for lights, sensors and heat.
-- Bosses wear the same frames with their own trade built on, and red eyes instead of cyan.
-- Values run dark at the ground, paint in the middle, lightest on the turret, so the eye
-- lands on the weapon first.
--
-- What else the body shows:
--   level band   Lv 20 side stripes, 40 light bar, 60 armoured deck, 80 crest fin, 100 gold trim
--   upgrades     barrels per Extra Barrel (spaced like the bullets), barrel thickness per Damage
--                stack, plates for armor, a battery for HP, bigger wheels and a wing for speed,
--                an antenna and dish for pickup, glowing heat vents for Fire Rate and Overdrive
--   mounts       on swivels that turn with the aim; each grows a little per rank
--
-- tests/RobotShape.spec.luau measures every build: nothing floats, flickers or is buried,
-- wheels touch the ground, and weapons end where they hit. Run the tests after any change.
--
-- Joints that move: everything hangs off the Carriage, which RobotDrive glides between the
-- server's updates; on it sit Lean (the body on its suspension), Wheel, TrackRun, Spade and
-- Whip. Robots.luau turns the Turret, Gun (recoil; attributes Slide, Climb, Settle, Rock), Swivel
-- (mount yaw), GatlingSpin, Saw, Drum, Swing, SideSaw, SmashHub and FlipperHub, and drives
-- GuardShield, Nozzle (the flame emitters) and any part with a Blink (Hz) or HeatGlow.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Stats = require(Shared.Stats)
local Upgrades = require(Shared.Upgrades)

local RobotBuilder = {}

local R = Config.Robot
local P = Config.Presentation
local M = Enum.Material
local SHAPE = Enum.PartType

-- Materials (D77): painted metal panels, gunmetal frames, brushed steel, rubber, brass.
local DARK = Color3.fromRGB(52, 54, 58) -- gunmetal
local STEEL = Color3.fromRGB(128, 131, 136) -- brushed steel
local BRIGHT = Color3.fromRGB(205, 210, 215) -- ground cutting edges
local RUBBER = Color3.fromRGB(30, 30, 32)
local TREAD = Color3.fromRGB(62, 62, 66) -- lugs and cleats, light enough to see them roll by
local BRASS = Color3.fromRGB(176, 140, 64)
local HAZARD = Color3.fromRGB(206, 162, 42) -- warning-stripe yellow
local WOOD = Color3.fromRGB(110, 75, 45)
local ROPE = Color3.fromRGB(150, 120, 80)
local FUEL = Color3.fromRGB(176, 42, 30) -- fuel tanks and rocket noses
local ROCKET = Color3.fromRGB(205, 205, 196)
local EMBER = Color3.fromRGB(90, 40, 30)
local SENSOR = Color3.fromRGB(63, 212, 255) -- every robot's eyes (D78)
local LAMP = Color3.fromRGB(255, 238, 200)
local TAIL = Color3.fromRGB(190, 28, 24)
local AMBER = Color3.fromRGB(255, 170, 40)
local LAVA = Color3.fromRGB(255, 104, 28)
local PLASMA = Color3.fromRGB(110, 190, 255)
local GROUND = -R.BodyLift -- the floor, below the root centre (unscaled)

-- Cylinders run along X; these turn the axis forward (Z) or up (Y).
local AXIS_Z = CFrame.Angles(0, math.rad(90), 0)
local AXIS_Y = CFrame.Angles(0, 0, math.rad(90))

local function shade(c: Color3, k: number): Color3
	return c:Lerp(Color3.new(0, 0, 0), k)
end

local function lighten(c: Color3, k: number): Color3
	return c:Lerp(Color3.new(1, 1, 1), k)
end

-- Part helpers ------------------------------------------------------------------

local SHADOW_SIZE = 1.1 -- a part casts a shadow only when two of its sides are at least this long

local function makePart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or M.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	-- The middle-sized side decides: rods and trim don't earn a shadow, panels do.
	local middle = size.X + size.Y + size.Z - math.max(size.X, size.Y, size.Z) - math.min(size.X, size.Y, size.Z)
	p.CastShadow = middle >= SHADOW_SIZE and p.Material ~= M.Neon
	p.Parent = parent
	return p
end

local function weldTo(anchor: BasePart, p: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = anchor
	w.Part1 = p
	w.Parent = p
end

-- s = visual scale; lift raises everything on the carriage so the bigger body still stands
-- on the ground (the physical root never resizes). root is the carriage, which wheels and
-- tracks hang off; hull is the frame on it that leans, which the body hangs off.
type Ctx = { folder: Folder, s: number, lift: number, root: BasePart, hull: BasePart, eyes: Color3 }

-- Offsets and sizes are in unscaled studs.
local function attach(ctx: Ctx, anchor: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local s = ctx.s
	local lift = if anchor == ctx.root then ctx.lift else 0
	local scaled = CFrame.new(offset.Position * s + Vector3.new(0, lift, 0)) * offset.Rotation
	local p = makePart(ctx.folder, name, size * s, anchor.CFrame * scaled, color, material or M.Metal)
	if shape then
		p.Shape = shape
	end
	weldTo(anchor, p)
	return p
end

-- Round stock: `rod` lies along the robot (Z), `post` stands up (Y), `bar` lies across (X).
local function rod(ctx: Ctx, anchor: BasePart, name: string, length: number, d: number, at: Vector3, color: Color3, material: Enum.Material?): Part
	return attach(ctx, anchor, name, Vector3.new(length, d, d), CFrame.new(at) * AXIS_Z, color, material, SHAPE.Cylinder)
end

local function post(ctx: Ctx, anchor: BasePart, name: string, height: number, d: number, at: Vector3, color: Color3, material: Enum.Material?): Part
	return attach(ctx, anchor, name, Vector3.new(height, d, d), CFrame.new(at) * AXIS_Y, color, material, SHAPE.Cylinder)
end

local function bar(ctx: Ctx, anchor: BasePart, name: string, length: number, d: number, at: Vector3, color: Color3, material: Enum.Material?): Part
	return attach(ctx, anchor, name, Vector3.new(length, d, d), CFrame.new(at), color, material, SHAPE.Cylinder)
end

local function ball(ctx: Ctx, anchor: BasePart, name: string, d: number, at: Vector3, color: Color3, material: Enum.Material?): Part
	return attach(ctx, anchor, name, Vector3.new(d, d, d), CFrame.new(at), color, material, SHAPE.Ball)
end

-- Parts your own camera looks through in third-person (D72): clients fade them
-- for the robot's owner only, so a big hammer or saw never blocks the view.
local function fade(p: Instance)
	p:SetAttribute("ViewFade", true)
end

local function tier(stacks: number, first: number, second: number): number
	if stacks >= second then
		return 2
	elseif stacks >= first then
		return 1
	end
	return 0
end

-- A part on a Motor6D, so clients can move it locally (turret, gun, swivels, saw).
-- `rotation` tilts its resting pose (the Bombard's launcher points up).
local function motorPart(ctx: Ctx, anchor: BasePart, name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material, shape: Enum.PartType?, rotation: CFrame?): (Part, Motor6D)
	local s = ctx.s
	local lift = if anchor == ctx.root then ctx.lift else 0
	local c0 = CFrame.new(offset * s + Vector3.new(0, lift, 0)) * (rotation or CFrame.identity)
	local p = makePart(ctx.folder, name, size * s, anchor.CFrame * c0, color, material)
	if shape then
		p.Shape = shape
	end
	local motor = Instance.new("Motor6D")
	motor.Name = name .. "Motor"
	motor.Part0 = anchor
	motor.Part1 = p
	motor.C0 = c0
	motor.Parent = p
	return p, motor
end

-- An invisible frame other parts hang off (body lean, turret yaw, gun recoil).
local function frame(ctx: Ctx, anchor: BasePart, name: string, offset: Vector3, rotation: CFrame?): Part
	local p = motorPart(ctx, anchor, name, Vector3.new(0.3, 0.3, 0.3), offset, DARK, M.SmoothPlastic, nil, rotation)
	p.Transparency = 1
	p.CastShadow = false
	return p
end

-- A tyre on a steel rim, standing on the ground, that clients roll. Each tread bar crosses
-- the whole tyre, so `bars` of them make twice as many lugs: that is what shows the spin.
local function wheel(ctx: Ctx, x: number, z: number, d: number, width: number, bars: number, steers: boolean?): Part
	local tyre = motorPart(ctx, ctx.root, "Wheel", Vector3.new(width, d - 0.12, d - 0.12), Vector3.new(x, GROUND + d / 2, z), RUBBER, M.SmoothPlastic, SHAPE.Cylinder)
	tyre:SetAttribute("Lugs", bars * 2)
	tyre:SetAttribute("Steer", steers == true)
	for i = 1, bars do
		attach(ctx, tyre, "Lug", Vector3.new(width - 0.08, d, d * 0.16), CFrame.Angles(i * math.pi / bars, 0, 0), TREAD, M.SmoothPlastic)
	end
	attach(ctx, tyre, "Rim", Vector3.new(width + 0.08, d * 0.52, d * 0.52), CFrame.identity, STEEL, M.Metal, SHAPE.Cylinder)
	return tyre
end

-- A thin aerial hinged at its foot, so it whips about as the robot moves. Returns the
-- hinge, for a tip `height` above it.
local function whip(ctx: Ctx, foot: Vector3, height: number, d: number, tilt: number): Part
	local hinge = frame(ctx, ctx.hull, "Whip", foot, CFrame.Angles(math.rad(tilt), 0, 0))
	post(ctx, hinge, "Aerial", height, d, Vector3.new(0, height / 2, 0), STEEL)
	return hinge
end

-- A pair of round headlights set into a nose that slopes by `slope` radians.
local function headlights(ctx: Ctx, x: number, y: number, z: number, slope: number, d: number)
	for _, side in { -1, 1 } do
		local face = CFrame.new(side * x, y, z) * CFrame.Angles(-slope, 0, 0)
		attach(ctx, ctx.hull, "LampRing", Vector3.new(0.16, d + 0.16, d + 0.16), face * AXIS_Y, DARK, nil, SHAPE.Cylinder)
		attach(ctx, ctx.hull, "Headlight", Vector3.new(0.24, d, d), face * AXIS_Y, LAMP, M.Neon, SHAPE.Cylinder)
	end
end

local function tailLights(ctx: Ctx, x: number, y: number, z: number)
	for _, side in { -1, 1 } do
		attach(ctx, ctx.hull, "TailLight", Vector3.new(0.4, 0.22, 0.14), CFrame.new(side * x, y, z), TAIL, M.Neon)
	end
end

-- Melee visuals match the real hit area (D71) --------------------------------------

-- Studs of weapon reach (beyond the hitbox) in unscaled body units: the body is
-- drawn at visualScale x bodySize, the hitbox is HitboxRadius x the same.
local function reachU(build, studs: number): number
	local rangeMult = 1 + (build.stacks.stat_range or 0) * Config.StatPerStack.stat_range
	return studs * rangeMult / Stats.bodySize(build)
end

-- An overhead hammer on a yoke on the turret, built in its impact pose: the head on
-- the ground `impactZ` in front. Clients hold it upright in front at rest, lift it
-- and slam it to 0 on every smash, counted by the model attribute `counter` (D80).
-- A real sledge head is about 3.2 times as long as its face is wide.
local function buildSmashHammer(ctx: Ctx, turret: BasePart, turretY: number, hubName: string, counter: string, pivot: Vector3, impactZ: number, headWidth: number, thick: number, hot: boolean)
	local hub = motorPart(ctx, turret, hubName, Vector3.new(1.5, 0.7, 0.7), pivot, STEEL, M.Metal, SHAPE.Cylinder)
	hub:SetAttribute("SmashCounter", counter)
	fade(hub)
	for _, x in { -0.62, 0.62 } do
		attach(ctx, turret, "HammerYoke", Vector3.new(0.3, 1.1, 1.0), CFrame.new(pivot + Vector3.new(x, -0.4, 0.2)), DARK, M.Metal)
	end
	local head = Vector3.new(0, GROUND - turretY + thick * 0.55, impactZ) - pivot
	local along = CFrame.lookAt(head, head * 2)
	fade(attach(ctx, hub, hubName .. "Haft", Vector3.new(head.Magnitude, 0.42, 0.42), CFrame.lookAt(head / 2, head) * AXIS_Z, WOOD, M.Wood, SHAPE.Cylinder))
	fade(attach(ctx, hub, hubName .. "Collar", Vector3.new(0.9, thick * 0.8, thick * 1.2), along, STEEL, M.Metal))
	fade(attach(ctx, hub, hubName .. "Head", Vector3.new(headWidth, thick, thick), along, DARK, M.Metal, SHAPE.Cylinder))
	for _, x in { -1, 1 } do
		fade(attach(ctx, hub, hubName .. "Face", Vector3.new(0.35, thick * 1.1, thick * 1.1), along * CFrame.new(x * (headWidth / 2 - 0.1), 0, 0), if hot then LAVA else BRIGHT, if hot then M.Neon else M.Metal, SHAPE.Cylinder))
	end
end

-- Bodies (D78, D100) ----------------------------------------------------------------
-- Each builds its hull on ctx.hull and its running gear on ctx.root, and returns the hard
-- points everything else bolts to. A plate is a size and the middle of where it sits.

type Plate = { size: Vector3, at: Vector3 }
type Body = {
	turretY: number,
	front: number, -- the hull's ends
	back: number,
	stripe: Plate, -- Lv 20: one side's trim stripe (mirrored)
	deck: Plate, -- Lv 60: the armoured deck
	trim: Plate, -- Lv 100: one side's gold edge (mirrored)
	side: Plate, -- Armor Plating: one side's plate (mirrored)
	nose: Plate, -- Armor Plating: the front plate
	bustle: Plate, -- Armor Plating: a plate on the back of the turret (turret space)
	bar: Vector3, -- Lv 40: the light bar's foot
	mast: Vector3, -- pickup aerial's foot
	wing: Vector3, -- speed wing's foot
	tail: Vector3, -- the battery's middle
	hinge: Vector3, -- the Flipper's hinge
	sockets: { [string]: Vector3 }, -- where a mount's pedestal stands
}

-- Rookie: the baseline. A narrow painted tub with a sloped nose slung between four knobbly
-- wheels on bare axles, an engine at the back and one thin whip antenna with a blinking tip.
local function rookieBody(ctx: Ctx, paint: Color3, trim: Color3, speedTier: number, barrels: number): Body
	local hull = ctx.hull
	-- Side mounts stand clear of the outermost blaster barrel, on longer pods.
	local out = math.max(1.8, (barrels - 1) / 2 * Config.Barrels.gap + 0.6)
	attach(ctx, hull, "Skirt", Vector3.new(2.5, 0.5, 4.2), CFrame.new(0, -1.32, 0.05), DARK, M.DiamondPlate)
	attach(ctx, hull, "Chassis", Vector3.new(2.9, 0.8, 2.9), CFrame.new(0, -0.7, 0.45), paint)
	attach(ctx, hull, "Glacis", Vector3.new(2.9, 0.8, 1.6), CFrame.new(0, -0.7, -1.8), paint, nil, SHAPE.Wedge)
	attach(ctx, hull, "Deck", Vector3.new(2.3, 0.3, 2.3), CFrame.new(0, -0.2, 0.2), lighten(paint, 0.12))
	bar(ctx, hull, "Bumper", 2.5, 0.34, Vector3.new(0, -1.1, -2.6), STEEL)
	for _, x in { -1, 1 } do
		attach(ctx, hull, "SidePod", Vector3.new(out - 1.1, 0.5, 1.0), CFrame.new(x * (out / 2 + 0.85), -0.95, 0), shade(paint, 0.25))
		-- Racing stripes down the nose, either side of the barrel.
		attach(ctx, hull, "RaceStripe", Vector3.new(0.34, 0.05, 1.7), CFrame.new(x * 0.62, -0.68, -1.8) * CFrame.Angles(-math.atan(0.5), 0, 0), trim)
	end
	-- The engine: a dark block with steel cooling fins and a tail pipe.
	attach(ctx, hull, "Engine", Vector3.new(1.9, 0.6, 1.0), CFrame.new(0, -0.05, 1.5), DARK)
	for i = 0, 2 do
		attach(ctx, hull, "EngineFin", Vector3.new(1.6, 0.16, 0.12), CFrame.new(0, 0.28, 1.2 + i * 0.3), STEEL)
	end
	rod(ctx, hull, "Exhaust", 0.8, 0.32, Vector3.new(0.85, -0.7, 2.1), shade(STEEL, 0.4))
	local d = if speedTier >= 1 then 2.15 else 1.9
	for _, z in { -1.6, 1.6 } do
		bar(ctx, hull, "Axle", 3.5, 0.3, Vector3.new(0, GROUND + d / 2, z), shade(STEEL, 0.3))
		for _, x in { -2.05, 2.05 } do
			wheel(ctx, x, z, d, 0.8, 2, z < 0)
		end
	end
	headlights(ctx, 1.12, -0.83, -2.05, math.atan(0.5), 0.34)
	tailLights(ctx, 1.1, -0.55, 1.92)
	ball(ctx, whip(ctx, Vector3.new(-1.2, -0.35, 1.55), 3.2, 0.1, 0), "AerialTip", 0.32, Vector3.new(0, 3.25, 0), TAIL, M.Neon):SetAttribute("Blink", 1.2)
	return {
		turretY = -0.05,
		front = -2.7,
		back = 1.95,
		stripe = { size = Vector3.new(0.06, 0.2, 2.6), at = Vector3.new(1.46, -0.45, 0.45) },
		deck = { size = Vector3.new(2.6, 0.16, 1.3), at = Vector3.new(0, -0.27, -0.45) },
		trim = { size = Vector3.new(0.14, 0.14, 3.0), at = Vector3.new(1.42, -0.27, 0.45) },
		side = { size = Vector3.new(1.35, 0.16, 4.7), at = Vector3.new(1.8, 0.02, 0) },
		nose = { size = Vector3.new(2.36, 0.75, 0.25), at = Vector3.new(0, -0.72, -2.5) },
		bustle = { size = Vector3.new(1.7, 0.6, 0.45), at = Vector3.new(0, 0.3, 1.2) },
		bar = Vector3.new(0, 0.25, 1.85),
		mast = Vector3.new(1.2, -0.3, 1.55),
		wing = Vector3.new(0, -0.3, 1.75),
		tail = Vector3.new(0, -0.75, 2.25),
		hinge = Vector3.new(0, -1.15, -2.7),
		sockets = { MountLeft = Vector3.new(-out, -0.72, 0), MountRight = Vector3.new(out, -0.72, 0), MountBack = Vector3.new(0, 0.33, 1.5) },
	}
end

-- Bombard: a low hull slung between two exposed tracks. The cleats along the top and round
-- both ends roll as it drives. Two spare rockets ride on the rear deck, and a hazard-striped
-- recoil spade digs in behind it whenever it stands still.
local function bombardBody(ctx: Ctx, paint: Color3): Body
	local root, hull = ctx.root, ctx.hull
	attach(ctx, hull, "Chassis", Vector3.new(3.0, 1.15, 4.1), CFrame.new(0, -1.1, 0.15), paint)
	attach(ctx, hull, "Glacis", Vector3.new(3.0, 0.8, 1.1), CFrame.new(0, -0.925, -2.45), paint, nil, SHAPE.Wedge)
	attach(ctx, hull, "Deck", Vector3.new(2.5, 0.2, 3.0), CFrame.new(0, -0.44, -0.2), lighten(paint, 0.12))
	-- Tracks: a belt with rounded ends. A belt is about a sixth of a real tank's width.
	local h, half = 1.2, 2.0
	for _, x in { -1.98, 1.98 } do
		attach(ctx, root, "Track", Vector3.new(0.86, h - 0.12, half * 2), CFrame.new(x, GROUND + h / 2, 0), RUBBER, M.SmoothPlastic)
		for _, z in { -half, half } do
			wheel(ctx, x, z, h, 0.86, 2)
		end
		for _, z in { -0.95, 0, 0.95 } do
			bar(ctx, root, "RoadWheel", 0.96, 0.72, Vector3.new(x, GROUND + 0.44, z), STEEL)
		end
		-- The top run: cleats on one frame that clients slide by up to a cleat and repeat.
		local gap = half * 2 / 5
		local run = frame(ctx, root, "TrackRun", Vector3.new(x, GROUND + h - 0.09, 0))
		run:SetAttribute("CleatGap", gap * ctx.s)
		for i = -2, 2 do
			attach(ctx, run, "Cleat", Vector3.new(0.78, 0.18, 0.2), CFrame.new(0, 0, i * gap), TREAD, M.SmoothPlastic)
		end
		-- A mudguard over the front of each track, where a mount can stand.
		attach(ctx, hull, "TrackGuard", Vector3.new(1.0, 0.14, 1.5), CFrame.new(x * 0.98, GROUND + h + 0.16, -1.35), shade(paint, 0.2))
	end
	for _, x in { -0.7, 0.7 } do
		rod(ctx, hull, "SpareRocket", 1.5, 0.46, Vector3.new(x, -0.32, 1.75), ROCKET)
		ball(ctx, hull, "SpareNose", 0.44, Vector3.new(x, -0.32, 1.0), FUEL)
	end
	headlights(ctx, 1.05, -0.9, -2.42, math.atan(0.8 / 1.1), 0.36)
	tailLights(ctx, 1.2, -0.75, 2.21)
	-- The recoil spade, drawn planted; clients lift it while the robot drives.
	local spade = motorPart(ctx, hull, "Spade", Vector3.new(2.2, 0.3, 0.3), Vector3.new(0, -1.45, 2.25), DARK, M.Metal, SHAPE.Cylinder)
	for _, x in { -0.8, 0.8 } do
		attach(ctx, spade, "SpadeArm", Vector3.new(0.24, 0.24, 1.15), CFrame.lookAt(Vector3.new(x, -0.2, 0.5), Vector3.new(x, -0.4, 1.0)), STEEL)
	end
	attach(ctx, spade, "SpadeBlade", Vector3.new(2.6, 0.6, 0.2), CFrame.new(0, -0.44, 1.05) * CFrame.Angles(math.rad(20), 0, 0), HAZARD, M.DiamondPlate)
	return {
		turretY = -0.34,
		front = -3.0,
		back = 2.2,
		stripe = { size = Vector3.new(0.4, 0.05, 3.9), at = Vector3.new(1.28, -0.515, 0.15) },
		deck = { size = Vector3.new(2.9, 0.16, 1.7), at = Vector3.new(0, -0.32, -0.95) },
		trim = { size = Vector3.new(0.14, 0.14, 3.96), at = Vector3.new(1.48, -0.5, 0.15) },
		side = { size = Vector3.new(0.14, 0.62, 3.2), at = Vector3.new(2.5, -1.3, 0) },
		nose = { size = Vector3.new(2.56, 0.65, 0.25), at = Vector3.new(0, -1.05, -2.85) },
		bustle = { size = Vector3.new(1.4, 0.55, 0.4), at = Vector3.new(0, 0.28, 1.35) },
		bar = Vector3.new(0, -0.52, 2.05),
		mast = Vector3.new(1.3, -0.52, 2.0),
		wing = Vector3.new(0, -0.52, 2.0),
		tail = Vector3.new(0, -0.95, 2.45),
		hinge = Vector3.new(0, -1.35, -2.95),
		sockets = { MountLeft = Vector3.new(-1.95, -0.78, -1.35), MountRight = Vector3.new(1.95, -0.78, -1.35), MountBack = Vector3.new(0, -0.52, 1.7) },
	}
end

-- Scorcher: a hot-rod. A long wedge nose on small front wheels, fat slicks behind, an open
-- engine with two raked exhaust stacks whose tips glow.
local function scorcherBody(ctx: Ctx, paint: Color3, trim: Color3, speedTier: number): Body
	local hull = ctx.hull
	attach(ctx, hull, "Skirt", Vector3.new(1.9, 0.4, 4.7), CFrame.new(0, -1.45, 0), DARK, M.DiamondPlate)
	attach(ctx, hull, "Chassis", Vector3.new(2.3, 1.2, 3.6), CFrame.new(0, -0.75, -0.9), paint, nil, SHAPE.Wedge)
	attach(ctx, hull, "RearBody", Vector3.new(2.3, 1.2, 1.4), CFrame.new(0, -0.75, 1.6), paint)
	for _, x in { -1, 1 } do
		attach(ctx, hull, "RaceStripe", Vector3.new(0.3, 0.05, 2.0), CFrame.new(x * 0.62, -0.95, -1.55) * CFrame.Angles(-math.atan(1.2 / 3.6), 0, 0), trim)
		attach(ctx, hull, "SidePod", Vector3.new(0.75, 0.55, 1.15), CFrame.new(x * 1.45, -1.1, -0.65), shade(paint, 0.25))
		-- Exhaust stacks, raked back and out, with tips that glow as the gun heats up.
		local lean = CFrame.new(x * 0.62, 0.35, 1.75) * CFrame.Angles(math.rad(14), 0, math.rad(-8 * x))
		attach(ctx, hull, "Stack", Vector3.new(2.0, 0.42, 0.42), lean * CFrame.new(0, 0.9, 0) * AXIS_Y, shade(STEEL, 0.4), nil, SHAPE.Cylinder)
		attach(ctx, hull, "StackTip", Vector3.new(0.3, 0.54, 0.54), lean * CFrame.new(0, 1.85, 0) * AXIS_Y, EMBER, M.Neon, SHAPE.Cylinder):SetAttribute("HeatGlow", true)
	end
	-- The engine sits in the open: a dark block, two steel rocker covers and a scoop.
	attach(ctx, hull, "Engine", Vector3.new(1.7, 0.7, 1.35), CFrame.new(0, 0.1, 1.5), DARK)
	for _, x in { -0.52, 0.52 } do
		attach(ctx, hull, "RockerCover", Vector3.new(0.42, 0.3, 1.2), CFrame.new(x, 0.5, 1.45) * CFrame.Angles(0, 0, math.rad(if x > 0 then -20 else 20)), STEEL)
	end
	local rear = if speedTier >= 1 then 2.75 else 2.45
	for _, x in { -1, 1 } do
		wheel(ctx, x * 1.9, 1.3, rear, 1.0, 3)
		wheel(ctx, x * 1.6, -1.95, 1.3, 0.6, 2, true)
	end
	bar(ctx, hull, "Axle", 3.2, 0.34, Vector3.new(0, GROUND + rear / 2, 1.3), shade(STEEL, 0.3))
	bar(ctx, hull, "Axle", 2.9, 0.26, Vector3.new(0, GROUND + 0.65, -1.95), shade(STEEL, 0.3))
	headlights(ctx, 0.8, -1.17, -2.22, math.atan(1.2 / 3.6), 0.34)
	tailLights(ctx, 0.85, -0.5, 2.31)
	return {
		turretY = -0.25,
		front = -2.7,
		back = 2.3,
		stripe = { size = Vector3.new(0.06, 0.22, 1.3), at = Vector3.new(1.16, -0.4, 1.6) },
		deck = { size = Vector3.new(2.5, 0.2, 0.76), at = Vector3.new(0, -0.17, 1.96) },
		trim = { size = Vector3.new(0.14, 0.14, 1.3), at = Vector3.new(1.12, -0.13, 1.58) },
		side = { size = Vector3.new(0.2, 0.75, 1.5), at = Vector3.new(1.9, -0.95, -0.65) },
		nose = { size = Vector3.new(2.1, 0.6, 0.25), at = Vector3.new(0, -1.15, -2.55) },
		bustle = { size = Vector3.new(1.3, 0.5, 0.35), at = Vector3.new(0, 0.2, 0.94) },
		bar = Vector3.new(0, 0.45, 2.1),
		mast = Vector3.new(0.95, -0.15, 2.1),
		wing = Vector3.new(0, -0.15, 2.15),
		tail = Vector3.new(0, -0.85, 2.55),
		hinge = Vector3.new(0, -1.35, -2.75),
		sockets = { MountLeft = Vector3.new(-1.55, -0.84, -0.7), MountRight = Vector3.new(1.55, -0.84, -0.7), MountBack = Vector3.new(0, 0.44, 1.5) },
	}
end

-- Brawler: wide and flat. A low slab with sloped armour on three sides that hides its
-- wheels, steel bollards on the corners, side tusks and a hazard-striped plow.
local function brawlerBody(ctx: Ctx, paint: Color3, plow: boolean): Body
	local hull = ctx.hull
	attach(ctx, hull, "Chassis", Vector3.new(3.8, 0.9, 3.5), CFrame.new(0, -1.05, 0.05), paint)
	attach(ctx, hull, "Deck", Vector3.new(3.0, 0.16, 2.8), CFrame.new(0, -0.55, 0.05), lighten(paint, 0.12))
	attach(ctx, hull, "Skirt", Vector3.new(3.9, 0.6, 3.7), CFrame.new(0, -1.75, 0.05), DARK, M.DiamondPlate)
	for _, x in { -1, 1 } do
		-- A wedge lying on its side: its slope runs from the deck edge down and out.
		attach(ctx, hull, "SideSkirt", Vector3.new(3.5, 1.45, 0.85), CFrame.lookAt(Vector3.new(x * 2.3, -1.34, 0.05), Vector3.new(x * 9, -1.34, 0.05)), shade(paint, 0.18), nil, SHAPE.Wedge)
		for _, z in { -0.85, 0.95 } do
			attach(ctx, hull, "Tusk", Vector3.new(0.45, 0.42, 1.05), CFrame.lookAt(Vector3.new(x * 2.6, -1.3, z), Vector3.new(x * 9, -1.3, z)), STEEL, nil, SHAPE.Wedge)
		end
		for _, z in { -1.85, 1.95 } do
			post(ctx, hull, "Bollard", 1.35, 0.9, Vector3.new(x * 2.05, -1.35, z), shade(STEEL, 0.25))
			post(ctx, hull, "BollardCap", 0.12, 0.62, Vector3.new(x * 2.05, -0.65, z), STEEL)
		end
		rod(ctx, hull, "Exhaust", 0.9, 0.34, Vector3.new(x * 0.9, -0.85, 2.1), shade(STEEL, 0.4))
	end
	attach(ctx, hull, "BackSkirt", Vector3.new(3.4, 1.45, 0.75), CFrame.lookAt(Vector3.new(0, -1.34, 2.17), Vector3.new(0, -1.34, 9)), shade(paint, 0.18), nil, SHAPE.Wedge)
	if plow then
		attach(ctx, hull, "Plow", Vector3.new(4.9, 1.15, 1.5), CFrame.new(0, -1.55, -2.4), HAZARD, M.DiamondPlate, SHAPE.Wedge)
		-- Black chevrons laid on the plow's slope.
		local slope = math.atan(1.15 / 1.5)
		for _, x in { -1.75, 0, 1.75 } do
			attach(ctx, hull, "WarningStripe", Vector3.new(0.5, 0.06, 1.7), CFrame.new(x, -1.55, -2.4) * CFrame.Angles(-slope, 0, 0) * CFrame.Angles(0, math.rad(28), 0), RUBBER)
		end
	end
	headlights(ctx, 1.35, -0.78, -1.66, math.rad(80), 0.3)
	tailLights(ctx, 1.4, -0.75, 1.92)
	return {
		turretY = -0.47,
		front = -3.15,
		back = 2.5,
		stripe = { size = Vector3.new(0.3, 0.05, 3.3), at = Vector3.new(1.7, -0.605, 0.05) },
		deck = { size = Vector3.new(3.6, 0.2, 1.3), at = Vector3.new(0, -0.45, 1.05) },
		trim = { size = Vector3.new(0.16, 0.16, 3.5), at = Vector3.new(1.88, -0.6, 0.05) },
		side = { size = Vector3.new(0.25, 0.7, 2.6), at = Vector3.new(2.72, -1.75, 0.05) },
		nose = { size = Vector3.new(2.2, 0.5, 0.3), at = Vector3.new(0, -0.8, -1.8) }, -- between the headlights
		bustle = { size = Vector3.new(1.5, 0.4, 0.4), at = Vector3.new(0, 0.12, 1.1) },
		bar = Vector3.new(0, -0.48, 1.6),
		mast = Vector3.new(1.55, -0.6, 1.5),
		wing = Vector3.new(0, -0.6, 1.6),
		tail = Vector3.new(0, -1.0, 2.6),
		hinge = Vector3.new(0, -1.66, -2.8), -- on the plow's slope
		sockets = { MountLeft = Vector3.new(-1.45, -0.6, 0.5), MountRight = Vector3.new(1.45, -0.6, 0.5), MountBack = Vector3.new(0, -0.48, 1.35) },
	}
end

-- Bomber, big form: a round mine body between two giant wheels, with an armour belt,
-- a dark seam over the top and four detonator horns. The fuse on top fizzes.
local function bomberBody(ctx: Ctx, paint: Color3): Body
	local hull = ctx.hull
	ball(ctx, hull, "Chassis", 4.0, Vector3.new(0, 0, 0), paint)
	post(ctx, hull, "ArmorBelt", 0.55, 4.2, Vector3.new(0, -0.1, 0), shade(paint, 0.45), M.DiamondPlate)
	bar(ctx, hull, "Seam", 0.5, 4.08, Vector3.new(0, 0, 0), DARK)
	for _, x in { -2.42, 2.42 } do
		local tyre = wheel(ctx, x, 0, 3.9, 0.8, 4)
		bar(ctx, tyre, "HubCap", 1.0, 0.8, Vector3.new(0, 0, 0), HAZARD)
		attach(ctx, tyre, "Spoke", Vector3.new(0.92, 1.9, 0.26), CFrame.identity, DARK)
	end
	-- Detonator horns on the upper diagonals: the strapped explosive (D70).
	for i = 0, 3 do
		local az, up = math.rad(45 + i * 90), math.rad(28)
		local dir = Vector3.new(math.cos(az) * math.cos(up), math.sin(up), math.sin(az) * math.cos(up))
		attach(ctx, hull, "Horn", Vector3.new(0.75, 0.62, 0.62), CFrame.lookAt(dir * 2.15, dir * 3) * AXIS_Z, DARK, nil, SHAPE.Cylinder)
		ball(ctx, hull, "HornTip", 0.56, dir * 2.55, BRASS)
	end
	attach(ctx, hull, "Visor", Vector3.new(1.3, 0.34, 0.3), CFrame.new(0, 0.78, -1.78) * CFrame.Angles(math.rad(24), 0, 0), SENSOR, M.Neon)
	-- Off to one side, where no mount can cover it.
	post(ctx, hull, "Fuse", 0.9, 0.3, Vector3.new(-0.95, 1.7, 1.1), RUBBER, M.Fabric)
	ball(ctx, hull, "FuseSpark", 0.42, Vector3.new(-0.95, 2.2, 1.1), AMBER, M.Neon):SetAttribute("Blink", 6)
	tailLights(ctx, 0.8, 0.45, 1.8)
	return {
		turretY = 1.9,
		front = -2.1,
		back = 2.05,
		stripe = { size = Vector3.new(0.3, 0.05, 1.3), at = Vector3.new(0.75, 1.82, 0) },
		deck = { size = Vector3.new(1.78, 0.9, 0.36), at = Vector3.new(0, 0.85, 1.75) },
		trim = { size = Vector3.new(0.16, 4.26, 4.26), at = Vector3.new(0.3, 0, 0) },
		side = { size = Vector3.new(0.3, 1.7, 1.7), at = Vector3.new(2.86, GROUND + 1.95, 0) },
		nose = { size = Vector3.new(2.4, 1.0, 0.35), at = Vector3.new(0, -0.55, -1.95) },
		bustle = { size = Vector3.new(1.4, 0.55, 0.35), at = Vector3.new(0, 0.2, 1.0) },
		bar = Vector3.new(0, 1.3, 1.5),
		mast = Vector3.new(1.0, 1.35, 1.0),
		wing = Vector3.new(0, 1.0, 1.7),
		tail = Vector3.new(0, -0.4, 2.2),
		hinge = Vector3.new(0, -1.3, -1.7),
		sockets = { MountLeft = Vector3.new(-1.3, 1.3, -0.3), MountRight = Vector3.new(1.3, 1.3, -0.3), MountBack = Vector3.new(0, 1.3, 1.45) },
	}
end

-- Bomber, small form: the armour and horns are gone. A smooth hazard-banded ball on two
-- small wheels, a red core that blinks fast, a burning fuse and a whip aerial.
local function bomberSmallBody(ctx: Ctx, paint: Color3): Body
	local hull = ctx.hull
	local r, y0 = 2.0, -0.15
	ball(ctx, hull, "Chassis", r * 2, Vector3.new(0, y0, 0), paint)
	for _, y in { -0.56, 0.56 } do
		local d = 2 * math.sqrt(r * r - y * y) + 0.08
		post(ctx, hull, "HazardBand", 0.34, d, Vector3.new(0, y0 + y, 0), HAZARD)
	end
	rod(ctx, hull, "CoreRing", 0.6, 1.65, Vector3.new(0, y0 + 0.05, -1.75), DARK)
	rod(ctx, hull, "Core", 0.6, 1.2, Vector3.new(0, y0 + 0.05, -1.83), Color3.fromRGB(255, 50, 40), M.Neon):SetAttribute("Blink", 4)
	attach(ctx, hull, "Visor", Vector3.new(1.2, 0.32, 0.32), CFrame.new(0, y0 + 1.36, -1.42) * CFrame.Angles(math.rad(42), 0, 0), SENSOR, M.Neon)
	bar(ctx, hull, "Axle", 4.3, 0.46, Vector3.new(0, GROUND + 1.05, 0), DARK)
	for _, x in { -2.3, 2.3 } do
		wheel(ctx, x, 0, 2.1, 0.8, 2)
	end
	whip(ctx, Vector3.new(0.7, 1.03, 0.87), 3.2, 0.12, 12)
	post(ctx, hull, "Fuse", 0.8, 0.34, Vector3.new(-0.7, 1.75, 0.85), RUBBER, M.Fabric)
	ball(ctx, hull, "FuseSpark", 0.58, Vector3.new(-0.7, 2.28, 0.85), AMBER, M.Neon):SetAttribute("Blink", 10)
	return {
		turretY = 1.78,
		front = -2.1,
		back = 2.0,
		stripe = { size = Vector3.new(0.06, 0.4, 0.8), at = Vector3.new(1.95, y0, 0) },
		deck = { size = Vector3.new(1.7, 0.9, 0.36), at = Vector3.new(0, 0.7, 1.7) },
		trim = { size = Vector3.new(0.16, 4.08, 4.08), at = Vector3.new(0.3, y0, 0) },
		side = { size = Vector3.new(0.3, 1.05, 1.05), at = Vector3.new(2.72, GROUND + 1.05, 0) },
		nose = { size = Vector3.new(1.9, 0.65, 0.35), at = Vector3.new(0, -1.25, -1.65) },
		bustle = { size = Vector3.new(1.2, 0.45, 0.3), at = Vector3.new(0, 0.15, 0.8) },
		bar = Vector3.new(0, 1.2, 1.45),
		mast = Vector3.new(1.2, 0.95, 0.9),
		wing = Vector3.new(0, 0.95, 1.6),
		tail = Vector3.new(0, -0.25, 2.15),
		hinge = Vector3.new(0, -1.5, -1.6),
		sockets = { MountLeft = Vector3.new(-1.4, 1.1, 0), MountRight = Vector3.new(1.4, 1.1, 0), MountBack = Vector3.new(0, 1.2, 1.35) },
	}
end

-- The Bombard's launcher box. With one tube it is 1.46 times as wide as it is tall, like the
-- M270's rocket pod; each Extra Barrel adds a tube's width.
local POD_HEIGHT = 1.2

-- Turret tops: what sits on each robot's yaw frame (D78, D100). The ring is about 0.6 of the
-- hull's width, as on a real tank, and the paint is a touch lighter than the hull's.
-- Returns where the Lv 80 crest and the fire-rate heat vents (mirrored) go.
local function turretTop(ctx: Ctx, turret: BasePart, chassisId: string, build, paint: Color3, podWidth: number): (Vector3, Vector3)
	local top = lighten(paint, 0.12)
	if chassisId == "rookie" then
		post(ctx, turret, "TurretRing", 0.36, 2.4, Vector3.new(0, 0.1, 0), DARK)
		ball(ctx, turret, "Dome", 2.1, Vector3.new(0, 0.42, 0.1), top)
		post(ctx, turret, "Hatch", 0.24, 0.9, Vector3.new(0, 1.38, 0.2), DARK)
		attach(ctx, turret, "Visor", Vector3.new(1.3, 0.4, 0.3), CFrame.new(0, 0.98, -0.66) * CFrame.Angles(math.rad(42), 0, 0), SENSOR, M.Neon)
		bar(ctx, turret, "SensorEar", 2.5, 0.55, Vector3.new(0, 0.55, 0.15), STEEL)
		return Vector3.new(0, 1.75, 0.55), Vector3.new(0.62, 0.76, 0.95)
	elseif chassisId == "bombard" then
		post(ctx, turret, "TurretRing", 0.4, 2.4, Vector3.new(0, 0.08, 0), DARK)
		attach(ctx, turret, "Cradle", Vector3.new(podWidth + 0.7, 0.3, 1.1), CFrame.new(0, 0.38, 0.2), shade(paint, 0.3))
		for _, x in { -1, 1 } do
			attach(ctx, turret, "CradleArm", Vector3.new(0.28, 1.25, 1.0), CFrame.new(x * (podWidth / 2 + 0.2), 0.95, 0.2), shade(paint, 0.3))
		end
		bar(ctx, turret, "Trunnion", podWidth + 0.8, 0.5, Vector3.new(0, 1.3, 0.2), STEEL)
		return Vector3.new(0, POD_HEIGHT / 2 + 0.35, 0.3), Vector3.new(podWidth / 2 - 0.38, POD_HEIGHT / 2 + 0.05, 0.7) -- on the launcher
	elseif chassisId == "scorcher" then
		post(ctx, turret, "TurretRing", 0.7, 1.9, Vector3.new(0, 0.05, 0), DARK)
		attach(ctx, turret, "Cowl", Vector3.new(1.6, 0.6, 1.5), CFrame.new(0, 0.6, 0), top)
		attach(ctx, turret, "Visor", Vector3.new(1.1, 0.34, 0.3), CFrame.new(0, 0.86, -0.7) * CFrame.Angles(math.rad(40), 0, 0), ctx.eyes, M.Neon)
		return Vector3.new(0, 1.2, 0.15), Vector3.new(0.92, 0.62, 0.3)
	elseif chassisId == "brawler" then
		post(ctx, turret, "Housing", 0.5, 2.3, Vector3.new(0, 0.12, 0), shade(paint, 0.3))
		post(ctx, turret, "HousingCap", 0.45, 1.6, Vector3.new(0, 0.5, 0), top)
		attach(ctx, turret, "Visor", Vector3.new(1.0, 0.3, 0.3), CFrame.new(0, 0.58, -0.68) * CFrame.Angles(math.rad(38), 0, 0), ctx.eyes, M.Neon)
		return Vector3.new(0, 1.05, 0.25), Vector3.new(0.88, 0.44, 0.35)
	end
	post(ctx, turret, "MortarBase", 0.4, if build.small then 1.8 else 2.0, Vector3.new(0, -0.05, 0), DARK)
	if build.small then
		return Vector3.new(0, 1.0, 0.35), Vector3.new(0.72, 0.22, 0.4)
	end
	for _, x in { -0.84, 0.84 } do
		attach(ctx, turret, "Cheek", Vector3.new(0.28, 1.1, 1.0), CFrame.new(x, 0.5, 0.05), shade(paint, 0.35))
	end
	-- The next net, rolled up behind the mortar.
	bar(ctx, turret, "NetRoll", 1.5, 0.62, Vector3.new(0, 0.36, 0.85), ROPE, M.Fabric)
	return Vector3.new(0, 1.0, 0.95), Vector3.new(1.12, 0.5, 0.05)
end

-- The recoiling gun frame on the turret, with its kick tuning for clients.
local function gunFrame(ctx: Ctx, turret: BasePart, kind: string, offset: Vector3, pitchDegrees: number): Part
	local gun = frame(ctx, turret, "Gun", offset, CFrame.Angles(math.rad(pitchDegrees), 0, 0))
	local k = P.recoil[kind] or P.recoil.default
	gun:SetAttribute("Slide", k.slide)
	gun:SetAttribute("Climb", math.rad(k.climb))
	gun:SetAttribute("Settle", k.settle)
	gun:SetAttribute("Rock", math.rad(k.rock))
	return gun
end

-- Mounted weapons -----------------------------------------------------------------

-- Each stands on a swivel plate that clients turn with the aim, within the hull's front arc
-- (D78). `at` is the spot on the hull it stands on. Weapons grow a little per rank (D36) and
-- the signature weapon a little more, but never past the size of the main turret (D100).
local function buildMount(ctx: Ctx, turret: BasePart, at: Vector3, weaponId: string, rank: number, signature: boolean, front: number, bodySize: number)
	local k = (1 + Config.MountRankScale * (rank - 1)) * (if signature then Config.MountSignatureScale else 1)
	local hull = ctx.hull
	local swivel: Part? = nil
	local function base(): Part
		if not swivel then
			swivel = motorPart(ctx, hull, "Swivel", Vector3.new(1.0, 0.3, 1.0) * k, at + Vector3.new(0, 0.08 * k, 0), DARK, M.Metal)
		end
		return swivel :: Part
	end
	-- Offsets are from the middle of the swivel plate; its top is at 0.15.
	local function part(name: string, size: Vector3, x: number, y: number, z: number, color: Color3, material: Enum.Material, rotation: CFrame?, shape: Enum.PartType?): Part
		return attach(ctx, base(), name, size * k, CFrame.new(Vector3.new(x, y, z) * k) * (rotation or CFrame.identity), color, material, shape)
	end
	-- Where this mount's shots leave from (D82): clients start its bullets, rockets and
	-- bolts here and turn the swivel toward each shot.
	local function muzzle(x: number, y: number, z: number)
		local sw = base()
		sw:SetAttribute("Mount", weaponId)
		local a = Instance.new("Attachment")
		a.Name = "Muzzle"
		a.Position = Vector3.new(x, y, z) * k * ctx.s
		a.Parent = sw
	end
	-- Along a barrel: `line` starts at its foot and runs out along -Z. A ring round it, a ball
	-- on it, or its muzzle, `along` studs up it.
	local function ring(line: CFrame, name: string, length: number, d: number, along: number, color: Color3, material: Enum.Material?)
		local cf = line * CFrame.new(0, 0, -along)
		part(name, Vector3.new(length, d, d), cf.X, cf.Y, cf.Z, color, material or M.Metal, cf.Rotation * AXIS_Z, SHAPE.Cylinder)
	end
	local function bead(line: CFrame, name: string, d: number, along: number, color: Color3, material: Enum.Material?): Part
		local cf = line * CFrame.new(0, 0, -along)
		return part(name, Vector3.new(d, d, d), cf.X, cf.Y, cf.Z, color, material or M.Metal, nil, SHAPE.Ball)
	end
	local function muzzleAt(line: CFrame, along: number)
		local cf = line * CFrame.new(0, 0, -along)
		muzzle(cf.X, cf.Y, cf.Z)
	end
	-- A thin rod from a to b.
	local function strut(name: string, a: Vector3, b: Vector3, d: number, color: Color3)
		local middle = (a + b) / 2
		part(name, Vector3.new((b - a).Magnitude, d, d), middle.X, middle.Y, middle.Z, color, M.Metal, CFrame.lookAt(middle, b).Rotation * AXIS_Z, SHAPE.Cylinder)
	end

	if weaponId == "wpn_gatling" then
		-- A minigun: barrels in a ring on a rotor that spins as it fires, fed by a drum.
		part("Gatling", Vector3.new(0.72, 0.72, 1.05), 0, 0.48, 0.15, shade(STEEL, 0.45), M.Metal)
		part("AmmoDrum", Vector3.new(0.5, 0.95, 0.95), 0.58, 0.55, 0.26, Color3.fromRGB(96, 104, 74), M.Metal, nil, SHAPE.Cylinder)
		local rotor = motorPart(ctx, base(), "GatlingSpin", Vector3.new(0.4, 0.66, 0.66) * k, Vector3.new(0, 0.5, -0.5) * k, DARK, M.Metal, SHAPE.Cylinder, AXIS_Z)
		local n = 3 + rank // 2
		for i = 1, n do
			local a = i / n * math.pi * 2
			attach(ctx, rotor, "GatlingBarrel", Vector3.new(1.5, 0.17, 0.17) * k, CFrame.new(Vector3.new(0.85, 0.2 * math.cos(a), 0.2 * math.sin(a)) * k), STEEL, M.Metal, SHAPE.Cylinder)
		end
		attach(ctx, rotor, "BarrelClamp", Vector3.new(0.16, 0.66, 0.66) * k, CFrame.new(1.25 * k, 0, 0), DARK, M.Metal, SHAPE.Cylinder)
		muzzle(0, 0.5, -2.1)
	elseif weaponId == "wpn_rocket" then
		-- A launch box wider than it is tall: one more tube than it fires, red noses showing.
		local tubes = Stats.rocketCount(rank) + 1
		local w = tubes * 0.42 + 0.2
		part("RocketPod", Vector3.new(w, 0.62, 1.35), 0, 0.5, -0.05, Color3.fromRGB(96, 104, 74), M.Metal)
		part("PodBand", Vector3.new(w + 0.08, 0.7, 0.2), 0, 0.5, 0.35, DARK, M.Metal)
		for i = 1, tubes do
			local x = (i - (tubes + 1) / 2) * 0.42
			part("RocketTube", Vector3.new(0.3, 0.38, 0.38), x, 0.5, -0.65, RUBBER, M.Metal, AXIS_Z, SHAPE.Cylinder)
			part("RocketTip", Vector3.new(0.3, 0.3, 0.3), x, 0.5, -0.78, FUEL, M.Metal, nil, SHAPE.Ball)
		end
		muzzle(0, 0.5, -1.0)
	elseif weaponId == "wpn_railgun" then
		-- Two long rails off a heavy breech, a glowing coil per rank and a muzzle bracket.
		part("RailBreech", Vector3.new(0.74, 0.62, 0.9), 0, 0.46, 0.4, shade(STEEL, 0.45), M.Metal)
		for _, x in { -0.2, 0.2 } do
			part("Rail", Vector3.new(0.14, 0.34, 2.5), x, 0.5, -1.2, DARK, M.Metal)
		end
		for i = 1, rank do
			part("RailCoil", Vector3.new(0.17, 0.62, 0.62), 0, 0.5, 0.05 - i * 0.38, Color3.fromRGB(80, 220, 255), M.Neon, AXIS_Z, SHAPE.Cylinder)
		end
		part("RailBracket", Vector3.new(0.66, 0.46, 0.22), 0, 0.5, -2.3, STEEL, M.Metal)
		muzzle(0, 0.5, -2.45)
	elseif weaponId == "wpn_shock" then
		-- A Tesla coil: a dark core up the middle, one glowing ring per rank, an orb on top.
		local h = 0.35 + rank * 0.24
		part("ShockBase", Vector3.new(0.4, 0.95, 0.95), 0, 0.3, 0, shade(STEEL, 0.45), M.Metal, AXIS_Y, SHAPE.Cylinder)
		part("ShockCore", Vector3.new(h + 0.1, 0.36, 0.36), 0, 0.45 + h / 2, 0, DARK, M.Metal, AXIS_Y, SHAPE.Cylinder)
		for i = 1, rank do
			local d = 0.84 - 0.05 * i
			part("ShockRing", Vector3.new(0.1, d, d), 0, 0.5 + i * 0.24, 0, Color3.fromRGB(120, 200, 255), M.Neon, AXIS_Y, SHAPE.Cylinder)
		end
		part("ShockOrb", Vector3.new(0.6, 0.6, 0.6), 0, 0.65 + h, 0, Color3.fromRGB(200, 240, 255), M.Neon, nil, SHAPE.Ball)
		muzzle(0, 0.65 + h, 0)
	elseif weaponId == "wpn_mortar" then
		-- A field mortar: a ball breech, a tube 60 degrees up (real ones fire between 43 and 85),
		-- two legs in front and a yellow band per rank.
		local line = CFrame.new(0, 0.34, 0.42) * CFrame.Angles(math.rad(60), 0, 0)
		bead(line, "ShellBreech", 0.62, 0, DARK)
		ring(line, "ShellTube", 1.7, 0.46, 0.85, shade(STEEL, 0.45))
		ring(line, "ShellBore", 0.06, 0.42, 1.73, RUBBER)
		for i = 1, rank do
			ring(line, "ShellBand", 0.09, 0.53, 0.32 + i * 0.21, HAZARD)
		end
		for _, x in { -0.42, 0.42 } do
			strut("ShellLeg", Vector3.new(0, 1.35, -0.16), Vector3.new(x, 0.12, -0.42), 0.14, STEEL)
		end
		muzzleAt(line, 1.75)
	elseif weaponId == "wpn_firebomb" then
		-- A cup thrower with the next bomb in it, its wick alight, and a yellow band per rank.
		local line = CFrame.new(0, 0.42, 0.3) * CFrame.Angles(math.rad(45), 0, 0)
		ring(line, "BombCup", 0.9, 0.92, 0.3, shade(STEEL, 0.45))
		ring(line, "BombLip", 0.18, 1.08, 0.7, STEEL)
		bead(line, "FireBomb", 0.88, 0.95, FUEL)
		ring(line, "BombCap", 0.16, 0.34, 1.4, STEEL)
		ring(line, "BombWick", 0.26, 0.12, 1.58, ROPE, M.Fabric)
		bead(line, "BombSpark", 0.24, 1.74, AMBER, M.Neon):SetAttribute("Blink", 6)
		for i = 1, rank do
			ring(line, "BombBand", 0.06, 1, i * 0.12 - 0.06, HAZARD)
		end
		muzzleAt(line, 1.4)
	elseif weaponId == "wpn_harpoon" then
		-- A whaling gun: a stubby barrel over its recoil cylinder, a barbed harpoon sticking out,
		-- the chain on a reel at its side and a yellow band per rank. A real 90 mm harpoon is 6.6
		-- times as long as its barbs are wide; these are wider, to read from above.
		local line = CFrame.new(0, 0.7, 0.55)
		part("HarpoonYoke", Vector3.new(0.5, 0.5, 0.6), 0, 0.38, 0.1, DARK, M.Metal)
		ring(line, "HarpoonGun", 1.3, 0.46, 0.65, shade(STEEL, 0.45))
		ring(line, "HarpoonLip", 0.16, 0.58, 1.25, STEEL)
		part("HarpoonRecoil", Vector3.new(0.9, 0.22, 0.22), 0, 0.4, -0.4, STEEL, M.Metal, AXIS_Z, SHAPE.Cylinder)
		for i = 1, rank do
			ring(line, "HarpoonBand", 0.09, 0.53, 0.02 + i * 0.2, HAZARD)
		end
		ring(line, "HarpoonShaft", 1.6, 0.17, 1.95, STEEL)
		part("HarpoonPoint", Vector3.new(0.36, 0.14, 0.36), 0, 0.7, -2.2, BRIGHT, M.Metal, CFrame.Angles(0, math.rad(45), 0))
		for _, x in { -0.3, 0.3 } do
			strut("HarpoonBarb", Vector3.new(0, 0.7, -2.1), Vector3.new(x, 0.7, -1.68), 0.12, BRIGHT)
		end
		part("ChainReel", Vector3.new(0.32, 0.66, 0.66), 0.4, 0.52, 0.22, shade(STEEL, 0.2), M.Metal, nil, SHAPE.Cylinder)
		part("ReelRim", Vector3.new(0.08, 0.86, 0.86), 0.58, 0.52, 0.22, DARK, M.Metal, nil, SHAPE.Cylinder)
		muzzleAt(line, 2.9)
	elseif weaponId == "wpn_spikeram" then
		-- Minotaur Horns: always on the front, whatever socket they took. Each horn sweeps
		-- out, forward and up in three tapering joints from a bull plate. The points end as
		-- far out as they gore (D71), at every rank: ranks make them thicker, not longer.
		local bone = Color3.fromRGB(235, 225, 200)
		attach(ctx, hull, "RamPlate", Vector3.new(2.7, 0.7, 0.45), CFrame.new(0, -0.95, front + 0.1), DARK, M.DiamondPlate)
		local out = R.HitboxRadius + Config.Weapons.spikeram.reach / bodySize + front - 0.16 * k
		for _, side in { -1, 1 } do
			local points = { Vector3.new(0.9, 0, 0), Vector3.new(1.75, 0.1, 0.22), Vector3.new(2.15, 0.45, 0.62), Vector3.new(1.95, 1.0, 1) }
			local function at3(i: number): Vector3
				local p = points[i]
				return Vector3.new(p.X * k * side, p.Y * k - 0.95, front - p.Z * out)
			end
			for i = 1, 3 do
				local a, b = at3(i), at3(i + 1)
				local d = (0.72 - 0.17 * (i - 1)) * k
				attach(ctx, hull, "Horn", Vector3.new((b - a).Magnitude + d * 0.35, d, d), CFrame.lookAt((a + b) / 2, b) * AXIS_Z, bone, M.SmoothPlastic, SHAPE.Cylinder)
			end
			ball(ctx, hull, "HornPoint", 0.32 * k, at3(4), DARK, M.Metal)
		end
	elseif weaponId == "wpn_sidesaw" then
		-- Vertical Saw: a toothed blade standing in a fork on the middle of the back (D71);
		-- clients keep it spinning.
		local d = 2.2 * k
		local middle = at + Vector3.new(0, 0.35 + d * 0.32, 0.55)
		local blade = motorPart(ctx, hull, "SideSaw", Vector3.new(0.24, d, d), middle, STEEL, M.Metal, SHAPE.Cylinder)
		fade(blade)
		for i = 0, 5 do
			fade(attach(ctx, blade, "SideTooth", Vector3.new(0.18, 0.36 * k, 0.5 * k), CFrame.Angles(i * math.pi / 3, 0, 0) * CFrame.new(0, d / 2 + 0.06 * k, 0), BRIGHT, M.Metal, SHAPE.Wedge))
		end
		fade(attach(ctx, blade, "SideSawHub", Vector3.new(0.5, 0.62 * k, 0.62 * k), CFrame.identity, FUEL, M.Metal, SHAPE.Cylinder))
		for _, x in { -0.36, 0.36 } do
			fade(attach(ctx, hull, "SideSawArm", Vector3.new(0.2, d * 0.32 + 0.7, 0.55), CFrame.new(middle + Vector3.new(x, -(d * 0.16 + 0.2), -0.05)), DARK))
		end
	elseif weaponId == "wpn_traps" then
		-- A trap dispenser: a hopper with a chute at the back and the next traps on top.
		part("TrapBox", Vector3.new(0.95, 0.6, 0.95), 0, 0.42, 0, shade(STEEL, 0.45), M.DiamondPlate)
		part("TrapChute", Vector3.new(0.8, 0.45, 0.5), 0, 0.35, 0.68, HAZARD, M.DiamondPlate, CFrame.Angles(0, math.pi, 0), SHAPE.Wedge)
		for i = 1, math.min(rank, 3) do
			local x = (i - (math.min(rank, 3) + 1) / 2) * 0.32
			part("TrapSpike", Vector3.new(0.55, 0.2, 0.2), x, 0.9, 0, FUEL, M.Metal, AXIS_Y, SHAPE.Cylinder)
		end
		muzzle(0, 1.1, 0) -- the top trap is the next one tossed
	elseif weaponId == "wpn_shieldgen" then
		-- A projector: a drum with a steel collar and a green core.
		part("ShieldGen", Vector3.new(0.5, 0.95, 0.95), 0, 0.36, 0, DARK, M.Metal, AXIS_Y, SHAPE.Cylinder)
		part("ShieldCollar", Vector3.new(0.16, 1.05, 1.05), 0, 0.42, 0, STEEL, M.Metal, AXIS_Y, SHAPE.Cylinder)
		part("ShieldCore", Vector3.new(0.7, 0.7, 0.7), 0, 0.75, 0, Color3.fromRGB(110, 230, 160), M.Neon, nil, SHAPE.Ball)
		-- The shield itself turns with the turret, so it faces where you aim: a middle panel
		-- and two angled wings. Clients hide it while it is broken (the Guard attribute).
		local w = 1.9 + 0.13 * rank
		for i = -1, 1 do
			local bend = CFrame.Angles(0, math.rad(-32 * i), 0)
			local edge = CFrame.new(w / 2 * i, 0.3, -4.2)
			attach(ctx, turret, "GuardShield", Vector3.new(w, 3.0, 0.2), if i == 0 then CFrame.new(0, 0.3, -4.2) else edge * bend * CFrame.new(w / 2 * i, 0, 0), Color3.fromRGB(110, 230, 160), M.ForceField)
		end
	end
end

-- Primary weapons (by robot type) ---------------------------------------------------

local function buildPrimary(ctx: Ctx, turret: BasePart, chassisId: string, build, body: Body, paint: Color3, podWidth: number)
	local st = build.stacks
	local barrels = math.min(Config.Barrels.max, 1 + (st.stat_barrels or 0))
	local spread = (st.mod_spread or 0) > 0
	local rangeTier = tier(st.stat_range or 0, 3, 6)
	local rateTier = tier(st.stat_firerate or 0, 3, 6)
	local damage = math.min(st.stat_damage or 0, 8)
	local variant = Upgrades.primaryFor(st, build.small)
	local weapon = variant and variant.weapon

	-- Battle Axe (D71): a long haft from the turret centre that clients spin a full
	-- 360 per swing; the blade tip reaches exactly as far as the axe hits. The edge faces
	-- +X, the way it swings (D83): a flared blade in front, a spike behind.
	if weapon == "axe" then
		local len = R.HitboxRadius + reachU(build, Config.Weapons.axe.reach)
		local hub = motorPart(ctx, turret, "Swing", Vector3.new(0.7, 1.0, 1.0), Vector3.new(0, 0.95, 0), DARK, M.Metal, SHAPE.Ball)
		hub:SetAttribute("SwingRate", Config.Weapons.axe.fireRate)
		local z = 1.425 - math.sqrt(len * len - 2.1 * 2.1) -- the blade's middle: its outer corner ends at `len`
		fade(attach(ctx, hub, "AxeHaft", Vector3.new(len - 0.8, 0.42, 0.42), CFrame.new(0, 0, -(len - 0.8) / 2) * AXIS_Z, WOOD, M.Wood, SHAPE.Cylinder))
		fade(attach(ctx, hub, "AxeHead", Vector3.new(1.1, 0.5, 1.0), CFrame.new(0.1, 0, z), DARK))
		fade(attach(ctx, hub, "AxeBlade", Vector3.new(1.3, 0.24, 1.5), CFrame.new(1.2, 0, z), STEEL))
		for _, side in { -1, 1 } do
			-- The flare: thin wedges either side of the blade that widen toward the edge.
			local flare = CFrame.new(1.25, 0, z + side * 1.07) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(90 * side))
			fade(attach(ctx, hub, "AxeFlare", Vector3.new(0.24, 0.66, 1.2), flare, STEEL, nil, SHAPE.Wedge))
		end
		fade(attach(ctx, hub, "AxeEdge", Vector3.new(0.3, 0.14, 2.85), CFrame.new(1.95, 0, z), BRIGHT))
		fade(attach(ctx, hub, "AxePick", Vector3.new(0.4, 0.4, 1.1), CFrame.lookAt(Vector3.new(-0.85, 0, z), Vector3.new(-9, 0, z)), STEEL, nil, SHAPE.Wedge))
		return
	end
	-- Sledgehammer (D71, D80): pivots on the front edge of the turret, held upright,
	-- and slams forward onto its smash area. The head is as wide as the area.
	if weapon == "hammer" then
		local def = Config.Weapons.hammer
		local reach, radius = reachU(build, def.reach), reachU(build, def.smashRadius)
		if build.boss then -- the Forge Titan's own smash, in studs of its giant body
			local b = Config.Bosses.list[build.boss]
			reach, radius = b.attack.reach / b.scale, b.attack.radius / b.scale
		end
		buildSmashHammer(ctx, turret, body.turretY, "SmashHub", "Smashes", Vector3.new(0, 0.95, -1.0), -(R.HitboxRadius + reach), math.min(3.4, radius * 0.7), 1.15, build.boss ~= nil)
		return
	end
	if build.boss == "grinder" then
		return -- its weapons are the drums and saws in bossParts: touching it is what hurts
	end

	if chassisId == "bomber" and build.small then
		-- The core's Scrap Cannon (D84): a stubby cluster of short barrels (one per pellet)
		-- fed from a rusty scrap hopper.
		local gun = gunFrame(ctx, turret, chassisId, Vector3.new(0, 0.48, -0.25), 0)
		attach(ctx, gun, "Hopper", Vector3.new(1.2, 0.95, 1.0), CFrame.new(0, 0.12, 0.35), HAZARD, M.CorrodedMetal)
		local n = Stats.pellets(Config, build)
		for i = 1, n do
			local a = (i - 1) / n * math.pi * 2
			rod(ctx, gun, "ScrapBarrel", 1.6, 0.34, Vector3.new(math.cos(a) * 0.28, math.sin(a) * 0.28, -0.7), DARK)
		end
		rod(ctx, gun, "ScrapBand", 0.28, 1.04, Vector3.new(0, 0, -0.95), STEEL)
		return
	end

	if chassisId == "bomber" then
		-- Net mortar: a short, wide tube tilted up on two cheeks, the net bundle bulging
		-- out of its mouth and four brass weights round the rim that pull the net open.
		local gun = gunFrame(ctx, turret, chassisId, Vector3.new(0, 0.75, 0), 35)
		rod(ctx, gun, "MortarTube", 2.1, 1.4, Vector3.new(0, 0, -0.45), DARK)
		rod(ctx, gun, "MortarBand", 0.24, 1.56, Vector3.new(0, 0, -0.55), STEEL)
		rod(ctx, gun, "MortarLip", 0.4, 1.8, Vector3.new(0, 0, -1.4), shade(STEEL, 0.25))
		-- The Fire Net (D111): the bundle is charred and alight, its weights glow.
		local burning = weapon == "firenet"
		local bundle = ball(ctx, gun, "NetBundle", 1.3, Vector3.new(0, 0, -1.4), if burning then Color3.fromRGB(74, 46, 32) else ROPE, M.Fabric)
		for i = 0, 3 do
			local a = math.rad(45 + i * 90)
			ball(ctx, gun, "NetWeight", 0.42, Vector3.new(math.cos(a) * 0.86, math.sin(a) * 0.86, -1.55), if burning then LAVA else BRASS, if burning then M.Neon else M.Metal)
		end
		if burning then
			local fire = Instance.new("ParticleEmitter")
			fire.Name = "NetFire"
			fire.Texture = "rbxasset://textures/particles/fire_main.dds"
			fire.EmissionDirection = Enum.NormalId.Top
			fire.Rate = 16
			fire.Lifetime = NumberRange.new(0.3, 0.55)
			fire.Speed = NumberRange.new(2, 4)
			fire.Size = NumberSequence.new(1.1 * ctx.s, 0)
			fire.Transparency = NumberSequence.new(0.2, 1)
			fire.Color = ColorSequence.new(Color3.fromRGB(255, 214, 110), Color3.fromRGB(255, 70, 15))
			fire.LightEmission = 1
			fire.LightInfluence = 0
			fire.Rotation = NumberRange.new(0, 360)
			fire.Parent = bundle
		end
		return
	end

	if chassisId == "brawler" then
		-- A big horizontal buzzsaw in front, sized so its tooth tips are where it hits (D71,
		-- D100); clients spin it while attacking. Two arms hold its hub from above, so the
		-- whole blade shows; dark slots make the spin readable.
		local tip = R.HitboxRadius + reachU(build, Config.Weapons.buzzsaw.reach)
		local radius = (tip - 2.6) / 2 -- to the tooth tips; the near edge runs over the plow
		local cz = radius - tip
		local disc = (radius - 0.39) * 2
		local y = -0.3
		local saw = motorPart(ctx, turret, "Saw", Vector3.new(0.3, disc, disc), Vector3.new(0, y, cz), STEEL, M.Metal, SHAPE.Cylinder, AXIS_Y)
		-- In the saw's frame X is up, so teeth go round its Y-Z plane, steep side leading.
		for i = 0, 9 do
			attach(ctx, saw, "SawTooth", Vector3.new(0.26, 0.62, 0.8), CFrame.Angles(i * math.pi / 5, 0, 0) * CFrame.new(0, disc / 2 + 0.08, 0), BRIGHT, nil, SHAPE.Wedge)
		end
		for i = 0, 2 do
			attach(ctx, saw, "SawSlot", Vector3.new(0.34, disc * 0.8, 0.16), CFrame.Angles(i * math.pi / 3, 0, 0), RUBBER)
		end
		attach(ctx, saw, "SawRing", Vector3.new(0.4, disc * 0.42, disc * 0.42), CFrame.identity, HAZARD, nil, SHAPE.Cylinder)
		post(ctx, turret, "SawHub", 0.62, 1.15, Vector3.new(0, y + 0.34, cz), DARK)
		for _, x in { -0.62, 0.62 } do
			attach(ctx, turret, "SawArm", Vector3.new(0.3, 0.36, -cz - 0.55), CFrame.new(x, y + 0.42, (cz - 0.55) / 2), shade(STEEL, 0.35))
		end
		attach(ctx, turret, "SawBridge", Vector3.new(1.55, 0.3, 0.7), CFrame.new(0, y + 0.44, cz), shade(STEEL, 0.35))
		return
	end

	if chassisId == "scorcher" then
		-- Flamethrower: a regulator block, a long barrel in a heat shroud, a bell that flares
		-- in two steps round a glowing throat, and a pilot igniter under it. The emitters sit
		-- on an invisible "Nozzle" at the tip.
		-- Plasma Torch (D111): a slim lance through three glowing magnet rings to a white
		-- ceramic tip, on blue gas bottles.
		local torch = weapon == "torch"
		local gun = gunFrame(ctx, turret, chassisId, Vector3.new(0, 0.55, -0.7), 0)
		local w = 0.62 + 0.03 * damage -- thicker with every Damage stack
		attach(ctx, gun, "Regulator", Vector3.new(0.95, 0.62, 0.7), CFrame.new(0, 0, -0.2), DARK)
		ball(ctx, gun, "Gauge", 0.36, Vector3.new(0.4, 0.36, -0.2), BRASS)
		if torch then
			w *= 0.7
			rod(ctx, gun, "TorchBarrel", 3.3, w, Vector3.new(0, 0, -1.95), DARK)
			for i = 0, 2 do
				rod(ctx, gun, "TorchCoil", 0.24, w + 0.3, Vector3.new(0, 0, -1.15 - i * 0.75), PLASMA, M.Neon)
			end
			rod(ctx, gun, "TorchTip", 0.6, w + 0.18, Vector3.new(0, 0, -3.6), Color3.fromRGB(222, 218, 206), M.SmoothPlastic)
			rod(ctx, gun, "TorchThroat", 0.1, w * 0.6, Vector3.new(0, 0, -3.93), PLASMA, M.Neon)
		else
			rod(ctx, gun, "NozzleBarrel", 2.5, w, Vector3.new(0, 0, -1.6), DARK)
			rod(ctx, gun, "Shroud", 1.0, w + 0.26, Vector3.new(0, 0, -1.55), shade(STEEL, 0.25))
			for _, z in { -0.95, -2.2 } do
				rod(ctx, gun, "HeatBand", 0.2, w + 0.36, Vector3.new(0, 0, z), Color3.fromRGB(70, 78, 96)):SetAttribute("HeatGlow", true)
			end
			rod(ctx, gun, "Bell", 0.4, w + 0.4, Vector3.new(0, 0, -2.9), shade(STEEL, 0.4))
			rod(ctx, gun, "BellLip", 0.4, w + 0.66, Vector3.new(0, 0, -3.25), STEEL)
			rod(ctx, gun, "Throat", 0.1, w + 0.36, Vector3.new(0, 0, -3.42), RUBBER)
			rod(ctx, gun, "NozzleTip", 0.1, w * 0.72, Vector3.new(0, 0, -3.45), EMBER, M.Neon):SetAttribute("HeatGlow", true)
			rod(ctx, gun, "Igniter", 1.1, 0.2, Vector3.new(0, -(w / 2 + 0.36), -2.95), BRASS)
		end
		-- Twin fuel tanks on the turret's back (D88): red, round-ended like real propane
		-- bottles (about 2.2 times as long as wide), brass valves, a hose to the regulator.
		local gas = if torch then Color3.fromRGB(52, 92, 140) else FUEL
		for _, x in { -0.4, 0.4 } do
			local lie = CFrame.new(x, 0.6, 1.1) * CFrame.Angles(math.rad(18), 0, 0)
			attach(ctx, gun, "FuelTank", Vector3.new(0.85, 0.7, 0.7), lie * AXIS_Z, gas, nil, SHAPE.Cylinder)
			for _, z in { -0.42, 0.42 } do
				attach(ctx, gun, "TankEnd", Vector3.new(0.7, 0.7, 0.7), lie * CFrame.new(0, 0, z), gas, nil, SHAPE.Ball)
			end
		end
		bar(ctx, gun, "TankValve", 1.5, 0.24, Vector3.new(0.1, 0.72, 0.4), BRASS)
		attach(ctx, gun, "FuelHose", Vector3.new(1.1, 0.2, 0.2), CFrame.lookAt(Vector3.new(0.72, 0.42, 0.1), Vector3.new(0.5, 0.05, -0.35)) * AXIS_Z, RUBBER, M.SmoothPlastic, SHAPE.Cylinder)
		local nozzle = attach(ctx, gun, "Nozzle", Vector3.new(0.4, 0.4, 0.4), CFrame.new(0, 0, if torch then -4 else -3.55), DARK, M.SmoothPlastic)
		nozzle.Transparency = 1
		-- The flame (D88, after Gregory's reference): a white-hot core at the nozzle, a
		-- thick jet that slows (Drag) and billows into a fireball at the end of its reach,
		-- embers, smoke rolling off the end, and a flickering glow. Clients switch them on
		-- while the robot attacks. Reach: speed / drag * (1 - e^(-drag * life)) is about
		-- 15.5 studs, the flamer's 16-stud range; the torch's longer range and Range cards
		-- stretch the speed. Spread: with the size of the flames it fills the cone that burns.
		local def = Config.Weapons[if torch then "torch" else "flamer"]
		local flameLen = def.range / Config.Weapons.flamer.range * (1 + (st.stat_range or 0) * Config.StatPerStack.stat_range)
		local flameSpread = def.coneDegrees * 0.36 * (1 + (st.stat_cone or 0) * Config.StatPerStack.stat_cone) -- Wider Flames (D71)
		-- The jet's width as it leaves, on its way and at its end, and its colours over its life.
		local jet = if torch
			then { size = { 0.4, 1, 2.4 }, colors = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(170, 225, 255), Color3.fromRGB(80, 140, 255), Color3.fromRGB(60, 40, 170) }, core = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 215, 255) }, glow = PLASMA, smoke = 8 }
			else { size = { 0.6, 2.2, 5.5 }, colors = { Color3.fromRGB(255, 250, 220), Color3.fromRGB(255, 215, 90), Color3.fromRGB(255, 120, 30), Color3.fromRGB(150, 30, 10) }, core = { Color3.fromRGB(200, 230, 255), Color3.fromRGB(255, 240, 180) }, glow = Color3.fromRGB(255, 140, 50), smoke = 35 }
		local FIRE = "rbxasset://textures/particles/fire_main.dds"
		local function emitter(name: string, props: { [string]: any })
			local pe = Instance.new("ParticleEmitter")
			pe.Name = name
			pe.Enabled = false
			pe.EmissionDirection = Enum.NormalId.Front
			for k, val in props do
				(pe :: any)[k] = val
			end
			pe.Parent = nozzle
		end
		emitter("Flame", {
			Texture = FIRE,
			Rate = 170,
			Speed = NumberRange.new(46 * flameLen, 54 * flameLen),
			Drag = 2.2,
			Lifetime = NumberRange.new(0.45, 0.6),
			SpreadAngle = Vector2.new(flameSpread, flameSpread),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, jet.size[1]), NumberSequenceKeypoint.new(0.3, jet.size[2]), NumberSequenceKeypoint.new(1, jet.size[3]) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.6, 0.3), NumberSequenceKeypoint.new(1, 1) }),
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, jet.colors[1]),
				ColorSequenceKeypoint.new(0.15, jet.colors[2]),
				ColorSequenceKeypoint.new(0.55, jet.colors[3]),
				ColorSequenceKeypoint.new(1, jet.colors[4]),
			}),
			LightEmission = 0.9,
			LightInfluence = 0,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-180, 180),
		})
		emitter("FlameCore", {
			Texture = FIRE,
			Rate = 120,
			Speed = NumberRange.new(40 * flameLen, 46 * flameLen),
			Lifetime = NumberRange.new(0.1, 0.14),
			SpreadAngle = Vector2.new(4, 4),
			Size = NumberSequence.new(0.5, 1.3),
			Transparency = NumberSequence.new(0, 0.6),
			Color = ColorSequence.new(jet.core[1], jet.core[2]),
			LightEmission = 1,
			LightInfluence = 0,
		})
		emitter("FlameEmbers", {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Rate = 30,
			Speed = NumberRange.new(30 * flameLen, 50 * flameLen),
			Drag = 1.5,
			Lifetime = NumberRange.new(0.5, 1),
			SpreadAngle = Vector2.new(flameSpread + 10, flameSpread + 10),
			Acceleration = Vector3.new(0, 6, 0),
			Size = NumberSequence.new(0.25, 0),
			Color = ColorSequence.new(jet.colors[2], jet.colors[3]),
			LightEmission = 1,
		})
		emitter("FlameSmoke", {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Rate = jet.smoke,
			Speed = NumberRange.new(44 * flameLen, 52 * flameLen),
			Drag = 2.4,
			Lifetime = NumberRange.new(1, 1.4),
			SpreadAngle = Vector2.new(flameSpread, flameSpread),
			Acceleration = Vector3.new(0, 4, 0),
			Size = NumberSequence.new(1.5, 6),
			-- Hidden inside the jet, then rolling off its end as dark smoke.
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.35, 1), NumberSequenceKeypoint.new(0.5, 0.55), NumberSequenceKeypoint.new(1, 1) }),
			Color = ColorSequence.new(Color3.fromRGB(50, 45, 42), Color3.fromRGB(90, 88, 85)),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-40, 40),
		})
		local glow = Instance.new("PointLight")
		glow.Name = "FlameLight"
		glow.Enabled = false
		glow.Color = jet.glow
		glow.Range = 18
		glow.Brightness = 3
		glow.Shadows = false
		glow.Parent = nozzle
		-- Pilot light: a small blue-tipped flame that burns at the tip while idle.
		local pilot = Instance.new("ParticleEmitter")
		pilot.Name = "PilotLight"
		pilot.EmissionDirection = Enum.NormalId.Front
		pilot.Rate = 25
		pilot.Speed = NumberRange.new(1, 2)
		pilot.Lifetime = NumberRange.new(0.15, 0.25)
		pilot.LightEmission = 1
		pilot.Color = ColorSequence.new(Color3.fromRGB(110, 170, 255), Color3.fromRGB(255, 150, 50))
		pilot.Size = NumberSequence.new(0.35, 0.1)
		pilot.Transparency = NumberSequence.new(0.2, 1)
		pilot.Parent = nozzle
		return
	end

	if chassisId == "bombard" then
		-- Box launcher on trunnions, tilted up: one big tube per barrel, spaced exactly like
		-- the rockets it fires, a red rocket nose showing in each, steel bands round the box,
		-- a sight with a cyan lens and a backblast vent.
		-- Siege Cannon (D111): one howitzer barrel per barrel instead, after the M109's: a
		-- sleeve, a long tube and a muzzle brake of two baffles, out of one breech block.
		local siege = weapon == "siege"
		local gun = gunFrame(ctx, turret, if siege then "siege" else chassisId, Vector3.new(0, 1.3, 0.2), if siege then 6 else 12)
		local podLen = if rangeTier >= 1 then 3.4 else 3.0
		local podHeight = POD_HEIGHT
		local z = -0.3
		local front = z - podLen / 2
		if siege then
			attach(ctx, gun, "SiegeBreech", Vector3.new(podWidth, podHeight, 1.9), CFrame.new(0, 0, 0.15), shade(paint, 0.1))
			attach(ctx, gun, "BreechBand", Vector3.new(podWidth + 0.1, podHeight + 0.1, 0.24), CFrame.new(0, 0, 0.06), HAZARD)
		else
			attach(ctx, gun, "Pod", Vector3.new(podWidth, podHeight, podLen), CFrame.new(0, 0, z), shade(paint, 0.1))
			attach(ctx, gun, "PodFront", Vector3.new(podWidth + 0.14, podHeight + 0.14, 0.4), CFrame.new(0, 0, front + 0.14), DARK)
			attach(ctx, gun, "PodBand", Vector3.new(podWidth + 0.1, podHeight + 0.1, 0.24), CFrame.new(0, 0, z + podLen * 0.12), HAZARD)
			attach(ctx, gun, "Backblast", Vector3.new(podWidth * 0.8, podHeight * 0.75, 0.2), CFrame.new(0, 0, z + podLen / 2 + 0.04), DARK, M.DiamondPlate)
		end
		for c = 1, barrels do
			local x = (c - (barrels + 1) / 2) * Config.Barrels.gap
			if siege then
				local d, len = if barrels == 1 then 0.92 else 0.62, podLen + 0.8
				local function tube(name: string, length: number, wide: number, out: number, color: Color3)
					rod(ctx, gun, name, length, wide, Vector3.new(x, 0, -0.8 - out), color)
				end
				tube("SiegeBarrel", len, d, len / 2, DARK)
				tube("SiegeBrake", 0.26, d + 0.24, len - 0.62, STEEL)
				tube("SiegeBrake", 0.32, d + 0.24, len - 0.15, STEEL)
				if barrels <= 2 then -- the parts budget, as for the Rookie's
					tube("SiegeSleeve", 1.1, d + 0.24, 0.5, shade(STEEL, 0.35))
					tube("SiegeBore", 0.06, d * 0.72, len + 0.02, RUBBER)
				end
			else
				local d = if barrels == 1 then 1.0 else 0.78
				rod(ctx, gun, "LaunchTube", 0.24, d, Vector3.new(x, 0, front - 0.02), RUBBER)
				rod(ctx, gun, "RocketBody", 0.3, d * 0.76, Vector3.new(x, 0, front - 0.04), ROCKET)
				ball(ctx, gun, "RocketNose", d * 0.62, Vector3.new(x, 0, front - 0.16), FUEL)
			end
		end
		local side = podWidth / 2 - 0.42
		attach(ctx, gun, "Sight", Vector3.new(0.6, 0.42, 1.0), CFrame.new(side, podHeight / 2 + 0.18, -0.85), DARK)
		attach(ctx, gun, "SightLens", Vector3.new(0.46, 0.3, 0.3), CFrame.new(side, podHeight / 2 + 0.26, -1.3) * CFrame.Angles(math.rad(35), 0, 0), SENSOR, M.Neon)
		if rateTier >= 1 then
			bar(ctx, gun, "AmmoDrum", 0.5, 1.0, Vector3.new(-(podWidth / 2 + 0.6), 0, 0), shade(STEEL, 0.3))
		end
		return
	end

	-- Rookie: blaster barrels (or the Laser Gun), one per Extra Barrel, side by side exactly
	-- as far apart as the bullets they fire, out of one mantlet.
	local gun = gunFrame(ctx, turret, chassisId, Vector3.new(0, 0.55, -0.75), 0)
	local w = 0.5 + 0.03 * damage -- thicker with every Damage stack
	local gap = if spread then 0.42 else Config.Barrels.gap
	local collar = if barrels > 1 then math.min(w + 0.2, Config.Barrels.gap - 0.08) else w + 0.2 -- so side-by-side muzzles stay apart
	attach(ctx, gun, "Mantlet", Vector3.new(math.max(1.15, (barrels - 1) * gap + w + 0.4), 0.74, 0.8), CFrame.new(0, 0, 0), DARK)
	local len = R.BarrelLength * (if rangeTier >= 1 then 1.2 else 1)
	for i = 1, barrels do
		local offset = i - (barrels + 1) / 2
		local yaw = if spread then -math.rad(offset * Config.Barrels.spreadDegrees) else 0
		-- The barrel's own frame: -Z runs out along it from the mantlet's face.
		local aim = CFrame.new(offset * gap, 0, -0.3) * CFrame.Angles(0, yaw, 0)
		local function ring(name: string, length: number, d: number, z: number, color: Color3, material: Enum.Material?)
			attach(ctx, gun, name, Vector3.new(length, d, d), aim * CFrame.new(0, 0, -z) * AXIS_Z, color, material, SHAPE.Cylinder)
		end
		if weapon == "laser" then
			-- A white housing, then a glowing rod between two prongs, with the lens at the tip.
			ring("Barrel", len * 0.5, w + 0.12, len * 0.25, Color3.fromRGB(200, 204, 210))
			ring("LaserRod", len * 0.6, 0.26, len * 0.7, Color3.fromRGB(255, 40, 60), M.Neon)
			for _, x in { -1, 1 } do
				attach(ctx, gun, "LaserProng", Vector3.new(0.12, 0.3, len * 0.56), aim * CFrame.new(x * 0.26, 0, -len * 0.72), DARK)
			end
			ball(ctx, gun, "LaserLens", 0.42, (aim * CFrame.new(0, 0, -len * 1.0)).Position, Color3.fromRGB(255, 90, 100), M.Neon)
		else
			ring("Barrel", len + 0.1, w, len / 2, DARK)
			-- An amber energy coil behind a steel muzzle brake, the brightest thing on the robot.
			ring("Coil", 0.24, collar, len * 0.42, Color3.fromRGB(255, 210, 90), M.Neon)
			ring("Muzzle", 0.55, collar, len - 0.15, STEEL)
			if barrels <= 2 then
				ring("Sleeve", 0.8, w + 0.16, 0.45, shade(STEEL, 0.45)) -- the recoil sleeve
				ring("Bore", 0.06, w * 0.75, len + 0.13, RUBBER)
			end
		end
		if rateTier >= 1 then
			ring("CoolingRing", 0.16, collar + 0.04, len * 0.62, STEEL)
		end
	end
	if rangeTier >= 2 then
		rod(ctx, gun, "Scope", 1.4, 0.36, Vector3.new(0.62, 0.52, -0.1), DARK)
		rod(ctx, gun, "ScopeLens", 0.1, 0.28, Vector3.new(0.62, 0.52, -0.83), SENSOR, M.Neon)
	end
end

-- Boss parts (D74, D100) -------------------------------------------------------------
-- Each boss carries its trade, so you know from across the arena which one walked out of the
-- gate. Everything here stays inside its hit circle, because touching a boss is what hurts.

local function chimney(ctx: Ctx, at: Vector3, height: number, d: number)
	post(ctx, ctx.hull, "Chimney", height, d, at + Vector3.new(0, height / 2, 0), shade(STEEL, 0.5))
	post(ctx, ctx.hull, "ChimneyRim", 0.3, d + 0.22, at + Vector3.new(0, height - 0.1, 0), DARK)
	local throat = post(ctx, ctx.hull, "ChimneyGlow", 0.1, d * 0.76, at + Vector3.new(0, height + 0.06, 0), LAVA, M.Neon)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "ChimneySmoke"
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.EmissionDirection = Enum.NormalId.Right -- up: the way the post points
	smoke.Rate = 9
	smoke.Lifetime = NumberRange.new(1.8, 2.8)
	smoke.Speed = NumberRange.new(5, 8)
	smoke.SpreadAngle = Vector2.new(12, 12)
	smoke.Size = NumberSequence.new(d * ctx.s * 0.8, d * ctx.s * 2.4)
	smoke.Transparency = NumberSequence.new(0.45, 1)
	smoke.Color = ColorSequence.new(Color3.fromRGB(48, 44, 42), Color3.fromRGB(104, 100, 96))
	smoke.Rotation = NumberRange.new(0, 360)
	smoke.RotSpeed = NumberRange.new(-25, 25)
	smoke.Parent = throat
end

local function bossParts(ctx: Ctx, turret: BasePart, key: string)
	local hull = ctx.hull
	if key == "inferno" then
		-- A walking furnace: lava behind the plates, two chimneys, horns on the cowl and a
		-- barred firebox at the back.
		local slope = math.atan(1.2 / 3.6)
		attach(ctx, hull, "LavaCrack", Vector3.new(0.3, 0.06, 2.3), CFrame.new(0, -0.95, -1.55) * CFrame.Angles(-slope, 0, 0), LAVA, M.Neon)
		attach(ctx, hull, "Firebox", Vector3.new(1.3, 0.56, 0.12), CFrame.new(0, -0.8, 2.32), LAVA, M.Neon)
		for i = -1, 1 do
			attach(ctx, hull, "FireboxBar", Vector3.new(0.14, 0.7, 0.14), CFrame.new(i * 0.4, -0.8, 2.36), DARK)
		end
		for _, x in { -1, 1 } do
			for i, tilt in { 24, -20 } do
				attach(ctx, hull, "LavaCrack", Vector3.new(0.06, 0.14, 1.0), CFrame.new(x * 1.16, -0.2 - i * 0.36, 1.6) * CFrame.Angles(math.rad(tilt), 0, 0), LAVA, M.Neon)
			end
			chimney(ctx, Vector3.new(x * 1.08, -0.3, 2.02), 2.7, 0.56)
			attach(ctx, turret, "BrowHorn", Vector3.new(0.34, 1.15, 0.55), CFrame.new(x * 0.74, 1.22, 0.1) * CFrame.Angles(0, 0, math.rad(-20 * x)), shade(STEEL, 0.45), nil, SHAPE.Wedge)
		end
	elseif key == "forge" then
		-- A smithy on wheels: an anvil on the back deck, a chimney on one side of it and a
		-- coal forge with an open mouth on the other.
		attach(ctx, hull, "AnvilFoot", Vector3.new(1.1, 0.34, 0.9), CFrame.new(0, -0.32, 1.38), DARK)
		attach(ctx, hull, "AnvilWaist", Vector3.new(0.62, 0.5, 0.56), CFrame.new(0, 0.05, 1.38), DARK)
		attach(ctx, hull, "AnvilTop", Vector3.new(1.4, 0.42, 0.84), CFrame.new(0, 0.48, 1.38), shade(STEEL, 0.35))
		attach(ctx, hull, "AnvilHorn", Vector3.new(0.6, 0.34, 0.75), CFrame.lookAt(Vector3.new(1.05, 0.5, 1.38), Vector3.new(9, 0.5, 1.38)), shade(STEEL, 0.35), nil, SHAPE.Wedge)
		attach(ctx, hull, "Billet", Vector3.new(0.9, 0.14, 0.24), CFrame.new(-0.1, 0.75, 1.38) * CFrame.Angles(0, math.rad(14), 0), LAVA, M.Neon) -- the iron it is working on
		chimney(ctx, Vector3.new(-1.42, -0.52, 1.36), 2.5, 0.8)
		attach(ctx, hull, "CoalForge", Vector3.new(0.95, 0.8, 0.95), CFrame.new(1.45, -0.12, 1.3), shade(STEEL, 0.55), M.DiamondPlate)
		attach(ctx, hull, "ForgeMouth", Vector3.new(0.6, 0.44, 0.1), CFrame.new(1.45, -0.1, 1.8), LAVA, M.Neon)
		attach(ctx, hull, "Coals", Vector3.new(0.7, 0.14, 0.7), CFrame.new(1.45, 0.3, 1.3), LAVA, M.Neon)
	elseif key == "grinder" then
		-- A demolition machine: two toothed drums across the front that clients spin, held
		-- between hazard-striped arms, and a rusty hopper of scrap where the turret was.
		for i, d in { 1.5, 0.95 } do
			local at = if i == 1 then Vector3.new(0, GROUND + d / 2 + 0.12, -2.5) else Vector3.new(0, -0.42, -2.12)
			local drum = motorPart(ctx, hull, "Drum", Vector3.new(4.3, d - 0.24, d - 0.24), at, shade(STEEL, 0.45), M.Metal, SHAPE.Cylinder)
			for k = 0, 2 do -- each bar crosses the drum, so three make six rows of teeth
				attach(ctx, drum, "DrumTeeth", Vector3.new(4.1, d, 0.24), CFrame.Angles(k * math.pi / 3, 0, 0), BRIGHT)
			end
		end
		for _, x in { -1, 1 } do
			attach(ctx, hull, "DrumArm", Vector3.new(0.36, 1.7, 2.0), CFrame.new(x * 2.36, -1.12, -2.1), HAZARD, M.DiamondPlate)
			attach(ctx, hull, "ArmStripe", Vector3.new(0.4, 0.34, 1.5), CFrame.new(x * 2.36, -1.0, -2.1) * CFrame.Angles(math.rad(35), 0, 0), RUBBER)
		end
		attach(ctx, turret, "Hopper", Vector3.new(1.9, 1.0, 1.6), CFrame.new(0, 1.05, 0.35), HAZARD, M.CorrodedMetal)
		attach(ctx, turret, "HopperRim", Vector3.new(2.1, 0.2, 1.8), CFrame.new(0, 1.5, 0.35), DARK)
		for i, at in { Vector3.new(-0.5, 1.65, 0.1), Vector3.new(0.45, 1.7, 0.6), Vector3.new(0.35, 1.62, -0.1) } do
			attach(ctx, turret, "Scrap", Vector3.new(0.7, 0.45, 0.55), CFrame.new(at) * CFrame.Angles(i * 0.9, i * 1.7, 0.4), shade(STEEL, 0.2 * i), M.CorrodedMetal)
		end
	end
end

-- Level bands and upgrade parts, on each body's hard points -----------------------------

local function dressDeck(ctx: Ctx, turret: BasePart, build, body: Body, level: number, trim: Color3, paint: Color3, speedTier: number, round: boolean)
	local hull = ctx.hull
	local st = build.stacks
	local function pair(name: string, p: Plate, color: Color3, material: Enum.Material, shape: Enum.PartType?)
		for _, x in { -1, 1 } do
			attach(ctx, hull, name, p.size, CFrame.new(p.at.X * x, p.at.Y, p.at.Z), color, material, shape)
		end
	end
	-- Level bands: a glance tells you how far along a robot is.
	if level >= 20 then
		pair("Stripe", body.stripe, trim, M.Metal)
	end
	if level >= 40 then
		local b = body.bar
		attach(ctx, hull, "LightBar", Vector3.new(1.9, 0.34, 0.3), CFrame.new(b + Vector3.new(0, 0.12, 0)), DARK)
		for _, x in { -0.68, 0.68 } do
			attach(ctx, hull, "BeaconLamp", Vector3.new(0.42, 0.26, 0.34), CFrame.new(b + Vector3.new(x, 0.36, 0)), AMBER, M.Neon):SetAttribute("Blink", 0.8)
		end
	end
	if level >= 60 then
		attach(ctx, hull, "Hull", body.deck.size, CFrame.new(body.deck.at), paint:Lerp(DARK, 0.4), M.DiamondPlate)
	end
	if level >= 100 then
		pair("GoldTrim", body.trim, BRASS, M.Metal, if round then SHAPE.Cylinder else nil)
	end

	-- Armor Plating shows as plates (D33); Max HP as a battery and a frame.
	local armorStacks = st.stat_armor or 0
	local plate = shade(STEEL, 0.25)
	if armorStacks >= 1 then
		pair("SideArmor", body.side, plate, M.DiamondPlate, if round then SHAPE.Cylinder else nil)
	end
	if armorStacks >= 3 then
		attach(ctx, hull, "FrontArmor", body.nose.size, CFrame.new(body.nose.at) * CFrame.Angles(math.rad(18), 0, 0), plate, M.DiamondPlate)
	end
	if armorStacks >= 5 then
		attach(ctx, turret, "TurretArmor", body.bustle.size, CFrame.new(body.bustle.at), plate, M.DiamondPlate)
	end
	local hpTier = tier(st.stat_hp or 0, 3, 6)
	if hpTier >= 1 then
		attach(ctx, hull, "Battery", Vector3.new(1.5, 0.75, 0.6), CFrame.new(body.tail), Color3.fromRGB(58, 66, 60))
		attach(ctx, hull, "Charge", Vector3.new(0.8, 0.18, 0.1), CFrame.new(body.tail + Vector3.new(0, 0.12, 0.28)), Color3.fromRGB(110, 230, 120), M.Neon)
	end
	if hpTier >= 2 then
		for _, x in { -0.5, 0.5 } do
			attach(ctx, hull, "BatteryStrap", Vector3.new(0.14, 0.83, 0.68), CFrame.new(body.tail + Vector3.new(x, 0, 0)), BRASS)
		end
	end
	local pickup = st.stat_pickup or 0
	if pickup >= 2 then
		post(ctx, hull, "PickupMast", 2.2, 0.16, body.mast + Vector3.new(0, 0.95, 0), STEEL)
	end
	if pickup >= 4 then
		attach(ctx, hull, "MagnetDish", Vector3.new(0.2, 1.3, 1.3), CFrame.new(body.mast + Vector3.new(0, 2.05, 0)) * CFrame.Angles(math.rad(-35), 0, 0) * AXIS_Y, shade(STEEL, 0.1), nil, SHAPE.Cylinder)
	end
	if speedTier >= 2 then
		-- A wing over the tail.
		for _, x in { -0.85, 0.85 } do
			attach(ctx, hull, "WingPost", Vector3.new(0.16, 1.3, 0.4), CFrame.new(body.wing + Vector3.new(x, 0.55, 0.1)), DARK)
		end
		attach(ctx, hull, "Wing", Vector3.new(3.0, 0.14, 0.8), CFrame.new(body.wing + Vector3.new(0, 1.22, 0.2)) * CFrame.Angles(math.rad(-10), 0, 0), lighten(paint, 0.12))
	end
end

-- Body -------------------------------------------------------------------------

local function buildBody(model: Model, root: BasePart, build, color: Color3, scale: number, chassisId: string, level: number)
	local old = model:FindFirstChild("Body")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Body"
	local boss: string? = build.boss
	if boss then
		level = 0 -- the level look is a player's; a boss wears its own parts
	end
	local ctx: Ctx = { folder = folder, s = scale, lift = 0, root = root, hull = root, eyes = if boss then Color3.fromRGB(255, 46, 32) else SENSOR }
	ctx.root = frame(ctx, root, "Carriage", Vector3.zero)
	ctx.lift = (scale - 1) * R.BodyLift
	-- The body leans on its suspension about the root's centre; wheels stay on the ground.
	ctx.hull = frame(ctx, ctx.root, "Lean", Vector3.zero)
	local st = build.stacks
	-- Paint (D77): the player's colour on metal panels; trim is off-white on dark
	-- paint and near-black on light paint, like stencilled markings.
	local paint = color
	local bright = (color.R + color.G + color.B) / 3 > 0.55
	local trim = if bright then Color3.fromRGB(40, 40, 42) else Color3.fromRGB(222, 216, 200)
	local speedTier = tier(st.stat_speed or 0, 3, 6)
	local barrels = math.min(Config.Barrels.max, 1 + (st.stat_barrels or 0))
	local podWidth = 0.85 + barrels * Config.Barrels.gap

	local body: Body
	if chassisId == "bombard" then
		body = bombardBody(ctx, paint)
	elseif chassisId == "scorcher" then
		body = scorcherBody(ctx, paint, trim, speedTier)
	elseif chassisId == "brawler" then
		body = brawlerBody(ctx, paint, build.boss ~= "grinder")
	elseif chassisId == "bomber" then
		body = if build.small then bomberSmallBody(ctx, paint) else bomberBody(ctx, paint)
	else
		body = rookieBody(ctx, paint, trim, speedTier, barrels)
	end

	-- Turret: an invisible yaw frame on a Motor6D that every client turns toward the aim.
	local turret = frame(ctx, ctx.hull, "Turret", Vector3.new(0, body.turretY, 0))
	local crest, vent = turretTop(ctx, turret, chassisId, build, paint, podWidth)
	buildPrimary(ctx, turret, chassisId, build, body, paint, podWidth)
	dressDeck(ctx, turret, build, body, level, trim, paint, speedTier, chassisId == "bomber")

	if boss then
		bossParts(ctx, turret, boss)
	end

	-- The launcher covers the Bombard's turret, so its crest and vents ride on the launcher.
	local crown = if chassisId == "bombard" then folder:FindFirstChild("Gun") :: BasePart else turret
	if level >= 80 then
		attach(ctx, crown, "Crest", Vector3.new(0.2, 0.8, 1.3), CFrame.new(crest), trim, nil, SHAPE.Wedge)
	end
	-- Glowing vents: six Fire Rate cards, or one Overdrive (D110); three Overdrives run white-hot.
	local overdrive = tier(st.stat_overdrive or 0, 1, 3)
	if overdrive >= 1 or tier(st.stat_firerate or 0, 3, 6) >= 2 then
		local size = if overdrive >= 2 then Vector3.new(0.6, 0.34, 0.86) else Vector3.new(0.5, 0.2, 0.7)
		for _, x in { -1, 1 } do
			attach(ctx, crown, "HeatVent", size, CFrame.new(vent.X * x, vent.Y, vent.Z), if overdrive >= 2 then Color3.fromRGB(255, 226, 150) else Color3.fromRGB(255, 120, 40), M.Neon)
		end
	end
	if build.skill == "skl_flipper" then
		-- Flipper plate on the front, hinged at its back edge; clients kick it up on each flip (Flips).
		local hinge = motorPart(ctx, ctx.hull, "FlipperHub", Vector3.new(3.6, 0.36, 0.36), body.hinge, DARK, M.Metal, SHAPE.Cylinder)
		attach(ctx, hinge, "FlipperPlate", Vector3.new(3.8, 0.2, 1.5), CFrame.new(0, -0.05, -0.8) * CFrame.Angles(math.rad(-8), 0, 0), HAZARD, M.DiamondPlate)
		for _, x in { -1.2, 1.2 } do
			attach(ctx, hinge, "FlipperRam", Vector3.new(0.3, 0.24, 1.3), CFrame.new(x, 0.08, -0.6) * CFrame.Angles(math.rad(-8), 0, 0), STEEL)
		end
	end

	-- Mounts; the highest rank is the signature weapon (first one wins a tie).
	local signatureIndex, best = 0, 0
	for i, weaponId in build.mounts do
		if (st[weaponId] or 1) > best then
			signatureIndex, best = i, st[weaponId] or 1
		end
	end
	for i, weaponId in build.mounts do
		local socket = Config.MountSockets[i]
		buildMount(ctx, turret, body.sockets[socket], weaponId, st[weaponId] or 1, i == signatureIndex and #build.mounts > 1 and not boss, body.front, Stats.bodySize(build))
	end

	folder.Parent = model
end

-- (Re)builds every visible part for the robot's build, size, type and level.
function RobotBuilder.dress(model: Model, build, color: Color3, scale: number, chassisId: string, level: number)
	buildBody(model, model.PrimaryPart :: BasePart, build, color, scale, chassisId, level)
end

return RobotBuilder
