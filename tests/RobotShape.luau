-- Builds the game's real robots offline (Lune's Roblox datatypes) and measures them:
-- parts that float, faces that flicker, parts nobody can see, ground contact and reach.
-- RobotShape.spec.luau holds the rules; this file only measures.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Engine = require("./sim/Engine")

local RobotShape = {}

-- The real RobotBuilder, with `game` and `require` stood in for ---------------------------

local env = setmetatable({}, { __index = getfenv() }) :: any
for _, k in { "Instance", "CFrame", "Vector3", "Vector2", "Color3", "Enum", "NumberRange", "NumberSequence", "NumberSequenceKeypoint", "ColorSequence", "ColorSequenceKeypoint" } do
	env[k] = (roblox :: any)[k]
end
env.Random = Engine.Random
local function load(path: string): any
	return luau.load(fs.readFile(path), { debugName = path, environment = env })()
end
local Shared = {} :: { [string]: any }
for _, name in { "Config", "Stats", "Upgrades", "Chassis" } do
	Shared[name] = load("src/shared/" .. name .. ".luau")
end
env.game = {
	GetService = function(_, name: string): any
		return if name == "ReplicatedStorage" then { WaitForChild = function() return Shared end } else {}
	end,
}
env.require = function(m) return m end
local RobotBuilder = load("src/client/RobotBuilder.luau")
RobotShape.Shared = Shared
RobotShape.SceneryPieces = load("src/client/SceneryPieces.luau")
RobotShape.roblox = roblox

export type Solid = { name: string, shape: string, pos: vector, x: vector, y: vector, z: vector, half: vector, radius: number, paint: string, seeThrough: boolean, attrs: { [string]: any } }
export type Robot = { label: string, id: string, scale: number, solids: { Solid }, joints: { [string]: any }, body: any, hitRadius: number, build: any }

local function v(p: any): vector
	return vector.create(p.X, p.Y, p.Z)
end

local function solid(p: any): Solid
	local cf, size, shape = p.CFrame, p.Size, p.Shape.Name
	local half = v(size) * 0.5
	local radius = 0
	if shape == "Ball" then
		radius = math.min(half.x, half.y, half.z)
		half = vector.create(radius, radius, radius)
	elseif shape == "Cylinder" then
		radius = math.min(half.y, half.z)
		half = vector.create(half.x, radius, radius)
	end
	return {
		name = p.Name,
		shape = shape,
		pos = v(cf.Position),
		x = v(cf.RightVector),
		y = v(cf.UpVector),
		z = -v(cf.LookVector),
		half = half,
		radius = radius,
		paint = string.format("%.3f %.3f %.3f %s", p.Color.R, p.Color.G, p.Color.B, p.Material.Name),
		seeThrough = p.Transparency > 0 or p.Material.Name == "ForceField",
		attrs = p:GetAttributes(),
	}
end

RobotShape.solid = solid

-- o = { stacks, mounts, small, skill, level, scale }. Colours are fixed: a mid grey paint.
function RobotShape.build(id: string, o: any): Robot
	local Config, Stats = Shared.Config, Shared.Stats
	local c = Shared.Chassis.byId[id]
	local b = { stacks = table.clone(o.stacks or {}), mounts = o.mounts or {}, chassis = c, tags = c.tags, small = o.small, boss = o.boss, skill = o.skill or c.skill, skillRank = 1 }
	for _, m in b.mounts do
		b.stacks[m] = b.stacks[m] or 1
	end
	local level = o.level or 0
	local model = roblox.Instance.new("Model") :: any
	local root = roblox.Instance.new("Part") :: any
	root.Name = "HumanoidRootPart"
	root.CFrame = (roblox :: any).CFrame.new(0, Config.Robot.HipHeight + Config.Robot.RootSize[2] / 2, 0)
	root.Parent = model
	model.PrimaryPart = root
	local scale = o.scale or Stats.visualScale(Config, level) * Stats.bodySize(b)
	RobotBuilder.dress(model, b, (roblox :: any).Color3.fromRGB(92, 102, 64), scale, id, level)
	local solids, joints = {}, {}
	for _, d in model.Body:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then
			table.insert(solids, solid(d))
		elseif d:IsA("Motor6D") then
			joints[d.Name] = d
		end
	end
	return { label = o.label or id, id = id, scale = scale, solids = solids, joints = joints, body = model.Body, hitRadius = Config.Robot.HitboxRadius * scale, build = b }
