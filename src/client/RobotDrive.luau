-- How a robot drives (D102): wheels and tracks that roll exactly as far as it moves, front
-- wheels that steer, a body that leans on its suspension and rocks when it fires or is hit,
-- a recoil spade, whip aerials, dust and tyre marks. All of it is measured from the robot's
-- own movement, so players, bots and bosses animate alike with nothing sent for it.
-- RobotMotion holds the curves (tested in Lune); this applies them to a body's joints.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local RobotMotion = require(Shared.RobotMotion)

local RobotDrive = {}

local MOTION = Config.Presentation.motion
local TURN = 2 * math.pi
local JUMP = 12 -- studs in one frame: a respawn or a map swap, not driving
local FLOOR = 0.07 - Config.Robot.BodyLift -- just above the ground, below the root's centre

-- Joints --------------------------------------------------------------------------

export type Joint = { motor: Motor6D, rest: CFrame, offset: CFrame }

-- A joint and its resting pose, read once when the body is built.
function RobotDrive.joint(motor: Motor6D): Joint
	return { motor = motor, rest = motor.C0, offset = CFrame.identity }
end

-- Moves a joint `offset` away from its resting pose, and does nothing while that hasn't
-- changed. The one place robot joints are written. (Roblox recommends Motor6D.Transform,
-- set in RunService.PreSimulation, as the cheaper route. C0 is what this game's play tests
-- have proven; to try the other one, change this function and the render loop's event.)
local function pose(joint: Joint, offset: CFrame)
	if joint.offset ~= offset then
		joint.offset = offset
		joint.motor.C0 = joint.rest * offset
	end
end
RobotDrive.pose = pose

-- Rounds an angle or a distance to steps nobody can see, so a body that has settled stops
-- being written to.
local function settle(x: number): number
	return math.round(x * 2000) / 2000
end

-- Gear: the running gear found in one body -------------------------------------------

type Wheel = { joint: Joint, radius: number, x: number, period: number, steers: boolean, angle: number }
type Run = { joint: Joint, x: number, gap: number, at: number }
export type Gear = { carriage: Joint?, lean: Joint?, spade: Joint?, whip: Joint?, wheels: { Wheel }, runs: { Run }, track: number, width: number }

function RobotDrive.gear(body: Instance): Gear
	local gear: Gear = { carriage = nil, lean = nil, spade = nil, whip = nil, wheels = {}, runs = {}, track = 0, width = 0 }
	for _, d in body:GetDescendants() do
		if not d:IsA("Motor6D") then
			continue
		end
		local part = d.Part1 :: BasePart
		if d.Name == "CarriageMotor" then
			gear.carriage = RobotDrive.joint(d)
		elseif d.Name == "LeanMotor" then
			gear.lean = RobotDrive.joint(d)
		elseif d.Name == "SpadeMotor" then
			gear.spade = RobotDrive.joint(d)
		elseif d.Name == "WhipMotor" then
			gear.whip = RobotDrive.joint(d)
		elseif d.Name == "WheelMotor" then
			local at = d.C0.Position
			table.insert(gear.wheels, {
				joint = RobotDrive.joint(d),
				radius = at.Y + Config.Robot.BodyLift, -- it stands on the floor
				x = at.X,
				period = TURN / (part:GetAttribute("Lugs") or 4),
				steers = part:GetAttribute("Steer") == true,
				angle = 0,
			})
			if at.X > gear.track then
				gear.track, gear.width = at.X, part.Size.X
			end
		elseif d.Name == "TrackRunMotor" then
			table.insert(gear.runs, { joint = RobotDrive.joint(d), x = d.C0.Position.X, gap = part:GetAttribute("CleatGap") or 1, at = 0 })
		end
	end
	return gear
end

-- Drive: what a robot remembers from frame to frame, through every new body ---------------

export type Drive = {
	at: CFrame?, -- where the body is drawn (bots glide between the server's updates)
	speed: number, -- studs per second along the ground
	glide: any,
	velocity: Vector3,
	usual: Vector3, -- a slow copy of the velocity: the difference is speed just gained
	pitch: number,
	pitchSpeed: number,
	roll: number,
	rollSpeed: number,
	whipPitch: number,
	whipPitchSpeed: number,
	whipRoll: number,
	whipRollSpeed: number,
	steer: number,
	lift: number, -- how far the spade is up, 0-1
	travel: number,
	sides: { { outer: Attachment, inner: Attachment, dust: ParticleEmitter, mark: Trail } },
	streak: { low: Attachment, high: Attachment, trail: Trail },
	driving: boolean,
	dashing: boolean,
	map: string?,
}

-- Smoke-grey dust and a flat dark ribbon behind one rear wheel.
local function wake(root: BasePart)
	local outer, inner = Instance.new("Attachment"), Instance.new("Attachment")
	outer.Name, inner.Name = "WakeOuter", "WakeInner"
	outer.Parent, inner.Parent = root, root
	local dust = Instance.new("ParticleEmitter")
	dust.Enabled = false
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Rate = 11
	dust.Lifetime = NumberRange.new(0.5, 0.9)
	dust.Speed = NumberRange.new(2, 5)
	dust.SpreadAngle = Vector2.new(45, 45)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Acceleration = Vector3.new(0, 1.5, 0)
	dust.Drag = 2.5
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(0.25, 0.6), NumberSequenceKeypoint.new(1, 1) })
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-50, 50)
	dust.Parent = outer
	local mark = Instance.new("Trail")
	mark.Enabled = false
	mark.Attachment0, mark.Attachment1 = outer, inner
	mark.Lifetime = 1.6
	mark.MinLength = 0.6
	mark.FaceCamera = false
	mark.LightInfluence = 1
	mark.Color = ColorSequence.new(Color3.fromRGB(46, 38, 30))
	mark.Transparency = NumberSequence.new(0.62, 1)
	mark.Parent = outer
	return { outer = outer, inner = inner, dust = dust, mark = mark }
