--!nocheck
-- A small stand-in for the Roblox engine (D103), so the game's real server and client
-- scripts run in Lune with no Studio: instances, signals, tasks, tags, attributes, joints,
-- tweens, raycasts and replication, on a clock the test controls.
--
-- Every property is checked against Roblox's own reflection data (name, type, read-only), so
-- a typo or a wrong type fails here the way it does in Studio. What it can't judge: real
-- physics, real rendering, frame rate on a device. Those still need a Studio play test.
--
-- One "machine" is one running copy of the game: the server, or one player's client.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local V3, V2, CF, C3 = roblox.Vector3, roblox.Vector2, roblox.CFrame, roblox.Color3
local UD2, UD, Enum = roblox.UDim2, roblox.UDim, roblox.Enum
local db = roblox.getReflectionDatabase()

local R = 1 -- where an instance keeps its record (a number, so it never clashes with a member name)

local Engine = {
	clock = 0, -- seconds since the test began, the same for every machine
	EPOCH = 1798000000, -- what the clock reads at 0, as a real server time
	deferred = false, -- Workspace.SignalBehavior: false = Immediate, true = Deferred
	R = R,
}

local function report(m, kind: string, message: any, trace: string?)
	message = tostring(message)
	local key = kind .. ":" .. message:gsub("%-?%d+%.?%d*", "#")
	local p = m.known[key]
	if p then
		p.count += 1
		return
	end
	p = { kind = kind, message = message, trace = trace, count = 1, at = Engine.clock, machine = m.name }
	m.known[key] = p
	table.insert(m.problems, p)
end
Engine.report = report

-- Threads and signals ---------------------------------------------------------------

local function resume(m, thread: thread, ...)
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		report(m, "error", err, debug.traceback(thread))
	end
end

local function spawn(m, fn, ...): thread
	local thread = if type(fn) == "thread" then fn else coroutine.create(fn)
	resume(m, thread, ...)
	return thread
end
Engine.spawn = spawn

local Signal = { __robloxType = "RBXScriptSignal" }
Signal.__index = Signal
local Connection = { __robloxType = "RBXScriptConnection" }
Connection.__index = Connection

local function newSignal(m, name: string)
	return setmetatable({ m = m, name = name, list = {} }, Signal)
end

function Connection:Disconnect()
	if self.Connected then
		self.Connected = false
		local list = self.signal.list
		local i = table.find(list, self)
		if i then
			table.remove(list, i)
			self.signal.m.connections -= 1
		end
	end
end

function Signal:Connect(fn)
	if type(fn) ~= "function" then
		error("Attempt to connect failed: Passed value is not a function", 2)
	end
	local c = setmetatable({ Connected = true, signal = self, fn = fn }, Connection)
	table.insert(self.list, c)
	self.m.connections += 1
	local backlog = self.backlog
	if backlog then -- a RemoteEvent holds what arrived before anyone listened
		self.backlog = nil
		for _, args in backlog do
			table.insert(self.m.queue, { conn = c, args = args })
		end
	end
	return c
end

function Signal:Once(fn)
	local c
	c = self:Connect(function(...)
		c:Disconnect()
		fn(...)
	end)
	return c
end

function Signal:Wait()
	local thread, m = coroutine.running(), self.m
	local c
	c = self:Connect(function(...)
		c:Disconnect()
		resume(m, thread, ...)
	end)
	return coroutine.yield()
end

local function fire(sig, ...)
	local list = sig.list
	if #list == 0 then
		return
	end
	local m = sig.m
	if Engine.deferred and not sig.now then
		local args = table.pack(...)
		for _, c in list do
			table.insert(m.queue, { conn = c, args = args })
		end
	elseif #list == 1 then
		spawn(m, list[1].fn, ...)
	else
		for _, c in table.clone(list) do
			if c.Connected then
				spawn(m, c.fn, ...)
			end
		end
	end
end
Engine.fire = fire

-- Runs everything deferred (task.defer, and events when SignalBehavior is Deferred).
local function flush(m)
	local depth = 0
	while #m.queue > 0 do
		depth += 1
		if depth > 80 then
			report(m, "error", "Maximum event re-entrancy depth exceeded")
			table.clear(m.queue)
			return
		end
		local q = m.queue
		m.queue = {}
		for _, item in q do
			if item.thread then
				resume(m, item.thread, table.unpack(item.args, 1, item.args.n))
			elseif item.conn.Connected then
				spawn(m, item.conn.fn, table.unpack(item.args, 1, item.args.n))
			end
		end
	end
end
Engine.flush = flush

local function sleep(m, seconds: number, thread: thread, ...)
	table.insert(m.timers, { at = Engine.clock + math.max(0, seconds or 0), start = Engine.clock, thread = thread, args = table.pack(...) })
end

local function runTimers(m)
	local due, rest = {}, {}
	for _, t in m.timers do
		table.insert(if t.at <= Engine.clock + 1e-9 then due else rest, t)
	end
	if #due == 0 then
		return
	end
	m.timers = rest -- anything scheduled while these run lands in the new list
	table.sort(due, function(a, b)
		return a.at < b.at
	end)
	for _, t in due do
		if t.wait then
			resume(m, t.thread, Engine.clock - t.start)
		elseif not t.cancelled then
			resume(m, t.thread, table.unpack(t.args, 1, t.args.n))
		end
	end
end

-- Classes ---------------------------------------------------------------------------

local METHODS, EVENTS, GET, SET = {}, {}, {}, {}
for _, t in { METHODS, EVENTS, GET, SET } do
	setmetatable(t, { __index = function(self, k)
		local v = {}
		rawset(self, k, v)
		return v
	end })
end

local ZERO = {
	Bool = false, Float32 = 0, Float64 = 0, Int32 = 0, Int64 = 0, String = "", ContentId = "",
	Vector3 = V3.zero, Vector2 = V2.zero, CFrame = CF.identity, Color3 = C3.new(), UDim2 = UD2.new(), UDim = UD.new(),
}
-- Defaults the reflection data doesn't carry.
local EXTRA = {
	Humanoid = { Health = 100 },
	Sound = { TimeLength = 1, IsLoaded = true },
	Workspace = { StreamingEnabled = true },
	Lighting = { ClockTime = 14 },
}
local LUA_TYPE = {
	Bool = "boolean", Float32 = "number", Float64 = "number", Int32 = "number", Int64 = "number", String = "string", ContentId = "string",
	Color3uint8 = "Color3",
}

local classes = {}
local function classOf(name: string)
	local c = classes[name]
	if c then
		return c
	end
	local raw = db:GetClass(name)
	if not raw then
		error(`Unable to create an Instance of type "{name}"`, 3)
	end
	local up = raw.Superclass and classOf(raw.Superclass)
	c = { name = name, isa = {}, kinds = {}, locked = {}, defaults = {}, methods = {}, events = {}, get = {}, set = {} }
	for _, field in { "isa", "kinds", "locked", "defaults", "methods", "events", "get", "set" } do
		if up then
			for k, v in up[field] do
				c[field][k] = v
			end
		end
	end
	c.isa[name] = true
	for key, p in raw.Properties do
		c.kinds[key] = tostring(p.Datatype)
		local access = tostring(p.Scriptability)
		c.locked[key] = if access == "ReadWrite" then nil else access
	end
	for key, v in raw.DefaultProperties do
		c.defaults[key] = v
	end
	for key, v in EXTRA[name] or {} do
		c.defaults[key] = v
	end
	for key, v in METHODS[name] do
		c.methods[key] = v
	end
	for _, key in EVENTS[name] do
		c.events[key] = true
	end
	for key, v in GET[name] do
		c.get[key] = v
	end
	for key, v in SET[name] do
		c.set[key] = v
	end
	classes[name] = c
	return c
end

local Meta = { __robloxType = "Instance" }

local function isInstance(v): boolean
	return type(v) == "table" and getmetatable(v) == Meta
end
Engine.isInstance = isInstance

local function kindOf(v): string
	local mt = if type(v) == "table" then getmetatable(v) else nil
	return if type(mt) == "table" and mt.__robloxType then mt.__robloxType else typeof(v)
end

local function fullName(rec): string
	local out = rec.props.Name
	local p = rec.parent
	while p and p.parent do
		out = p.props.Name .. "." .. out
		p = p.parent
	end
	return out
