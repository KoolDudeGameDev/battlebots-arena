--!nocheck
-- What must stay true while the game runs in the headless sandbox (D103). Call Check.new(game)
-- once and check:tick() every frame; check:report() prints what broke.

local Engine = require("./Engine")
local Game = require("./Game")
local roblox = require("@lune/roblox")

local R = Engine.R
local V3, Enum = roblox.Vector3, roblox.Enum

local Check = {}
Check.__index = Check

function Check.new(game)
	local self = setmetatable({ game = game, seen = {}, stuck = {}, smallAt = {}, samples = {}, kills = {}, lives = {}, worst = {}, firstAt = {}, views = {} }, Check)
	local World = Game.module(game.server, "World")
	self.World = World
	local real = World.hooks.onKill
	World.hooks.onKill = function(victim, killer)
		local born = self.lives[victim.id]
		table.insert(self.kills, {
			victim = victim.chassisId, killer = if killer then killer.chassisId else "none", level = victim.level, at = Engine.clock,
			lived = if born then Engine.clock - born.at else 0, weapon = victim.lastWeapon, bot = victim.isBot, boss = victim.isBoss or (killer and killer.isBoss),
		})
		self.lives[victim.id] = nil
		return real(victim, killer)
	end
	return self
end

function Check:fail(m, what: string, detail: string)
	Engine.report(m, "broken", `{what}: {detail}`)
end

local function flatAngle(v): number
	return math.atan2(v.Z, v.X)
end
local function apart(a: number, b: number): number
	return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi)
end

function Check:server()
	local server, World = self.game.server, self.World
	local Arena = Game.module(server, "Arena")
	local MapQuery = Game.module(server, "MapQuery")
	local half = Arena.half()
	local map, broken = Arena.map(), Arena.broken
	local t, crates = Engine.EPOCH + Engine.clock, Game.module(server, "Pickups").crates
	local husks = {}
	for id, e in World.entities do
		if e.husk and e.husk.part then
			husks[e.husk.part] = true
		end
		if not e.alive or not e.root then
			continue
		end
		-- A flag clients show says what its timer says: not stuck on, nor off too soon.
		for flag, field in { Protected = "protectedUntil", Shield = "shieldUntil", Flipped = "stunnedUntil", Netted = "netUntil", Marked = "markedUntil" } do
			if (e.model:GetAttribute(flag) == true) == (t < e[field]) then
				e.wrong = e.wrong or {}
				e.wrong[flag] = nil
			else
				e.wrong = e.wrong or {}
				e.wrong[flag] = e.wrong[flag] or t
				if t - e.wrong[flag] > 0.4 then
					self:fail(server, `{flag} doesn't match its timer`, `{e.name}: shown {tostring(e.model:GetAttribute(flag))}, {string.format("%.1f", e[field] - t)} s left`)
				end
			end
		end
		self.lives[id] = self.lives[id] or { at = Engine.clock }
		local x, z = World.position(e)
		-- For a moment after a map swap a player's own machine may still send the old place.
		if x == x and math.abs(x) <= half + 8 and math.abs(z) <= half + 8 then
			e.outAt = nil
		else
			e.outAt = e.outAt or t
			if t - e.outAt > 0.6 or x ~= x then
				self:fail(server, "outside the arena", `{e.name} at {x}, {z} on {server.services.Workspace:GetAttribute("Map")}`)
			end
		end
		if e.condition.hp > e.stats.maxHp + 0.5 or e.condition.hp <= 0 or e.condition.hp ~= e.condition.hp then
			self:fail(server, "health out of range", `{e.name} {e.condition.hp} of {e.stats.maxHp}`)
		end
		if not e.model or e.model.Parent ~= server.services.Workspace then
			self:fail(server, "alive without a model", e.name)
		end
		local r = e.stats.hitRadius
		if e.isBoss then -- it smashes the cover that breaks and goes round the rest
			for _, b in map.boxes do
				if not b.d and MapQuery.touchesBox(b, x, z, r - 1) then
					self:fail(server, "boss inside solid cover", `{e.name} in {b.name}`)
				end
			end
			for _, c in map.circles do
				if not c.d and (c.x - x) ^ 2 + (c.z - z) ^ 2 < (c.r + r - 1) ^ 2 then
					self:fail(server, "boss inside solid cover", `{e.name} in {c.name}`)
				end
			end
		end
		if e.isBot and e.bot then
			if MapQuery.inCover(map, x, z, 0.5, broken) then
				self:fail(server, "bot inside cover", `{e.name} at {math.floor(x)}, {math.floor(z)}`)
			end
			if e.build.small then
				self.smallAt[id] = t
			end
			-- A Bomber growing its shell back beside scrap overlaps it until it drives off.
			local grew = self.smallAt[id] and t - self.smallAt[id] < 4
			for _, c in crates do
				if not grew and c.alive and (c.x - x) ^ 2 + (c.z - z) ^ 2 < (c.radius + r - 1) ^ 2 then
					self:fail(server, "bot inside a crate", `{e.name} at {math.floor(x)}, {math.floor(z)}`)
				end
			end
			local s = self.stuck[id]
			if not s or (x - s.x) ^ 2 + (z - s.z) ^ 2 > 9 or e.bot.mood ~= "roam" or e.stunnedUntil > t then
				self.stuck[id] = { x = x, z = z, at = Engine.clock }
			elseif Engine.clock - s.at > 12 then
				s.at = Engine.clock
				self:fail(server, "bot stuck while roaming", `{e.name} ({e.chassisId} lv {e.level}) at {math.floor(x)}, {math.floor(z)} on {server.services.Workspace:GetAttribute("Map")}`)
			end
		end
	end
	for _, wall in server.services.Workspace.EarthWalls:GetChildren() do
		if wall.Name == "BomberHusk" and not husks[wall] then
			self:fail(server, "a husk nobody owns", "its Bomber left or climbed back in")
		end
	end