end

function RobotDrive.new(root: BasePart, color: Color3): Drive
	local low, high = Instance.new("Attachment"), Instance.new("Attachment")
	low.Name, high.Name = "StreakLow", "StreakHigh"
	low.Parent, high.Parent = root, root
	local trail = Instance.new("Trail")
	trail.Enabled = false
	trail.Attachment0, trail.Attachment1 = low, high
	trail.Lifetime = 0.28
	trail.LightEmission = 0.8
	trail.LightInfluence = 0
	trail.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.55))
	trail.Transparency = NumberSequence.new(0.55, 1)
	trail.WidthScale = NumberSequence.new(1, 0.2)
	trail.Parent = low
	return {
		at = nil,
		speed = 0,
		glide = RobotMotion.newGlide(),
		velocity = Vector3.zero,
		usual = Vector3.zero,
		pitch = 0,
		pitchSpeed = 0,
		roll = 0,
		rollSpeed = 0,
		whipPitch = 0,
		whipPitchSpeed = 0,
		whipRoll = 0,
		whipRollSpeed = 0,
		steer = 0,
		lift = 0,
		travel = 0,
		sides = { wake(root), wake(root) },
		streak = { low = low, high = high, trail = trail },
		driving = false,
		dashing = false,
		map = nil,
	}
end

-- Fits the wake to a new body: behind its rear wheels, as wide as they are.
function RobotDrive.fit(d: Drive, gear: Gear, scale: number)
	local x = if gear.track > 0 then gear.track else 1.6 * scale -- the Brawler hides its wheels
	local half = (if gear.width > 0 then gear.width else 0.7 * scale) / 2
	for i, side in d.sides do
		local s = if i == 1 then -1 else 1
		side.outer.Position = Vector3.new(s * (x + half), FLOOR, 1.5 * scale)
		side.inner.Position = Vector3.new(s * (x - half), FLOOR, 1.5 * scale)
		side.dust.Size = NumberSequence.new(0.9 * scale, 3 * scale)
	end
	d.streak.low.Position = Vector3.new(0, 0.4 - Config.Robot.BodyLift, 1.6 * scale)
	d.streak.high.Position = Vector3.new(0, 0.4 - Config.Robot.BodyLift + 2.4 * scale, 1.6 * scale)
end

function RobotDrive.destroy(d: Drive)
	for _, side in d.sides do
		side.outer:Destroy()
		side.inner:Destroy()
	end
	d.streak.low:Destroy()
	d.streak.high:Destroy()
end

-- Rocks the body: a shot fired `rel` radians left of the hull's front pushes it back the
-- other way, `strength` radians per second at first.
function RobotDrive.recoil(d: Drive, rel: number, strength: number)
	d.pitchSpeed += math.cos(rel) * strength
	d.rollSpeed -= math.sin(rel) * strength
end

-- A hit jolts it any way at all.
function RobotDrive.jolt(d: Drive, strength: number)
	RobotDrive.recoil(d, math.random() * TURN, strength)
end

-- Dust, tyre marks and the dash streak: on while it drives fast enough and is close enough.
local function wakes(d: Drive, visible: boolean)
	local driving = visible and d.speed > MOTION.dustFrom
	local dashing = visible and d.speed > MOTION.streakFrom
	local map = Workspace:GetAttribute("Map")
	if driving and map ~= d.map then
		d.map = map
		local c = Config.Maps.dust[map] or Config.Maps.dust.grassland
		for _, side in d.sides do
			side.dust.Color = ColorSequence.new(Color3.fromRGB(c[1], c[2], c[3]))
		end
	end
	if driving ~= d.driving then
		d.driving = driving
		for _, side in d.sides do
			side.dust.Enabled, side.mark.Enabled = driving, driving
		end
	end
	if dashing ~= d.dashing then
		d.dashing = dashing
		d.streak.trail.Enabled = dashing
	end
