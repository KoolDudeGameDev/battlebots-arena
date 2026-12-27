-- The map's art against the shapes that stop robots and shots (D107): what you see is where
-- a bullet stops. Every piece of every map is drawn by the real SceneryPieces and measured.
local MapLayouts = require("../src/shared/MapLayouts")
local RobotShape = require("./RobotShape")

local Pieces = RobotShape.SceneryPieces
local roblox = RobotShape.roblox
local inside = RobotShape.inside

local STICKS_OUT = 0.5 -- studs past its shape a piece may reach, from the floor to 8 studs up
local BUDGET = { overworld = 1800, arena = 450 } -- parts of art on one map
local LIGHTS = 24

local function look(parts): { any }
	local out = {}
	for _, p in parts do
		if p.Transparency < 1 then
			table.insert(out, RobotShape.solid(p))
		end
	end
	return out
end

-- How far outside a piece's shape a point on the floor plan is (negative: inside).
local function outside(piece, x: number, z: number): number
	if piece.r then
		return math.sqrt((x - piece.x) ^ 2 + (z - piece.z) ^ 2) - piece.r
	end
	local ax, az = x - piece.cx, z - piece.cz
	local u, v = math.abs(ax * piece.ux + az * piece.uz) - piece.hu, math.abs(-ax * piece.uz + az * piece.ux) - piece.hv
	return math.max(u, v)
end

-- Points along every edge or ring of a part.
local function rim(s): { vector }
	local out, h = {}, s.half
	local function add(x: number, y: number, z: number)
		table.insert(out, s.pos + s.x * (x * h.x) + s.y * (y * h.y) + s.z * (z * h.z))
	end
	if s.shape == "Cylinder" or s.shape == "Ball" then
		for k = 0, 23 do
			local a = k * math.pi / 12
			for x = -1, 1, 0.25 do
				local r = if s.shape == "Ball" then math.sqrt(1 - x * x) else 1
				add(x, math.cos(a) * r, math.sin(a) * r)
			end
		end
		return out
	end
	for t = -1, 1, 0.125 do
		for _, i in { -1, 1 } do
			for _, k in { -1, 1 } do
				local top = s.shape == "Wedge" and k < 0 and i > 0 -- a wedge has no top edge at its front
				if not top then
					add(t, i, k)
				end
				if s.shape ~= "Wedge" or k > 0 then
					add(i, t, k)
				end
				if s.shape ~= "Wedge" or k < 0 then
					add(i, k, t)
				end
			end
		end
	end
	return out
end

