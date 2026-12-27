-- Explosions, deflect sparks, Earth Wall dust, and floating damage numbers
-- for every hit (D43): yellow = you dealt it, red = you took it, blue = your
-- armor took it, BLOCK = it deflected.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Vfx = require(script.Parent.Vfx)
local Sfx = require(script.Parent.Sfx)
local ClientState = require(script.Parent.ClientState)

local Effects = {}

local folder: Folder

local COLORS = {
	explosion = Color3.fromRGB(255, 140, 50),
	death = Color3.fromRGB(255, 90, 60),
	crate = Color3.fromRGB(220, 180, 110),
	deflect = Color3.fromRGB(255, 245, 200),
	wall = Color3.fromRGB(150, 115, 80),
	slam = Color3.fromRGB(190, 165, 120), -- Sledgehammer ground smash, Flipper kick
	trap = Color3.fromRGB(220, 60, 50), -- a Spike Trap snapping shut
	net = Color3.fromRGB(170, 140, 90), -- a Bomber net landing
	warn = Color3.fromRGB(255, 50, 40), -- a boss attack about to land here
	mine = Color3.fromRGB(255, 205, 90), -- your own shell or bomb about to land here
}

local NUMBER_COLORS = {
	dealt = Color3.fromRGB(255, 235, 110),
	taken = Color3.fromRGB(255, 85, 75),
	armor = Color3.fromRGB(110, 170, 255),
	block = Color3.fromRGB(240, 240, 240),
}
local MERGE_WINDOW = 0.15 -- hits on one target this close together share a number
local NUMBER_LIFE = 0.7

-- A boss warning (D74): a flat red circle on the ground where the hit will land.
local function warnCircle(x: number, z: number, radius: number)
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Material = Enum.Material.Neon
	p.Color = COLORS.warn
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = Vector3.new(0.2, radius * 2, radius * 2)
	p.CFrame = CFrame.new(x, 0.25, z) * CFrame.Angles(0, 0, math.rad(90))
	p.Transparency = 0.6
	p.Parent = folder
	local tween = TweenService:Create(p, TweenInfo.new(0.8), { Transparency = 0.2 })
	tween.Completed:Once(function()
		p:Destroy()
	end)
	tween:Play()
end

-- Richer effects (D75) for the events that have them; the plain neon burst below
-- is the fallback for anything else.
local RICH: { [string]: (x: number, z: number, radius: number) -> () } = {
	explosion = function(x, z, r)
		Vfx.explosion(x, z, r)
	end,
	death = function(x, z, r)
		Vfx.explosion(x, z, r, true)
	end,
	slam = Vfx.slam,
	fire = Vfx.fire,
	crate = function(x, z, r)
		Vfx.puff(x, z, r, "metal")
	end,
	wall = function(x, z, r)
		Vfx.puff(x, z, r, "stone")
	end,
	net = function(x, z, r)
		Vfx.puff(x, z, r, "none")
	end,
	trap = function(x, z)
		Vfx.sparks(x, z, 10)
	end,
	deflect = function(x, z)
		Vfx.sparks(x, z, 5)
	end,
}

-- What each event sounds like (D78).
local SOUND_OF = {
	explosion = "Explosion",
	death = "BigExplosion",
	slam = "Slam",
	fire = "FireBurst",
	crate = "HeavyHit",
	wall = "Rubble",
	net = "NetLand",
	trap = "TrapSnap",
	deflect = "Deflect",
}

local function burst(kind: string, x: number, z: number, radius: number)
	local sound = SOUND_OF[kind]
	if sound then
		Sfx.at(sound, Vector3.new(x, 3, z))
	end
	if kind == "warn" then
		warnCircle(x, z, radius)
		return
	end
	local rich = RICH[kind]
	if rich then
		rich(x, z, radius)
		return
	end
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Material = Enum.Material.Neon
	p.Color = COLORS[kind] or COLORS.explosion
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = Vector3.one
	p.Transparency = 0.2
	p.CFrame = CFrame.new(x, 2, z)
	p.Parent = folder
	local duration = if kind == "deflect" then 0.15 else 0.3
	local tween = TweenService:Create(p, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * radius * 2,
		Transparency = 1,
	})
	tween.Completed:Once(function()
		p:Destroy()
	end)
	tween:Play()
