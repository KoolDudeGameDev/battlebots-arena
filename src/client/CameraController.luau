-- Two views (D37): the default third-person camera behind the robot that turns
-- with ClientState.camYaw, and the fixed top-down camera (about 66 degrees of tilt),
-- which pulls back as your weapon's reach grows (D82). Both follow your robot, hold on the death point, snap to
-- a new robot, and shake when you are hit. Neither lets a wall or a tree hide it (D106).

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local ClientState = require(script.Parent.ClientState)

local CameraController = {}

local player = Players.LocalPlayer
local C = Config.Camera
local THIRD_DIST = 18 -- camera distance from the robot (16 back and 8 up at the default pitch)
local THIRD_LOOK_AHEAD = 30
local DASH_SPEED = Config.Presentation.motion.streakFrom
local JUMP_SPEED = 400 -- studs/s that can only be a respawn or a new map
local trauma = 0

local solids = RaycastParams.new()
solids.FilterType = Enum.RaycastFilterType.Include
local arena: Instance? = nil
local reach = 1 -- the share of its full distance the third-person camera has
local faded: { [BasePart]: number } = {} -- overhead parts that aren't fully solid now

function CameraController.shake(amount: number)
	trauma = math.min(1, trauma + amount)
end

-- A wall or rock between your robot and the camera pulls it in at once; it eases back out.
local function clearOfWalls(from: Vector3, eye: Vector3, scale: number, dt: number): Vector3
	local way = eye - from
	local hit = Workspace:Raycast(from, way, solids)
	local free = if hit then math.max(0, (hit.Position - from).Magnitude - C.WallGap) / way.Magnitude else 1
	reach = math.min(free, reach + C.WallEase * dt)
	return from + way * reach + Vector3.new(0, (1 - reach) * C.WallLift * scale, 0)
end

-- Does the line from `from` along `way` pass through the part, or within a stud of it?
local function meets(part: BasePart, from: Vector3, way: Vector3): boolean
	local gap = part.Position - from
	local along = math.clamp(gap:Dot(way) / way:Dot(way), 0, 1)
	local size = part.Size
	if (gap - way * along).Magnitude > size.Magnitude / 2 + 1 then
		return false -- nowhere near: nearly every part, every frame
	end
	local p, d = part.CFrame:PointToObjectSpace(from), part.CFrame:VectorToObjectSpace(way)
	local first, last = 0, 1
	for _, axis in { "X", "Y", "Z" } do
		local at, step, half = (p :: any)[axis], (d :: any)[axis], (size :: any)[axis] / 2 + 1
		if math.abs(step) < 1e-6 then
			if math.abs(at) > half then
				return false
			end
		else
			local a, b = (-half - at) / step, (half - at) / step
			first, last = math.max(first, math.min(a, b)), math.min(last, math.max(a, b))
		end
	end
	return first <= last
end

-- Tree crowns, arches and cranes between your robot and the camera turn see-through
-- (from = nil: none do).
local function clearOverhead(from: Vector3?, eye: Vector3, dt: number)
	for _, crown in CollectionService:GetTagged("Overhead") do
		local hides = from ~= nil and meets(crown, from, eye - from)
		local was = faded[crown] or 0
		if hides or was > 0 then
			local now = was + ((if hides then C.CrownFade else 0) - was) * math.min(1, dt * 10)
			now = if hides or now > 0.02 then now else 0
			faded[crown] = if now > 0 then now else nil
			crown.LocalTransparencyModifier = now
		end
	end
end

function CameraController.init()
	local focus = Vector3.zero
	local lastAt = Vector3.zero
	local kick = 0 -- 0-1: how far the view has opened up for a dash
	local zoom = 1
	local lastCharacter: Model? = nil
	local rng = Random.new()

	RunService:BindToRenderStep("BattleCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		cam.CameraType = Enum.CameraType.Scriptable
		local map = Workspace:FindFirstChild("Arena")
		if map ~= arena then -- a new map
			arena = map
			solids.FilterDescendantsInstances = if map then { map } else {}
			table.clear(faded)
		end

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local scale = 1
		local dashing = false
		if root then
			local p = root.Position
			local target = Vector3.new(p.X, 0, p.Z)
			scale = (character :: Model):GetAttribute("VisualScale") or 1
			local speed = (target - lastAt).Magnitude / math.max(dt, 1e-3)
			dashing = speed > DASH_SPEED and speed < JUMP_SPEED
			lastAt = target
			if character ~= lastCharacter then
				lastCharacter = character
				focus = target -- snap on respawn
				local look = root.CFrame.LookVector
				ClientState.camYaw = math.atan2(look.Z, look.X) -- start behind the new robot
			else
				local alpha = 1 - (1 - C.Lerp) ^ (dt * 60)
				focus = focus:Lerp(target, alpha)
			end
		else
			-- Out of a boss fight (D85): watch the boss until the fight ends.
			local boss = CollectionService:GetTagged("Boss")[1]
			local bossRoot = boss and boss:IsA("Model") and boss.PrimaryPart
			if bossRoot then
				local p = bossRoot.Position
				focus = focus:Lerp(Vector3.new(p.X, 0, p.Z), 1 - (1 - C.Lerp * 0.3) ^ (dt * 60))
			end
		end

		local calm = GuiService.ReducedMotionEnabled -- Roblox's "reduce motion" setting: no shake, no dash zoom
		trauma = math.max(0, trauma - dt * 1.8)
		local s = if calm then 0 else trauma * trauma * 1.5
		local offset = Vector3.new(rng:NextNumber(-s, s), 0, rng:NextNumber(-s, s))
		kick += ((if dashing and not calm then 1 else 0) - kick) * math.min(1, dt * (if dashing then 14 else 5))
		-- The middle of your robot: low cover hides it too. Not `focus`: that trails a driving robot
		-- by up to a stud, enough for a tree trunk to slip in between.
		local see = (if root then lastAt else focus) + Vector3.new(0, 2.4 * scale, 0)
		local eye: Vector3

		if ClientState.camMode == "third" then
			cam.FieldOfView = 70 + C.DashFov * kick
			local yaw = ClientState.camYaw
			local dir = Vector3.new(math.cos(yaw), 0, math.sin(yaw))
			local base = focus + Vector3.new(0, 3 * scale, 0)
			-- Mouse up and down swings the camera lower (look out across the arena) or
			-- higher (look down on the fight) round the robot (D78).
			local pitch = ClientState.camPitch or C.PitchDefault
			eye = base - dir * math.cos(pitch) * THIRD_DIST * scale + Vector3.new(0, math.sin(pitch) * THIRD_DIST * scale, 0)
			eye = if root then clearOfWalls(see, eye, scale, dt) else eye
			cam.CFrame = CFrame.lookAt(eye, base + dir * THIRD_LOOK_AHEAD) + offset
		else
			-- Zoom out with your weapon's reach (D82), never closer than the default view.
			local weapon = if character then character:GetAttribute("AttackRange") else nil
			local want = math.clamp((if type(weapon) == "number" then weapon else 0) / C.ZoomBaseRange, 1, C.ZoomMax)
			zoom += (want - zoom) * math.min(1, dt * 3)
			cam.FieldOfView = C.Fov
			eye = focus + Vector3.new(0, C.Height * zoom, C.Back * zoom)
			cam.CFrame = CFrame.lookAt(eye, focus) + offset
		end
		clearOverhead(if root then see else nil, eye, dt)
	end)
end

return CameraController