-- What is wrong, a line each (one long error message gets cut short).
local function report(bad: { string })
	table.sort(bad)
	for i = 1, math.min(#bad, 40) do
		print("      " .. bad[i])
	end
	assert(#bad == 0, `{#bad} kinds of piece are wrong`)
end

-- The floor, as one solid: whatever touches it isn't floating.
local floor = roblox.Instance.new("Part") :: any
floor.Size = roblox.Vector3.new(900, 2, 900)
floor.CFrame = roblox.CFrame.new(0, -1, 0)
local FLOOR = RobotShape.solid(floor)

local function eachPiece(fn: (map: any, piece: any, parts: { any }, label: string) -> ())
	for name, map in MapLayouts do
		for _, list in { map.boxes, map.circles } do
			for _, piece in list do
				local home = roblox.Instance.new("Folder")
				local parts = Pieces.draw(map, piece, home)
				fn(map, piece, parts, `{name} {piece.name} {piece.id}`)
			end
		end
	end
end

return function(test)
	test("scenery: every kind of cover piece has its own art", function()
		for name, map in MapLayouts do
			for _, list in { map.boxes, map.circles } do
				for _, piece in list do
					assert(Pieces.names[piece.name], `{name} has no art for {piece.name}`)
				end
			end
		end
	end)

	test("scenery: no piece reaches past its shape where robots drive, and none has a hole", function()
		local worst = {}
		eachPiece(function(map, piece, parts, label)
			local solids = look(parts)
			local kind = `{map.name} {piece.name}`
			worst[kind] = worst[kind] or { out = 0, holes = 0, points = 0 }
			local w = worst[kind]
			for _, s in solids do
				for _, p in rim(s) do
					if p.y > 0.6 and p.y < 8 then
						w.out = math.max(w.out, outside(piece, p.x, p.z))
					end
				end
			end
			-- Walk in from the shape's edge at the height of a gun: within a stud there is art.
			local heights = if piece.h < 4.5 then { 2 } else { 2, 3.4 }
			for k = 0, 23 do
				local ex, ez, nx, nz
				if piece.r then
					nx, nz = math.cos(k * math.pi / 12), math.sin(k * math.pi / 12)
					ex, ez = piece.x + nx * piece.r, piece.z + nz * piece.r
				else
					local side, t = k % 4, (math.floor(k / 4) + 0.5) / 3 - 1
					local u = if side == 0 then piece.hu elseif side == 1 then -piece.hu else t * piece.hu
					local v = if side == 2 then piece.hv elseif side == 3 then -piece.hv else t * piece.hv
					local nu, nv = if side == 0 then 1 elseif side == 1 then -1 else 0, if side == 2 then 1 elseif side == 3 then -1 else 0
					ex, ez = piece.cx + u * piece.ux - v * piece.uz, piece.cz + u * piece.uz + v * piece.ux
					nx, nz = nu * piece.ux - nv * piece.uz, nu * piece.uz + nv * piece.ux
				end
				for _, y in heights do
					local solid = false
					for d = 0, 1, 0.2 do
						local p = vector.create(ex - nx * (d + 0.01), y, ez - nz * (d + 0.01))
						for _, s in solids do
							if inside(s, p, 0) then
								solid = true
								break
							end
						end
						if solid then
							break
						end
					end
					w.points += 1
					w.holes += if solid then 0 else 1
				end
			end
		end)
		local bad = {}
		for kind, w in worst do
			if w.out > STICKS_OUT + 0.02 then
				table.insert(bad, `{kind} reaches {string.format("%.2f", w.out)} studs out`)
			end
			if w.holes / w.points > 0.12 then
				table.insert(bad, `{kind} is open on {math.floor(w.holes / w.points * 100)}% of its edge`)
			end
		end
		report(bad)
	end)

	test("scenery: art never collides, never floats and never flickers", function()
		local bad, seen = {}, {}
		eachPiece(function(map, piece, parts, label)
			local kind = `{map.name} {piece.name}`
			seen[kind] = (seen[kind] or 0) + 1
			for _, p in parts do
				assert(p.Anchored and not p.CanCollide and not p.CanQuery and not p.CanTouch, `{label}: a part of the art is solid`)
			end
			if seen[kind] > 2 then
				return -- the slow measurements: two of each kind on each map
			end
			local r = { solids = look(parts) } :: any
			local flicker = RobotShape.surfaces(r, 0)
			table.insert(r.solids, FLOOR)
			if #flicker > 0 and not bad[kind .. " flickers"] then
				bad[kind .. " flickers"] = true
				table.insert(bad, `{kind} flickers ({#flicker} faces)`)
			end
			local loose = RobotShape.floating(r, {})
			if #loose > 0 and not bad[kind .. " floats"] then
				bad[kind .. " floats"] = true
				table.insert(bad, `{kind} has {#loose} loose parts`)
			end
		end)
		report(bad)
	end)

	test("scenery: what stands round the cover leaves the floor clear, within budget", function()
		for name, map in MapLayouts do
			local home = roblox.Instance.new("Folder")
			local count = 0
			for _, list in { map.boxes, map.circles } do
				for _, piece in list do
					count += #Pieces.draw(map, piece, home)
				end
			end
			local around = Pieces.surround(map, home)
			count += #around
			for _, s in look(around) do
				for _, p in rim(s) do
					if p.y > 0.6 and p.y < 8 and math.max(math.abs(p.x), math.abs(p.z)) < map.half - 1 then
						local best = math.huge
						for _, list in { map.boxes, map.circles } do
							for _, piece in list do
								best = math.min(best, outside(piece, p.x, p.z))
							end
						end
						assert(best < STICKS_OUT, `{name}: something stands on the open floor at {math.round(p.x)}, {math.round(p.z)}`)
					end
				end
			end
			local lights = 0
			for _, d in home:GetDescendants() do
				lights += if d:IsA("Light") then 1 else 0
			end
			assert(count <= BUDGET[map.kind], `{name}: {count} parts of art, over {BUDGET[map.kind]}`)
			assert(lights <= LIGHTS, `{name}: {lights} lights, over {LIGHTS}`)
		end
	end)

	test("scenery: every client draws the same map", function()
		local map = MapLayouts.grassland
		for _, piece in { map.boxes[2], map.circles[3] } do
			local a = Pieces.draw(map, piece, roblox.Instance.new("Folder"))
			local b = Pieces.draw(map, piece, roblox.Instance.new("Folder"))
			assert(#a == #b, "a different number of parts")
			for i, p in a do
				assert(p.CFrame == b[i].CFrame and p.Color == b[i].Color, "a part moved or changed colour")
			end
		end
	end)
end