end

type Floating = { anchor: Part, label: TextLabel, amount: number, at: number }
local active: { [string]: Floating } = {}

local function show(targetId: number, x: number, z: number, amount: number, kind: string)
	local key = targetId .. ":" .. kind
	local now = os.clock()
	local f = active[key]
	if f and f.anchor.Parent and now - f.at < MERGE_WINDOW then
		f.amount += amount
		f.at = now
		f.label.Text = if kind == "block" then "BLOCK" else tostring(f.amount)
		return
	end

	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.CFrame = CFrame.new(x + math.random() - 0.5, 4, z)
	anchor.Parent = folder

	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(70, 26)
	gui.AlwaysOnTop = true
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextSize = if kind == "taken" then 20 else 18
	label.TextColor3 = NUMBER_COLORS[kind] or NUMBER_COLORS.dealt
	label.TextStrokeTransparency = 0.3
	label.Text = if kind == "block" then "BLOCK" else tostring(amount)
	label.Parent = gui
	gui.Parent = anchor

	f = { anchor = anchor, label = label, amount = amount, at = now }
	active[key] = f
	local rise = TweenService:Create(anchor, TweenInfo.new(NUMBER_LIFE), { CFrame = anchor.CFrame + Vector3.new(0, 3, 0) })
	TweenService:Create(label, TweenInfo.new(NUMBER_LIFE, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	rise.Completed:Once(function()
		if active[key] == f then
			active[key] = nil
		end
		anchor:Destroy()
	end)
	rise:Play()
end

-- A Laser Gun beam between two points.
local function beam(a: Vector3, b: Vector3, color: Color3, width: number)
	local length = (b - a).Magnitude
	if length < 0.1 then
		return
	end
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(width, width, length)
	p.CFrame = CFrame.lookAt((a + b) / 2, b)
	p.Parent = folder
	local tween = TweenService:Create(p, TweenInfo.new(0.18), { Transparency = 1, Size = Vector3.new(0.05, 0.05, length) })
	tween.Completed:Once(function()
		p:Destroy()
	end)
	tween:Play()
end

-- Shock Coil lightning (D82): a jagged, flickering bolt with a glow, a side branch and
-- a flash of blue light where it lands, instead of a straight bar.
local BOLT_CORE = Color3.fromRGB(235, 250, 255)
local BOLT_GLOW = Color3.fromRGB(110, 190, 255)

local function segment(a: Vector3, b: Vector3, width: number, color: Color3, transparency: number, life: number)
	local length = (b - a).Magnitude
	if length < 0.05 then
		return
	end
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = transparency
	p.Size = Vector3.new(width, width, length)
	p.CFrame = CFrame.lookAt((a + b) / 2, b)
	p.Parent = folder
	local tween = TweenService:Create(p, TweenInfo.new(life), { Transparency = 1 })
	tween.Completed:Once(function()
		p:Destroy()
	end)
	tween:Play()
end

-- Points from a to b, pushed sideways at random, most in the middle, none at the ends.
local function jagged(a: Vector3, b: Vector3, amp: number, n: number): { Vector3 }
	local dir = b - a
	local side = dir:Cross(Vector3.yAxis)
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
	local up = side:Cross(dir).Unit
	local pts = { a }
	for i = 1, n - 1 do
		local t = i / n
		local taper = math.sin(math.pi * t)
		table.insert(pts, a + dir * t + side * (math.random() * 2 - 1) * amp * taper + up * (math.random() * 2 - 1) * amp * 0.6 * taper)
	end
	table.insert(pts, b)
	return pts
end

local function bolt(a: Vector3, b: Vector3)
	local length = (b - a).Magnitude
	if length < 0.5 then
		return
	end
	local n = math.clamp(math.floor(length / 2.5), 3, 10)
	local amp = math.min(2.2, length * 0.12)
	for flicker = 0, 1 do -- two quick flashes, each a different shape
		task.delay(flicker * 0.06, function()
			local pts = jagged(a, b, amp, n)
			for i = 1, #pts - 1 do
				segment(pts[i], pts[i + 1], 0.16, BOLT_CORE, 0, 0.12)
				segment(pts[i], pts[i + 1], 0.6, BOLT_GLOW, 0.6, 0.16)
			end
			if #pts > 3 then
				local from = pts[math.random(2, #pts - 2)]
				local tip = from + (b - a).Unit * length * 0.2 + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * amp * 2
				local branch = jagged(from, tip, amp * 0.5, 3)
				for i = 1, #branch - 1 do
					segment(branch[i], branch[i + 1], 0.1, BOLT_CORE, 0.2, 0.1)
				end
			end
		end)
	end
	local glow = Instance.new("Part")
	glow.Anchored = true
	glow.CanCollide = false
	glow.CanQuery = false
	glow.CanTouch = false
	glow.Transparency = 1
	glow.Size = Vector3.one * 0.2
	glow.CFrame = CFrame.new(b)
	glow.Parent = folder
	local light = Instance.new("PointLight")
	light.Color = BOLT_GLOW
	light.Range = 14
	light.Brightness = 4
	light.Parent = glow
	local fadeLight = TweenService:Create(light, TweenInfo.new(0.25), { Brightness = 0 })
	fadeLight.Completed:Once(function()
		glow:Destroy()
	end)
	fadeLight:Play()
	Vfx.impact(b.X, b.Z, "shock", nil, nil, b.Y)
end

-- The robot with this entity id, if it is here.
local function robot(id: any): Model?
	for _, m in CollectionService:GetTagged("Robot") do
		if m:IsA("Model") and m:GetAttribute("EntityId") == id then
			return m
		end
	end
	return nil
end

-- A flat ring on the ground, `width` studs of it inside `radius`.
local function groundRing(x: number, z: number, radius: number, width: number, color: Color3): (Part, CylinderHandleAdornment)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.CFrame = CFrame.new(x, 0.3, z)
	anchor.Parent = folder
	local ring = Instance.new("CylinderHandleAdornment")
	ring.Adornee = anchor
	ring.Radius = radius
	ring.InnerRadius = math.max(0, radius - width)
	ring.Height = 0.1
	ring.CFrame = CFrame.Angles(math.rad(90), 0, 0)
	ring.Color3 = color
	ring.Parent = anchor
	return anchor, ring
end

-- A part in the air: a shell, a bomb, a spear or its chain.
local function flying(shape: Enum.PartType, size: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.Metal
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = folder
	return p
end

-- Mortar shells and Fire Bombs (D110): the shot climbs out of its mount and comes down where
-- the server bursts it `seconds` later, inside a ring of its exact reach that fills up as it
-- falls: red, or yellow for your own.
local LOBS = {
	mortar = { mount = "wpn_mortar", sound = "MortarLaunch", shape = Enum.PartType.Block, size = Vector3.new(0.7, 0.7, 1.7), color = Color3.fromRGB(80, 86, 62), trail = Color3.fromRGB(200, 196, 186) },
	firebomb = { mount = "wpn_firebomb", sound = "BombThrow", shape = Enum.PartType.Ball, size = Vector3.one * 1.2, color = Color3.fromRGB(176, 42, 30), trail = Color3.fromRGB(255, 140, 40) },
	trapthrow = { mount = "wpn_traps", sound = "BombThrow", shape = Enum.PartType.Block, size = Vector3.one * 0.8, color = Color3.fromRGB(150, 152, 158), trail = Color3.fromRGB(230, 60, 45) },
}

local function lob(kind: string, x: number, z: number, radius: number, seconds: number, owner: any)
	local look = LOBS[kind]
	local model = robot(owner)
	local root = model and model.PrimaryPart
	local from = Vector3.new(x, 3, z)
	if root then
		local mountShot = ClientState.actions.mountShot
		from = mountShot and mountShot(owner, look.mount, math.atan2(z - root.Position.Z, x - root.Position.X)) or root.Position
	end
	Sfx.at(look.sound, from)
	local anchor, ring = groundRing(x, z, radius, 0.6, if model and model == Players.LocalPlayer.Character then COLORS.mine else COLORS.warn)
	ring.Transparency = 0.6
	local shot = flying(look.shape, look.size, look.color)
	local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
	a0.Position, a1.Position = Vector3.new(0, 0.3, 0), Vector3.new(0, -0.3, 0)
	a0.Parent, a1.Parent = shot, shot
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Lifetime = 0.35
	trail.Color = ColorSequence.new(look.trail)
	trail.Transparency = NumberSequence.new(0.35, 1)
	trail.Parent = shot
	local to = Vector3.new(x, 0.5, z)
	local climb = 6 + (to - from).Magnitude * 0.25
	local function at(t: number): Vector3
		return from:Lerp(to, t) + Vector3.new(0, climb * 4 * t * (1 - t), 0)
	end
	shot.CFrame = CFrame.lookAt(from, at(0.02))
	local start = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - start) / seconds
		if t >= 1 then
			conn:Disconnect()
			anchor:Destroy()
			shot:Destroy()
			return
		end
		shot.CFrame = CFrame.lookAt(at(t), at(t + 0.02))
		ring.InnerRadius = (radius - 0.6) * (1 - t)
	end)
end

-- The Harpoon (D110): a spear on a chain, from its mount to the robot it caught, tight while
-- that robot is dragged in, then gone. It follows both bodies as they are drawn.
local REEL_TIME, SPEAR_TIME = 0.5, 0.08

local function drawnBody(model: Model?): BasePart?
	local body = model and model:FindFirstChild("Body")
	return (body and body:FindFirstChild("Carriage") or (model and model.PrimaryPart)) :: BasePart?
end

local function harpoon(x: number, z: number, targetId: number, tx: number, tz: number, owner: any)
	local shooter, target = drawnBody(robot(owner)), drawnBody(robot(targetId))
	local mountShot = ClientState.actions.mountShot
	local muzzle = mountShot and mountShot(owner, "wpn_harpoon", math.atan2(tz - z, tx - x)) or Vector3.new(x, 3, z)
	local held = shooter and shooter.CFrame:PointToObjectSpace(muzzle)
	Sfx.at("Harpoon", muzzle)
	local chain = flying(Enum.PartType.Block, Vector3.new(0.2, 0.2, 1), Color3.fromRGB(88, 90, 96))
	local spear = flying(Enum.PartType.Block, Vector3.new(0.35, 0.35, 2.4), Color3.fromRGB(205, 210, 215))
	local start, struck = os.clock(), false
	local function draw(t: number)
		local a = if shooter and held and shooter.Parent then shooter.CFrame:PointToWorldSpace(held) else muzzle
		local b = if target and target.Parent then target.Position else Vector3.new(tx, 3, tz)
		local way = b - a
		if way.Magnitude < 0.5 then
			return
		end
		local tip = a + way * math.min(1, t / SPEAR_TIME)
		spear.CFrame = CFrame.lookAt(tip, tip + way)
		chain.Size = Vector3.new(0.2, 0.2, math.max(0.1, (tip - a).Magnitude))
		chain.CFrame = CFrame.lookAt((a + tip) / 2, (a + tip) / 2 + way)
		if not struck and t >= SPEAR_TIME then
			struck = true
			Vfx.sparks(b.X, b.Z, 8)
		end
	end
	draw(0)
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - start
		if t >= REEL_TIME then
			conn:Disconnect()
			chain:Destroy()
			spear:Destroy()
			return
		end
		draw(t)
	end)
end

-- The Bomber's fuse (D83): a red ring at the blast's exact reach follows it, pulsing
-- faster, the robot flashes red and beeps, for `seconds` until it detonates.
local function fuse(x: number, z: number, radius: number, seconds: number, owner: any)
	local model = robot(owner)
	local anchor, ring = groundRing(x, z, radius, 1, COLORS.warn)
	local glow: Highlight? = nil
	if model then
		local h = Instance.new("Highlight")
		h.FillColor = COLORS.warn
		h.OutlineColor = Color3.fromRGB(255, 220, 120)
		h.DepthMode = Enum.HighlightDepthMode.Occluded
		h.Parent = model
		glow = h
	end
	local start = os.clock()
	local beeps = 0
	local conn: RBXScriptConnection
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - start
		if t >= seconds or (model and not model.Parent) then
			conn:Disconnect()
			anchor:Destroy()
			if glow then
				glow:Destroy()
			end
			return
		end
		local root = model and model.PrimaryPart
		if root then
			anchor.CFrame = CFrame.new(root.Position.X, 0.3, root.Position.Z)
		end
		local pulse = 0.5 + 0.5 * math.cos(t * (10 + 30 * t / seconds))
		ring.Transparency = 0.1 + 0.5 * pulse
		if glow then
			glow.FillTransparency = 0.2 + 0.6 * pulse
		end
		if t >= beeps * seconds / 4 then
			beeps += 1
			Sfx.at("HitConfirm", anchor.Position + Vector3.new(0, 3, 0), 3)
		end
	end)
end

function Effects.init(fx: Folder)
	folder = fx
	Remotes.Effect.OnClientEvent:Connect(function(kind, x, z, radius, x2, z2, owner)
		if type(x) ~= "number" or type(z) ~= "number" or type(radius) ~= "number" then
			return
		end
		if kind == "fuse" then
			fuse(x, z, radius, if type(x2) == "number" then x2 else 0.8, owner)
		elseif LOBS[kind] then
			lob(kind, x, z, radius, if type(x2) == "number" then math.max(0.1, x2) else 1, owner)
		elseif kind == "harpoon" then
			if type(x2) == "number" and type(z2) == "number" then
				harpoon(x, z, radius, x2, z2, owner) -- its fourth value is the robot it caught, not a radius
			end
		elseif kind == "detonation" then
			Sfx.at("BigExplosion", Vector3.new(x, 3, z))
			Vfx.detonation(x, z, radius)
		elseif kind == "beam" or kind == "laser" then
			if type(x2) == "number" and type(z2) == "number" then
				if kind == "laser" then
					-- Level, at the height of the gun it leaves.
					local gunShot = ClientState.actions.gunShot
					local from = type(owner) == "number" and gunShot and gunShot(owner, x, z) or Vector3.new(x, 3, z)
					beam(from, Vector3.new(x2, from.Y, z2), Color3.fromRGB(255, 50, 70), 0.6)
					Vfx.impact(x2, z2, "laser", nil, nil, from.Y)
					Sfx.at("Laser", from)
				else
					-- The first jump starts at the coil on the robot (it swings to face the target).
					local from = Vector3.new(x, 3, z)
					local mountShot = ClientState.actions.mountShot
					if type(owner) == "number" and mountShot then
						from = mountShot(owner, "wpn_shock", math.atan2(z2 - z, x2 - x)) or from
					end
					bolt(from, Vector3.new(x2, 3, z2))
					Sfx.at("Zap", Vector3.new(x2, 3, z2))
				end
			end
		else
			burst(kind, x, z, radius)
		end
	end)
	Remotes.HitFeedback.OnClientEvent:Connect(function(targetId, x, z, amount, kind)
		if type(targetId) == "number" and type(x) == "number" and type(z) == "number" and type(amount) == "number" and type(kind) == "string" then
			show(targetId, x, z, amount, kind)
			if kind ~= "block" then
				Vfx.sparks(x, z, 3) -- melee and flame hits spark too
			end
			if kind == "dealt" then
				Sfx.ui("HitConfirm") -- a small tick: your hit landed
			elseif kind == "block" then
				Sfx.at("Deflect", Vector3.new(x, 3, z))
			end
		end
	end)
end

return Effects
