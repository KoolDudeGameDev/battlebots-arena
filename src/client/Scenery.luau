-- Puts up the map's art on this client (D107) and keeps it moving: draws every cover piece
-- when the map changes, takes a piece down when it breaks, dresses the hazards the server
-- moves, and turns drums, presses and the Giant's Heart near the camera.
-- What things look like is in SceneryPieces.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapLayouts = require(Shared.MapLayouts)
local MapQuery = require(Shared.MapQuery)
local SceneryPieces = require(script.Parent.SceneryPieces)

local Scenery = {}

local PIECES_PER_FRAME = 30 -- drawn behind the map swap's blast doors, a few frames in all
local MOVE_RANGE = 200 -- studs from the camera

type Moving = SceneryPieces.Moving

local fx: Instance
local folder: Folder? = nil
local drawn: { [number]: { BasePart } } = {} -- by piece key (MapQuery.CIRCLE_KEY + id for circles)
local moving: { Moving } = {}
local hazardMoving: { Moving } = {}
local hazardFolder: Folder? = nil
local build = 0

local function add(list: { Moving }, more: { Moving })
	table.move(more, 1, #more, #list + 1, list)
end

local function takeDownBroken()
	for key in string.gmatch(Workspace:GetAttribute("CoverBroken") or "", "%d+") do
		local parts = drawn[tonumber(key) :: number]
		if parts then
			for _, p in parts do
				p:Destroy()
			end
			drawn[tonumber(key) :: number] = nil
		end
	end
end

local function putUp()
	build += 1
	local mine = build
	if folder then
		folder:Destroy()
	end
	drawn, moving = {}, {}
	local map = MapLayouts[Workspace:GetAttribute("Map")]
	if not map then
		return
	end
	local home = Instance.new("Folder")
	home.Name = "Scenery"
	home.Parent = fx
	folder = home
	local count = 0
	for _, list in { map.boxes, map.circles } do
		for _, piece in list do
			local parts, moves = SceneryPieces.draw(map, piece, home)
			drawn[if piece.r then MapQuery.CIRCLE_KEY + piece.id else piece.id] = parts
			add(moving, moves)
			count += 1
			if count % PIECES_PER_FRAME == 0 then
				task.wait()
				if build ~= mine then
					return -- the map changed again
				end
			end
		end
	end
	local _, moves = SceneryPieces.surround(map, home)
	add(moving, moves)
	takeDownBroken()
end

-- The server replaces the Hazard folder with every map.
local function dressHazard(hazard: Instance)
	if hazardFolder then
		hazardFolder:Destroy()
	end
	hazardMoving = {}
	local home = Instance.new("Folder")
	home.Name = "HazardArt"
	home.Parent = fx
	hazardFolder = home
	local dressed: { [Instance]: boolean } = {} -- a part that streams out comes back as the same part
	local function dress(part: Instance)
		if part:IsA("BasePart") and (part.Name == "HammerHead" or part.Name == "FloorSaw") and not dressed[part] then
			dressed[part] = true
			local _, moves = SceneryPieces.hazard(part, home)
			add(hazardMoving, moves)
		end
	end
	for _, part in hazard:GetChildren() do
		dress(part)
	end
	hazard.ChildAdded:Connect(dress)
	hazard.AncestryChanged:Connect(function()
		if not hazard:IsDescendantOf(Workspace) and hazardFolder == home then
			home:Destroy()
			hazardFolder, hazardMoving = nil, {}
		end
	end)
end

function Scenery.init(parent: Instance)
	fx = parent
	Workspace:GetAttributeChangedSignal("Map"):Connect(putUp)
	Workspace:GetAttributeChangedSignal("CoverBroken"):Connect(takeDownBroken)
	Workspace.ChildAdded:Connect(function(child)
		if child.Name == "Hazard" then
			dressHazard(child)
		end
	end)
	local hazard = Workspace:FindFirstChild("Hazard")
	if hazard then
		dressHazard(hazard)
	end
	task.spawn(putUp)

	RunService.RenderStepped:Connect(function()
		local cam = Workspace.CurrentCamera
		if not cam then
			return
		end
		local eye, t = cam.CFrame.Position, Workspace:GetServerTimeNow()
		for _, list in { moving, hazardMoving } do
			for _, m in list do
				if (m.at - eye).Magnitude < MOVE_RANGE then
					m.step(t)
				end
			end
		end
	end)
end

return Scenery