end

-- Convex shapes -------------------------------------------------------------------------

-- Corner lists for the flat-sided shapes. A wedge is tall at its back (+Z) and slopes
-- down to its front (-Z).
local CORNERS = {
	Block = { { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 }, { -1, 1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { -1, 1, 1 } },
	Wedge = { { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 }, { -1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 } },
}

local function toWorld(s: Solid, p: vector): vector
	return s.pos + s.x * p.x + s.y * p.y + s.z * p.z
end

local function toLocal(s: Solid, p: vector): vector
	local d = p - s.pos
	return vector.create(vector.dot(d, s.x), vector.dot(d, s.y), vector.dot(d, s.z))
end

-- The furthest point of the shape along direction d.
local function support(s: Solid, d: vector): vector
	local h = s.half
	if s.shape == "Ball" then
		return s.pos + vector.normalize(d) * s.radius
	end
	local lx, ly, lz = vector.dot(d, s.x), vector.dot(d, s.y), vector.dot(d, s.z)
	if s.shape == "Cylinder" then
		local flat = math.sqrt(ly * ly + lz * lz)
		local k = if flat > 1e-9 then s.radius / flat else 0
		return toWorld(s, vector.create(if lx >= 0 then h.x else -h.x, ly * k, lz * k))
	end
	if s.shape == "Wedge" then
		local best, bestDot = nil, -math.huge
		for _, c in CORNERS.Wedge do
			local dot = lx * c[1] * h.x + ly * c[2] * h.y + lz * c[3] * h.z
			if dot > bestDot then
				best, bestDot = c, dot
			end
		end
		local c = best :: { number }
		return toWorld(s, vector.create(c[1] * h.x, c[2] * h.y, c[3] * h.z))
	end
	return toWorld(s, vector.create(if lx >= 0 then h.x else -h.x, if ly >= 0 then h.y else -h.y, if lz >= 0 then h.z else -h.z))
end
RobotShape.support = support

local ZERO = vector.create(0, 0, 0)

-- GJK: do two convex shapes come within `slack` studs of each other?
local function near(a: Solid, b: Solid, slack: number): boolean
	local reach = vector.magnitude(a.half) + vector.magnitude(b.half) + slack
	if vector.magnitude(a.pos - b.pos) > reach then
		return false
	end
	local function sup(d: vector): vector
		return support(a, d) - support(b, -d) + vector.normalize(d) * slack
	end
	local s = { sup(vector.create(1, 0.01, 0.02)) }
	local d = -s[1]
	for _ = 1, 48 do
		if vector.magnitude(d) < 1e-7 then
			return true
		end
		local p = sup(d)
		if vector.dot(p, d) < 0 then
			return false
		end
		table.insert(s, 1, p)
		-- Keep the part of the simplex nearest the origin.
		local A, B, C, D = s[1], s[2], s[3], s[4]
		local ao = -A
		if #s == 2 then
			local ab = B - A
			if vector.dot(ab, ao) > 0 then
				d = vector.cross(vector.cross(ab, ao), ab)
			else
				s, d = { A }, ao
			end
		else
			if #s == 4 then
				local abc = vector.cross(B - A, C - A)
				local acd = vector.cross(C - A, D - A)
				local adb = vector.cross(D - A, B - A)
				-- Point every face normal outward (away from the opposite corner).
				if vector.dot(abc, D - A) > 0 then abc = -abc end
				if vector.dot(acd, B - A) > 0 then acd = -acd end
				if vector.dot(adb, C - A) > 0 then adb = -adb end
				if vector.dot(abc, ao) > 0 then
					s = { A, B, C }
				elseif vector.dot(acd, ao) > 0 then
					s = { A, C, D }
				elseif vector.dot(adb, ao) > 0 then
					s = { A, D, B }
				else
					return true
				end
				B, C = s[2], s[3]
			end
			local ab, ac = B - A, C - A
			local abc = vector.cross(ab, ac)
			if vector.dot(vector.cross(abc, ac), ao) > 0 then
				if vector.dot(ac, ao) > 0 then
					s, d = { A, C }, vector.cross(vector.cross(ac, ao), ac)
				elseif vector.dot(ab, ao) > 0 then
					s, d = { A, B }, vector.cross(vector.cross(ab, ao), ab)
				else
					s, d = { A }, ao
				end
			elseif vector.dot(vector.cross(ab, abc), ao) > 0 then
				if vector.dot(ab, ao) > 0 then
					s, d = { A, B }, vector.cross(vector.cross(ab, ao), ab)
				else
					s, d = { A }, ao
				end
			elseif vector.dot(abc, ao) > 0 then
				d = abc
			else
				s, d = { A, C, B }, -abc
			end
		end
	end
	return true -- still undecided after 48 steps: touching to within rounding
end
RobotShape.near = near

local function inside(s: Solid, p: vector, slack: number): boolean
	local q, h = toLocal(s, p), s.half
	if s.shape == "Ball" then
		return vector.magnitude(q) < s.radius - slack
	elseif s.shape == "Cylinder" then
		return math.abs(q.x) < h.x - slack and math.sqrt(q.y * q.y + q.z * q.z) < s.radius - slack
	end
	if math.abs(q.x) >= h.x - slack or math.abs(q.y) >= h.y - slack or math.abs(q.z) >= h.z - slack then
		return false
	end
	-- Under the wedge's slope: the top falls from +y at the back to -y at the front.
	return s.shape ~= "Wedge" or q.y / h.y < q.z / h.z - slack / math.min(h.y, h.z)
end
RobotShape.inside = inside

-- Points spread over a shape's surface, each with its outward normal.
local function surface(s: Solid): { { p: vector, n: vector } }
	local out, h = {}, s.half
	local function add(p: vector, n: vector)
		table.insert(out, { p = toWorld(s, p), n = s.x * n.x + s.y * n.y + s.z * n.z })
	end
	if s.shape == "Ball" then
		for i = 0, 5 do
			local lat = math.rad(-75 + i * 30)
			for k = 0, 7 do
				local az = k * math.pi / 4
				local n = vector.create(math.cos(lat) * math.cos(az), math.sin(lat), math.cos(lat) * math.sin(az))
				add(n * s.radius, n)
			end
		end
	elseif s.shape == "Cylinder" then
		for k = 0, 11 do
			local n = vector.create(0, math.cos(k * math.pi / 6), math.sin(k * math.pi / 6))
			for _, x in { -0.97, -0.88, -0.75, -0.5, 0, 0.5, 0.75, 0.88, 0.97 } do
				add(n * s.radius + vector.create(x * h.x, 0, 0), n)
			end
			for _, r in { 0.4, 0.97 } do
				add(n * s.radius * r + vector.create(h.x, 0, 0), vector.create(1, 0, 0))
				add(n * s.radius * r - vector.create(h.x, 0, 0), vector.create(-1, 0, 0))
			end
		end
	else
		local grid = { -0.97, -0.5, 0, 0.5, 0.97 }
		for _, i in grid do
			for _, k in grid do
				add(vector.create(i * h.x, -h.y, k * h.z), vector.create(0, -1, 0))
				add(vector.create(i * h.x, k * h.y, h.z), vector.create(0, 0, 1))
				if s.shape == "Block" then
					add(vector.create(i * h.x, h.y, k * h.z), vector.create(0, 1, 0))
					add(vector.create(i * h.x, k * h.y, -h.z), vector.create(0, 0, -1))
					add(vector.create(h.x, i * h.y, k * h.z), vector.create(1, 0, 0))
					add(vector.create(-h.x, i * h.y, k * h.z), vector.create(-1, 0, 0))
				else
					add(vector.create(i * h.x, k * h.y, k * h.z), vector.normalize(vector.create(0, h.z, -h.y)))
					if i < k then
						add(vector.create(h.x, i * h.y, k * h.z), vector.create(1, 0, 0))
						add(vector.create(-h.x, i * h.y, k * h.z), vector.create(-1, 0, 0))
					end
				end
			end
		end
	end
	return out
end

-- Findings --------------------------------------------------------------------------------

-- Parts not joined to the rest of the robot by touching parts (within 0.03 studs).
-- `loose` names parts that are meant to float, such as a force field.
function RobotShape.floating(r: Robot, loose: { [string]: boolean }): { string }
	local list = {}
	for _, s in r.solids do
		if not loose[s.name] then
			table.insert(list, s)
		end
	end
	local group, sizes = {}, {}
	for i in list do
		if not group[i] then
			group[i], sizes[i] = i, 1
			local queue = { i }
			while #queue > 0 do
				local a = table.remove(queue) :: number
				for k in list do
					if not group[k] and near(list[a], list[k], 0.03) then
						group[k] = i
						sizes[i] += 1
						table.insert(queue, k)
					end
				end
			end
		end
	end
	local main = 0
	for i, n in sizes do
		if main == 0 or n > sizes[main] then
			main = i
		end
	end
	local out = {}
	for i, s in list do
		if group[i] ~= main then
			table.insert(out, s.name)
		end
	end
	return out
end

-- Pairs of faces in the same plane, different paint, both visible: they flicker in game.
-- Also returns the parts with every surface point inside other parts (nobody can see them).
-- `floor`: the height of the ground a map piece stands on; faces lying on it don't count.
function RobotShape.surfaces(r: Robot, floor: number?): ({ string }, { Solid })
	local flicker, buried = {}, {}
	for i, a in r.solids do
		if a.seeThrough then
			continue
		end
		local close = {}
		for k, b in r.solids do
			if k ~= i and not b.seeThrough and near(a, b, 0.02) then
				table.insert(close, b)
			end
		end
		local hidden = true
		local hits: { [Solid]: number } = {}
		for _, q in surface(a) do
			if floor and q.p.y < floor + 0.1 and q.n.y < -0.9 then
				continue
			end
			local covered = false
			for _, b in close do
				if inside(b, q.p + q.n * 0.012, 0) then -- something solid right in front of it
					covered = true
					break
				end
			end
			if not covered then
				hidden = false
				for _, b in close do
					-- Just inside b beneath the face, just outside above it: b's face is here too.
					if b.paint ~= a.paint and inside(b, q.p - q.n * 0.007, 0) and not inside(b, q.p + q.n * 0.007, 0) then
						-- Only a face pointing the same way fights; an edge poking through does not.
						local l = toLocal(b, q.p)
						local n = vector.create(vector.dot(q.n, b.x), vector.dot(q.n, b.y), vector.dot(q.n, b.z))
						local h = b.half
						local flat = (math.abs(n.x) > 0.999 and math.abs(math.abs(l.x) - h.x) < 0.007)
							or (b.shape ~= "Cylinder" and b.shape ~= "Ball" and ((math.abs(n.y) > 0.999 and math.abs(math.abs(l.y) - h.y) < 0.007) or (math.abs(n.z) > 0.999 and math.abs(math.abs(l.z) - h.z) < 0.007)))
							or (b.shape == "Wedge" and vector.dot(n, vector.normalize(vector.create(0, h.z, -h.y))) > 0.999)
						if flat then
							hits[b] = (hits[b] or 0) + 1
						end
					end
				end
			end
		end
		if hidden then
			table.insert(buried, a)
		end
		for b, n in hits do
			if n >= 2 then
				table.insert(flicker, a.name .. "/" .. b.name)
			end
		end
	end
	return flicker, buried
end

-- The box around a set of parts, in world studs: { min, max } vectors.
function RobotShape.bounds(r: Robot, pick: (Solid) -> boolean): (vector, vector)
	local lo, hi = vector.create(math.huge, math.huge, math.huge), vector.create(-math.huge, -math.huge, -math.huge)
	for _, s in r.solids do
		if pick(s) then
			hi = vector.max(hi, vector.create(support(s, vector.create(1, 0, 0)).x, support(s, vector.create(0, 1, 0)).y, support(s, vector.create(0, 0, 1)).z))
			lo = vector.min(lo, vector.create(support(s, vector.create(-1, 0, 0)).x, support(s, vector.create(0, -1, 0)).y, support(s, vector.create(0, 0, -1)).z))
		end
	end
	return lo, hi
end

-- The furthest any picked part reaches from the robot's centre, seen from above.
function RobotShape.radius(r: Robot, pick: (Solid) -> boolean): number
	local best = 0
	for _, s in r.solids do
		if pick(s) then
			for i = 0, 47 do
				local a = i * math.pi / 24
				local p = support(s, vector.create(math.cos(a), 0, math.sin(a)) + ZERO)
				best = math.max(best, math.sqrt(p.x * p.x + p.z * p.z))
			end
		end
	end
	return best
end

function RobotShape.find(r: Robot, name: string): { Solid }
	local out = {}
	for _, s in r.solids do
		if s.name == name then
			table.insert(out, s)
		end
	end
	return out
end

return RobotShape
