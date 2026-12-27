--!nocheck
-- Boots the whole game in the headless sandbox (D103): the real server scripts on one
-- machine and the real client scripts on one machine per player, joined by Net. Players walk
-- the way Roblox characters do (their own machine moves them, cover pushes them out) and are
-- driven through the same keys, mouse and touches a person uses.

local Engine = require("./Engine")
local Net = require("./Net")
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")

local R = Engine.R
local V3, V2, CF, Enum = roblox.Vector3, roblox.Vector2, roblox.CFrame, roblox.Enum

local Game = {}
Game.__index = Game

local DEVICES = {
	pc = { size = V2.new(1920, 1080), touch = false },
	phone = { size = V2.new(844, 390), touch = true },
	tablet = { size = V2.new(1180, 820), touch = true },
}

-- Project files -> instances, following default.project.json and Rojo's init rules.
local function mount(m, parent, name: string, path: string)
	local inst
	local function script(class: string, source: string)
		local s = Engine.create(m, class)
		Engine.compile(source)
		s[R].source = source
		return s
	end
	if fs.isDir(path) then
		if fs.isFile(path .. "/init.server.luau") then
			inst = script("Script", path .. "/init.server.luau")
		elseif fs.isFile(path .. "/init.client.luau") then
			inst = script("LocalScript", path .. "/init.client.luau")
		else
			inst = Engine.create(m, "Folder")
		end
		local files = fs.readDir(path)
		table.sort(files)
		for _, file in files do
			local base = file:gsub("%.luau$", "")
			if base ~= "init.server" and base ~= "init.client" and (file:match("%.luau$") or fs.isDir(path .. "/" .. file)) then
				mount(m, inst, base, path .. "/" .. file)
			end
		end
	elseif path:match("%.client%.luau$") then
		inst = script("LocalScript", path)
	else
		inst = script("ModuleScript", path)
	end
	inst.Name = name
	inst.Parent = parent
	return inst
end

function Game.new(opts)
	opts = opts or {}
	Engine.clock, Engine.seed, Engine.saves = 0, opts.seed or 1, opts.saves or {}
	Engine.deferred, Engine.studio = opts.deferred == true, opts.studio ~= false
	local self = setmetatable({ clients = {}, frame = 0, dt = opts.dt or 1 / 60, rng = Engine.Random.new(opts.seed or 1), trickle = opts.trickle, collide = opts.collide ~= false }, Game)
	local server = Engine.machine("server", true)
	self.server = server
	Net.attach(server)
	local game = server.game
	mount(server, game:GetService("ReplicatedStorage"), "Shared", "src/shared")
	local main = mount(server, game:GetService("ServerScriptService"), "Server", "src/server")
	local starter = game:GetService("StarterPlayer")
	local playerScripts = Engine.create(server, "StarterPlayerScripts")
	playerScripts.Parent = starter
	mount(server, playerScripts, "Client", "src/client")
	local characterScripts = Engine.create(server, "StarterCharacterScripts")
	characterScripts.Parent = starter
	mount(server, characterScripts, "Animate", "src/character/Animate.client.luau")
	game:GetService("Players").CharacterAutoLoads = false
	Engine.spawn(server, function()
		Engine.run(server, main)
	end)
	Engine.flush(server)
	return self
end

-- The value a module returned on one machine, e.g. module(client, "Robots").
function Game.module(m, name: string)
	for rec, loaded in m.modules do
		if rec.props.Name == name and type(loaded) == "table" then
			return loaded[1]
		end
	end
	return nil
end

-- Players ---------------------------------------------------------------------------------

