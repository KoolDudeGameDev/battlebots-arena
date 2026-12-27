-- The look of every cover piece (D107, vault 09-environment-bible.md sections 5, 8 and 9),
-- from primitives, on each client. The server keeps only the invisible shapes that robots
-- and shots meet, so what is drawn here has to agree with them: from the floor to 8 studs
-- nothing reaches more than half a stud past its shape, and a bullet stops where you see it
-- stop. Higher up, arches, crowns and cranes may overhang; those carry the "Overhead" tag
-- and CameraController sees through them.
-- tests/Scenery.spec.luau measures every piece of every map.
--
-- Values: the floor is the lightest, cover darker with a dark foot, hazards brightest, and
-- robots stay the most colourful things on the map. Shapes are few and big, because they
-- are seen from 20 to 80 studs away.

local SceneryPieces = {}

local M = Enum.Material
local SHAPE = Enum.PartType
local V, CF, ROT = Vector3.new, CFrame.new, CFrame.Angles
local PI, TAU = math.pi, math.pi * 2
local BLACK, WHITE = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local AXIS_Y = ROT(0, 0, PI / 2) -- a cylinder runs along X; this stands it up
local AXIS_Z = ROT(0, PI / 2, 0)

-- Paints ---------------------------------------------------------------------------------

type Paint = { color: Color3, material: Enum.Material }

local function paint(hex: number, material: Enum.Material): Paint
	return { color = Color3.fromRGB(bit32.rshift(hex, 16), bit32.band(bit32.rshift(hex, 8), 255), bit32.band(hex, 255)), material = material }
end

local STONE = paint(0x8C877C, M.Cobblestone) -- the old coliseum
local TRIM = paint(0x5F5B53, M.Slate) -- its footings, piers and copings
local PALE = paint(0xA8A294, M.Limestone) -- its columns
local MOSS = paint(0x55753C, M.LeafyGrass)
local BRONZE = paint(0x84A893, M.Metal) -- statues, gone green
local OLD_BRONZE = paint(0x5C7A69, M.Metal)
local CREAM = paint(0xE6DCC0, M.Fabric)
local BANNERS = { paint(0xB83A2E, M.Fabric), paint(0x2E5FB8, M.Fabric), paint(0xD6A62E, M.Fabric), paint(0x3E8E4A, M.Fabric) } -- east, south, west, north
local BARK = paint(0x6B4F35, M.Wood)
local TIMBER = paint(0x8A6A42, M.Wood)
local PLANKS = paint(0x6E5236, M.WoodPlanks)
local IRON = paint(0x575C64, M.Metal)
local DARK_IRON = paint(0x383B41, M.Metal)
local ORE = paint(0xFF8A2A, M.Neon)
local BASALT = paint(0x3A3533, M.Basalt)
local OBSIDIAN = paint(0x2B2533, M.Glass)
local CHAR = paint(0x26211F, M.Wood)
local LAVA = paint(0xFF6A1A, M.Neon)
local EMBER = paint(0xFFB347, M.Neon)
local STEEL = paint(0x5F6C79, M.DiamondPlate)
local DARK_STEEL = paint(0x3D454E, M.Metal)
local RUST = paint(0x7A4E32, M.CorrodedMetal)
local CONCRETE = paint(0x8F8A80, M.Concrete)
local BOXES_OF = { paint(0x2F6E8E, M.Metal), paint(0xA9452E, M.Metal), paint(0x5E7A3A, M.Metal) } -- shipping containers
local CARS = { paint(0x8E3A30, M.CorrodedMetal), paint(0x3A5A86, M.CorrodedMetal), paint(0xA59C88, M.CorrodedMetal), paint(0x4F6B46, M.CorrodedMetal), paint(0x6A6A70, M.CorrodedMetal), paint(0x97702F, M.CorrodedMetal) }
local YELLOW = paint(0xD9AC24, M.SmoothPlastic)
local INK = paint(0x17181A, M.SmoothPlastic)
local RUBBER = paint(0x29292D, M.SmoothPlastic)
local SODIUM = paint(0xFFC880, M.Neon)
local AMBER = paint(0xFFA028, M.Neon)
local WARM = paint(0xFFD9A0, M.Neon)
local CRACK = paint(0xFF7828, M.Neon)

-- What a piece is made of on this map: the same boulder stands on grass, granite and ash.
local ROCK: { [string]: Paint } = {
	grassland = paint(0x827E75, M.Slate),
	forge_highlands = paint(0x6F6A63, M.Slate),
	inferno_fields = paint(0x3A3533, M.Basalt),
	grinder_scrapyard = paint(0x7A756C, M.Slate),
}
local WALL: { [string]: Paint } = {
	arena_forge = paint(0x4A4541, M.Metal),
	arena_inferno = paint(0x2C2628, M.Basalt),
	arena_grinder = paint(0x4A4440, M.CorrodedMetal),
}
local PLAIN: { [string]: Paint } = { stone = STONE, metal = STEEL, scrap = RUST, obsidian = OBSIDIAN, wood = BARK }

-- Drawing --------------------------------------------------------------------------------

export type Moving = { at: Vector3, step: (t: number) -> () } -- t: seconds, the same on every client

local holder: Instance
local into: { BasePart } = {}
local moves: { Moving } = {}
local rng = Random.new(1)
local shadows = true
local SHADOW_SIZE = 1.6 -- a part casts a shadow only when two of its sides are at least this long

local function put(shape: Enum.PartType, size: Vector3, cf: CFrame, p: Paint): Part
	local part = Instance.new("Part")
	part.Name = "Scenery"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Shape = shape
	part.Size = size
	part.CFrame = cf
	part.Color = p.color
	part.Material = p.material
	local middle = size.X + size.Y + size.Z - math.max(size.X, size.Y, size.Z) - math.min(size.X, size.Y, size.Z)
	part.CastShadow = shadows and middle >= SHADOW_SIZE and p.material ~= M.Neon
	part.Parent = holder
	table.insert(into, part)
	return part
end

local function box(size: Vector3, cf: CFrame, p: Paint): Part
	return put(SHAPE.Block, size, cf, p)
end

-- Tall at its back (+Z), down to nothing at its front (-Z).
local function wedge(size: Vector3, cf: CFrame, p: Paint): Part
	return put(SHAPE.Wedge, size, cf, p)
end

local function ball(d: number, cf: CFrame, p: Paint): Part
	return put(SHAPE.Ball, V(d, d, d), cf, p)
end

-- These three stand on `foot`, a point on the ground or on top of something.
local function stand(size: Vector3, foot: CFrame, p: Paint): Part
	return box(size, foot * CF(0, size.Y / 2, 0), p)
end

local function post(h: number, r: number, foot: CFrame, p: Paint): Part
	return put(SHAPE.Cylinder, V(h, r * 2, r * 2), foot * CF(0, h / 2, 0) * AXIS_Y, p)
end

local function up(at: CFrame, y: number): CFrame
	return at * CF(0, y, 0)
end

-- A round bar lying along X.
local function log(length: number, r: number, cf: CFrame, p: Paint): Part
	return put(SHAPE.Cylinder, V(length, r * 2, r * 2), cf, p)
end

-- A place round the piece: X points outward.
local function around(at: CFrame, angle: number, out: number, y: number?): CFrame
	return at * ROT(0, angle, 0) * CF(out, y or 0, 0)
end

local function rnd(a: number, b: number): number
	return rng:NextNumber(a, b)
end

local function chance(p: number): boolean
	return rng:NextNumber(0, 1) < p
end

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

-- The same paint a little lighter or darker, so neighbours don't melt into one slab.
local function vary(p: Paint, by: number): Paint
	return { color = p.color:Lerp(if chance(0.5) then BLACK else WHITE, rnd(0, by)), material = p.material }
end

local function dark(p: Paint, by: number): Paint
	return { color = p.color:Lerp(BLACK, by), material = p.material }
end

local function overhead(part: BasePart): BasePart
	part:AddTag("Overhead")
	return part
end

