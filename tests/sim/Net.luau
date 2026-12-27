--!nocheck
-- What Roblox replicates between the server and each player's client, for the headless
-- sandbox (D103): new and removed instances, properties, attributes, tags, remote events,
-- and the character each player's own machine moves. Everything arrives late (latency), in
-- order for reliable traffic, and can be lost or shuffled for unreliable events.

local Engine = require("./Engine")
local roblox = require("@lune/roblox")

local R = Engine.R
local CF, V3 = roblox.CFrame, roblox.Vector3

local Net = {}

-- What a client can see. Everything else (ServerScriptService) stays on the server.
local SHARED = { "Workspace", "Players", "ReplicatedStorage", "StarterPlayer", "StarterGui", "Lighting", "SoundService", "TextChatService" }
local MOVE_EVERY = 3 -- frames between position updates (about 20 a second)
local UNRELIABLE_LIMIT = 1000 -- bytes; Roblox drops anything bigger

-- Values on the wire ------------------------------------------------------------------

local Ref = {} -- marks an instance on the wire

local function pack(m, v, path: string?)
	if Engine.isInstance(v) then
		return setmetatable({ v[R].id }, Ref)
	elseif type(v) == "table" then
		if getmetatable(v) ~= nil then
			Engine.report(m, "payload", `{path}: a table with a metatable loses it on the way`)
		end
		local out, n, count = {}, #v, 0
		for k, x in v do
			count += 1
			if type(k) == "number" and (k > n or k < 1 or k % 1 ~= 0) then
				Engine.report(m, "payload", `{path}: number key {k} in a table that isn't a list`)
			end
			out[k] = pack(m, x, path)
		end
		if n > 0 and count > n then
			Engine.report(m, "payload", `{path}: a table with both a list and named keys loses the names`)
		end
		return out
	elseif type(v) == "function" or type(v) == "thread" then
		Engine.report(m, "payload", `{path}: a {type(v)} can't be sent`)
		return nil
	end
	return v
end

local function unpackWire(m, v)
	if type(v) == "table" then
		if getmetatable(v) == Ref then
			local rec = m.byId[v[1]]
			return rec and rec.self
		end
		local out = {}
		for k, x in v do
			out[k] = unpackWire(m, x)
		end
		return out
	end
	return v
end