end

-- A client's robots: each has a body, close to where the robot is, pointing where it aims.
function Check:client(client)
	local World = self.World
	local byModel = {}
	for _, e in World.entities do
		if e.model and e.model[R].id then
			byModel[e.model[R].id] = e
		end
	end
	for _, model in client.game:GetService("CollectionService"):GetTagged("Robot") do
		local rec = model[R]
		self.firstAt[rec] = self.firstAt[rec] or Engine.clock
		local age = Engine.clock - self.firstAt[rec]
		local root = model.PrimaryPart
		if not root or age < 1.5 then
			continue
		end
		local body = model:FindFirstChild("Body")
		if not body then
			self:fail(client, "robot without a body", `{model.Name} after {math.floor(age)} s`)
			continue
		end
		local e = byModel[rec.id]
		local scale = model:GetAttribute("VisualScale") or 1
		local at = root.Position
		local flipped = model:GetAttribute("Flipped") == true
		for _, p in Engine.partsUnder(body[R]) do
			local pos = Engine.worldOf(p).Position
			local far = (pos - at).Magnitude
			if far > 14 * scale + 4 or far ~= far then
				self:fail(client, "part far from its robot", `{p.props.Name} of {model:GetAttribute("Chassis")} is {math.floor(far)} studs away`)
				break
			end
			if pos.Y < -0.6 * scale and not flipped then
				self:fail(client, "part under the floor", `{p.props.Name} of {model:GetAttribute("Chassis")} at height {string.format("%.1f", pos.Y)}`)
				break
			end
		end
		local carriage = body:FindFirstChild("Carriage")
		if carriage and not flipped then
			local gap = (carriage.Position - at) * V3.new(1, 0, 1)
			self.worst.gap = math.max(self.worst.gap or 0, gap.Magnitude)
		end
		-- The gun points where the server says it aims, within what the turret can turn.
		local gun = body:FindFirstChild("Gun", true)
		if e and gun and e.alive and not flipped and not e.isDummy and not e.isBoss then
			local off = apart(flatAngle(gun.CFrame.LookVector), e.aim)
			local s = self.seen[rec] or { off = 0, since = Engine.clock }
			self.seen[rec] = s
			local hull = flatAngle(root.CFrame.LookVector)
			if off < math.rad(30) or apart(hull, e.aim) > math.rad(80) or not e.firing then
				s.since = Engine.clock
			elseif Engine.clock - s.since > 1.2 then
				self:fail(client, "gun points the wrong way", `{e.chassisId} {if client.me.Character == model then "own" else "other"}: gun {math.floor(math.deg(off))} degrees off its aim`)
				s.since = Engine.clock
			end
		end
	end

	-- Nothing solid stays between you and your own robot, and no tree crown hides it.
	local me = client.me.Character
	local mine = me and me.PrimaryPart
	local view = Game.module(client, "ClientState")
	local arena = client.services.Workspace:FindFirstChild("Arena")
	local blocker = nil
	if mine and arena and view and (me:GetAttribute("HP") or 0) > 0 then
		local eye = client.services.Workspace.CurrentCamera.CFrame.Position
		local from = mine.Position -- the middle of its hull
		if view.camMode == "third" then
			local hit = client.services.Workspace:Raycast(from, eye - from, { FilterType = Enum.RaycastFilterType.Include, FilterDescendantsInstances = { arena } })
			blocker = hit and hit.Instance.Name
		end
		for _, part in client.game:GetService("CollectionService"):GetTagged("Overhead") do
			local way = eye - from
			local gap = part.Position - from
			local near = way * math.clamp(gap:Dot(way) / way:Dot(way), 0, 1)
			local size = part.Size
			if part.LocalTransparencyModifier >= 0.5 or (near - gap).Magnitude > size.Magnitude / 2 then
				continue
			end
			if math.min(size.X, size.Y, size.Z) > 5 and size.X == size.Y and size.Y == size.Z then -- a tree crown
				blocker = if (near - gap).Magnitude < size.X / 2 - 1 then "a tree crown" else blocker
				continue
			end
			for i = 1, 60 do -- a beam, a platform, a crane: any point of the line well inside it
				local q = part.CFrame:PointToObjectSpace(from + way * (i / 60))
				if math.abs(q.X) < size.X / 2 - 0.2 and math.abs(q.Y) < size.Y / 2 - 0.2 and math.abs(q.Z) < size.Z / 2 - 0.2 then
					blocker = `an overhead {part.Name}`
					break
				end
			end
		end
	end
	local v = self.views[client.name] or { since = Engine.clock }
	self.views[client.name] = v
	if not blocker then
		v.since = Engine.clock
	elseif Engine.clock - v.since > 0.7 then
		self:fail(client, "can't see your own robot", `{blocker} in the way, {view.camMode} view`)
		v.since = Engine.clock
	end
end

function Check:sample()
	local row = { at = Engine.clock }
	for _, m in self.game:machines() do
		row[m.name] = { things = m.population, connections = m.connections, timers = #m.timers, writes = m.writes, created = m.created, received = if m.link then m.link.received else 0, sounds = m.sounds, particles = m.particles }
	end
	table.insert(self.samples, row)
end

function Check:tick()
	local f = self.game.frame
	if f % 15 == 0 then
		self:server()
		for _, c in self.game.clients do
			if c.running then
				self:client(c)
			end
		end
	end
	if f % 600 == 0 then
		self:sample()
	end
end

function Check:problems()
	local list = {}
	for _, m in self.everyone or self.game:machines() do
		for _, p in m.problems do
			table.insert(list, p)
		end
	end
	return list
end

return Check