function Game:join(name: string, opts)
	opts = opts or {}
	local server = self.server
	local userId = opts.userId or (1000 + #self.clients + 1)
	local player = Engine.create(server, "Player")
	player[R].props.Name, player[R].props.DisplayName, player[R].props.UserId = name, name, userId
	local client = Engine.machine(name, false)
	client.player, client.device = player, DEVICES[opts.device or "pc"]
	Engine.setParent(player[R], server.services.Players)
	local link = Net.connect(server, client, player, opts)
	client.starts = Engine.clock + (opts.loadTime or 1)
	local uis = client.game:GetService("UserInputService")
	local props = uis[R].props
	props.TouchEnabled, props.KeyboardEnabled, props.MouseEnabled = client.device.touch, not client.device.touch, not client.device.touch
	local camera = Engine.create(client, "Camera")
	camera[R].props.ViewportSize = client.device.size
	camera.Parent = client.services.Workspace
	client.services.Workspace[R].props.CurrentCamera = camera
	local channels = Engine.create(client, "Folder")
	channels.Name = "TextChannels"
	local general = Engine.create(client, "TextChannel")
	general.Name = "RBXGeneral"
	general.Parent = channels
	channels.Parent = client.services.TextChatService
	client.uis = uis
	table.insert(self.clients, client)
	client.link = link
	Engine.fireOn(server.services.Players, "PlayerAdded", player)
	Engine.flush(server)
	return client
end

-- The client's own scripts start once its copy of the place has arrived.
local function startClient(client)
	local mine = client.byId[client.player[R].id]
	if not mine then
		return false
	end
	client.me = mine.self
	client.services.Players[R].props.LocalPlayer = mine.self
	local gui = Engine.create(client, "PlayerGui")
	gui.Parent = mine.self
	local scripts = Engine.create(client, "PlayerScripts")
	scripts.Parent = mine.self
	client.running = true
	local starter = client.services.StarterPlayer:FindFirstChild("StarterPlayerScripts")
	for _, s in starter:GetChildren() do
		local copy = s:Clone()
		copy.Parent = scripts
		Engine.spawn(client, function()
			Engine.run(client, copy)
		end)
	end
	Engine.flush(client)
	return true
end

function Game:leave(client)
	local server, player = self.server, client.player
	Engine.fireOn(server.services.Players, "PlayerRemoving", player)
	Engine.flush(server)
	Net.disconnect(server, client.link)
	local character = player.Character
	if character and not character[R].gone then
		character:Destroy()
	end
	player:Destroy()
	client.running = false
	local i = table.find(self.clients, client)
	if i then
		table.remove(self.clients, i)
	end
end

function Engine.kick(player, message)
	player[R].kicked = message or "kicked"
end

function Engine.loadCharacter(player)
	local m = player[R].m
	local old = player.Character
	if old then
		Engine.fireOn(player, "CharacterRemoving", old)
		old:Destroy()
	end
	local starter = m.services.StarterPlayer
	local model = starter.StarterCharacter:Clone()
	model.Name = player.Name
	for _, s in starter.StarterCharacterScripts:GetChildren() do
		s:Clone().Parent = model
	end
	model.HumanoidRootPart[R].owner = player
	model:PivotTo(CF.new(0, 100, 0)) -- where Roblox puts you when the map has no SpawnLocation
	model.Parent = m.services.Workspace
	player.Character = model
	Engine.fireOn(player, "CharacterAdded", model)
	table.insert(m.timers, { at = Engine.clock + 0.05, start = Engine.clock, thread = coroutine.running(), wait = true })
	coroutine.yield()
end

-- Input ------------------------------------------------------------------------------------

local function input(client, fields)
	local o = Engine.create(client, "InputObject")
	for k, v in fields do
		o[R].props[k] = v
	end
	return o
end

function Game.key(client, code, down: boolean?)
	local uis = client.uis
	uis[R].keys = uis[R].keys or {}
	for _, isDown in if down == nil then { true, false } else { down } do
		uis[R].keys[code] = isDown
		local state = if isDown then Enum.UserInputState.Begin else Enum.UserInputState.End
		local o = input(client, { KeyCode = code, UserInputType = Enum.UserInputType.Keyboard, UserInputState = state })
		local taken = false
		for name, a in client.actions do
			if table.find(a.keys, code) then
				taken = true
				Engine.spawn(client, a.fn, name, state, o)
			end
		end
		Engine.fireOn(uis, if isDown then "InputBegan" else "InputEnded", o, taken)
	end
	Engine.flush(client)
end

function Game.mouse(client, down: boolean)
	if client.mouseIsDown ~= down then
		client.mouseIsDown = down
		local o = input(client, { UserInputType = Enum.UserInputType.MouseButton1, UserInputState = if down then Enum.UserInputState.Begin else Enum.UserInputState.End })
		Engine.fireOn(client.uis, if down then "InputBegan" else "InputEnded", o, false)
		Engine.flush(client)
	end
end

-- Moves the mouse: turns the camera in third-person, points in top-down.
function Game.look(client, dx: number, dy: number)
	local at = client.uis[R].mouse or client.device.size / 2
	client.uis[R].mouse = V2.new(math.clamp(at.X + dx, 0, client.device.size.X), math.clamp(at.Y + dy, 0, client.device.size.Y))
	local o = input(client, { UserInputType = Enum.UserInputType.MouseMovement, UserInputState = Enum.UserInputState.Change, Delta = V3.new(dx, dy, 0), Position = V3.new(at.X, at.Y, 0) })
	Engine.fireOn(client.uis, "InputChanged", o, false)
	Engine.flush(client)
end

-- One finger: kind is "TouchStarted", "TouchMoved" or "TouchEnded".
function Game.touch(client, kind: string, x: number, y: number)
	if kind == "TouchStarted" then
		client.finger = input(client, { UserInputType = Enum.UserInputType.Touch })
	end
	client.finger[R].props.Position = V3.new(x, y, 0)
	Engine.fireOn(client.uis, kind, client.finger, false)
	Engine.flush(client)
end

-- Presses a button in the HUD by its text or Name, or failing that by part of its text.
function Game.press(client, label: string): boolean
	local partly = nil
	for _, d in client.me.PlayerGui:GetDescendants() do
		if d:IsA("TextButton") and d.Visible then
			if d.Text == label or d.Name == label then
				partly = d
				break
			elseif d.Text:find(label, 1, true) then
				partly = partly or d
			end
		end
	end
	if partly then
		Engine.fireOn(partly, "Activated")
		Engine.flush(client)
	end
	return partly ~= nil
end

-- Types in the chat: debug commands.
function Game:chat(client, text: string)
	local alias = text:match("^%S+")
	for _, c in self.server.services.TextChatService:GetChildren() do
		if c:IsA("TextChatCommand") and c.PrimaryAlias == alias then
			Engine.fireOn(c, "Triggered", { UserId = client.player.UserId }, text)
			Engine.flush(self.server)
			return true
		end
	end
	return false
end

-- Walking ------------------------------------------------------------------------------------

local GRAVITY = 196.2

local function groundUnder(m, p): boolean
	for _, f in m.services.Workspace.Terrain[R].fills do
		local rel = f.cf:PointToObjectSpace(p)
		if math.abs(rel.X) <= f.size.X / 2 and math.abs(rel.Z) <= f.size.Z / 2 then
			return true
		end
	end
	return false
end

-- Solid parts a robot can bump into (cover, walls, crates), listed again only when they change.
local function solids(m)
	local list = {}
	for _, name in { "Arena", "Crates", "EarthWalls" } do
		local folder = m.services.Workspace:FindFirstChild(name)
		if folder then
			local rec = folder[R]
			if not rec.solids or rec.solids.version ~= rec.version then
				rec.solids = { version = rec.version, parts = {} }
				for _, p in Engine.partsUnder(rec) do
					if p.self.CanCollide then
						table.insert(rec.solids.parts, p)
					end
				end
			end
			table.insert(list, rec.solids.parts)
		end
	end
	return list
end

local function pushOut(pos, radius: number, lists)
	for _, list in lists do
		for _, rec in list do
			local cf = Engine.worldOf(rec)
			local size = rec.self.Size
			if (cf.Position - pos).Magnitude < size.Magnitude / 2 + radius then
				local rel = cf:PointToObjectSpace(pos)
				local half = size / 2
				local near = V3.new(math.clamp(rel.X, -half.X, half.X), math.clamp(rel.Y, -half.Y, half.Y), math.clamp(rel.Z, -half.Z, half.Z))
				local gap = pos - cf:PointToWorldSpace(near)
				local flat = V3.new(gap.X, 0, gap.Z)
				if math.abs(gap.Y) < 1.5 and flat.Magnitude < radius then
					if flat.Magnitude > 1e-3 then
						pos += flat.Unit * (radius - flat.Magnitude)
					else
						local away = V3.new(pos.X - cf.Position.X, 0, pos.Z - cf.Position.Z)
						pos += (if away.Magnitude > 1e-3 then away.Unit else V3.xAxis) * radius
					end
				end
			end
		end
	end
	return pos
end

function Game:physics(client, dt: number)
	local character = client.me and client.me.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end
	local rec = root[R]
	local pos = rec.cf.Position
	local height = humanoid.HipHeight + root.Size.Y / 2
	local onGround = groundUnder(client, pos) and pos.Y <= height + 0.3
	local fall = (rec.vel or V3.zero).Y
	local move = client.move or V3.zero
	humanoid[R].move = move
	local flat = if humanoid.PlatformStand then V3.zero else move * humanoid.WalkSpeed
	fall = if onGround then 0 else fall - GRAVITY * dt
	local next = pos + flat * dt + V3.new(0, fall * dt, 0)
	if groundUnder(client, next) and next.Y < height and pos.Y > -5 then
		next = V3.new(next.X, height, next.Z)
		fall = 0
	end
	if self.collide then
		next = pushOut(next, root.Size.X / 2, solids(client))
	end
	rec.vel = flat + V3.new(0, fall, 0)
	rec.cf = CF.new(next) * rec.cf.Rotation
	if self.frame % 3 == 0 and rec.id then
		Net.sendMove(client.link, rec)
	end
end

-- Time -------------------------------------------------------------------------------------------

function Game:step()
	local dt = self.dt
	Engine.clock += dt
	self.frame += 1
	Net.receiveOnServer(self.server)
	Engine.step(self.server, dt)
	Net.flush(self.server, self.frame)
	for _, client in table.clone(self.clients) do
		-- Roblox runs no scripts before the first copy of the place is complete, so only what
		-- comes after it can arrive in dribs.
		Net.receive(client.link, if self.trickle and client.running then self.rng:NextInteger(1, self.trickle) else math.huge)
		if not client.running then
			if Engine.clock >= client.starts then
				startClient(client)
			end
			continue
		end
		if client.brain then
			client.brain(client, dt)
		end
		Engine.step(client, dt, function(c, d)
			self:physics(c, d)
		end)
		if client.player[R].kicked then
			self:leave(client)
		end
	end
end

function Game:run(seconds: number, each)
	local till = Engine.clock + seconds
	while Engine.clock < till do
		self:step()
		if each then
			each(self)
		end
	end
end

-- Shuts the server down the way Roblox does: every BindToClose function gets to finish.
function Game:close()
	local left = 0
	for _, fn in self.server.closing do
		left += 1
		Engine.spawn(self.server, function()
			fn()
			left -= 1
		end)
	end
	local from = Engine.clock
	while left > 0 and Engine.clock - from < 30 do
		self:step()
	end
	return left == 0
end

function Game:machines()
	local list = { self.server }
	for _, c in self.clients do
		table.insert(list, c)
	end
	return list
end

return Game