end

local function broken(v, kind: string): boolean
	local sum = 0
	if kind == "number" then
		sum = v
	elseif kind == "Vector3" then
		sum = v.X + v.Y + v.Z
	elseif kind == "CFrame" then
		for _, n in { v:GetComponents() } do
			sum += n
		end
	elseif kind == "UDim2" then
		sum = v.X.Scale + v.X.Offset + v.Y.Scale + v.Y.Offset
	else
		return false
	end
	return sum ~= sum or math.abs(sum) > 1e9
end

-- Checks a value against a property's type, the way the engine does on assignment.
local function coerce(rec, key: string, value)
	local kind = rec.cls.kinds[key]
	local got = kindOf(value)
	if kind == "Ref" then
		if value ~= nil and got ~= "Instance" then
			error(`invalid argument #3 (Instance expected, got {got})`, 3)
		end
		return value
	end
	if kind:sub(1, 5) == "Enum." then
		if got == "EnumItem" and tostring(value):sub(1, #kind + 1) == kind .. "." then
			return value
		end
		error(`Invalid value for {key} on {rec.cls.name}: expected {kind}, got {tostring(value)}`, 3)
	end
	local want = LUA_TYPE[kind] or kind
	if want == "string" and got == "number" then
		return tostring(value)
	end
	if got ~= want then
		error(`Unable to assign property {key}. {want} expected, got {got}`, 3)
	end
	if broken(value, want) then
		report(rec.m, "nan", `{rec.cls.name}.{key} was given {tostring(value)}`, debug.traceback())
	end
	return value
end

-- Joints ----------------------------------------------------------------------------
-- A part held by a joint has rec.drive; its place is worked out from its parent's on every
-- read, so moving a turret moves the barrels on it.

local function worldOf(rec)
	local d = rec.drive
	if not d then
		return rec.cf
	end
	local cf = worldOf(d.from)
	if d.motor then
		local p = d.motor.props
		local c1 = p.C1
		if d.flip then
			return cf * (c1 or CF.identity) * ((p.C0 or CF.identity) * (p.Transform or CF.identity)):Inverse()
		end
		if p.C0 then
			cf *= p.C0
		end
		if p.Transform then
			cf *= p.Transform
		end
		return if c1 then cf * c1:Inverse() else cf
	end
	return cf * d.offset
end
Engine.worldOf = worldOf

local function unlink(j)
	local child = j.child
	if child then
		child.cf = worldOf(child)
		child.drive = nil
		j.child = nil
	end
end

local function link(j)
	unlink(j)
	local a, b = j.props.Part0, j.props.Part1
	if not a or not b then
		return
	end
	a, b = a[R], b[R]
	local weld = j.cls.isa.WeldConstraint
	if weld and not j.offset then -- a WeldConstraint keeps the parts as they were when it was made
		j.offset = worldOf(a):Inverse() * worldOf(b)
	end
	if not (j.live and a.live and b.live) or j.props.Enabled == false then
		return
	end
	if not b.drive and not b.props.Anchored then
		b.drive = if weld then { from = a, offset = j.offset } else { from = a, motor = j }
		j.child = b
	elseif not a.drive and not a.props.Anchored then
		a.drive = if weld then { from = b, offset = j.offset:Inverse() } else { from = b, motor = j, flip = true }
		j.child = a
	else
		report(j.m, "joint", `{fullName(j)} joins two parts that are already held`)
	end
end

local function touchJoint(j, key: string, old)
	if key == "Part0" or key == "Part1" then
		j.offset = nil
		for _, p in { old, j.props[key] } do
			if p then
				p[R].joints = p[R].joints or {}
				p[R].joints[j] = if p == j.props.Part0 or p == j.props.Part1 then true else nil
			end
		end
		link(j)
	elseif key == "Enabled" then
		link(j)
	end
end

-- Tree --------------------------------------------------------------------------------

local function signalOf(rec, name: string)
	rec.sigs = rec.sigs or {}
	local s = rec.sigs[name]
	if not s then
		s = newSignal(rec.m, name)
		rec.sigs[name] = s
	end
	return s
end
Engine.signalOf = function(inst, name: string)
	return signalOf(inst[R], name)
end

local function fireOn(rec, name: string, ...)
	local s = rec.sigs and rec.sigs[name]
	if s then
		fire(s, ...)
	end
end
Engine.fireOn = function(inst, name: string, ...)
	fireOn(inst[R], name, ...)
end

local function walk(rec, out)
	table.insert(out, rec)
	for _, kid in rec.kids do
		walk(kid, out)
	end
	return out
end

local function tagList(m, tag: string)
	local t = m.tags[tag]
	if not t then
		t = { list = {}, added = newSignal(m, "InstanceAdded"), removed = newSignal(m, "InstanceRemoved") }
		m.tags[tag] = t
	end
	return t
end

local function enterTag(rec, tag: string)
	local t = tagList(rec.m, tag)
	table.insert(t.list, rec.self)
	fire(t.added, rec.self)
end

local function leaveTag(rec, tag: string)
	local t = tagList(rec.m, tag)
	local i = table.find(t.list, rec.self)
	if i then
		table.remove(t.list, i)
		fire(t.removed, rec.self)
	end
end

local function setLive(rec, live: boolean, shared: boolean)
	local all = walk(rec, {})
	if not live then
		for _, r in all do -- read every place before any joint lets go
			if r.drive then
				r.cf = worldOf(r)
			end
		end
	end
	local joints = {}
	for _, r in all do
		r.live, r.shared = live, shared
		if r.cls.isa.JointInstance or r.cls.isa.WeldConstraint then
			joints[r] = true
		end
		if r.joints then
			for j in r.joints do
				joints[j] = true
			end
		end
	end
	if not live then
		for j in joints do
			local child = j.child
			if child then
				child.drive = nil
				j.child = nil
			end
		end
	end
	for j in joints do
		link(j)
	end
	rec.m.population += if live then #all else -#all
	for _, r in all do
		if r.tags then
			for tag in r.tags do
				if live then
					enterTag(r, tag)
				else
					leaveTag(r, tag)
				end
			end
		end
	end
end

local function setParent(rec, new)
	if new ~= nil and not isInstance(new) then
		error(`invalid argument #3 (Instance expected, got {kindOf(new)})`, 3)
	end
	local up = new and new[R]
	local old = rec.parent
	if up == old then
		return
	end
	if rec.gone then
		error(`The Parent property of {rec.props.Name} is locked, current parent: NULL, new parent {if up then up.props.Name else "NULL"}`, 3)
	end
	local a = up
	while a do
		if a == rec then
			error(`Attempt to set parent of {fullName(rec)} to {fullName(up)} would result in circular reference`, 3)
		end
		a = a.parent
	end
	if old then
		local i = table.find(old.kids, rec)
		if i then
			table.remove(old.kids, i)
		end
	end
	rec.parent = up
	if up then
		table.insert(up.kids, rec)
	end
	local live, shared = up ~= nil and up.live == true, up ~= nil and up.shared == true
	local m = rec.m
	if m.net and rec.shared and not shared then
		m.net.gone(rec)
	end
	if live ~= (rec.live == true) or shared ~= (rec.shared == true) then
		setLive(rec, live, shared)
	end
	if m.net and shared then
		m.net.placed(rec)
	end
	-- Anything that caches the parts under a folder watches this number.
	local top = old
	while top do
		top.version = (top.version or 0) + 1
		top = top.parent
	end
	top = up
	while top do
		top.version = (top.version or 0) + 1
		top = top.parent
	end
	if old then
		fireOn(old, "ChildRemoved", rec.self)
	end
	if up then
		fireOn(up, "ChildAdded", rec.self)
	end
	fireOn(rec, "AncestryChanged", rec.self, new)
	fireOn(rec, "prop:Parent")
end

local function create(m, className: string)
	local cls = classOf(className)
	local rec = { cls = cls, props = { Name = className }, kids = {}, m = m, live = false }
	local self = setmetatable({ rec }, Meta)
	rec.self = self
	if cls.isa.BasePart then
		rec.cf = CF.identity
	end
	m.created += 1
	m.createdOf[className] = (m.createdOf[className] or 0) + 1
	return self
end
Engine.create = create

local function changed(rec, key: string)
	if rec.sigs then
		fireOn(rec, "prop:" .. key)
		fireOn(rec, "Changed", key)
	end
	if rec.shared and rec.m.net then
		rec.m.net.set(rec, key)
	end
end
Engine.changed = changed

Meta.__index = function(self, key)
	local rec = rawget(self, R)
	local cls = rec.cls
	local get = cls.get[key]
	if get then
		return get(rec)
	end
	local v = rec.props[key]
	if v ~= nil then
		return v
	end
	v = cls.methods[key]
	if v then
		return v
	end
	if cls.events[key] then
		return signalOf(rec, key)
	end
	local kind = cls.kinds[key]
	if kind then
		if cls.locked[key] == "None" then
			error(`{key} is not a scriptable member of {cls.name}`, 2)
		end
		v = cls.defaults[key]
		return if v ~= nil then v else ZERO[kind]
	end
	for _, kid in rec.kids do
		if kid.props.Name == key then
			return kid.self
		end
	end
	error(`{tostring(key)} is not a valid member of {cls.name} "{fullName(rec)}"`, 2)
end

Meta.__newindex = function(self, key, value)
	local rec = rawget(self, R)
	local cls = rec.cls
	rec.m.writes += 1
	if key == "Parent" then
		setParent(rec, value)
		return
	end
	if not cls.kinds[key] then
		error(`{tostring(key)} is not a valid member of {cls.name} "{fullName(rec)}"`, 2)
	end
	if cls.locked[key] then
		error(`Unable to assign property {key}. Property is read only`, 2)
	end
	value = coerce(rec, key, value)
	local set = cls.set[key]
	if set then
		set(rec, value)
		changed(rec, key)
		return
	end
	local old = rec.props[key]
	if old == nil then
		old = cls.defaults[key]
	end
	if old == value then
		return
	end
	rec.props[key] = value
	if cls.isa.JointInstance or cls.isa.WeldConstraint then
		touchJoint(rec, key, old)
	end
	changed(rec, key)
end

Meta.__tostring = function(self)
	return rawget(self, R).props.Name
end

-- Instance ------------------------------------------------------------------------------

EVENTS.Instance = { "ChildAdded", "ChildRemoved", "DescendantAdded", "DescendantRemoving", "AncestryChanged", "Destroying", "Changed", "AttributeChanged" }
GET.Instance.Parent = function(rec)
	return rec.parent and rec.parent.self
end

local I = METHODS.Instance
local function me(self)
	if not isInstance(self) then
		error("Expected ':' not '.' calling member function", 3)
	end
	return rawget(self, R)
end

function I:IsA(name)
	return me(self).cls.isa[name] == true
end
function I:GetChildren()
	local out = {}
	for i, kid in me(self).kids do
		out[i] = kid.self
	end
	return out
end
function I:GetDescendants()
	local out = walk(me(self), {})
	table.remove(out, 1)
	for i, r in out do
		out[i] = r.self
	end
	return out
end
function I:FindFirstChild(name, deep)
	for _, kid in me(self).kids do
		if kid.props.Name == name then
			return kid.self
		end
	end
	if deep then
		for _, kid in me(self).kids do
			local found = I.FindFirstChild(kid.self, name, true)
			if found then
				return found
			end
		end
	end
	return nil
end
function I:FindFirstChildOfClass(name)
	for _, kid in me(self).kids do
		if kid.cls.name == name then
			return kid.self
		end
	end
	return nil
end
function I:FindFirstChildWhichIsA(name)
	for _, kid in me(self).kids do
		if kid.cls.isa[name] then
			return kid.self
		end
	end
	return nil
end
function I:FindFirstAncestorOfClass(name)
	local p = me(self).parent
	while p do
		if p.cls.name == name then
			return p.self
		end
		p = p.parent
	end
	return nil
end
function I:FindFirstAncestor(name)
	local p = me(self).parent
	while p do
		if p.props.Name == name then
			return p.self
		end
		p = p.parent
	end
	return nil
end
function I:WaitForChild(name, timeout)
	local rec = me(self)
	local found = I.FindFirstChild(self, name)
	if found then
		return found
	end
	table.insert(rec.m.waits, { rec = rec, name = name, start = Engine.clock, timeout = timeout, thread = coroutine.running() })
	return coroutine.yield()
end
function I:IsDescendantOf(other)
	local p, target = me(self).parent, me(other)
	while p do
		if p == target then
			return true
		end
		p = p.parent
	end
	return false
end
function I:IsAncestorOf(other)
	return I.IsDescendantOf(other, self)
end
function I:GetFullName()
	return fullName(me(self))
end
function I:GetPropertyChangedSignal(key)
	local rec = me(self)
	if not rec.cls.kinds[key] then
		error(`{key} is not a valid property name.`, 2)
	end
	return signalOf(rec, "prop:" .. key)
end

local ATTRIBUTE = { string = true, boolean = true, number = true, UDim = true, UDim2 = true, BrickColor = true, Color3 = true, Vector2 = true, Vector3 = true, CFrame = true, NumberSequence = true, ColorSequence = true, NumberRange = true, Rect = true, Font = true, EnumItem = true }
function I:SetAttribute(name, value)
	local rec = me(self)
	if type(name) ~= "string" or not name:match("^[%w_]+$") or #name > 100 then
		error(`Attribute name "{tostring(name)}" is not valid`, 2)
	end
	if value ~= nil and not ATTRIBUTE[kindOf(value)] then
		error(`{kindOf(value)} is not a supported attribute type`, 2)
	end
	if value ~= value then
		report(rec.m, "nan", `attribute {name} was set to NaN`, debug.traceback())
	end
	rec.m.writes += 1
	rec.attrs = rec.attrs or {}
	if rec.attrs[name] == value then
		return
	end
	rec.attrs[name] = value
	fireOn(rec, "attr:" .. name)
	fireOn(rec, "AttributeChanged", name)
	if rec.shared and rec.m.net then
		rec.m.net.attr(rec, name)
	end
end
function I:GetAttribute(name)
	local attrs = me(self).attrs
	return attrs and attrs[name]
end
function I:GetAttributes()
	return table.clone(me(self).attrs or {})
end
function I:GetAttributeChangedSignal(name)
	return signalOf(me(self), "attr:" .. name)
end
function I:AddTag(tag)
	local rec = me(self)
	rec.tags = rec.tags or {}
	if not rec.tags[tag] then
		rec.tags[tag] = true
		if rec.live then
			enterTag(rec, tag)
		end
		if rec.shared and rec.m.net then
			rec.m.net.tag(rec, tag, true)
		end
	end
end
function I:RemoveTag(tag)
	local rec = me(self)
	if rec.tags and rec.tags[tag] then
		rec.tags[tag] = nil
		if rec.live then
			leaveTag(rec, tag)
		end
		if rec.shared and rec.m.net then
			rec.m.net.tag(rec, tag, false)
		end
	end
end
function I:HasTag(tag)
	local tags = me(self).tags
	return tags ~= nil and tags[tag] == true
end
function I:GetTags()
	local out = {}
	for tag in me(self).tags or {} do
		table.insert(out, tag)
	end
	return out
end

function I:Destroy()
	local rec = me(self)
	if rec.gone then
		return
	end
	local all = walk(rec, {})
	fireOn(rec, "Destroying")
	setParent(rec, nil)
	for _, r in all do
		r.gone = true
		r.parent = nil
		if r.sigs then
			for _, s in r.sigs do
				for _, c in s.list do
					c.Connected = false
				end
				r.m.connections -= #s.list
				table.clear(s.list)
			end
		end
	end
	for _, r in all do
		r.kids = {}
	end
end
function I:ClearAllChildren()
	for _, kid in table.clone(me(self).kids) do
		I.Destroy(kid.self)
	end
end

function I:Clone()
	local map, refs = {}, {}
	local function copy(rec)
		local new = create(rec.m, rec.cls.name)[R]
		map[rec] = new
		new.cf, new.offset, new.source = if rec.drive then worldOf(rec) else rec.cf, rec.offset, rec.source
		new.attrs = rec.attrs and table.clone(rec.attrs)
		new.tags = rec.tags and table.clone(rec.tags)
		for k, v in rec.props do
			if isInstance(v) then
				table.insert(refs, { new, k, v[R] })
			else
				new.props[k] = v
			end
		end
		for _, kid in rec.kids do
			setParent(copy(kid), new.self)
		end
		return new
	end
	local new = copy(me(self))
	for _, r in refs do
		local target = map[r[3]] or r[3]
		local offset = r[1].offset
		r[1].props[r[2]] = target.self
		if r[1].cls.isa.JointInstance or r[1].cls.isa.WeldConstraint then
			touchJoint(r[1], r[2], nil)
			r[1].offset = offset
		end
	end
	return new.self
end

-- Parts, attachments and models -----------------------------------------------------------

GET.BasePart.CFrame = worldOf
GET.BasePart.Position = function(rec)
	return worldOf(rec).Position
end
local function degrees(rec)
	local x, y, z = worldOf(rec):ToOrientation()
	return V3.new(math.deg(x), math.deg(y), math.deg(z))
end
GET.BasePart.Orientation, GET.BasePart.Rotation = degrees, degrees
GET.BasePart.AssemblyLinearVelocity = function(rec)
	return rec.vel or V3.zero
end
GET.BasePart.AssemblyAngularVelocity = function(rec)
	return rec.spin or V3.zero
end
SET.BasePart.AssemblyLinearVelocity = function(rec, v)
	rec.vel = v
end
SET.BasePart.AssemblyAngularVelocity = function(rec, v)
	rec.spin = v
end
SET.BasePart.CFrame = function(rec, cf)
	if rec.drive then
		report(rec.m, "joint", `CFrame written on {fullName(rec)}, which a joint holds`, debug.traceback())
		return
	end
	rec.cf = cf
	rec.moved = true
end
SET.BasePart.Position = function(rec, p)
	SET.BasePart.CFrame(rec, CF.new(p) * worldOf(rec).Rotation)
end
METHODS.BasePart = {
	SetNetworkOwner = function(self, player)
		me(self).owner = player
	end,
	GetNetworkOwner = function(self)
		return me(self).owner
	end,
	GetMass = function()
		return 1
	end,
	ApplyImpulse = function(self, v)
		local rec = me(self)
		rec.vel = (rec.vel or V3.zero) + v
	end,
}
EVENTS.BasePart = { "Touched", "TouchEnded" }

local function attachmentWorld(rec)
	local at = rec.props.CFrame or CF.identity
	return if rec.parent and rec.parent.cf then worldOf(rec.parent) * at else at
end
GET.Attachment.WorldCFrame = attachmentWorld
GET.Attachment.WorldPosition = function(rec)
	return attachmentWorld(rec).Position
end
GET.Attachment.Position = function(rec)
	return (rec.props.CFrame or CF.identity).Position
end
SET.Attachment.Position = function(rec, p)
	rec.props.CFrame = CF.new(p) * (rec.props.CFrame or CF.identity).Rotation
end
SET.Attachment.WorldPosition = function(rec, p)
	local parent = rec.parent -- with no parent yet, it is a plain Position, as in Roblox
	rec.props.CFrame = CF.new(if parent and parent.cf then worldOf(parent):PointToObjectSpace(p) else p)
end
SET.Attachment.WorldCFrame = function(rec, cf)
	rec.props.CFrame = if rec.parent and rec.parent.cf then worldOf(rec.parent):ToObjectSpace(cf) else cf
end

-- Every BasePart under a record, cached until something is added or removed there.
local function partsUnder(rec)
	local cache = rec.partCache
	if cache and cache.version == rec.version then
		return cache.list
	end
	local list = {}
	for _, r in walk(rec, {}) do
		if r.cf then
			table.insert(list, r)
		end
	end
	rec.partCache = { version = rec.version, list = list }
	return list
end
Engine.partsUnder = partsUnder

local function bounds(rec, frame)
	local lo, hi = V3.new(math.huge, math.huge, math.huge), V3.new(-math.huge, -math.huge, -math.huge)
	for _, p in partsUnder(rec) do
		local rel = frame:ToObjectSpace(worldOf(p))
		local half = p.self.Size / 2
		local r, u, b = rel.RightVector, rel.UpVector, rel.LookVector
		local ext = V3.new(
			math.abs(r.X) * half.X + math.abs(u.X) * half.Y + math.abs(b.X) * half.Z,
			math.abs(r.Y) * half.X + math.abs(u.Y) * half.Y + math.abs(b.Y) * half.Z,
			math.abs(r.Z) * half.X + math.abs(u.Z) * half.Y + math.abs(b.Z) * half.Z
		)
		lo, hi = lo:Min(rel.Position - ext), hi:Max(rel.Position + ext)
	end
	return lo, hi
end
local function pivotOf(rec)
	local primary = rec.props.PrimaryPart
	if rec.cf then
		return worldOf(rec) * (rec.props.PivotOffset or CF.identity)
	elseif primary then
		return worldOf(primary[R]) * (primary[R].props.PivotOffset or CF.identity)
	elseif rec.props.WorldPivot then
		return rec.props.WorldPivot
	end
	if #partsUnder(rec) == 0 then
		return CF.identity
	end
	local lo, hi = bounds(rec, CF.identity)
	return CF.new((lo + hi) / 2)
end
METHODS.PVInstance = {
	GetPivot = function(self)
		return pivotOf(me(self))
	end,
	PivotTo = function(self, cf)
		local rec = me(self)
		if broken(cf, "CFrame") then
			report(rec.m, "nan", `{fullName(rec)}:PivotTo was given {tostring(cf)}`, debug.traceback())
		end
		local old = pivotOf(rec):Inverse()
		for _, p in partsUnder(rec) do
			if not p.drive then
				p.cf = cf * (old * p.cf)
				p.moved = true
				if p.shared and p.m.net then
					p.m.net.set(p, "CFrame")
				end
			end
		end
		if rec.cls.isa.Model and not rec.props.PrimaryPart then
			rec.props.WorldPivot = cf
		end
	end,
}
METHODS.Model = {
	GetBoundingBox = function(self)
		local rec = me(self)
		if #partsUnder(rec) == 0 then
			return pivotOf(rec), V3.zero
		end
		local frame = pivotOf(rec).Rotation
		local lo, hi = bounds(rec, frame)
		return frame * CF.new((lo + hi) / 2), hi - lo
	end,
	GetExtentsSize = function(self)
		local _, size = METHODS.Model.GetBoundingBox(self)
		return size
	end,
	GetScale = function(self)
		return me(self).scale or 1
	end,
	ScaleTo = function(self, factor)
		local rec = me(self)
		local k = factor / (rec.scale or 1)
		rec.scale = factor
		local pivot = pivotOf(rec)
		for _, r in walk(rec, {}) do
			if r.cf then
				local rel = pivot:ToObjectSpace(r.cf)
				r.cf = pivot * (CF.new(rel.Position * k) * rel.Rotation)
				r.props.Size = r.self.Size * k
			elseif r.cls.isa.Attachment then
				local at = r.props.CFrame or CF.identity
				r.props.CFrame = CF.new(at.Position * k) * at.Rotation
			elseif r.cls.isa.JointInstance then
				local c0 = r.props.C0 or CF.identity
				r.props.C0 = CF.new(c0.Position * k) * c0.Rotation
			end
		end
	end,
}

-- Rays --------------------------------------------------------------------------------------

local function rayBox(o, d, half)
	local near, far, axis, side = -math.huge, math.huge, "X", 1
	for _, k in { "X", "Y", "Z" } do
		local oo, dd, h = o[k], d[k], half[k]
		if math.abs(dd) < 1e-9 then
			if math.abs(oo) > h then
				return nil
			end
		else
			local t1, t2 = (-h - oo) / dd, (h - oo) / dd
			local s = -1
			if t1 > t2 then
				t1, t2, s = t2, t1, 1
			end
			if t1 > near then
				near, axis, side = t1, k, s
			end
			far = math.min(far, t2)
		end
	end
	if near > far or near < 0 or near > 1 then -- a ray that starts inside a part ignores it
		return nil
	end
	return near, V3.new(if axis == "X" then side else 0, if axis == "Y" then side else 0, if axis == "Z" then side else 0)
end

local function rayRound(o, d, radius, half)
	-- A cylinder along X (half = its half length), or a ball when half is nil.
	local a = d.Y ^ 2 + d.Z ^ 2 + (if half then 0 else d.X ^ 2)
	local b = 2 * (o.Y * d.Y + o.Z * d.Z + (if half then 0 else o.X * d.X))
	local c = o.Y ^ 2 + o.Z ^ 2 + (if half then 0 else o.X ^ 2) - radius ^ 2
	local best, normal = nil, nil
	if a > 1e-12 then
		local disc = b * b - 4 * a * c
		if disc < 0 then
			return nil
		end
		local t = (-b - math.sqrt(disc)) / (2 * a)
		local p = o + d * t
		if t >= 0 and t <= 1 and (not half or math.abs(p.X) <= half) then
			best, normal = t, V3.new(if half then 0 else p.X, p.Y, p.Z) / radius
		end
	end
	if half and math.abs(d.X) > 1e-9 then
		for _, s in { -1, 1 } do
			local t = (s * half - o.X) / d.X
			local p = o + d * t
			if t >= 0 and t <= 1 and s * d.X < 0 and p.Y ^ 2 + p.Z ^ 2 <= radius ^ 2 and (not best or t < best) then
				best, normal = t, V3.new(s, 0, 0)
			end
		end
	end
	return best, normal
end

local function rayPart(rec, origin, direction)
	local cf = worldOf(rec)
	local size = rec.self.Size
	local offset = cf.Position - origin
	local along = math.clamp(offset:Dot(direction) / direction:Dot(direction), 0, 1)
	if (offset - direction * along).Magnitude > size.Magnitude / 2 then
		return nil -- nowhere near: skip the exact test
	end
	local o, d = cf:PointToObjectSpace(origin), cf:VectorToObjectSpace(direction)
	local shape = if rec.cls.name == "Part" then rec.self.Shape.Name else "Block"
	local t, n
	if shape == "Cylinder" then
		t, n = rayRound(o, d, math.min(size.Y, size.Z) / 2, size.X / 2)
	elseif shape == "Ball" then
		t, n = rayRound(o, d, math.min(size.X, size.Y, size.Z) / 2, nil)
	else
		t, n = rayBox(o, d, size / 2)
	end
	return t, n and cf:VectorToWorldSpace(n)
end

METHODS.WorldRoot = {
	Raycast = function(self, origin, direction, params)
		local m = me(self).m
		m.raycasts += 1
		local include = params ~= nil and params.FilterType == Enum.RaycastFilterType.Include
		local list = params and params.FilterDescendantsInstances or {}
		local best, normal, hit = math.huge, nil, nil
		local function try(rec)
			if rec.live and rec.self.CanQuery then
				local t, n = rayPart(rec, origin, direction)
				if t and t < best then
					best, normal, hit = t, n, rec
				end
			end
		end
		if include then
			for _, root in list do
				if root[R].cls.name == "Terrain" then
					for _, fill in root[R].fills do
						local o, d = fill.cf:PointToObjectSpace(origin), fill.cf:VectorToObjectSpace(direction)
						local t, n = rayBox(o, d, fill.size / 2)
						if t and t < best then
							best, normal, hit = t, fill.cf:VectorToWorldSpace(n), root[R]
						end
					end
				else
					for _, rec in partsUnder(root[R]) do
						try(rec)
					end
				end
			end
		else
			local skip = {}
			for _, root in list do
				for _, rec in walk(root[R], {}) do
					skip[rec] = true
				end
			end
			for _, rec in partsUnder(me(self)) do
				if not skip[rec] and rec.cls.name ~= "Terrain" then
					try(rec)
				end
			end
		end
		if not hit then
			return nil
		end
		local at = origin + direction * best
		return { Instance = hit.self, Position = at, Normal = normal, Distance = (at - origin).Magnitude, Material = if hit.cls.name == "Terrain" then Enum.Material.Grass else hit.self.Material }
	end,
	BulkMoveTo = function(self, parts, frames)
		if #parts ~= #frames then
			error("BulkMoveTo: the two lists differ in length", 2)
		end
		me(self).m.writes += #parts
		for i, p in parts do
			SET.BasePart.CFrame(p[R], frames[i])
		end
	end,
}

-- The ground: what was filled, minus what was cleared.
local function fill(self, cf, size, material, round: boolean?)
	local rec = me(self)
	if material ~= Enum.Material.Air then
		table.insert(rec.fills, { cf = cf, size = size, material = material, round = round, color = rec.colors[material.Name] })
	end
end
METHODS.Terrain = {
	FillBlock = fill,
	FillCylinder = function(self, cf, height, radius, material)
		fill(self, cf, V3.new(radius * 2, height, radius * 2), material, true)
	end,
	FillBall = function(self, center, radius, material)
		fill(self, CF.new(center), V3.one * radius * 2, material)
	end,
	Clear = function(self)
		table.clear(me(self).fills)
	end,
	-- One colour a material, for all the ground there is: two in one go means one is lost.
	SetMaterialColor = function(self, material, color)
		local rec = me(self)
		local old = rec.colors[material.Name]
		if old and old ~= color and rec.colored[material.Name] == Engine.clock then
			Engine.report(rec.m, "broken", `Terrain: {material.Name} got two colours at once; only the last one shows`)
		end
		rec.colors[material.Name], rec.colored[material.Name] = color, Engine.clock
	end,
	GetMaterialColor = function()
		return C3.new(0.4, 0.5, 0.3)
	end,
}

-- Camera, screens, sound, particles ------------------------------------------------------------

METHODS.Camera = {
	WorldToViewportPoint = function(self, p)
		local rec = me(self)
		local v = rec.props.ViewportSize
		local rel = self.CFrame:PointToObjectSpace(p)
		local k = v.Y / 2 / math.tan(math.rad(self.FieldOfView) / 2)
		local z = -rel.Z
		local x, y = v.X / 2 + rel.X / math.max(z, 1e-3) * k, v.Y / 2 - rel.Y / math.max(z, 1e-3) * k
		return V3.new(x, y, z), z > 0 and x >= 0 and x <= v.X and y >= 0 and y <= v.Y
	end,
	ViewportPointToRay = function(self, x, y)
		local v = me(self).props.ViewportSize
		local k = v.Y / 2 / math.tan(math.rad(self.FieldOfView) / 2)
		local dir = self.CFrame:VectorToWorldSpace(V3.new((x - v.X / 2) / k, (v.Y / 2 - y) / k, -1)).Unit
		return { Origin = self.CFrame.Position, Direction = dir }
	end,
}
METHODS.Camera.ScreenPointToRay = METHODS.Camera.ViewportPointToRay

local TOP_BAR = 58
local function screenBox(rec)
	local cam = rec.m.services.Workspace.CurrentCamera
	local v = cam.ViewportSize
	local inset = if rec.props.IgnoreGuiInset or rec.props.ScreenInsets == Enum.ScreenInsets.DeviceSafeInsets or rec.props.ScreenInsets == Enum.ScreenInsets.None then 0 else TOP_BAR
	return V2.new(0, inset), V2.new(v.X, v.Y - inset)
end
local function guiBox(rec)
	if rec.cls.isa.ScreenGui then
		return screenBox(rec)
	elseif not rec.cls.isa.GuiObject then
		return V2.zero, V2.new(100, 100)
	end
	local at, size = V2.zero, V2.zero
	if rec.parent then
		at, size = guiBox(rec.parent)
	end
	local s, p, a = rec.self.Size, rec.self.Position, rec.self.AnchorPoint
	local mine = V2.new(size.X * s.X.Scale + s.X.Offset, size.Y * s.Y.Scale + s.Y.Offset)
	return at + V2.new(size.X * p.X.Scale + p.X.Offset - mine.X * a.X, size.Y * p.Y.Scale + p.Y.Offset - mine.Y * a.Y), mine
end
GET.GuiBase2d.AbsolutePosition = function(rec)
	return (guiBox(rec))
end
GET.GuiBase2d.AbsoluteSize = function(rec)
	local _, size = guiBox(rec)
	return size
end
EVENTS.GuiObject = { "InputBegan", "InputChanged", "InputEnded", "MouseEnter", "MouseLeave", "MouseMoved", "TouchTap" }
EVENTS.GuiButton = { "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }

EVENTS.Sound = { "Ended", "Played", "Stopped", "Loaded" }
METHODS.Sound = {
	Play = function(self)
		local rec = me(self)
		rec.props.Playing = true
		rec.m.sounds += 1
		if not self.Looped then
			local thread = coroutine.create(function()
				if not rec.gone then
					rec.props.Playing = false
					fireOn(rec, "Ended", self.SoundId)
				end
			end)
			sleep(rec.m, 1 / math.max(0.1, self.PlaybackSpeed), thread)
		end
	end,
	Stop = function(self)
		me(self).props.Playing = false
	end,
}
METHODS.ParticleEmitter = {
	Emit = function(self, count)
		me(self).m.particles += count or 16
	end,
	Clear = function() end,
}
METHODS.Trail = { Clear = function() end }

-- Tweens -------------------------------------------------------------------------------------

local ease = {
	Linear = function(t)
		return t
	end,
	Sine = function(t)
		return 1 - math.cos(t * math.pi / 2)
	end,
	Quad = function(t)
		return t ^ 2
	end,
	Cubic = function(t)
		return t ^ 3
	end,
	Quart = function(t)
		return t ^ 4
	end,
	Quint = function(t)
		return t ^ 5
	end,
	Exponential = function(t)
		return if t <= 0 then 0 else 2 ^ (10 * (t - 1))
	end,
	Circular = function(t)
		return 1 - math.sqrt(math.max(0, 1 - t * t))
	end,
	Back = function(t)
		return t * t * (2.70158 * t - 1.70158)
	end,
	Elastic = function(t)
		return if t <= 0 or t >= 1 then t else -(2 ^ (10 * t - 10)) * math.sin((t * 10 - 10.75) * 2 * math.pi / 3)
	end,
	Bounce = function(t)
		t = 1 - t
		local v = if t < 1 / 2.75 then 7.5625 * t * t elseif t < 2 / 2.75 then 7.5625 * (t - 1.5 / 2.75) ^ 2 + 0.75 elseif t < 2.5 / 2.75 then 7.5625 * (t - 2.25 / 2.75) ^ 2 + 0.9375 else 7.5625 * (t - 2.625 / 2.75) ^ 2 + 0.984375
		return 1 - v
	end,
}
local function easeAt(info, t: number): number
	local f = ease[info.EasingStyle.Name]
	local dir = info.EasingDirection.Name
	if dir == "In" then
		return f(t)
	elseif dir == "Out" then
		return 1 - f(1 - t)
	end
	return if t < 0.5 then f(t * 2) / 2 else 1 - f(2 - t * 2) / 2
end
local TWEENABLE = { number = true, boolean = true, CFrame = true, Rect = true, Color3 = true, UDim = true, UDim2 = true, Vector2 = true, Vector3 = true, EnumItem = true }

EVENTS.TweenBase = { "Completed" }
METHODS.TweenBase = {
	Play = function(self)
		local rec = me(self)
		local t = rec.tween
		t.from, t.start = {}, Engine.clock + t.info.DelayTime
		for key in t.goals do
			t.from[key] = t.target[key]
		end
		rec.m.tweens[rec] = t
	end,
	Cancel = function(self)
		local rec = me(self)
		if rec.m.tweens[rec] then
			rec.m.tweens[rec] = nil
			fireOn(rec, "Completed", Enum.PlaybackState.Cancelled)
		end
	end,
	Pause = function(self)
		me(self).m.tweens[me(self)] = nil
	end,
}
METHODS.TweenService = {
	Create = function(self, target, info, goals)
		local rec = me(target)
		if kindOf(info) ~= "TweenInfo" then
			error(`Unable to cast {kindOf(info)} to TweenInfo`, 2)
		end
		for key, goal in goals do
			if not rec.cls.kinds[key] then
				error(`TweenService:Create no property named '{key}' for object '{rec.props.Name}'`, 2)
			end
			if kindOf(target[key]) ~= kindOf(goal) or not TWEENABLE[kindOf(goal)] then
				error(`TweenService:Create property named '{key}' cannot be tweened due to type mismatch (property is a '{kindOf(target[key])}', but given type is '{kindOf(goal)}')`, 2)
			end
		end
		local tween = create(me(self).m, "Tween")
		tween[R].tween = { target = target, info = info, goals = goals }
		return tween
	end,
}
local function runTweens(m)
	for rec, t in table.clone(m.tweens) do
		local gone = t.target[R].gone
		local time = Engine.clock - t.start
		if time < 0 or m.tweens[rec] ~= t then
			continue
		end
		local length = math.max(t.info.Time, 1e-6)
		local laps = if t.info.RepeatCount < 0 then math.huge else (t.info.RepeatCount + 1) * (if t.info.Reverses then 2 else 1)
		local lap = time / length
		local done = lap >= laps
		local k = if done then (if t.info.Reverses then 0 else 1) else lap % 1
		if not done and t.info.Reverses and math.floor(lap) % 2 == 1 then
			k = 1 - k
		end
		k = easeAt(t.info, k)
		if not gone then
			for key, goal in t.goals do
				local from = t.from[key]
				local kind = type(goal)
				t.target[key] = if kind == "number" then from + (goal - from) * k elseif kind == "boolean" or kindOf(goal) == "EnumItem" then (if k >= 1 then goal else from) else from:Lerp(goal, k)
			end
		end
		if done then
			m.tweens[rec] = nil
			fireOn(rec, "Completed", Enum.PlaybackState.Completed)
		end
	end
end

-- Services ---------------------------------------------------------------------------------------

METHODS.DataModel = {
	GetService = function(self, name)
		local m = me(self).m
		local s = m.services[name]
		if not s then
			s = create(m, name)
			m.services[name] = s
			setParent(s[R], self)
		end
		return s
	end,
	BindToClose = function(self, fn)
		table.insert(me(self).m.closing, fn)
	end,
	IsLoaded = function()
		return true
	end,
}
METHODS.DataModel.FindService = METHODS.DataModel.GetService
EVENTS.DataModel = { "Loaded" }

EVENTS.RunService = { "Heartbeat", "Stepped", "RenderStepped", "PreRender", "PreAnimation", "PreSimulation", "PostSimulation" }
METHODS.RunService = {
	IsServer = function(self)
		return me(self).m.isServer
	end,
	IsClient = function(self)
		return not me(self).m.isServer
	end,
	IsStudio = function()
		return Engine.studio ~= false
	end,
	IsRunning = function()
		return true
	end,
	BindToRenderStep = function(self, name, priority, fn)
		local steps = me(self).m.renderSteps
		table.insert(steps, { name = name, priority = priority, fn = fn })
		table.sort(steps, function(a, b)
			return a.priority < b.priority
		end)
	end,
	UnbindFromRenderStep = function(self, name)
		local steps = me(self).m.renderSteps
		for i = #steps, 1, -1 do
			if steps[i].name == name then
				table.remove(steps, i)
			end
		end
	end,
}

METHODS.CollectionService = {
	GetTagged = function(self, tag)
		return table.clone(tagList(me(self).m, tag).list)
	end,
	GetInstanceAddedSignal = function(self, tag)
		return tagList(me(self).m, tag).added
	end,
	GetInstanceRemovedSignal = function(self, tag)
		return tagList(me(self).m, tag).removed
	end,
	AddTag = function(_, inst, tag)
		inst:AddTag(tag)
	end,
	RemoveTag = function(_, inst, tag)
		inst:RemoveTag(tag)
	end,
	HasTag = function(_, inst, tag)
		return inst:HasTag(tag)
	end,
}

METHODS.HttpService = {
	JSONEncode = function(_, v)
		return serde.encode("json", v)
	end,
	JSONDecode = function(_, s)
		return serde.decode("json", s)
	end,
	GenerateGUID = function(self, braces)
		local m = me(self).m
		m.guids = (m.guids or 0) + 1
		local id = string.format("%08X-0000-4000-8000-%012X", m.guids, m.guids * 7919)
		return if braces == false then id else `\{{id}}`
	end,
}

METHODS.Workspace = {
	GetServerTimeNow = function()
		return Engine.EPOCH + Engine.clock
	end,
}
EVENTS.Players = { "PlayerAdded", "PlayerRemoving" }
METHODS.Players = {
	GetPlayers = function(self)
		local out = {}
		for _, kid in me(self).kids do
			if kid.cls.name == "Player" then
				table.insert(out, kid.self)
			end
		end
		return out
	end,
	GetPlayerByUserId = function(self, id)
		for _, p in self:GetPlayers() do
			if p.UserId == id then
				return p
			end
		end
		return nil
	end,
	GetPlayerFromCharacter = function(self, model)
		for _, p in self:GetPlayers() do
			if p.Character == model then
				return p
			end
		end
		return nil
	end,
}
EVENTS.Player = { "CharacterAdded", "CharacterRemoving", "Chatted", "Idled" }
METHODS.Player = {
	LoadCharacter = function(self)
		Engine.loadCharacter(self)
	end,
	Kick = function(self, message)
		Engine.kick(self, message)
	end,
	GetNetworkPing = function(self)
		local link = me(self).link
		return if link then link.latency * 2 else 0
	end,
}
EVENTS.Humanoid = { "Died", "Running", "StateChanged", "HealthChanged" }
GET.Humanoid.MoveDirection = function(rec)
	return rec.move or V3.zero
end
METHODS.Humanoid = {
	Move = function(self, v)
		me(self).move = v
	end,
	ChangeState = function() end,
}

EVENTS.UserInputService = { "InputBegan", "InputChanged", "InputEnded", "TouchStarted", "TouchMoved", "TouchEnded", "TouchTap", "WindowFocused", "WindowFocusReleased", "LastInputTypeChanged" }
METHODS.UserInputService = {
	GetMouseLocation = function(self)
		return me(self).mouse or V2.zero
	end,
	GetMouseDelta = function()
		return V2.zero
	end,
	IsKeyDown = function(self, key)
		return (me(self).keys or {})[key] == true
	end,
	IsMouseButtonPressed = function(self, button)
		return (me(self).keys or {})[button] == true
	end,
	GetLastInputType = function(self)
		return if self.TouchEnabled then Enum.UserInputType.Touch else Enum.UserInputType.Keyboard
	end,
}
METHODS.ContextActionService = {
	BindActionAtPriority = function(self, name, fn, _button, priority, ...)
		me(self).m.actions[name] = { fn = fn, priority = priority, keys = { ... } }
	end,
	BindAction = function(self, name, fn, _button, ...)
		me(self).m.actions[name] = { fn = fn, priority = 2000, keys = { ... } }
	end,
	UnbindAction = function(self, name)
		me(self).m.actions[name] = nil
	end,
}
METHODS.StarterGui = {
	SetCoreGuiEnabled = function() end,
	SetCore = function(self, name)
		if Engine.clock - me(self).m.born < 1 then -- the core scripts take a moment to register
			error(`SetCore: {name} has not been registered by the CoreScripts`, 2)
		end
	end,
}
METHODS.ContentProvider = {
	PreloadAsync = function(self)
		local m = me(self).m
		table.insert(m.timers, { at = Engine.clock + 0.5, start = Engine.clock, thread = coroutine.running(), wait = true })
		coroutine.yield()
	end,
}
EVENTS.TextChatCommand = { "Triggered" }
METHODS.TextChannel = {
	DisplaySystemMessage = function(self, text)
		table.insert(me(self).m.chat, text)
	end,
}

-- Saves. In "Studio" the API is switched off, which sends ProfileStore to its own mock; with
-- Engine.studio = false these keep the data in memory, shared by every server in the test.
Engine.saves = {}
local function saveCall(self)
	local m = me(self).m
	m.saveCalls = (m.saveCalls or 0) + 1
	table.insert(m.timers, { at = Engine.clock + 0.15, start = Engine.clock, thread = coroutine.running(), wait = true })
	coroutine.yield()
	if Engine.studio ~= false then
		error("403: Cannot write to DataStore from studio if API access is not enabled.", 0)
	elseif Engine.savesDown then
		error("502: API Services rejected request with error. HTTP 502 (Bad Gateway)", 0)
	end
end
local function keyInfo(entry)
	return {
		Version = tostring(entry.version), CreatedTime = 0, UpdatedTime = 0,
		GetUserIds = function()
			return entry.ids or {}
		end,
		GetMetadata = function()
			return entry.meta or {}
		end,
	}
end
METHODS.DataStoreService = {
	GetDataStore = function(self, name)
		local store = create(me(self).m, "DataStore")
		Engine.saves[name] = Engine.saves[name] or {}
		store[R].saves = Engine.saves[name]
		return store
	end,
}
METHODS.DataStoreOptions = { SetExperimentalFeatures = function() end }
local function deep(v)
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deep(x)
	end
	return out
end
METHODS.GlobalDataStore = {
	GetAsync = function(self, key)
		saveCall(self)
		local e = me(self).saves[key]
		if e then
			return deep(e.value), keyInfo(e)
		end
		return nil, nil
	end,
	SetAsync = function(self, key, value)
		saveCall(self)
		local old = me(self).saves[key]
		me(self).saves[key] = { value = deep(value), version = (if old then old.version else 0) + 1 }
	end,
	UpdateAsync = function(self, key, fn)
		saveCall(self)
		local saves = me(self).saves
		local e = saves[key]
		local value, ids, meta = fn(if e then deep(e.value) else nil, if e then keyInfo(e) else nil)
		if value == nil then
			return nil, nil
		end
		saves[key] = { value = deep(value), ids = ids, meta = meta, version = (if e then e.version else 0) + 1 }
		return deep(value), keyInfo(saves[key])
	end,
	RemoveAsync = function(self, key)
		saveCall(self)
		me(self).saves[key] = nil
	end,
}
METHODS.MessagingService = {
	SubscribeAsync = function()
		return { Disconnect = function() end, Connected = true }
	end,
	PublishAsync = function() end,
}

-- Remotes: Net fills these in.
EVENTS.RemoteEvent = { "OnServerEvent", "OnClientEvent" }
EVENTS.UnreliableRemoteEvent = { "OnServerEvent", "OnClientEvent" }

-- Values Lune doesn't have ------------------------------------------------------------------------

local Random = { __robloxType = "Random" }
Random.__index = Random
local seeds = 0
Engine.seed = 1
function Random.new(seed)
	if seed == nil then
		seeds += 1
		seed = Engine.seed * 100003 + seeds * 7919
	end
	return setmetatable({ s = math.floor(math.abs(seed) * 16807 + 12345) % 2147483646 + 1 }, Random)
end
function Random:NextNumber(a, b)
	self.s = self.s * 48271 % 2147483647
	local k = self.s / 2147483647
	return if a then a + (b - a) * k else k
end
function Random:NextInteger(a, b)
	if a > b then
		error("invalid argument #2 to 'NextInteger' (interval is empty)", 2)
	end
	return math.min(b, a + math.floor(self:NextNumber() * (b - a + 1)))
end
function Random:NextUnitVector()
	local z, a = self:NextNumber(-1, 1), self:NextNumber(0, 2 * math.pi)
	local r = math.sqrt(1 - z * z)
	return V3.new(r * math.cos(a), r * math.sin(a), z)
end
function Random:Shuffle(t)
	for i = #t, 2, -1 do
		local j = self:NextInteger(1, i)
		t[i], t[j] = t[j], t[i]
	end
end
function Random:Clone()
	return setmetatable({ s = self.s }, Random)
end
Engine.Random = Random

local TweenInfo = { __robloxType = "TweenInfo" }
TweenInfo.__index = TweenInfo
function TweenInfo.new(time, style, direction, count, reverses, delay)
	return table.freeze(setmetatable({
		Time = time or 1, EasingStyle = style or Enum.EasingStyle.Quad, EasingDirection = direction or Enum.EasingDirection.Out,
		RepeatCount = count or 0, Reverses = reverses or false, DelayTime = delay or 0,
	}, TweenInfo))
end

local RaycastParams = { __robloxType = "RaycastParams" }
RaycastParams.__index = RaycastParams
function RaycastParams.new()
	return setmetatable({ FilterType = Enum.RaycastFilterType.Exclude, FilterDescendantsInstances = {}, IgnoreWater = false, RespectCanCollide = false }, RaycastParams)
end

-- Roblox rejects a sequence that doesn't run from exactly 0 to exactly 1 (the D82 bug).
local function sequence(real, name: string)
	return {
		new = function(a, b)
			if type(a) == "table" then
				if #a < 2 or #a > 20 then
					error(`{name}: requires at least 2 keypoints and at most 20`, 2)
				end
				if a[1].Time ~= 0 or a[#a].Time ~= 1 then
					error(`{name}: must start at time=0.0 and end at time=1.0`, 2)
				end
				for i = 2, #a do
					if a[i].Time < a[i - 1].Time then
						error(`{name}: all keypoints must be ordered by time`, 2)
					end
				end
				return real.new(a)
			end
			return if b ~= nil then real.new(a, b) else real.new(a)
		end,
	}
end

-- Scripts ------------------------------------------------------------------------------------------

-- Read up front (Game.new): a file read inside a game thread would hand it to Lune's scheduler.
local compiled: { [string]: string } = {}
function Engine.compile(path: string)
	compiled[path] = compiled[path] or luau.compile(fs.readFile(path), { optimizationLevel = 1, debugLevel = 1 })
end

local function makeGlobals(m)
	local g = {
		assert = assert, error = error, ipairs = ipairs, pairs = pairs, next = next, pcall = pcall, xpcall = xpcall, select = select,
		tonumber = tonumber, tostring = tostring, rawget = rawget, rawset = rawset, rawequal = rawequal, rawlen = rawlen,
		setmetatable = setmetatable, getmetatable = getmetatable, unpack = unpack, newproxy = newproxy, _G = {}, shared = {},
		math = math, string = string, table = table, coroutine = coroutine, bit32 = bit32, utf8 = utf8, buffer = buffer, debug = debug,
	}
	for _, k in { "CFrame", "Vector3", "Vector2", "Color3", "Enum", "NumberRange", "NumberSequenceKeypoint", "ColorSequenceKeypoint", "UDim2", "UDim", "BrickColor", "Font", "Rect", "PhysicalProperties", "Region3", "Ray", "Content" } do
		g[k] = roblox[k]
	end
	g.NumberSequence, g.ColorSequence = sequence(roblox.NumberSequence, "NumberSequence"), sequence(roblox.ColorSequence, "ColorSequence")
	g.Random, g.TweenInfo, g.RaycastParams = Random, TweenInfo, RaycastParams
	g.game, g.workspace = m.game, m.services.Workspace
	g.typeof = kindOf
	g.type = function(v)
		return if type(v) == "table" and kindOf(v) ~= "table" then "userdata" else type(v)
	end
	g.Instance = {
		new = function(name, parent)
			local inst = create(m, name)
			if parent then
				inst.Parent = parent
			end
			return inst
		end,
	}
	g.os = setmetatable({
		clock = function()
			return Engine.clock + m.clockOffset
		end,
		time = function(t)
			return if t then os.time(t) else math.floor(Engine.EPOCH + Engine.clock)
		end,
	}, { __index = os })
	g.time = function()
		return Engine.clock - m.born
	end
	g.tick = function()
		return Engine.EPOCH + Engine.clock
	end
	g.task = {
		spawn = function(fn, ...)
			return spawn(m, fn, ...)
		end,
		defer = function(fn, ...)
			local thread = if type(fn) == "thread" then fn else coroutine.create(fn)
			table.insert(m.queue, { thread = thread, args = table.pack(...) })
			return thread
		end,
		delay = function(seconds, fn, ...)
			local thread = if type(fn) == "thread" then fn else coroutine.create(fn)
			sleep(m, seconds, thread, ...)
			return thread
		end,
		wait = function(seconds)
			table.insert(m.timers, { at = Engine.clock + math.max(seconds or 0, 1e-6), start = Engine.clock, thread = coroutine.running(), wait = true })
			return coroutine.yield()
		end,
		cancel = function(thread)
			for _, t in m.timers do
				if t.thread == thread then
					t.cancelled, t.wait = true, nil
				end
			end
			if coroutine.status(thread) == "suspended" then
				coroutine.close(thread)
			end
		end,
	}
	g.print = function(...)
		local out = {}
		for i, v in { ... } do
			out[i] = tostring(v)
		end
		table.insert(m.prints, table.concat(out, " "))
	end
	g.warn = function(...)
		local out = {}
		for i = 1, select("#", ...) do
			out[i] = tostring((select(i, ...)))
		end
		report(m, "warn", table.concat(out, " "))
	end
	g.require = function(module)
		local rec = me(module)
		if rec.cls.name ~= "ModuleScript" then
			error("Attempted to call require with invalid argument(s).", 2)
		end
		local loaded = m.modules[rec]
		if loaded == nil then
			m.modules[rec] = "loading"
			local value = Engine.run(m, module)
			if value == nil then
				error(`Module code did not return exactly one value ({fullName(rec)})`, 2)
			end
			m.modules[rec] = { value }
			return value
		elseif loaded == "loading" then
			error("Requested module was required recursively", 2)
		end
		return loaded[1]
	end
	return g
end

-- Runs a script instance's source in its machine (in the calling thread).
function Engine.run(m, scriptInstance)
	local rec = scriptInstance[R]
	local env = table.clone(m.globals)
	env.script = scriptInstance
	return luau.load(compiled[rec.source], { debugName = rec.source, environment = env, injectGlobals = false, codegenEnabled = true })()
end

-- Machines ---------------------------------------------------------------------------------------------

function Engine.machine(name: string, isServer: boolean)
	local m = {
		name = name, isServer = isServer, born = Engine.clock, clockOffset = if isServer then 1000 else 50,
		problems = {}, known = {}, queue = {}, timers = {}, waits = {}, tweens = {}, tags = {}, services = {}, modules = {}, renderSteps = {}, closing = {}, actions = {}, chat = {}, prints = {},
		connections = 0, population = 0, created = 0, createdOf = {}, writes = 0, raycasts = 0, sounds = 0, particles = 0,
	}
	local game = create(m, "DataModel")
	game[R].props.Name = "Game"
	game[R].live = true
	m.game = game
	for _, s in { "Workspace", "Players", "ReplicatedStorage", "StarterPlayer", "StarterGui", "Lighting", "SoundService", "TextChatService", "RunService", "CollectionService" } do
		game:GetService(s)
	end
	local terrain = create(m, "Terrain")
	terrain[R].fills, terrain[R].colors, terrain[R].colored = {}, {}, {}
	setParent(terrain[R], m.services.Workspace)
	m.services.Workspace[R].props.Terrain = terrain
	m.globals = makeGlobals(m)
	return m
end

-- One frame of a machine. `physics(m, dt)` moves what this machine simulates.
function Engine.step(m, dt: number, physics)
	local run = m.services.RunService[R]
	for i = #m.waits, 1, -1 do
		local w = m.waits[i]
		local found = I.FindFirstChild(w.rec.self, w.name)
		local waited = Engine.clock - w.start
		if found or (w.timeout and waited >= w.timeout) then
			table.remove(m.waits, i)
			resume(m, w.thread, found)
		elseif not w.timeout and waited > 5 and not w.told then
			w.told = true
			report(m, "warn", `Infinite yield possible on '{fullName(w.rec)}:WaitForChild("{w.name}")'`, debug.traceback(w.thread))
		end
	end
	flush(m)
	if not m.isServer then
		for _, step in table.clone(m.renderSteps) do
			spawn(m, step.fn, dt)
		end
		flush(m)
		fireOn(run, "PreRender", dt)
		fireOn(run, "RenderStepped", dt)
		flush(m)
	end
	runTweens(m)
	flush(m)
	runTimers(m)
	flush(m)
	fireOn(run, "PreSimulation", dt)
	fireOn(run, "Stepped", Engine.clock, dt)
	flush(m)
	if physics then
		physics(m, dt)
	end
	fireOn(run, "PostSimulation", dt)
	fireOn(run, "Heartbeat", dt)
	flush(m)
end

Engine.METHODS, Engine.classOf, Engine.setParent, Engine.kindOf, Engine.walk = METHODS, classOf, setParent, kindOf, walk
Engine.signal, Engine.touchJoint, Engine.fullName, Engine.pivotOf, Engine.bounds = newSignal, touchJoint, fullName, pivotOf, bounds

return Engine
