-- The timing curves behind robot animation (D94), pinned from Robots.luau before
-- the move: saw spin-up, Scorcher heat, hammer smash, Flipper kick, Null Field
-- opening, lamp blinks.
local RobotMotion = require("../src/shared/RobotMotion")
local Config = require("../src/shared/Config")

local M = Config.Presentation.motion

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

return function(test)
	test("robot motion: the saw spins up while attacking and winds down after, never snapping", function()
		local r = RobotMotion.sawRate(M, 3, true, 1 / 60)
		assert(r > 3 and r < 32, tostring(r))
		assert(near(r, 3 + (32 - 3) * (4 / 60)))
		local settled = 3
		for _ = 1, 600 do
			settled = RobotMotion.sawRate(M, settled, true, 1 / 60)
		end
		assert(math.abs(settled - 32) < 0.01, "settles at the attack speed")
		assert(RobotMotion.sawRate(M, 32, false, 1 / 60) < 32, "winds down when idle")
		assert(near(RobotMotion.sawRate(M, 10, true, 1), 32), "a long frame lands exactly on the target")
	end)

	test("robot motion: the saw's sound follows its speed", function()
		local vol, pitch = RobotMotion.sawSound(M, 32)
		assert(near(vol, 0.4) and near(pitch, 1.1))
		local vol0, pitch0 = RobotMotion.sawSound(M, 0)
		assert(near(vol0, 0.08) and near(pitch0, 0.7))
	end)

	test("robot motion: Scorcher heat rises while firing, cools after, and stays 0-1", function()
		assert(near(RobotMotion.heat(M, 0, true, 0.5), 0.6))
		assert(near(RobotMotion.heat(M, 1, false, 0.5), 0.75))
		assert(RobotMotion.heat(M, 0.9, true, 1) == 1 and RobotMotion.heat(M, 0.1, false, 1) == 0)
	end)

	test("robot motion: the hammer lifts, slams by 0.2 s, holds, then rises back to rest", function()
		local rest, lift = math.rad(100), math.rad(130)
		assert(near(RobotMotion.smashAngle(M, 0), rest))
		assert(near(RobotMotion.smashAngle(M, 0.1), lift))
		assert(near(RobotMotion.smashAngle(M, 0.2), 0))
		assert(RobotMotion.smashAngle(M, 0.3) == 0, "held on the ground")
		assert(near(RobotMotion.smashAngle(M, 0.6), rest * 0.5))
		assert(RobotMotion.smashAngle(M, 0.9) == rest and RobotMotion.smashAngle(M, math.huge) == rest)
		assert(near(RobotMotion.smashRest(M), rest))
	end)

	test("robot motion: the Flipper plate kicks up in 0.1 s and settles by 0.5 s", function()
		assert(RobotMotion.flipAngle(M, 0) == 0)
		assert(near(RobotMotion.flipAngle(M, 0.1), math.rad(70)))
		assert(near(RobotMotion.flipAngle(M, 0.3), math.rad(70) * 0.5))
		assert(RobotMotion.flipAngle(M, 0.5) == 0 and RobotMotion.flipAngle(M, math.huge) == 0)
	end)

	test("robot motion: the Null Field dome swells open over 0.3 s", function()
		assert(RobotMotion.fieldOpen(M, 0) == 0 and RobotMotion.fieldOpen(M, 0.3) == 1 and RobotMotion.fieldOpen(M, 5) == 1)
		assert(near(RobotMotion.fieldOpen(M, 0.15), 1 - 0.5 ^ 3))
	end)

	-- Driving (D102) -------------------------------------------------------------

	test("robot motion: a wheel turns exactly as far as its robot drives", function()
		local r = 1.1
		assert(near(RobotMotion.wheelTurn(2 * math.pi * r, r) % (2 * math.pi), 0), "one circumference is one turn")
		assert(RobotMotion.wheelTurn(1, r) < 0, "the front is -Z, so rolling forward is a negative turn about X")
		assert(near(RobotMotion.wheelTurn(-1, r), -RobotMotion.wheelTurn(1, r)), "and backing up undoes it")
	end)

	test("robot motion: track cleats slide forward with the drive and repeat every gap", function()
		local gap = 0.8
		assert(near(RobotMotion.cleatSlide(0, gap), 0))
		assert(near(RobotMotion.cleatSlide(0.3, gap), -0.3), "forward is -Z")
		assert(near(RobotMotion.cleatSlide(gap, gap), 0), "a whole gap looks the same as none")
		for i = -200, 200 do
			assert(math.abs(RobotMotion.cleatSlide(i * 0.037, gap)) <= gap / 2 + 1e-9, "never slides more than half a gap, so no cleat leaves the track")
		end
	end)

	test("robot motion: treads never seem to run backwards, even on a slow screen", function()
		assert(RobotMotion.readable(0.1, 1) == 0.1, "slow rolling is shown as it is")
		assert(RobotMotion.readable(0.9, 1) < 0.5 and RobotMotion.readable(-0.9, 1) > -0.5, "fast rolling stays under half a pattern per frame")
	end)

	test("robot motion: front wheels point the way the robot moves, forward or backing up", function()
		local most = math.rad(M.steerDegrees)
		assert(RobotMotion.steer(M, 0, 0) == 0 and RobotMotion.steer(M, 20, 0) == 0)
		assert(RobotMotion.steer(M, 20, 3) < 0, "drifting right turns them right (negative yaw)")
		assert(RobotMotion.steer(M, 20, -3) > 0)
		assert(RobotMotion.steer(M, -20, 3) > 0, "backing up to the right points them the other way")
		assert(near(RobotMotion.steer(M, 0, 20), -most) and near(RobotMotion.steer(M, 0, -20), most), "and they stop at full lock")
	end)

	test("robot motion: pulling away lifts the nose, braking dips it, a turn rolls the body outward", function()
		local s = { pitch = 3, roll = 4 }
		local pitch, roll = RobotMotion.lean(M, s, 10, 0)
		assert(pitch > 0 and roll == 0)
		assert(RobotMotion.lean(M, s, -10, 0) < 0)
		local _, left = RobotMotion.lean(M, s, 0, -10) -- gaining speed to the left: a left turn
		assert(left < 0, "the right side drops")
		local most = RobotMotion.lean(M, s, 1000, 0)
		assert(near(most, math.rad(3)), "a dash or a knockback never leans it past its limit")
	end)

	test("robot motion: a spring settles on its target at any frame rate", function()
		for _, s in Config.Presentation.suspension do
			for _, fps in { 10, 30, 60, 144 } do
				local x, v, peak = 0, 0, 0
				for _ = 1, fps * 6 do
					x, v = RobotMotion.spring(x, v, 1, s.hz, s.damping, 1 / fps)
					assert(x == x and math.abs(x) < 2.2, "it never blows up")
					peak = math.max(peak, x)
				end
				assert(math.abs(x - 1) < 0.01 and math.abs(v) < 0.1, `settles at {fps} fps`)
				assert(peak > 1.005, "and overshoots first: it is a suspension, not a slider")
			end
		end
		local x = RobotMotion.spring(0, 0, 1, 3, 0.4, 5)
		assert(x == x and math.abs(x) < 3, "a five-second hitch doesn't throw it")
	end)

	test("robot motion: easing covers the same ground at any frame rate", function()
		local function after(fps: number): number
			local x = 0
			for _ = 1, fps do
				x = RobotMotion.ease(x, 10, 4, 1 / fps)
			end
			return x
		end
		assert(math.abs(after(20) - after(120)) < 1e-6)
		assert(after(60) > 9.8 and after(60) < 10)
	end)

	test("robot motion: a bot glides through the server's updates at a steady speed", function()
		-- A bot driving at 22 studs/s, seen through 20 updates a second on a 60 fps screen.
		local g = RobotMotion.newGlide()
		local shown, slowest, fastest = nil, math.huge, 0
		for frame = 0, 240 do
			local server = math.floor(frame / 3) * 22 / 20
			local share, fresh = RobotMotion.glide(M, g, server, 1 / 60)
			if fresh then
				g.from, g.to = shown or server, server
			end
			local x = g.from + (g.to - g.from) * share
			if shown and frame > 30 then
				local step = x - shown
				slowest, fastest = math.min(slowest, step), math.max(fastest, step)
			end
			shown = x
		end
		assert(near(slowest, 22 / 60) and near(fastest, 22 / 60), `every frame moves it the same: {slowest} to {fastest}`)
	end)

	test("robot motion: after a pause a bot sets off at once, not in slow motion", function()
		local g = RobotMotion.newGlide()
		RobotMotion.glide(M, g, 0, 1 / 60)
		for _ = 1, 300 do -- stands still for five seconds
			RobotMotion.glide(M, g, 0, 1 / 60)
		end
		RobotMotion.glide(M, g, 1.1, 1 / 60)
		local share = 0
		for _ = 1, 8 do
			share = RobotMotion.glide(M, g, 1.1, 1 / 60)
		end
		assert(share == 1, "it reaches the first new position within the longest glide")
	end)

	test("robot motion: lamps blink on for the first half of each cycle", function()
		assert(RobotMotion.blinkOn(0.2, 1) and not RobotMotion.blinkOn(0.7, 1))
		assert(RobotMotion.blinkOn(1.3, 2) == false and RobotMotion.blinkOn(1.0, 2))
	end)
end