local function lamp(host: Instance, p: Paint, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = p.color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = host
end

-- Turns parts together round cf's Y axis, `speed` radians a second.
local function spin(cf: CFrame, parts: { BasePart }, speed: number)
	local offsets: { CFrame } = {}
	for i, p in parts do
		offsets[i] = cf:ToObjectSpace(p.CFrame)
	end
	table.insert(moves, {
		at = cf.Position,
		step = function(t)
			local now = cf * ROT(0, t * speed % TAU, 0)
			for i, p in parts do
				p.CFrame = now * offsets[i]
			end
		end,
	})
end

-- The longer side along X: most pieces are drawn lengthways, whichever way they lie.
local function lengthways(at: CFrame, b: any): (CFrame, number, number)
	if b.hv > b.hu then
		return at * AXIS_Z, b.hv * 2, b.hu * 2
	end
	return at, b.hu * 2, b.hv * 2
end

-- Shared shapes ---------------------------------------------------------------------------

-- n crossing slabs make a column with 2n flat faces at distance r. Each slab picks its own
-- height, so the top steps down to the edges; even a flat top steps a hair, or it flickers.
-- Returns the height of each slab.
local function facets(at: CFrame, r: number, n: number, height: () -> number, p: Paint): { number }
	local side = 2 * r * math.tan(PI / (2 * n))
	local tops = {}
	for i = 1, n do
		local step = i * 0.03
		tops[i] = math.round(height() * 4) / 4 + step
		stand(V(2 * r, tops[i] + step, side), at * ROT(0, i * PI / n, 0) * CF(0, -step, 0), vary(p, 0.1))
	end
	return tops
end

-- How many slabs keep the corners inside the half-stud rule.
local function slabs(r: number): number
	local n = 3
	while r / math.cos(PI / (2 * n)) - r > 0.42 do
		n += 1
	end
	return n
end

local function flat(h: number): () -> number
	return function()
		return h
	end
end

-- Jagged rock on a round footprint: flat faces at the foot, climbing to the middle, broken
-- blocks on top. Returns its frame and the height of each slab, for veins.
local function crag(at: CFrame, r: number, h: number, p: Paint): (CFrame, { number })
	at *= ROT(0, rnd(0, TAU), 0)
	local n = slabs(r)
	post(1.1, r + 0.44, at, dark(p, 0.3))
	local tops = facets(at, r, n, function()
		return math.max(h * rnd(0.5, 0.82), math.min(h, 4.5))
	end, p)
	if r > 6 then
		facets(at * ROT(0, 0.35, 0), r * 0.68, 4, function()
			return h * rnd(0.88, 1.15)
		end, p)
	end
	for i = 1, if r > 6 then 4 else 2 do
		local size = r * rnd(0.55, 0.85)
		local spot = around(at, i * 2.4, r * rnd(0.05, 0.3), h * rnd(0.72, 0.95))
		box(V(size, h * rnd(0.35, 0.55), size * rnd(0.7, 1)), spot * ROT(rnd(-0.35, 0.35), rnd(0, 3), rnd(-0.35, 0.35)), vary(p, 0.14))
	end
	return at, tops
end

-- Ore glowing in cracks, high enough (9 studs) that nobody takes it for fire on the floor.
local function veins(at: CFrame, r: number, tops: { number }, count: number)
	local n = #tops
	for _ = 1, count do
		local side = rng:NextInteger(1, 2 * n)
		local top = tops[(side - 1) % n + 1]
		if top > 11 then
			local face = around(at, side * PI / n, r, rnd(10.6, math.max(10.6, top - 1.6)))
			box(V(0.36, rnd(2.6, 5), 0.8), face * CF(0, 0, rnd(-1, 1)) * ROT(rnd(-0.7, 0.7), 0, 0), ORE)
		end
	end
end

-- A pile of cut blocks or scrap that fills a round footprint.
local function pile(at: CFrame, r: number, h: number, paints: { Paint })
	at *= ROT(0, rnd(0, TAU), 0)
	facets(at, r * 0.86, 3, function()
		return h * rnd(0.72, 0.84)
	end, dark(paints[1], 0.25))
	for i = 1, 5 do
		local cf = around(at, i * TAU / 5 + rnd(-0.1, 0.1), r * 0.54)
		local tall = math.round(h * rnd(0.45, 0.85) * 4) / 4 + 0.14 + i * 0.02 -- between the slabs' own steps
		stand(V(r * 0.88, tall, r * rnd(0.72, 0.82)), cf, vary(pick(paints), 0.12))
	end
	for i = 1, 2 do
		local size = r * rnd(0.55, 0.8)
		box(V(size, h * rnd(0.25, 0.4), size * rnd(0.6, 1)), around(at, i * 2.8, r * 0.25, h * rnd(0.8, 1)) * ROT(rnd(-0.4, 0.4), rnd(0, 3), rnd(-0.4, 0.4)), vary(pick(paints), 0.14))
	end
end

-- Grassland: the old coliseum, long after the crowds left -----------------------------------

-- `face` sits at the top edge of a wall with Z pointing out of it.
local function ivy(face: CFrame, wide: number, drop: number)
	box(V(wide, drop, 0.44), face * CF(0, 0.25 - drop / 2, 0), vary(MOSS, 0.12))
	box(V(wide * 0.6, drop * 0.55, 0.72), face * CF(wide * 0.4, 0.3 - drop * 0.28, 0), vary(MOSS, 0.12))
end

local function ruinWall(at: CFrame, b: any)
	local long, thick
	at, long, thick = lengthways(at, b)
	local h = b.h
	local bays = math.max(2, math.round(long / 10))
	local w = long / bays
	stand(V(long + 0.7, 1.2, thick + 0.7), at, TRIM)
	for i = 1, bays do
		local x = (i - 0.5) * w - long / 2
		local drop = pick({ 0, 0, 0, 1.1, 1.9 }) -- some bays have lost their top courses
		local top = h - drop
		stand(V(w, top, thick), at * CF(x, 0, 0), vary(STONE, 0.1))
		if drop == 0 then
			stand(V(w - 1.4, 0.6, thick + 0.6), at * CF(x, h, 0), TRIM)
			for _, s in { -1, 1 } do
				if chance(0.7) then
					stand(V(w * 0.27, 1.4, thick), at * CF(x + s * w * 0.24, h + 0.6, 0), vary(STONE, 0.1))
				end
			end
		else
			box(V(w * 0.45, 1, thick * 0.8), at * CF(x + rnd(-0.2, 0.2) * w, top + 0.35, 0) * ROT(rnd(-0.1, 0.1), rnd(-0.3, 0.3), rnd(-0.25, 0.25)), vary(STONE, 0.14))
		end
		if chance(0.55) then
			local s = pick({ -1, 1 })
			ivy(at * CF(x + rnd(-0.2, 0.2) * w, top, s * thick / 2) * ROT(0, if s < 0 then PI else 0, 0), rnd(2, 3.6), rnd(2, h * 0.65))
		end
	end
	for i = 0, bays do
		stand(V(1.8, h + 0.3, thick + 0.9), at * CF(math.clamp(i * w - long / 2, 0.5 - long / 2, long / 2 - 0.5), 0, 0), vary(TRIM, 0.08))
	end
end

local function pedestal(at: CFrame, w: number, d: number, h: number)
	stand(V(w + 0.8, 1.3, d + 0.8), at, TRIM)
	stand(V(w, h - 1.6, d), up(at, 0.8), vary(STONE, 0.08))
	stand(V(w + 0.8, 0.9, d + 0.8), up(at, h - 0.9), TRIM)
end

local function banner(face: CFrame, wide: number, drop: number, cloth: Paint)
	log(wide + 0.8, 0.2, face * CF(0, 0, 0.18), OLD_BRONZE)
	box(V(wide, drop, 0.16), face * CF(0, -drop / 2, 0.2), cloth)
	box(V(wide * 0.36, wide * 0.36, 0.2), face * CF(0, -drop * 0.4, 0.2) * ROT(0, 0, PI / 4), CREAM)
	box(V(wide + 0.04, 0.5, 0.2), face * CF(0, 0.5 - drop, 0.2), CREAM)
end

local function gatePier(at: CFrame, b: any)
	local w, d, h = b.hu * 2, b.hv * 2, b.h
	local p = at.Position
	local onX = math.abs(p.X) > math.abs(p.Z)
	local cloth = BANNERS[if onX then (if p.X > 0 then 1 else 3) else (if p.Z > 0 then 2 else 4)]
	pedestal(at, w, d, h)
	stand(V(w - 1, 2.2, d - 0.6), up(at, h), vary(STONE, 0.08))
	banner(at * CF(-w / 2, h - 1.6, 0) * ROT(0, -PI / 2, 0), 3.6, 7.6, cloth) -- toward the plaza
	-- Each pier carries its half of the arch, to the middle of the gate.
	local middle = at:PointToObjectSpace(V(if onX then p.X else 0, 0, if onX then 0 else p.Z)).Z
	local side = math.sign(middle)
	local function beam(wide: number, tall: number, y: number, back: number, stop: number, stone: Paint)
		local reach = math.abs(middle) - stop
		overhead(box(V(wide, tall, reach + back), at * CF(0, h + y, side * (reach - back) / 2), stone))
	end
	beam(w - 3, 2.8, 3.6, d / 2 - 0.6, 0.2, vary(STONE, 0.08))
	beam(w - 2.2, 0.7, 5.3, d / 2 - 0.2, 0, TRIM)
	overhead(wedge(V(w - 3.4, 3.4, 4.4), at * CF(0, h + 0.5, side * (d / 2 + 2)) * ROT(PI, if side > 0 then 0 else PI, 0), vary(STONE, 0.08)))
	if side > 0 then -- the keystone, with the side's colours and a lantern
		local key = up(at * CF(0, 0, middle), h + 1.6)
		overhead(stand(V(w - 1.8, 5.2, 3), key, TRIM))
		for _, s in { -1, 1 } do
			overhead(box(V(0.3, 2, 2), key * CF(s * (w - 1.8) / 2, 2.6, 0) * ROT(PI / 4, 0, 0), cloth))
		end
		lamp(overhead(stand(V(1, 1.4, 1), up(key, -1.4), WARM)), WARM, 16, 1.2)
	end
end

local function drumStack(at: CFrame, r: number, h: number) -- a fluted column, snapped off
	facets(at, r, 4, flat(h), PALE)
	facets(at * CF(rnd(-0.3, 0.3), h, 0) * ROT(rnd(0.06, 0.16), rnd(0, 3), 0), r * 0.94, 4, flat(rnd(0.8, 1.6)), PALE)
end

-- The league's first champion, a boxy old gladiator, 26 studs tall (bible 5.1).
local function champion(at: CFrame)
	local function part(size: Vector3, x: number, y: number, z: number, p: Paint?, turn: CFrame?): BasePart
		return overhead(box(size, at * CF(x, y, z) * (turn or CFrame.identity), p or vary(BRONZE, 0.07)))
	end
	for _, s in { -1, 1 } do
		part(V(3, 1.5, 4.6), s * 2, 0.75, -0.3, OLD_BRONZE)
		part(V(2.4, 6.6, 2.8), s * 2, 4.4, 0)
		part(V(2.8, 1.4, 3.3), s * 2, 4.6, -0.1, OLD_BRONZE) -- knee
		part(V(3.2, 3.2, 4), s * 5.3, 15.4, 0) -- shoulder
	end
	part(V(6.6, 2.2, 3.8), 0, 8.4, 0, OLD_BRONZE)
	part(V(5, 1.4, 3.2), 0, 10, 0)
	part(V(7.8, 5.4, 4.8), 0, 13.2, 0)
	part(V(4.6, 2.8, 0.6), 0, 13.8, -2.5, OLD_BRONZE) -- chest plate
	part(V(3.4, 3.2, 3.4), 0, 17.4, 0)
	part(V(2.7, 0.8, 0.4), 0, 17.6, -1.7, paint(0x173A40, M.Glass)) -- the visor, long dark
	part(V(0.7, 1.7, 3.8), 0, 19.6, 0.1, OLD_BRONZE)
	part(V(1.9, 5, 2.2), -5.6, 11.8, -0.2) -- shield arm
	part(V(1.8, 1.8, 4.4), -5.6, 9.8, -2.4)
	overhead(log(0.8, 3.7, at * CF(-5.6, 10.6, -4.8) * AXIS_Z, vary(BRONZE, 0.07)))
	overhead(log(1.1, 1.3, at * CF(-5.6, 10.6, -5.05) * AXIS_Z, OLD_BRONZE))
	part(V(2, 6, 2.2), 6, 18.6, 0, nil, ROT(0, 0, -0.12)) -- sword arm, raised
	part(V(2.2, 2, 2.4), 6.5, 22, 0, OLD_BRONZE)
	part(V(4.2, 0.7, 1), 6.5, 23.3, 0, OLD_BRONZE)
	part(V(1.4, 10.4, 0.5), 6.5, 28.6, 0)
end

local LEAVES = { paint(0x5C9A3E, M.LeafyGrass), paint(0xA86A32, M.LeafyGrass), paint(0xC09A34, M.LeafyGrass), paint(0x3A7A42, M.LeafyGrass) } -- one per corner oak

local function crown(d: number, cf: CFrame, p: Paint): BasePart
	local part = ball(d, cf, p)
	part:AddTag("Canopy") -- sways when a shot hits the trunk
	return overhead(part)
end

local PIECES: { [string]: (at: CFrame, p: any, map: any) -> () } = {}

for _, name in { "GatehouseWall", "GatehouseInnerArm", "GatehouseOuterArm", "BastionArmX", "BastionArmZ", "CollapsedArenaWall" } do
	PIECES[name] = ruinWall
end
PIECES.GatePier = gatePier

function PIECES.ColumnStump(at, b)
	pedestal(at, b.hu * 2, b.hv * 2, b.h)
	drumStack(up(at, b.h), 2.3, rnd(2.5, 6))
end

function PIECES.FallenDrum(at, c)
	local leaning = at * ROT(rnd(-0.05, 0.05), rnd(0, 3), rnd(-0.05, 0.05)) * CF(0, -0.15, 0)
	facets(leaning, c.r, 4, flat(c.h * 0.8), PALE)
	post(0.5, c.r - 0.25, up(leaning, c.h * 0.8), dark(PALE, 0.12))
	post(0.3, c.r * 0.6, up(leaning, c.h * 0.8 + 0.4), MOSS)
end

function PIECES.ColumnBase(at, c)
	post(1.3, c.r + 0.4, at, TRIM)
	post(0.9, c.r + 0.1, up(at, 1.3), PALE)
	facets(up(at, 1.5), c.r - 0.3, 5, function()
		return c.h * rnd(0.5, 0.85)
	end, PALE)
	for i = 1, 2 do
		box(V(2.6, 1.6, 2.2), around(at, i * 2.6, 2.4, c.h * 0.95) * ROT(rnd(-0.4, 0.4), rnd(0, 3), rnd(-0.3, 0.3)), vary(PALE, 0.12))
	end
	post(0.3, c.r * 0.45, up(at, c.h * 0.85 + 1.5), MOSS)
end

function PIECES.WatchtowerStump(at, c)
	local r, h = c.r, c.h
	at *= ROT(0, rnd(0, TAU), 0)
	post(1.4, r + 0.4, at, TRIM)
	post(h - 1.6, r, at, vary(STONE, 0.06))
	post(0.6, r + 0.25, up(at, 5.4), TRIM)
	post(0.1, r - 1.2, up(at, h - 1.6), INK) -- hollow
	for i = 1, 7 do
		local tall = rnd(0.7, 3.6)
		stand(V(1.5, tall, TAU * r / 7 * 0.74), around(at, i * TAU / 7, r - 0.8, h - 1.6), vary(STONE, 0.12))
	end
	for _, a in { 0.45, 0.45 + PI } do
		box(V(0.3, 2.2, 0.8), around(at, a, r, 3.9), INK)
	end
	ivy(around(at, 2, r - 0.15, h - 2) * ROT(0, PI / 2, 0), 1.9, rnd(2.5, 4))
end

-- Pieces of the champion's twin: a fist, or the shield it dropped.
function PIECES.StatueFragment(at, c)
	at *= ROT(0, rnd(0, TAU), 0)
	facets(at, c.r - 0.1, 3, function()
		return rnd(0.8, 1.5)
	end, vary(STONE, 0.1))
	if (c.x > 0) == (c.z > 0) then
		local wrist = at * ROT(0.05, 0, 0.04)
		facets(up(wrist, 0.6), 2, 3, flat(1.6), OLD_BRONZE)
		stand(V(4.6, 3.3, 4.4), up(wrist, 1.3), vary(BRONZE, 0.06))
		for i = -1.5, 1.5 do
			box(V(1.04, 1.5, 1.7), wrist * CF(i * 1.1, 4.4, -1.4), vary(BRONZE, 0.12))
		end
		box(V(0.9, 1.4, 2.4), wrist * CF(2.3, 3, 0.3), OLD_BRONZE)
	else
		stand(V(4.8, 3.4, 4), at * CF(0, 0.6, 0.4), vary(STONE, 0.1))
		local shield = at * CF(0, 2.7, -1.5) * ROT(-0.42, 0, 0) * AXIS_Z
		log(0.7, 2.6, shield, vary(BRONZE, 0.06))
		log(1, 1.1, shield, OLD_BRONZE)
		box(V(0.9, 5, 0.7), shield, OLD_BRONZE)
	end
end

function PIECES.RubblePile(at, c)
	pile(at, c.r, c.h, { STONE, STONE, TRIM, PALE })
end

function PIECES.Boulder(at, c, map)
	crag(at, c.r, c.h, ROCK[map.name])
end

function PIECES.ChampionPlinth(at, c)
	post(1.4, c.r + 0.45, at, TRIM)
	post(1, c.r + 0.2, up(at, 1.4), PALE)
	facets(at, c.r - 0.05, 5, flat(c.h - 0.9), STONE)
	post(0.9, c.r + 0.4, up(at, c.h - 0.9), TRIM)
	for i = 0, 3 do
		local face = around(at, i * PI / 2, c.r, 4.4)
		box(V(0.3, 2.4, 3.6), face, OLD_BRONZE)
		box(V(0.36, 0.25, 2.8), face * CF(0, 0.5, 0), paint(0x2A8C98, M.Neon))
	end
	champion(up(at, c.h))
end

function PIECES.Tree(at, c)
	at *= ROT(0, rnd(0, TAU), 0)
	local height = rnd(12, 14.5) -- crowns start above 8 studs, clear of the robots
	post(1.2, c.r + 0.35, at, dark(BARK, 0.15))
	post(height, c.r, at, vary(BARK, 0.12))
	local green = vary(LEAVES[1], 0.14)
	if chance(0.35) then -- pine: stacked, shrinking tiers
		green = dark(green, 0.28)
		for i = 0, 3 do
			local tier = post(2.4, 4.3 - i, up(at, height - 4 + i * 2.5), vary(green, 0.08))
			tier:AddTag("Canopy")
			overhead(tier)
		end
	else -- broadleaf: a dark skirt, a lighter top
		for i = 1, 3 do
			crown(rnd(6, 7.4), around(at, i * TAU / 3, 2.4, height + rnd(0, 1)), vary(dark(green, 0.12), 0.08))
		end
		crown(rnd(6.6, 8.4), up(at, height + 3.2), { color = green.color:Lerp(WHITE, 0.08), material = green.material })
	end
end

function PIECES.SentinelOakTrunk(at, c)
	local leaf = LEAVES[if c.x > 0 then (if c.z > 0 then 1 else 2) else (if c.z > 0 then 4 else 3)]
	facets(at, c.r, 4, function()
		return rnd(3, 9)
	end, dark(BARK, 0.12))
	facets(at * ROT(0, 0.4, 0), c.r * 0.78, 4, flat(c.h + 5), BARK)
	for i = 1, 5 do
		local a = i * TAU / 5
		overhead(log(13, 1, around(at, a, 4.6, c.h + 5.4) * ROT(0, 0, 0.7), BARK))
		crown(rnd(15, 18), around(at, a, 9.5, 27 + rnd(-2, 2)), vary(dark(leaf, 0.1), 0.08))
	end
	crown(21, up(at, 33), vary(leaf, 0.05))
	crown(12, around(at, 1, 5, 41), { color = leaf.color:Lerp(WHITE, 0.1), material = leaf.material })
end

-- Forge Highlands: a quarry over the fallen Titan -------------------------------------------

-- An open wagon on four wheels, length along X.
local function wagon(at: CFrame, long: number, wide: number, h: number, body: Paint)
	stand(V(long * 0.94, h * 0.16, wide * 0.7), up(at, h * 0.2), DARK_IRON)
	stand(V(long, h * 0.5, wide), up(at, h * 0.32), body)
	stand(V(long + 0.4, h * 0.1, wide + 0.5), up(at, h * 0.76), DARK_IRON)
	for _, x in { -0.32, 0, 0.32 } do
		stand(V(0.5, h * 0.46, wide + 0.35), at * CF(x * long, h * 0.3, 0), dark(body, 0.25))
	end
	for _, x in { -0.3, 0.3 } do
		log(wide * 0.98, h * 0.18, at * CF(x * long, h * 0.18, 0) * AXIS_Z, DARK_IRON)
	end
	for i = -1, 1 do
		box(V(long * 0.36, h * 0.3, wide * 0.7), at * CF(i * long * 0.27, h * 0.86, 0) * ROT(rnd(-0.3, 0.3), rnd(-0.5, 0.5), rnd(-0.3, 0.3)), vary(ROCK.forge_highlands, 0.14))
	end
	box(V(0.9, 0.9, 0.9), at * CF(rnd(-0.2, 0.2) * long, h * 1.02, 0) * ROT(0.6, 0.4, 0), ORE)
end

function PIECES.OreCart(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	wagon(at, long, wide, b.h, RUST)
end

function PIECES.DerailedOreTrain(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	local each = long / 3
	for i, lean in { 0, 0.05, -0.04 } do
		wagon(at * CF((i - 2) * each, 0, 0) * ROT(lean, 0, 0), each - 0.9, wide - 0.2, b.h * 0.92, if i == 2 then IRON else RUST)
	end
	log(long - 1, 0.35, up(at, 1.8), DARK_IRON) -- couplings
end

function PIECES.AxisRidge(at, b, map)
	local rock = ROCK[map.name]
	local long, wide
	at, long, wide = lengthways(at, b)
	local n = math.round(long / 8)
	local w = long / n
	for i = 1, n do
		local x = (i - 0.5) * w - long / 2
		local big = i % 2 -- neighbours never share a face
		stand(V(w + 0.6, b.h * (rnd(0.6, 0.71) + big * 0.14), wide + rnd(0.1, 0.4) + big * 0.4), at * CF(x, 0, 0), vary(rock, 0.1))
		stand(V(w * rnd(0.6, 0.9), b.h * rnd(0.95, 1.25), wide * rnd(0.45, 0.7)), at * CF(x + rnd(-1, 1), 0, rnd(-1, 1)) * ROT(rnd(-0.05, 0.05), rnd(-0.2, 0.2), rnd(-0.05, 0.05)), vary(rock, 0.14))
		if i % 2 == 0 then
			box(V(0.5, rnd(2, 3.4), wide + 0.9), at * CF(x, 9.6, 0) * ROT(0, 0, rnd(-0.6, 0.6)), ORE)
		end
	end
	-- The rail line along its foot (floor detail).
	for _, z in { 2, 4.4 } do
		box(V(long + 6, 0.24, 0.3), at * CF(0, 0.2, wide / 2 + z), DARK_IRON)
	end
	for x = -long / 2, long / 2, 5 do
		box(V(1, 0.14, 4), at * CF(x, 0.07, wide / 2 + 3.2), PLANKS)
	end
end

local function massif(at: CFrame, c: any, map: any)
	local frame, tops = crag(at, c.r, c.h, ROCK[map.name])
	veins(frame, c.r, tops, if c.r > 12 then 9 else 4)
end
for _, name in { "MassifShoulder", "MassifSpur", "SideMassif" } do
	PIECES[name] = massif
end

function PIECES.MassifCore(at, c, map)
	massif(at, c, map)
	-- A miners' platform hanging off the side that faces the plaza.
	local face = CFrame.lookAt(at.Position, V(0, at.Position.Y, 0)) * CF(0, 12.6, -c.r - 1.6)
	overhead(box(V(10, 0.5, 4.4), face, PLANKS))
	for _, x in { -4, 4 } do
		overhead(box(V(0.6, 5.6, 0.6), face * CF(x, -2, 1.6) * ROT(0.7, 0, 0), TIMBER))
		overhead(box(V(0.5, 3, 0.5), face * CF(x, 1.7, -1.8), TIMBER))
	end
	overhead(box(V(8.6, 0.35, 0.35), face * CF(0, 2.8, -1.8), TIMBER))
	lamp(overhead(box(V(0.8, 1.1, 0.8), face * CF(4, 3.6, -1.8), WARM)), WARM, 14, 1)
end

function PIECES.RockSpire(at, c, map)
	local rock = ROCK[map.name]
	at *= ROT(0, rnd(0, TAU), 0)
	facets(at, c.r, 4, function()
		return c.h * rnd(0.42, 0.62)
	end, rock)
	facets(up(at, c.h * 0.3) * ROT(rnd(-0.06, 0.06), 0.5, rnd(-0.06, 0.06)), c.r * 0.72, 3, function()
		return c.h * rnd(0.4, 0.6)
	end, rock)
	local tip = up(at, c.h * 0.65) * ROT(rnd(-0.1, 0.1), 1, rnd(-0.1, 0.1))
	stand(V(c.r * 0.95, c.h * 0.6, c.r * 0.85), tip, vary(rock, 0.1))
	wedge(V(c.r * 0.95, c.h * 0.22, c.r * 0.85), up(tip, c.h * 0.71), vary(rock, 0.1))
end

function PIECES.OrePile(at, c)
	pile(at, c.r, c.h * 0.86, { ROCK.forge_highlands, dark(ROCK.forge_highlands, 0.2) })
	for i = 1, 4 do
		box(V(1, 0.9, 1), around(at, i * 1.7, c.r * 0.5, c.h * 0.74) * ROT(rnd(0, 1), rnd(0, 3), rnd(0, 1)), ORE)
	end
end

function PIECES.QuarryAnvil(at, b)
	local w, d, h = b.hu * 2, b.hv * 2, b.h
	stand(V(w + 0.4, h * 0.26, d + 0.4), at, DARK_IRON)
	stand(V(w - 0.8, h * 0.4, d - 0.8), up(at, h * 0.2), IRON)
	stand(V(w + 0.8, h * 0.4, d + 0.8), up(at, h * 0.6), vary(IRON, 0.06))
	stand(V(w * 0.8, 0.2, d * 0.3), up(at, h), ORE)
end

function PIECES.TimberStack(at, b)
	local w, h = b.hu * 2, b.h
	stand(V(w - 1.3, h - 1.2, w - 1.3), at, dark(PLANKS, 0.5)) -- the dark between the logs
	for layer = 0, 3 do
		local turned = at * ROT(0, layer * PI / 2, 0)
		for i = -1.5, 1.5 do
			log(w + 0.6, w / 8, turned * CF(0, w / 8 + layer * h / 4, i * w / 4), vary(TIMBER, 0.14))
		end
	end
end

function PIECES.TitanHammerhead(at, b)
	local w, d, h = b.hu * 2, b.hv * 2, b.h
	stand(V(w, h * 0.86, d * 0.7), at, IRON)
	for _, s in { -1, 1 } do -- the two striking faces
		stand(V(w + 0.6, h, d * 0.2), at * CF(0, 0, s * d * 0.4), vary(DARK_IRON, 0.06))
		stand(V(w + 0.2, h * 0.9, 0.5), at * CF(0, 0, s * d * 0.27), ORE) -- still hot inside
	end
	stand(V(w * 0.42, 1.8, d * 0.42), up(at, h * 0.86), DARK_IRON)
	-- The haft, rising to 40 studs.
	local haft = up(at, h * 0.8) * ROT(0, 0, math.rad(-40))
	overhead(post(38, 1.5, haft, vary(PLANKS, 0.06)))
	for _, y in { 6, 14, 22 } do
		overhead(post(1.4, 1.75, up(haft, y), DARK_IRON))
	end
	overhead(post(7, 1.7, up(haft, 28), dark(BARK, 0.45))) -- the grip
	overhead(post(1.6, 2.1, up(haft, 37), DARK_IRON))
	for i = 1, 7 do -- the ground it split
		local a = i * TAU / 7 + rnd(-0.2, 0.2)
		local crack = around(at, a, 0, 0.05)
		box(V(rnd(7, 12), 0.08, 0.5), crack * CF(12, 0, 0), ORE)
		box(V(rnd(3, 6), 0.08, 0.35), crack * CF(18.5, 0, 0.8) * ROT(0, rnd(-0.5, 0.5), 0), ORE)
	end
end

-- Inferno Fields: what the Giant's death did to the meadow ------------------------------------

local function fire(cf: CFrame, r: number) -- a bowl of fire
	post(0.9, r, cf, DARK_IRON)
	local flame = ball(r * 1.5, up(cf, 1), EMBER)
	ball(r, up(cf, 1.8), LAVA)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/fire_main.dds"
	e.Rate = 10
	e.Lifetime = NumberRange.new(0.5, 0.9)
	e.Speed = NumberRange.new(3, 6)
	e.Size = NumberSequence.new(r * 1.4, 0.3)
	e.LightEmission = 1
	e.Color = ColorSequence.new(Color3.fromRGB(255, 220, 130), Color3.fromRGB(255, 80, 20))
	e.Parent = flame
	lamp(flame, EMBER, 18, 1.5)
end

function PIECES.BridgeParapet(at, b)
	local long, thick
	at, long, thick = lengthways(at, b)
	local carved = math.abs(b.ux) > 0.99 or math.abs(b.uz) > 0.99 -- the League's causeways; the diagonal steps are rough lava
	local n = math.round(long / 8)
	local w = long / n
	if carved then
		stand(V(long + 0.5, 0.9, thick + 0.8), at, dark(BASALT, 0.3))
		stand(V(long, b.h - 0.7, thick - 0.2), at, OBSIDIAN)
		stand(V(long + 0.3, 0.8, thick + 0.4), up(at, b.h - 0.8), BASALT)
		for i = 0, n do
			stand(V(1.8, b.h + 0.5, thick + 0.94), at * CF(math.clamp(i * w - long / 2, 0.6 - long / 2, long / 2 - 0.6), 0, 0), vary(BASALT, 0.08))
		end
		local out = if (at * CF(1, 0, 0)).Position.Magnitude > at.Position.Magnitude then 1 else -1
		local pillar = at * CF(out * (long / 2 - 1.4), 0, 0)
		stand(V(2.6, 8.6, 2.6), pillar, BASALT)
		fire(up(pillar, 8.6), 1.7)
	else
		for i = 1, n do
			stand(V(w + 0.5, b.h * rnd(0.85, 1.15), thick + rnd(-0.1, 0.8)), at * CF((i - 0.5) * w - long / 2, 0, 0) * ROT(0, rnd(-0.03, 0.03), 0), vary(BASALT, 0.14))
			if i % 2 == 0 then
				box(V(1.2, rnd(1.2, 2), 0.8), at * CF((i - 0.5) * w - long / 2, b.h + 0.6, 0) * ROT(0, 0.5, rnd(-0.4, 0.4)), vary(OBSIDIAN, 0.1))
			end
		end
		box(V(long, 0.3, thick + 0.9), up(at, 0.4), LAVA)
	end
end

-- Six-sided columns in a row, like a cooled lava flow's edge.
function PIECES.BasaltDike(at, b)
	local long, thick
	at, long, thick = lengthways(at, b)
	stand(V(long, b.h * 0.7, thick * 0.6), at, dark(BASALT, 0.35))
	local n = math.round(long / 3.4)
	for i = 1, n do
		local x = (i - 0.5) * long / n - long / 2
		stand(V(3.1, b.h * (rnd(0.75, 0.97) + i % 2 * 0.25), 3.1), at * CF(x, 0, (i % 2 - 0.5) * 0.4) * ROT(0, i * 0.52, 0), vary(BASALT, 0.16))
	end
end

function PIECES.BasaltColumn(at, c)
	at *= ROT(0, rnd(0, TAU), 0)
	post(0.35, c.r + 0.35, at, LAVA) -- lava glowing round the foot
	for i = 1, 6 do
		local a = i * TAU / 6
		stand(V(c.r * 0.95, c.h * rnd(0.55, 0.95), c.r * 0.95), around(at, a, c.r * 0.52), vary(BASALT, 0.14))
	end
	facets(at, c.r * 0.55, 3, flat(c.h * 1.1), OBSIDIAN)
	post(0.3, c.r * 0.35, up(at, c.h * 1.1), LAVA)
end

-- Shards of black glass leaning apart.
function PIECES.ObsidianSpire(at, c)
	at *= ROT(0, rnd(0, TAU), 0)
	post(0.3, c.r + 0.2, at, dark(LAVA, 0.25))
	facets(at, c.r * 0.86, 3, function()
		return c.h * rnd(0.28, 0.42)
	end, OBSIDIAN)
	for i = 0, 5 do
		local tall = if i == 0 then c.h * 1.15 else c.h * rnd(0.5, 0.85)
		local w = if i == 0 then c.r * 0.95 else c.r * rnd(0.55, 0.7)
		local cf = if i == 0 then at else around(at, i * TAU / 5, c.r * 0.45) * ROT(rnd(-0.05, 0.05), rnd(0, 1), -rnd(0.03, 0.08))
		local shade = vary(OBSIDIAN, 0.16)
		stand(V(w, tall, w), cf, shade)
		wedge(V(w, w * 1.3, w), up(cf, tall + w * 0.65), shade)
	end
end

function PIECES.LavaRock(at, c, map)
	local frame, tops = crag(at, c.r, c.h, ROCK[map.name])
	for i = 1, 4 do -- the glow of what is still molten inside
		box(V(0.3, rnd(1.5, 3), 0.5), around(frame, i * 2 * PI / #tops, c.r, rnd(1.4, 3)) * ROT(rnd(-0.6, 0.6), 0, 0), LAVA)
	end
end

function PIECES.CharredTree(at, c)
	at *= ROT(0, rnd(0, TAU), 0) * ROT(rnd(-0.03, 0.03), 0, 0)
	post(1.2, c.r + 0.35, at, dark(CHAR, 0.2))
	post(c.h * 0.7, c.r, at, CHAR)
	post(c.h * 0.5, c.r * 0.66, up(at, c.h * 0.7), CHAR)
	for i = 1, 4 do
		local limb = around(at, i * 1.7, 0, c.h * rnd(0.85, 1.1)) * ROT(0, 0, rnd(0.4, 0.9))
		log(rnd(4, 6.5), 0.4, limb * CF(2.8, 0, 0), CHAR)
	end
	box(V(0.3, 1.2, 0.5), around(at, 1, c.r, 3), LAVA)
	box(V(0.3, 0.8, 0.4), around(at, 3.4, c.r, 5), EMBER)
end

function PIECES.Cairn(at, c)
	at *= ROT(0, rnd(0, TAU), 0)
	facets(at, c.r - 0.05, 4, flat(c.h * 0.45), BASALT)
	facets(up(at, c.h * 0.45) * ROT(0.05, 0.6, 0), c.r * 0.85, 3, flat(c.h * 0.3), vary(BASALT, 0.12))
	stand(V(c.r * 1.2, c.h * 0.24, c.r), up(at, c.h * 0.74) * ROT(-0.06, 0.4, 0.05), OBSIDIAN)
	stand(V(c.r * 0.75, c.h * 0.24, c.r * 0.7), up(at, c.h * 0.96) * ROT(0.05, 1.2, 0), vary(BASALT, 0.12))
end

-- The Giant's furnace core, cracked open and still beating (bible 5.3).
function PIECES.GiantHeart(at, c)
	facets(at, c.r, slabs(c.r), function()
		return c.h * rnd(0.36, 0.56)
	end, BASALT)
	local heart = ball(c.r * 1.3, up(at, c.h * 0.9), LAVA)
	lamp(heart, LAVA, 44, 2)
	for i = 1, 6 do -- the shell, leaning in to a point, cracked wide open
		local rib = around(at, i * TAU / 6, c.r * 0.9) * ROT(0, 0, rnd(0.2, 0.28))
		stand(V(1.7, rnd(15, 21), c.r * 0.36), rib, vary(OBSIDIAN, 0.12))
		stand(V(2, 5, c.r * 0.6), rib, vary(BASALT, 0.12))
	end
	local dim, bright = dark(LAVA, 0.22).color, LAVA.color:Lerp(EMBER.color, 0.55)
	table.insert(moves, {
		at = at.Position,
		step = function(t)
			heart.Color = dim:Lerp(bright, (0.5 + 0.5 * math.sin(t * TAU / 4)) ^ 3) -- a beat every 4 seconds
		end,
	})
end

-- Grinder Scrapyard: machines that sort and crush ---------------------------------------------

-- Shipping containers: 7 studs a level, side by side when the pile is wide.
function PIECES.ContainerStack(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	local levels, lanes = math.round(b.h / 7), math.max(1, math.round(wide / 6.5))
	local w, tall = wide / lanes, b.h / levels
	for level = 0, levels - 1 do
		for lane = 1, lanes do
			stand(V(long, tall, w - 0.06), at * CF(0, level * tall, (lane - 0.5) * w - wide / 2), vary(BOXES_OF[(b.id + level * 2 + lane) % 3 + 1], 0.08))
		end
		stand(V(long + 0.3, 0.5, wide + 0.3), up(at, level * tall), DARK_STEEL)
	end
	stand(V(long + 0.3, 0.45, wide + 0.3), up(at, b.h - 0.4), DARK_STEEL)
	local ribs = math.floor(long / 3.6)
	for i = 1, ribs do -- corrugation: one dark band round sides and roof
		stand(V(0.5, b.h - 0.3, wide + 0.12), at * CF((i - 0.5) * long / ribs - long / 2, 0.4, 0), dark(DARK_STEEL, 0.25))
	end
	for lane = 1, lanes do -- doors: two lock rods
		local z = (lane - 0.5) * w - wide / 2
		for _, s in { -1, 1 } do
			stand(V(0.4, b.h - 1.2, 0.25), at * CF(long / 2 + 0.05, 0.6, z + s * w * 0.22), PALE)
		end
	end
end

-- Cars pressed flat and stacked.
local function crushed(at: CFrame, w: number, d: number, h: number, layers: number)
	stand(V(w - 0.8, h - 0.3, d - 0.8), at, INK)
	local each = h / layers
	for i = 0, layers - 1 do
		stand(V(w + rnd(-0.3, 0.7), each - 0.22, d + rnd(-0.3, 0.7)), up(at, i * each + 0.1) * ROT(0, rnd(-0.015, 0.015), 0), vary(pick(CARS), 0.12))
	end
	log(0.7, h * 0.13, at * CF(w * 0.2, h * 0.36, d / 2 + 0.05) * AXIS_Z, RUBBER) -- a wheel and a bumper sticking out
	log(0.7, h * 0.13, at * CF(-w / 2 - 0.05, h * 0.7, -d * 0.2), RUBBER)
	box(V(w * 0.6, 0.35, 0.7), at * CF(-w * 0.05, h * 0.52, d / 2 + 0.06), PALE)
	box(V(0.7, 0.45, 0.7), at * CF(-w * 0.28, h * 0.66, d / 2 + 0.1), WARM)
end

function PIECES.CarCube(at, b)
	crushed(at, b.hu * 2, b.hv * 2, b.h, 3)
end
PIECES.ScrapCube = PIECES.CarCube

function PIECES.ScrapWall(at, b)
	local long, thick
	at, long, thick = lengthways(at, b)
	local n = math.round(long / 9)
	local w = long / n
	stand(V(long - 0.8, b.h - 0.6, thick - 0.8), at, INK)
	for row = 0, 1 do
		for i = 1, n do
			stand(V(w - 0.25, b.h / 2 - 0.2, thick + rnd(-0.3, 0.7)), at * CF((i - 0.5) * w - long / 2, row * b.h / 2, 0) * ROT(0, 0, rnd(-0.012, 0.012)), vary(pick(CARS), 0.14))
		end
	end
	for i = 0, 4 do -- posts that hold it up
		stand(V(0.9, b.h + 1.4, thick + 0.95), at * CF((i / 4 - 0.5) * (long - 6), 0, 0), DARK_STEEL)
	end
	for _ = 1, 3 do
		box(V(rnd(2, 5), 0.6, rnd(2, 4)), at * CF(rnd(-0.45, 0.45) * long, b.h, 0) * ROT(rnd(-0.2, 0.2), rnd(0, 3), rnd(-0.2, 0.2)), vary(pick(CARS), 0.14))
	end
end

-- A steel housing: dark foot, ribs, a yellow and black band round its top edge.
local function housing(at: CFrame, long: number, wide: number, h: number, p: Paint)
	stand(V(long + 0.6, 1, wide + 0.6), at, DARK_STEEL)
	stand(V(long, h - 0.5, wide), at, vary(p, 0.06))
	stand(V(long + 0.4, 1, wide + 0.4), up(at, h - 1), YELLOW)
	for x = 1.5 - long / 2, long / 2 - 1, 3 do
		stand(V(1.2, 1.04, wide + 0.46), at * CF(x, h - 1.02, 0), INK)
	end
	local ribs = math.round(long / 5)
	for i = 0, ribs do
		stand(V(0.7, h - 2, wide + 0.5), at * CF((i / ribs - 0.5) * (long - 0.5), 0.9, 0), dark(p, 0.3))
	end
end

-- A toothed drum in a dark mouth, on the face `cf` looks out of (Z), turning.
local function shredder(cf: CFrame, r: number)
	log(0.3, r + 0.4, cf * AXIS_Z, INK)
	local hub = cf * CF(0, 0, 0.12) * ROT(PI / 2, 0, 0)
	local teeth: { BasePart } = {}
	for i = 1, 3 do
		table.insert(teeth, box(V(r * 1.9, 0.5, 0.9), hub * ROT(0, i * PI / 3, 0), vary(PALE, 0.1)))
	end
	post(0.4, r * 0.4, hub * CF(0, -0.1, 0), DARK_STEEL)
	spin(hub, teeth, 2.4)
end

local function beacon(foot: CFrame)
	post(0.5, 0.7, foot, DARK_STEEL)
	post(0.9, 0.5, up(foot, 0.5), AMBER)
end

local function station(at: CFrame, b: any)
	local w, d, h = b.hu * 2, b.hv * 2, b.h
	housing(at, w, d, h, STEEL)
	for _, s in { -1, 1 } do
		shredder(at * CF(0, 3.6, s * d / 2) * ROT(0, if s < 0 then PI else 0, 0), 2.7)
	end
	stand(V(w * 0.6, 1.6, d * 0.6), up(at, h), DARK_STEEL)
	post(4, 0.9, at * CF(w * 0.2, h + 1, -d * 0.15), RUST)
	beacon(at * CF(-w * 0.2, h + 1.6, d * 0.15))
end
PIECES.GrinderStation = station
PIECES.CornerStation = station

function PIECES.FeederHopper(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	housing(at, long, wide, b.h * 0.62, RUST)
	stand(V(long * 0.92, b.h * 0.4, wide * 0.96), up(at, b.h * 0.6), vary(STEEL, 0.06))
	stand(V(long * 0.86, 0.2, wide * 0.7), up(at, b.h), INK)
	for i = -2, 2 do
		box(V(3.2, 1.8, wide * 0.6), at * CF(i * long * 0.16, b.h + 0.4, 0) * ROT(rnd(-0.3, 0.3), rnd(0, 3), rnd(-0.3, 0.3)), vary(pick(CARS), 0.14))
	end
end

function PIECES.ScrapBaler(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	housing(at, long, wide, b.h * 0.86, STEEL)
	log(long * 0.5, 1.1, at * CF(-long * 0.18, b.h * 0.86 + 1.1, 0), RUST) -- the ram
	log(long * 0.3, 0.6, at * CF(long * 0.2, b.h * 0.86 + 1.1, 0), PALE)
	stand(V(3.4, 2.6, wide * 0.7), at * CF(long * 0.36, b.h * 0.86, 0), vary(pick(CARS), 0.1))
end

function PIECES.SortingBin(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	local p = BOXES_OF[b.id % 3 + 1]
	stand(V(long - 0.6, b.h * 0.8, wide - 0.6), at, INK)
	stand(V(long, b.h - 1.6, wide), at, vary(p, 0.08))
	stand(V(long + 0.6, 0.7, wide + 0.6), up(at, b.h - 1.9), dark(p, 0.3))
	stand(V(long + 0.5, 0.8, wide + 0.5), at, DARK_STEEL)
	for i = -1, 1 do
		stand(V(0.7, b.h - 2, wide + 0.4), at * CF(i * long * 0.33, 0.3, 0), dark(p, 0.2))
		box(V(rnd(3, 4.4), 1.6, wide * 0.7), at * CF(i * long * 0.27, b.h - 1, 0) * ROT(rnd(-0.35, 0.35), rnd(0, 3), rnd(-0.35, 0.35)), vary(pick(CARS), 0.14))
	end
end

-- The press behind each spawn: its head comes down every 6 seconds (for show, bible 5.4).
function PIECES.CrusherPress(at, b)
	local w, d, h = b.hu * 2, b.hv * 2, 8.4
	housing(at, w, d, h, STEEL)
	stand(V(w - 3, 0.3, d - 3), up(at, h - 0.1), INK)
	crushed(up(at, h), 6, 5, 2.6, 2)
	for _, x in { -1, 1 } do
		for _, z in { -1, 1 } do
			stand(V(1.5, 14, 1.5), at * CF(x * (w / 2 - 0.9), h, z * (d / 2 - 0.9)), DARK_STEEL)
		end
	end
	overhead(stand(V(w + 0.6, 2.6, d + 0.6), up(at, h + 14), YELLOW))
	overhead(stand(V(w + 0.7, 0.9, d + 0.7), up(at, h + 14.8), INK))
	local head = overhead(stand(V(w - 3.6, 2.4, d - 3.6), up(at, h + 8), IRON))
	local ram = overhead(post(6, 1.3, up(at, h + 9), PALE))
	table.insert(moves, {
		at = at.Position,
		step = function(t)
			local k = t % 6
			local down = if k < 0.25 then (k / 0.25) ^ 2 elseif k < 1 then 1 else math.max(0, 1 - (k - 1) / 3.5)
			head.CFrame = up(at, h + 10.4 - 6.4 * down)
			ram.CFrame = up(at, h + 14.4 - 6.4 * down) * AXIS_Y
		end,
	})
end

function PIECES.TyreWall(at, b)
	local long, wide
	at, long, wide = lengthways(at, b)
	local n = math.round(long / wide)
	stand(V(long - 1.6, b.h - 0.4, wide * 0.5), at, INK)
	for i = 1, n do
		local foot = at * CF((i - 0.5) * long / n - long / 2, 0, 0)
		for row = 0, 2 do
			local p = if row == 1 then (if i % 2 == 0 then paint(0xB9B4A8, M.SmoothPlastic) else paint(0xA33A2C, M.SmoothPlastic)) else RUBBER
			post(b.h / 3 - 0.12, wide / 2 + 0.1, up(foot, row * b.h / 3), p)
		end
		post(0.1, wide * 0.24, up(foot, b.h - 0.1), INK)
	end
end

function PIECES.ScrapPile(at, c)
	pile(at, c.r, c.h, CARS)
	log(c.r * 1.2, 0.4, up(at, c.h * 0.9) * ROT(0, 1, 0.5), DARK_STEEL)
	post(0.9, 1.5, around(at, 2, c.r * 0.4, c.h * 0.7) * ROT(0.5, 0, 0.3), RUBBER)
end
PIECES.ScrapHeap = PIECES.ScrapPile

function PIECES.OilDrums(at, c)
	at *= ROT(0, rnd(0, TAU), 0)
	local r = c.r * 0.46
	local colours = { BOXES_OF[1], BOXES_OF[2], RUST }
	local function drum(cf: CFrame, p: Paint, h: number)
		post(h, r, cf, p)
		for _, y in { 0.1, h * 0.5, h - 0.25 } do
			post(0.2, r + 0.08, up(cf, y), dark(p, 0.35))
		end
	end
	for i = 1, 3 do
		drum(around(at, i * TAU / 3, c.r * 0.54), colours[i], 3.5 + i * 0.07)
	end
	post(3.45, c.r * 0.74, at, INK) -- the dark between them
	drum(at * CF(-1.85, 3.7 + r, 0) * ROT(0, 0, -PI / 2), YELLOW, 3.7)
end

function PIECES.FloodlightTower(at, c)
	post(3.6, c.r + 0.2, at, CONCRETE)
	post(4.6, c.r - 0.3, at, dark(CONCRETE, 0.2))
	for i = 0, 3 do
		stand(V(0.45, c.h - 4.6, 0.45), around(at, i * PI / 2, 1.2, 4.6), DARK_STEEL)
	end
	for y = 8, c.h - 2, 4.4 do
		stand(V(2.1, 0.3, 2.1), up(at, y) * ROT(0, PI / 4, 0), DARK_STEEL)
	end
	local head = CFrame.lookAt(up(at, c.h).Position, V(0, 0, 0))
	overhead(box(V(8, 3.6, 0.8), head, DARK_STEEL))
	for _, x in { -2.7, 0, 2.7 } do
		overhead(box(V(2, 2.4, 0.3), head * CF(x, 0, -0.45), SODIUM))
	end
	local l = Instance.new("SpotLight")
	l.Color, l.Range, l.Angle, l.Brightness, l.Face, l.Shadows = SODIUM.color, 60, 70, 2, Enum.NormalId.Front, false
	l.Parent = into[#into]
end

-- The Grinder's own drum, torn off and standing on end, still turning (bible 5.4).
function PIECES.GrinderDrum(at, c)
	post(1.2, c.r + 0.4, at, DARK_STEEL)
	post(c.h - 1, c.r - 0.5, at, dark(STEEL, 0.15))
	post(0.8, c.r - 0.2, up(at, c.h - 1.2), DARK_STEEL)
	local teeth: { BasePart } = {}
	for ring = 0, 2 do
		for i = 1, 4 do
			table.insert(teeth, box(V(c.r * 2 + 0.6, 1.1, 1.3), up(at, 2.6 + ring * 2.5) * ROT(0, i * PI / 4 + ring * 0.26, 0), vary(PALE, 0.12)))
		end
	end
	spin(at, teeth, 0.5)
	-- The bent frame it hung in.
	for _, s in { -1, 1 } do
		overhead(stand(V(1.1, 9.4, 1.6), at * CF(s * 5.4, c.h - 0.6, 0) * ROT(0, 0, s * 0.12), YELLOW))
	end
	overhead(box(V(11, 1.3, 1.8), up(at, c.h + 8.6) * ROT(0, 0, 0.08), YELLOW))
	overhead(post(9, 0.7, up(at, c.h - 0.4), PALE))
end

-- Boss arenas -----------------------------------------------------------------------------

function PIECES.ArenaCornerWall(at, b, map)
	stand(V(b.hu * 2, b.h, b.hv * 2), at, WALL[map.name])
end

function PIECES.Anvil(at, b)
	local w, d, h = b.hu * 2, b.hv * 2, b.h
	stand(V(w + 0.4, h * 0.28, d + 0.4), at, DARK_IRON)
	stand(V(w - 1, h * 0.4, d - 0.8), up(at, h * 0.24), IRON)
	stand(V(w + 0.8, h * 0.4, d + 0.6), up(at, h * 0.6), vary(IRON, 0.08))
	stand(V(w * 0.6, 0.5, d * 0.25), up(at, h), ORE) -- a hot billet waiting for the hammer
end

function PIECES.CastingMould(at, b)
	local w, d, h = b.hu * 2, b.hv * 2, b.h
	stand(V(w + 0.7, h * 0.24, d + 0.7), at, DARK_IRON)
	stand(V(w, h * 0.8, d), at, vary(IRON, 0.08))
	for _, s in { -1, 1 } do -- the rim, open over molten metal
		stand(V(w + 0.8, h * 0.24, 1.3), at * CF(0, h * 0.76, s * (d / 2 - 0.3)), DARK_IRON)
		stand(V(1.3, h * 0.24, d - 1.6), at * CF(s * (w / 2 - 0.3), h * 0.76, 0), DARK_IRON)
	end
	stand(V(w - 1.6, 0.4, d - 1.6), up(at, h * 0.8), LAVA)
end

function PIECES.ShredderHub(at, c)
	post(1, c.r + 0.45, at, YELLOW)
	for i = 1, 6 do
		stand(V(2 * c.r + 0.94, 1.04, 0.9), at * ROT(0, i * PI / 6, 0), INK)
	end
	facets(at, c.r - 0.1, 5, flat(c.h - 1), STEEL)
	post(1, c.r + 0.2, up(at, c.h - 1.2), DARK_STEEL)
	local blades: { BasePart } = {}
	for i = 1, 3 do
		table.insert(blades, stand(V(c.r * 1.7, 0.7, 1), up(at, c.h - 0.2) * ROT(0, i * PI / 3, 0), vary(PALE, 0.1)))
	end
	spin(at, blades, 1.6)
	post(1.2, 1.3, up(at, c.h - 0.2), DARK_STEEL)
end

-- Destructible cover carries a glowing crack, so players learn that it breaks.
local function crackBand(at: CFrame, p: any)
	local band = if p.r then post(0.4, p.r + 0.42, up(at, p.h * 0.56), CRACK) else stand(V(p.hu * 2 + 0.84, 0.4, p.hv * 2 + 0.84), up(at, p.h * 0.56), CRACK)
	band.Transparency = 0.3
end

local function plain(at: CFrame, p: any)
	local paint_ = PLAIN[p.kind] or STONE
	if p.r then
		post(p.h, p.r, at, paint_)
	else
		stand(V(p.hu * 2, p.h, p.hv * 2), at, paint_)
	end
end

-- Around the pieces: floor details, gantries and the skyline -----------------------------------
-- Nobody can reach what stands beyond the wall, and it casts no shadow on the fight.

-- Calls place(cf, i) along all four sides, `out` studs beyond the wall; cf faces the arena (-Z).
local function eachSide(map: any, out: number, spacing: number, place: (cf: CFrame, i: number) -> ())
	local reach = map.half + out
	local n = math.floor(reach * 2 / spacing)
	for side = 0, 3 do
		for i = 1, n do
			place(ROT(0, side * PI / 2, 0) * CF((i - (n + 1) / 2) * spacing, 0, reach), side * n + i)
		end
	end
end

local function cliffs(map: any, p: Paint, low: number, high: number)
	eachSide(map, 17, 46, function(cf)
		stand(V(rnd(46, 58), low * rnd(0.6, 1.15), 18), cf * ROT(rnd(-0.05, 0.05), rnd(-0.12, 0.12), 0), vary(p, 0.1))
	end)
	eachSide(map, 44, 58, function(cf)
		stand(V(rnd(52, 74), high * rnd(0.6, 1.1), 26), cf * ROT(rnd(-0.06, 0.06), rnd(-0.2, 0.2), rnd(-0.04, 0.04)), vary(dark(p, 0.08), 0.1))
	end)
end

local SURROUND: { [string]: (map: any) -> () } = {}

function SURROUND.grassland(map)
	for i = 1, 14 do -- a faded duelling ring on the sand
		local dash = box(V(0.8, 0.06, 6), around(CF(0, 0.04, 0), i * TAU / 14, 23), CREAM)
		dash.Transparency = 0.45
	end
	-- The stands: three broken tiers of seats, an arched front.
	eachSide(map, 10, 40, function(cf, i)
		for tier = 0, 2 do
			if tier == 0 or not chance(0.12 + tier * 0.14) then
				stand(V(39.4, 11 + tier * 7 + rnd(-0.6, 0.6), 10), cf * CF(0, 0, tier * 10), vary(if tier % 2 == 0 then STONE else TRIM, 0.08))
			end
		end
		if i % 2 == 0 then
			box(V(9, 6, 0.6), cf * CF(rnd(-8, 8), 13.4, 4.8), INK)
		end
	end)
	for i = 0, 3 do
		local tower = ROT(0, PI / 4 + i * PI / 2, 0) * CF(0, 0, (map.half + 20) * math.sqrt(2))
		post(rnd(30, 40), 17, tower, vary(STONE, 0.06))
		post(2.4, 18, up(tower, 24), TRIM)
	end
	for i = 1, 11 do -- wooded hills
		local hill = around(CFrame.identity, i * TAU / 11 + rnd(-0.1, 0.1), rnd(350, 420))
		local d = rnd(170, 250)
		ball(d, up(hill, -d * 0.31), vary(paint(0x5F8F4C, M.LeafyGrass), 0.12))
	end
	-- A ruined League tower to the north, its beacon still lit.
	local league = CF(40, 0, -390)
	stand(V(22, 96, 22), league * ROT(0, 0.4, 0.03), vary(STONE, 0.05))
	stand(V(27, 6, 27), up(league, 78) * ROT(0, 0.4, 0.03), TRIM)
	stand(V(10, 26, 12), league * CF(-5, 94, 0) * ROT(0, 0.4, 0.1), vary(STONE, 0.05))
	ball(6, up(league, 126), paint(0x2FD6E8, M.Neon))
end

function SURROUND.forge_highlands(map)
	-- The gantries the drop-hammers fall from. Their legs stand inside the rock either side.
	for _, spot in map.hammers do
		local at, gap = CF(spot.x, 0, spot.z), nil
		local best = math.huge
		for _, c in map.circles do
			local d = math.sqrt((c.x - spot.x) ^ 2 + (c.z - spot.z) ^ 2)
			if d < best then
				best, gap = d, { V(c.x, 0, c.z), c.r }
			end
		end
		local half = best - gap[2] + 1.6
		local frame = CFrame.lookAt(at.Position, gap[1]) * AXIS_Z
		for _, s in { -1, 1 } do
			stand(V(1.8, 27, 2.4), frame * CF(s * half, 0, 0), IRON)
			overhead(box(V(1, 9, 1.4), frame * CF(s * (half - 2.8), 23, 0) * ROT(0, 0, s * -0.7), DARK_IRON))
		end
		overhead(box(V(half * 2 + 3, 2.4, 3), up(frame, 27), IRON))
		overhead(box(V(5.4, 3.4, 5.4), up(frame, 27.2), YELLOW))
		lamp(overhead(box(V(1.4, 0.8, 1.4), frame * CF(3.8, 25.2, 0), WARM)), WARM, 24, 1.4)
	end
	shadows = false
	cliffs(map, ROCK.forge_highlands, 26, 50)
	for i = 0, 3 do -- mine headframes over the corners, windows lit
		local foot = ROT(0, PI / 4 + i * PI / 2, 0) * CF(0, 0, (map.half + 26) * math.sqrt(2))
		for _, s in { -1, 1 } do
			stand(V(3, 62, 3), foot * CF(s * 11, 0, 0) * ROT(0, 0, s * 0.13), PLANKS)
			stand(V(3, 62, 3), foot * CF(s * 11, 0, 12) * ROT(-0.12, 0, s * 0.13), PLANKS)
		end
		for _, y in { 18, 36 } do
			box(V(24 - y * 0.25, 2, 2), up(foot, y), TIMBER)
		end
		stand(V(14, 9, 14), foot * CF(0, 58, 5), PLANKS)
		box(V(8, 3, 0.6), foot * CF(0, 63, -2.1), WARM)
		log(2, 6, foot * CF(0, 70, 5) * AXIS_Z, DARK_IRON)
	end
end

function SURROUND.inferno_fields(map)
	for k = 0, 7 do -- the bridge decks: four carved causeways, four rough lava steps
		local carved = k % 2 == 0
		local deck = around(CF(0, 0.06, 0), k * PI / 4, if carved then 96 else 98)
		local long, wide = if carved then 32 else 36, if carved then 17 else 13
		if carved then
			for i = -1.5, 1.5 do
				box(V(long / 4 - 0.4, 0.14, wide), deck * CF(i * long / 4, 0, 0), vary(paint(0x6A615C, M.Basalt), 0.08))
			end
		else
			for i = -2, 2 do
				box(V(long / 5 - 0.6, 0.14, wide - rnd(0, 1.6)), deck * CF(i * long / 5, 0, 0) * ROT(0, rnd(-0.06, 0.06), 0), vary(paint(0x5A4A42, M.CrackedLava), 0.1))
			end
		end
	end
	shadows = false
	cliffs(map, dark(ROCK.inferno_fields, 0.1), 38, 72)
	for _, s in { -1, 1 } do -- lava falling down the north and south walls
		for _, x in { -46, -40, 62 } do
			box(V(rnd(4, 9), 58, 1.4), CF(x * s, 26, s * (map.half + 6.4)), LAVA)
		end
	end
	local cone = CF(-330, 0, -330)
	for i = 1, 11 do -- a ring of slabs leaning in, open at the top
		local side = around(cone, i * TAU / 11, 150) * ROT(0, 0, 0.72)
		stand(V(34, 178 + rnd(-14, 10), 112), side, vary(dark(ROCK.inferno_fields, 0.1), 0.12))
		if i % 3 == 0 then
			box(V(4, 120, rnd(7, 13)), side * CF(17, 116, 0), LAVA)
		end
	end
	post(3, 40, up(cone, 122), LAVA)
end

function SURROUND.grinder_scrapyard(map)
	for _, run in map.saws do -- the Grinder Line: a dark grate with yellow edges
		local a, b = V(run.x1, 0, run.z1), V(run.x2, 0, run.z2)
		local along = CFrame.lookAt((a + b) / 2, b)
		local long = (b - a).Magnitude
		box(V(5.4, 0.06, long), up(along, 0.03), DARK_STEEL)
		for _, s in { -1, 1 } do
			box(V(0.7, 0.1, long), along * CF(s * 3, 0.05, 0), YELLOW)
		end
	end
	shadows = false
	eachSide(map, 5, 40, function(cf) -- corrugated fence over the boundary
		stand(V(39.6, 15 + rnd(-0.8, 0.8), 0.8), cf * ROT(rnd(-0.03, 0.03), 0, 0), vary(RUST, 0.12))
		stand(V(1.2, 17, 1.6), cf * CF(20, 0, 0), DARK_STEEL)
	end)
	eachSide(map, 42, 80, function(cf) -- mountains of scrap
		for i = 1, 3 do
			local size = rnd(30, 48)
			box(V(size, rnd(20, 34), size * 0.7), cf * CF((i - 2) * 25, rnd(4, 14), rnd(-6, 10)) * ROT(rnd(-0.4, 0.4), rnd(0, 3), rnd(-0.4, 0.4)), vary(if chance(0.5) then RUST else pick(CARS), 0.2))
		end
	end)
	eachSide(map, 24, 104, function(cf) -- containers three high
		for level = 0, 2 do
			stand(V(34, 9, 10), cf * CF(rnd(-3, 3), level * 9, 0) * ROT(0, rnd(-0.06, 0.06), 0), vary(pick(BOXES_OF), 0.12))
		end
	end)
	local crane = CF(map.half + 22, 0, -map.half - 22)
	stand(V(5, 86, 5), crane, YELLOW)
	box(V(120, 4, 4), crane * CF(-38, 84, 0), YELLOW)
	stand(V(10, 8, 7), crane * CF(18, 74, 0), DARK_STEEL)
	stand(V(0.5, 40, 0.5), crane * CF(-84, 43, 0), INK)
	box(V(8, 5, 8), crane * CF(-84, 41, 0), vary(CARS[1], 0.1))
end

-- The boss's way in: a frame round the server's glowing doorway, with its door hauled up.
local function gate(map: any, frame: Paint, door: Paint): CFrame
	local g = map.gate
	local inward = Vector3.new(if math.abs(g.x) > math.abs(g.z) then -math.sign(g.x) else 0, 0, if math.abs(g.x) > math.abs(g.z) then 0 else -math.sign(g.z))
	local foot = V(0, 0, 0) - inward * map.half + V(if inward.X == 0 then g.x else 0, 0, if inward.Z == 0 then g.z else 0)
	local at = CFrame.lookAt(foot, foot + inward) -- -Z looks into the arena
	for _, s in { -1, 1 } do
		stand(V(5, 27, 0.9), at * CF(s * 15, 0, -0.45), frame)
		overhead(stand(V(4, 18, 2.4), at * CF(s * 15, 9, -1.2), vary(frame, 0.12)))
	end
	overhead(stand(V(38, 6, 3), at * CF(0, 22, -1.5), vary(frame, 0.12)))
	overhead(stand(V(25, 9, 1), at * CF(0, 14, -1.5), door))
	return at
end

function SURROUND.arena_forge(map)
	local at = gate(map, IRON, dark(IRON, 0.35))
	for i = -3, 3 do -- rivet bands across the furnace door
		overhead(box(V(1, 9, 1.3), at * CF(i * 3.7, 18.5, -1.6), DARK_IRON))
	end
	overhead(box(V(25, 0.8, 1.3), at * CF(0, 14.4, -1.6), ORE))
end

function SURROUND.arena_inferno(map)
	local at = gate(map, BASALT, dark(BASALT, 0.3))
	for i = -4, 4 do -- a cave mouth: teeth of rock over the lava-fall
		overhead(box(V(4, rnd(6, 13), 3), at * CF(i * 3.6, rnd(19, 23), -2) * ROT(rnd(-0.1, 0.1), rnd(-0.4, 0.4), rnd(-0.2, 0.2)), vary(BASALT, 0.16)))
	end
end

function SURROUND.arena_grinder(map)
	local at = gate(map, STEEL, INK)
	for row = 0, 1 do -- two shredder rolls over the mouth
		local roll = at * CF(0, 16 + row * 4, -2)
		overhead(log(25, 1.4, roll, DARK_STEEL))
		local teeth: { BasePart } = {}
		for i = -5, 5 do
			table.insert(teeth, overhead(box(V(0.8, 3.8, 1), roll * CF(i * 2.2, 0, 0) * ROT(i * 0.7, 0, 0), vary(PALE, 0.1))))
		end
		spin(roll * AXIS_Y, teeth, if row == 0 then 2 else -2)
	end
end

SceneryPieces.names = PIECES

-- Draws what belongs to the map but isn't cover.
function SceneryPieces.surround(map: any, parent: Instance): ({ BasePart }, { Moving })
	holder, into, moves = parent, {}, {}
	rng, shadows = Random.new(#map.name * 77), true
	local art = SURROUND[map.name]
	if art then
		local ok, err = pcall(art, map)
		if not ok then
			warn(`[Scenery] the surroundings of {map.name} failed:`, err)
		end
	end
	shadows = true
	return into, moves
end

-- A moving hazard the server drives: its head or saw is a plain part, dressed here with
-- pieces that follow it.
function SceneryPieces.hazard(part: BasePart, parent: Instance): ({ BasePart }, { Moving })
	holder, into, moves = parent, {}, {}
	local size = part.Size
	if part.Name == "HammerHead" then
		local at = part.CFrame
		stand(V(size.X + 0.5, 0.9, size.Z + 0.5), up(at, -size.Y / 2), PALE) -- the worn striking face
		box(V(size.X + 0.3, 0.9, size.Z + 0.3), up(at, 0.9), YELLOW)
		for i = -1.5, 1.5 do
			box(V(1.1, 0.96, size.Z + 0.36), at * CF(i * size.X / 4, 0.9, 0), INK)
			box(V(size.X + 0.36, 0.96, 1.1), at * CF(0, 0.9, i * size.Z / 4), INK)
		end
		overhead(post(24, 1.3, up(at, size.Y / 2), PALE)) -- the ram, sliding through its gantry
	elseif part.Name == "FloorSaw" then
		local d = size.Y
		for i = 1, 3 do -- three crossed plates: twelve teeth
			box(V(0.3, d * 0.78, d * 0.78), part.CFrame * ROT(i * PI / 6, 0, 0), vary(PALE, 0.08))
		end
		log(0.7, d * 0.2, part.CFrame, YELLOW)
	end
	local offsets: { CFrame } = {}
	for i, p in into do
		offsets[i] = part.CFrame:ToObjectSpace(p.CFrame)
	end
	local mine = into
	table.insert(moves, {
		at = part.Position,
		step = function()
			for i, p in mine do
				p.CFrame = part.CFrame * offsets[i]
			end
		end,
	})
	return into, moves
end

-- Draws one cover piece of a map into `parent`: its parts, and what moves on it. Looks the
-- same on every client. A piece that has no art, or whose art fails, is drawn as a plain
-- block: cover may be ugly, never invisible.
function SceneryPieces.draw(map: any, piece: any, parent: Instance): ({ BasePart }, { Moving })
	holder, into, moves = parent, {}, {}
	rng = Random.new(piece.id * 31 + #map.name * 1009 + (if piece.r then 500 else 0))
	local at = if piece.r then CF(piece.x, 0, piece.z) else CFrame.fromMatrix(V(piece.cx, 0, piece.cz), V(piece.ux, 0, piece.uz), Vector3.yAxis)
	local art = PIECES[piece.name]
	local ok, err = pcall(function()
		(art or plain)(at, piece, map)
	end)
	if not ok then
		warn(`[Scenery] drawing {piece.name} on {map.name} failed:`, err)
		for _, p in into do
			p:Destroy()
		end
		into, moves = {}, {}
		plain(at, piece)
	end
	if piece.d then
		crackBand(at, piece)
	end
	return into, moves
end

return SceneryPieces
