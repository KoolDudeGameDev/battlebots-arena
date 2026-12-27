-- The physical robot (D101): an invisible root that never resizes (resizing it caused the
-- level-up glitch) and a Look attribute. Everything you see is built from the Look on each
-- client (client RobotBuilder), so no body part crosses the network or costs the server.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Look = require(Shared.Look)

local RobotModel = {}

local R = Config.Robot

-- The height of a robot's root centre: its hips plus half the root.
RobotModel.height = R.HipHeight + R.RootSize[2] / 2

local function newRoot(): Part
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(R.RootSize[1], R.RootSize[2], R.RootSize[3])
	root.Transparency = 1
	return root
end

-- The character template every player spawns with: root, Head and Humanoid.
function RobotModel.installStarterCharacter()
	local model = Instance.new("Model")
	model.Name = "StarterCharacter"

	local root = newRoot()
	root.CanCollide = true
	root.CFrame = CFrame.new(0, RobotModel.height, 0)
	root.Parent = model

	-- Humanoid rigs expect a Head; this one is invisible and welded to the root.
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(1, 1, 1)
	head.Transparency = 1
	head.CanCollide = false
	head.Massless = true
	head.CFrame = root.CFrame
	head.Parent = model
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = head
	weld.Parent = head

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = R.HipHeight
	humanoid.UseJumpPower = false
	humanoid.JumpHeight = 0 -- also hides the mobile jump button
	humanoid.WalkSpeed = R.MoveSpeed
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = model

	model.PrimaryPart = root
	model.Parent = StarterPlayer
end

-- A robot on an anchored root that the server moves: bots, bosses and dummies.
function RobotModel.anchored(name: string, x: number, z: number): Model
	local model = Instance.new("Model")
	model.Name = name
	local root = newRoot()
	root.Anchored = true
	root.CFrame = CFrame.new(x, RobotModel.height, z)
	root.Parent = model
	model.PrimaryPart = root
	model.Parent = Workspace
	return model
end

-- Tells every client what the robot looks like now. Nothing is sent if it looks the same.
function RobotModel.show(model: Model, build, color: Color3, scale: number, chassisId: string, level: number)
	local rgb = { math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5) }
	local json = HttpService:JSONEncode(Look.of(build, chassisId, scale, level, rgb))
	if json ~= model:GetAttribute("Look") then
		model:SetAttribute("Look", json)
	end
	model:SetAttribute("Small", build.small == true)
end

return RobotModel