-- Roughly what a value costs to send.
local function weigh(v): number
	local kind = Engine.kindOf(v)
	if kind == "string" then
		return 2 + #v
	elseif kind == "number" then
		return 9
	elseif kind == "buffer" then
		return 3 + buffer.len(v)
	elseif kind == "table" then
		if getmetatable(v) == Ref then
			return 5
		end
		local n = 2
		for k, x in v do
			n += (if type(k) == "number" and k <= #v then 0 else weigh(k)) + weigh(x)
		end
		return n
	end
	return ({ boolean = 2, ["nil"] = 1, Vector3 = 13, CFrame = 20, Color3 = 4, UDim2 = 17, EnumItem = 4 })[kind] or 9
end

-- Server side -----------------------------------------------------------------------------

function Net.attach(server)
	local net = { server = server, rng = Engine.Random.new(), links = {}, out = {}, byId = {}, nextId = 100, moved = {}, bytes = { new = 0, prop = 0, attr = 0, move = 0, event = 0, unreliable = 0 }, counts = {}, eventBytes = {} }
	server.net, server.byId = net, net.byId
	for i, name in SHARED do
		local rec = server.game:GetService(name)[R]
		rec.shared, rec.id = true, i
		net.byId[i] = rec
	end
	local terrain = server.services.Workspace.Terrain[R]
	terrain.shared, terrain.id = true, 50
	net.byId[50] = terrain

	local function emit(op)
		table.insert(net.out, op)
		net.counts[op.op] = (net.counts[op.op] or 0) + 1
	end

	-- One instance and everything in it, as a client will first see them. Ids come first, so a
	-- model can point at its own parts.
	local function describe(rec, into)
		for _, r in Engine.walk(rec, {}) do
			if not r.id then
				net.nextId += 1
				r.id = net.nextId
				net.byId[r.id] = r
			end
		end
		local props, cost = {}, 12
		for k, v in rec.props do
			props[k] = pack(server, v, rec.cls.name)
			cost += 2 + weigh(props[k])
		end
		for k, v in rec.attrs or {} do
			cost += 3 + #k + weigh(v)
		end
		table.insert(into, {
			op = "new", id = rec.id, class = rec.cls.name, parent = rec.parent.id, props = props, cost = cost + (if rec.cf then 20 else 0),
			attrs = rec.attrs and table.clone(rec.attrs), tags = rec.tags and table.clone(rec.tags),
			cf = rec.cf and Engine.worldOf(rec), offset = rec.offset, source = rec.source, scale = rec.scale, rec = rec,
		})
		for _, kid in rec.kids do
			describe(kid, into)
		end
		return into
	end
	net.describe = describe

	function net.placed(rec)
		if rec.id then
			emit({ op = "parent", id = rec.id, parent = rec.parent.id, cost = 8 })
			return
		end
		for _, op in describe(rec, {}) do
			net.bytes.new += op.cost
			emit(op)
		end
	end
	function net.gone(rec)
		if not rec.id then
			return
		end
		emit({ op = "gone", id = rec.id, cost = 5 })
		for _, r in Engine.walk(rec, {}) do
			if r.id then
				net.byId[r.id] = nil
				net.moved[r] = nil
				r.id = nil
			end
		end
	end
	-- Properties and attributes are sent as they stand at the end of the frame, once each.
	function net.set(rec, key: string)
		if not rec.id or key == "AssemblyLinearVelocity" or key == "AssemblyAngularVelocity" then
			return
		end
		if (key == "CFrame" or key == "Position") and rec.cf then
			if rec.owner then
				emit({ op = "place", rec = rec, id = rec.id }) -- a teleport: the owner hears it too
			else
				net.moved[rec] = true
			end
			return
		end
		rec.dirty = rec.dirty or {}
		if not rec.dirty[key] then
			rec.dirty[key] = true
			emit({ op = "set", rec = rec, id = rec.id, key = key })
		end
	end
	function net.attr(rec, name: string)
		if not rec.id then
			return
		end
		rec.dirtyAttrs = rec.dirtyAttrs or {}
		if not rec.dirtyAttrs[name] then
			rec.dirtyAttrs[name] = true
			emit({ op = "attr", rec = rec, id = rec.id, key = name })
		end
	end
	function net.tag(rec, tag: string, on: boolean)
		if rec.id then
			emit({ op = "tag", id = rec.id, key = tag, value = on, cost = 6 + #tag })
		end
	end
	function net.event(remote, to, ...)
		local args = table.pack(...)
		local cost = 4
		for i = 1, args.n do
			args[i] = pack(server, args[i], remote.props.Name)
			cost += weigh(args[i])
		end
		local reliable = remote.cls.name == "RemoteEvent"
		local all = net.eventBytes[remote.props.Name] or { count = 0, bytes = 0, largest = 0 }
		all.count, all.bytes, all.largest = all.count + 1, all.bytes + cost, math.max(all.largest, cost)
		net.eventBytes[remote.props.Name] = all
		if not reliable and cost > UNRELIABLE_LIMIT then
			Engine.report(server, "payload", `{remote.props.Name}: {cost} bytes in an unreliable event (Roblox drops anything over {UNRELIABLE_LIMIT})`)
			return
		end
		emit({ op = "event", id = remote.id, args = args, to = to, unreliable = not reliable, cost = cost })
	end
	return net
end

-- Sends what happened this frame to every client.
function Net.flush(server, frame: number)
	local net = server.net
	local rng = net.rng
	if frame % MOVE_EVERY == 0 then
		for rec, skip in net.moved do
			table.insert(net.out, { op = "place", rec = rec, id = rec.id, skip = if skip == true then nil else skip })
		end
		table.clear(net.moved)
	end
	local out = net.out
	if #out == 0 then
		return
	end
	net.out = {}
	for _, op in out do
		if op.op == "set" then
			op.value = pack(server, op.rec.props[op.key], op.key)
			op.rec.dirty[op.key] = nil
			op.cost = 5 + weigh(op.value)
			net.bytes.prop += op.cost
		elseif op.op == "attr" then
			op.value = op.rec.attrs[op.key]
			op.rec.dirtyAttrs[op.key] = nil
			op.cost = 5 + weigh(op.value)
			net.bytes.attr += op.cost
		elseif op.op == "place" then
			op.value, op.cost = Engine.worldOf(op.rec), 20
			net.bytes.move += op.cost
		elseif op.op == "event" then
			net.bytes[if op.unreliable then "unreliable" else "event"] += op.cost
		end
	end
	for _, link in net.links do
		local batch = {}
		for _, op in out do
			if (op.to ~= nil and op.to ~= link.player[R]) or (op.skip ~= nil and op.skip == link.player[R]) then
				continue
			end
			if op.unreliable then
				if rng:NextNumber() >= link.loss then
					table.insert(link.loose, { at = Engine.clock + link.latency + rng:NextNumber() * link.jitter, op = op })
				end
			else
				table.insert(batch, op)
			end
			link.received += op.cost or 0
		end
		if #batch > 0 then
			link.lastAt = math.max(link.lastAt, Engine.clock + link.latency + rng:NextNumber() * link.jitter)
			table.insert(link.inbox, { at = link.lastAt, ops = batch, next = 1 })
		end
	end
end

-- Client side ---------------------------------------------------------------------------------

local function setProp(m, rec, key: string, value)
	local old = rec.props[key]
	rec.props[key] = unpackWire(m, value)
	if type(value) == "table" and getmetatable(value) == Ref and rec.props[key] == nil and value[1] then
		m.awaiting[value[1]] = m.awaiting[value[1]] or {}
		table.insert(m.awaiting[value[1]], { rec, key }) -- points at something still on its way
	end
	if rec.cls.isa.JointInstance or rec.cls.isa.WeldConstraint then
		local offset = rec.offset
		Engine.touchJoint(rec, key, old)
		if rec.offset == nil and offset then
			rec.offset = offset
			Engine.touchJoint(rec, "Enabled")
		end
	end
	Engine.changed(rec, key)
end

local function receiveEvent(m, op)
	local rec = m.byId[op.id]
	if not rec then
		return
	end
	local args = { n = op.args.n }
	for i = 1, op.args.n do
		args[i] = unpackWire(m, op.args[i])
	end
	local sig = Engine.signalOf(rec.self, if m.isServer then "OnServerEvent" else "OnClientEvent")
	if #sig.list == 0 and not op.unreliable then
		sig.backlog = sig.backlog or {}
		table.insert(sig.backlog, args)
		return
	end
	Engine.fire(sig, table.unpack(args, 1, args.n))
end

local function apply(m, op)
	if op.op == "event" then
		receiveEvent(m, op)
		return
	end
	if op.op == "new" then
		local parent = m.byId[op.parent]
		if not parent or parent.gone then
			return
		end
		-- Streaming sends a model first and its parts later (opts.lateRoots, in seconds).
		local late = m.link.lateRoots
		if late and op.props.Name == "HumanoidRootPart" and parent.props.Name ~= m.player.Name and not op.held then
			local copy = table.clone(op)
			copy.held = true
			table.insert(m.link.held, { at = Engine.clock + late, op = copy })
			return
		end
		local rec = Engine.create(m, op.class)[R]
		rec.id, rec.cf, rec.offset, rec.source, rec.scale = op.id, op.cf, op.offset, op.source, op.scale
		m.byId[op.id] = rec
		rec.attrs = op.attrs and table.clone(op.attrs)
		rec.tags = op.tags and table.clone(op.tags)
		local offset = op.offset
		for k, v in op.props do
			setProp(m, rec, k, v)
		end
		rec.offset = offset
		for _, w in m.awaiting[op.id] or {} do
			setProp(m, w[1], w[2], setmetatable({ op.id }, Ref))
		end
		m.awaiting[op.id] = nil
		Engine.setParent(rec, parent.self)
		return
	end
	local rec = m.byId[op.id]
	if not rec or rec.gone then
		return
	end
	if op.op == "set" then
		setProp(m, rec, op.key, op.value)
	elseif op.op == "attr" then
		rec.self:SetAttribute(op.key, op.value)
	elseif op.op == "place" then
		rec.cf = op.value
		rec.moved = true
		Engine.changed(rec, "CFrame")
	elseif op.op == "tag" then
		if op.value then
			rec.self:AddTag(op.key)
		else
			rec.self:RemoveTag(op.key)
		end
	elseif op.op == "parent" then
		local parent = m.byId[op.parent]
		if parent then
			Engine.setParent(rec, parent.self)
		end
	elseif op.op == "gone" then
		for _, r in Engine.walk(rec, {}) do
			if r.id then
				m.byId[r.id] = nil
			end
		end
		rec.self:Destroy()
	end
end

-- Delivers what has reached a client by now. `budget` caps the operations per frame, so a big
-- arrival can be cut anywhere, the way streaming and slow phones cut it.
function Net.receive(link, budget: number)
	local m = link.client
	while #link.inbox > 0 and link.inbox[1].at <= Engine.clock and budget > 0 do
		local batch = link.inbox[1]
		while batch.next <= #batch.ops and budget > 0 do
			apply(m, batch.ops[batch.next])
			batch.next += 1
			budget -= 1
		end
		if batch.next > #batch.ops then
			table.remove(link.inbox, 1)
		end
	end
	while #link.held > 0 and link.held[1].at <= Engine.clock do
		local op = table.remove(link.held, 1).op
		if op.rec.id == op.id then -- still there: it arrives where it is by now
			op.cf = Engine.worldOf(op.rec)
			apply(m, op)
		end
	end
	for i = #link.loose, 1, -1 do
		if link.loose[i].at <= Engine.clock then
			receiveEvent(m, table.remove(link.loose, i).op)
		end
	end
	Engine.flush(m)
end

function Net.receiveOnServer(server)
	for _, link in table.clone(server.net.links) do
		for _, queue in { link.up, link.upLoose } do
			local i = 1
			while i <= #queue do
				if queue[i].at > Engine.clock then
					i += 1
					continue
				end
				local op = table.remove(queue, i).op
				if op.op == "move" then
					local rec = server.net.byId[op.id]
					if rec and rec.owner == link.player then
						rec.cf, rec.vel = op.cf, op.vel
						server.net.moved[rec] = link.player[R]
					end
				else
					local rec = server.net.byId[op.id]
					if rec then
						local args = { n = op.args.n }
						for k = 1, op.args.n do
							args[k] = unpackWire(server, op.args[k])
						end
						Engine.fire(Engine.signalOf(rec.self, "OnServerEvent"), link.player, table.unpack(args, 1, args.n))
					end
				end
			end
		end
	end
	Engine.flush(server)
end

function Net.sendMove(link, rec)
	table.insert(link.up, { at = Engine.clock + link.latency, op = { op = "move", id = rec.id, cf = rec.cf, vel = rec.vel or V3.zero } })
end

Engine.METHODS.BaseRemoteEvent = {
	FireServer = function(self, ...)
		local rec = self[R]
		local m = rec.m
		if m.isServer then
			error("FireServer can only be called from the client", 2)
		end
		local args = table.pack(...)
		local cost = 4
		for i = 1, args.n do
			args[i] = pack(m, args[i], rec.props.Name)
			cost += weigh(args[i])
		end
		local link = m.link
		link.sent += cost
		local op = { op = "event", id = rec.id, args = args }
		if rec.cls.name == "RemoteEvent" then
			table.insert(link.up, { at = Engine.clock + link.latency, op = op })
		elseif link.rng:NextNumber() >= link.loss then
			table.insert(link.upLoose, { at = Engine.clock + link.latency + link.rng:NextNumber() * link.jitter, op = op })
		end
	end,
	FireClient = function(self, player, ...)
		local rec = self[R]
		if not rec.m.isServer then
			error("FireClient can only be called from the server", 2)
		end
		if not Engine.isInstance(player) or not player:IsA("Player") then
			error("FireClient: player argument must be a Player object", 2)
		end
		rec.m.net.event(rec, player[R], ...)
	end,
	FireAllClients = function(self, ...)
		local rec = self[R]
		if not rec.m.isServer then
			error("FireAllClients can only be called from the server", 2)
		end
		rec.m.net.event(rec, nil, ...)
	end,
}

-- A client's copy of everything shared, as it stands now.
function Net.connect(server, client, player, opts)
	Net.flush(server, 0) -- what is still waiting belongs to the players already here
	local link = {
		client = client, player = player, latency = opts.latency or 0.05, jitter = opts.jitter or 0.01, loss = opts.loss or 0,
		lateRoots = opts.lateRoots, held = {},
		inbox = {}, loose = {}, up = {}, upLoose = {}, lastAt = 0, received = 0, sent = 0, rng = Engine.Random.new(),
	}
	client.link, client.byId, client.awaiting = link, {}, {}
	player[R].link = link
	local ops = {}
	for i, name in SHARED do
		local from, to = server.net.byId[i], client.game:GetService(name)[R]
		to.id = i
		client.byId[i] = to
		for k, v in from.props do
			if k ~= "Name" and k ~= "Terrain" and k ~= "CurrentCamera" then
				table.insert(ops, { op = "set", id = i, key = k, value = pack(server, v, k) })
			end
		end
		for k, v in from.attrs or {} do
			table.insert(ops, { op = "attr", id = i, key = k, value = v })
		end
		for _, kid in from.kids do
			if kid.cls.name ~= "Terrain" then
				server.net.describe(kid, ops)
			end
		end
	end
	local terrain = client.services.Workspace.Terrain[R]
	terrain.id = 50
	client.byId[50] = terrain
	terrain.fills = server.services.Workspace.Terrain[R].fills -- one table: the ground is the ground
	table.insert(link.inbox, { at = Engine.clock + link.latency, ops = ops, next = 1 })
	link.lastAt = Engine.clock + link.latency
	table.insert(server.net.links, link)
	return link
end

function Net.disconnect(server, link)
	local i = table.find(server.net.links, link)
	if i then
		table.remove(server.net.links, i)
	end
end

return Net
