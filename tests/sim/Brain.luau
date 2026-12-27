--!nocheck
-- Plays the game the way a person would, for the headless sandbox (D103): it only looks at
-- what the client shows and only presses keys, moves the mouse or touches the screen.

local Engine = require("./Engine")
local Game = require("./Game")
local roblox = require("@lune/roblox")

local R = Engine.R
local V3, V2, Enum = roblox.Vector3, roblox.Vector2, roblox.Enum
local K = Enum.KeyCode

local Brain = {}

local MOUSE_YAW = 0.0045 -- InputController: radians per pixel

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

local function nearest(client, root)
	local best, bestD = nil, math.huge
	local arena = string.sub(client.services.Workspace:GetAttribute("Map") or "", 1, 6) == "arena_"
	for _, m in client.game:GetService("CollectionService"):GetTagged("Robot") do
		local r = m.PrimaryPart
		if r and m ~= client.me.Character and (m:GetAttribute("HP") or 0) > 0 and not (arena and (m:GetAttribute("UserId") or 0) ~= 0) then
			local d = (r.Position - root.Position).Magnitude
			if d < bestD then
				best, bestD = r, d
			end
		end
	end
	return best, bestD
end

-- opts: fidget = also presses every other control now and then; greedy = goes for orbs only;
-- cards = seconds before picking (nil = 1 s, false = never).
function Brain.player(seed: number, opts)
	opts = opts or {}
	local rng = Engine.Random.new(seed)
	local goal, goalAt = V3.zero, 0
	local pickAt, fidgetAt, side, sideAt = nil, 5, 1, 0
	local jiggle = 0
	return function(client, dt: number)
		local t = Engine.clock
		local state = Game.module(client, "ClientState")
		local character = client.me.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not state or not state.state then
			return
		end
		-- Cards: like a person, a moment after they show up.
		local offer = state.state.offer
		if offer and opts.cards ~= false then
			pickAt = pickAt or t + (opts.cards or 1)
			if t >= pickAt then
				pickAt = nil
				local n = rng:NextInteger(1, #offer.cards)
				if client.device.touch then
					if not Game.press(client, offer.cards[n].name) then
						Game.press(client, "LEVEL UP")
					end
				else
					Game.key(client, ({ K.One, K.Two, K.Three })[n])
				end
			end
		else
			pickAt = nil
		end
		if opts.fidget and t >= fidgetAt then
			fidgetAt = t + rng:NextNumber(1.5, 5)
			if client.device.touch then
				Game.press(client, ({ "TOP", "3RD", "AUTO", "GARAGE", "X", "LEADERBOARD" })[rng:NextInteger(1, 6)])
			else
				Game.key(client, ({ K.V, K.E, K.Tab, K.G, K.LeftControl, K.Q })[rng:NextInteger(1, 6)])
			end
		end
		if not root or not state.state.alive then
			client.move = V3.zero
			Game.mouse(client, false)
			return
		end
		local target, distance = nearest(client, root)
		local reach = character:GetAttribute("AttackRange") or 40
		local p = root.Position
		if t >= goalAt or (goal - p).Magnitude < 8 then
			goal, goalAt = V3.new(rng:NextNumber(-150, 150), p.Y, rng:NextNumber(-150, 150)), t + 12
		end
		if t >= sideAt then
			side, sideAt = -side, t + rng:NextNumber(1, 4)
		end
		local fight = target ~= nil and distance < 90 and not opts.greedy
		local way = goal - p
		if fight then
			local to = target.Position - p
			way = if distance > reach * 0.7 then to else V3.new(-to.Z, 0, to.X) * side
		end
		way = V3.new(way.X, 0, way.Z)
		client.move = if way.Magnitude > 0.5 then way.Unit else V3.zero
		-- Aim
		if fight then
			local want = math.atan2(target.Position.Z - p.Z, target.Position.X - p.X)
			if client.device.touch then
				if state.camMode == "third" then
					local dx = math.clamp(wrap(want - state.camYaw) / 0.008, -60, 60)
					Game.touch(client, "TouchStarted", 700, 150)
					Game.touch(client, "TouchMoved", 700 + dx, 150)
					Game.touch(client, "TouchEnded", 700 + dx, 150)
				else
					Game.touch(client, "TouchStarted", 700, 200)
					Game.touch(client, "TouchMoved", 700 + math.cos(want) * 50, 200 + math.sin(want) * 50)
				end
			elseif state.camMode == "third" then
				jiggle = (jiggle + rng:NextNumber(-0.02, 0.02)) * 0.9
				local dx = math.clamp(wrap(want + jiggle - state.camYaw), -0.2, 0.2) / MOUSE_YAW
				Game.look(client, dx, rng:NextNumber(-3, 3))
			else
				local v = client.services.Workspace.CurrentCamera:WorldToViewportPoint(target.Position)
				client.uis[R].mouse = V2.new(v.X, v.Y)
			end
		elseif client.device.touch and client.finger then
			Game.touch(client, "TouchEnded", 700, 200)
		end
		local shoot = fight and distance < reach + 6
		if client.device.touch then
			state.fireButtonHeld = shoot and state.camMode == "third"
		else
			Game.mouse(client, shoot)
		end
		if fight and distance < 30 and rng:NextNumber() < dt * 0.5 then
			if client.device.touch then
				state.actions.useSkill()
			else
				Game.key(client, K.Space)
			end
		end
	end
end

return Brain