end

-- One frame. `limits` is the robot's Config suspension row, `flipped` a robot mid-somersault,
-- `close` whether you are near enough to see it all. Returns where the body is drawn.
function RobotDrive.step(d: Drive, gear: Gear, root: BasePart, limits: any, scale: number, flipped: boolean, close: boolean, dt: number): CFrame
	dt = math.clamp(dt, 1e-3, 0.25)
	local at = root.CFrame
	if root.Anchored then
		local g = d.glide
		local share, fresh = RobotMotion.glide(MOTION, g, at, dt)
		if fresh then
			local shown = d.at or at
			g.from, g.to = if (shown.Position - at.Position).Magnitude > JUMP then at else shown, at
		end
		at = g.from:Lerp(g.to, share)
		if gear.carriage then
			pose(gear.carriage, root.CFrame:ToObjectSpace(at))
		end
	end
	local last = d.at or at
	d.at = at

	local moved = at.Position - last.Position
	local look, right = at.LookVector, at.RightVector
	local forward, side, yaw = 0, 0, 0
	if flipped or moved.Magnitude > JUMP then
		moved = Vector3.zero
	else
		forward, side = moved:Dot(look), moved:Dot(right)
		yaw = last.LookVector.Z * look.X - last.LookVector.X * look.Z
	end
	d.velocity = d.velocity:Lerp(moved / dt, 1 - math.exp(-12 * dt))
	d.usual = d.usual:Lerp(d.velocity, 1 - math.exp(-MOTION.leanLag * dt))
	d.speed = Vector3.new(d.velocity.X, 0, d.velocity.Z).Magnitude
	wakes(d, close and not flipped)
	if not close then
		d.pitchSpeed, d.rollSpeed = 0, 0 -- or every shot out here would rock it at once when you come near
		return at
	end

	-- Suspension: lean for the speed just gained, with a little shudder over the ground.
	local gained = d.velocity - d.usual
	local gainForward, gainSide = gained:Dot(look), gained:Dot(right)
	if gear.lean then
		local pitch, roll = RobotMotion.lean(MOTION, limits, gainForward, gainSide)
		d.pitch, d.pitchSpeed = RobotMotion.spring(d.pitch, d.pitchSpeed, pitch, limits.hz, limits.damping, dt)
		d.roll, d.rollSpeed = RobotMotion.spring(d.roll, d.rollSpeed, roll, limits.hz, limits.damping, dt)
		d.travel += math.abs(forward)
		local bump = math.sin(d.travel * 1.1) * 0.035 * scale * math.min(1, d.speed / 20)
		pose(gear.lean, CFrame.new(0, settle(bump), 0) * CFrame.Angles(settle(d.pitch), 0, settle(d.roll)))
	end
	if gear.whip then
		local w = MOTION.whip
		local pitch, roll = RobotMotion.lean(MOTION, w, gainForward, gainSide)
		d.whipPitch, d.whipPitchSpeed = RobotMotion.spring(d.whipPitch, d.whipPitchSpeed, pitch, w.hz, w.damping, dt)
		d.whipRoll, d.whipRollSpeed = RobotMotion.spring(d.whipRoll, d.whipRollSpeed, roll, w.hz, w.damping, dt)
		pose(gear.whip, CFrame.Angles(settle(d.whipPitch), 0, settle(d.whipRoll)))
	end

	-- Running gear: each side rolls as far as it travels, so it also turns on the spot.
	local want = RobotMotion.steer(MOTION, forward / dt, side / dt)
	d.steer = RobotMotion.ease(d.steer, want, 10, dt)
	local lock = CFrame.Angles(0, settle(d.steer), 0)
	for _, w in gear.wheels do
		local turn = RobotMotion.wheelTurn(forward + yaw * w.x, w.radius)
		w.angle = (w.angle + RobotMotion.readable(turn, w.period)) % TURN
		local spin = CFrame.Angles(settle(w.angle), 0, 0)
		pose(w.joint, if w.steers then lock * spin else spin)
	end
	for _, r in gear.runs do
		r.at = (r.at + RobotMotion.readable(forward + yaw * r.x, r.gap)) % r.gap
		pose(r.joint, CFrame.new(0, 0, settle(RobotMotion.cleatSlide(r.at, r.gap))))
	end
	if gear.spade then -- planted while it stands, up while it drives
		d.lift = RobotMotion.ease(d.lift, if d.speed > MOTION.steerFrom then 1 else 0, MOTION.spadeEase, dt)
		pose(gear.spade, CFrame.Angles(-math.rad(MOTION.spadeDegrees) * settle(d.lift), 0, 0))
	end
	return at
end

return RobotDrive
