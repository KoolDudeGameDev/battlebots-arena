--!strict
-- The timing curves behind robot animation (D94): how fast a saw spins up, how the
-- Scorcher heats and cools, the hammer's smash, the Flipper's kick, the Null Field
-- dome opening, lamp blinks; and how a robot drives (D102): rolling wheels and tracks,
-- steering, suspension, and gliding between the server's updates. Pure:
-- Config.Presentation.motion is passed in, so Lune pins every curve. Robots.luau and
-- RobotDrive.luau apply them to parts.

local RobotMotion = {}

-- Saw spin rate one frame on: eases toward the attack or idle speed, never snaps.
function RobotMotion.sawRate(m: any, rate: number, attacking: boolean, dt: number): number
	local target = if attacking then m.sawAttackSpin else m.sawIdleSpin
	return rate + (target - rate) * math.min(1, dt * m.sawEase)
end

-- The saw loop's volume and pitch at a spin rate.
function RobotMotion.sawSound(m: any, rate: number): (number, number)
	local f = rate / m.sawAttackSpin
	return 0.08 + 0.32 * f, 0.7 + 0.4 * f
end

-- Scorcher heat (0-1) one frame on: rises while firing, cools after.
function RobotMotion.heat(m: any, heat: number, attacking: boolean, dt: number): number
	return math.clamp(heat + dt * (if attacking then m.heatUp else -m.heatDown), 0, 1)
end

function RobotMotion.smashRest(m: any): number
	return math.rad(m.smashRestDegrees)
end

-- Sledgehammer pitch t seconds into a smash (D80): lifts a little further back,
-- slams onto the ground by the server's windup, holds, then rises back to rest.
function RobotMotion.smashAngle(m: any, t: number): number
	local rest, lift = math.rad(m.smashRestDegrees), math.rad(m.smashLiftDegrees)
	if t < m.smashLiftTime then
		return rest + (lift - rest) * math.sin(t / m.smashLiftTime * math.pi / 2)
	elseif t < m.smashSlamTime then
		return lift * (1 - ((t - m.smashLiftTime) / (m.smashSlamTime - m.smashLiftTime)) ^ 2)
	elseif t < m.smashHoldTime then
		return 0
	elseif t < m.smashRestTime then
		return rest * ((t - m.smashHoldTime) / (m.smashRestTime - m.smashHoldTime))
	end
	return rest
end

-- Flipper plate pitch t seconds after a flip: kicks up, then settles.
function RobotMotion.flipAngle(m: any, t: number): number
	local up = if t < m.flipUpTime then t / m.flipUpTime
		elseif t < m.flipDownTime then 1 - (t - m.flipUpTime) / (m.flipDownTime - m.flipUpTime)
		else 0
	return math.rad(m.flipDegrees) * up
end

-- How far the Null Field dome has opened (0-1), t seconds after it appears.
function RobotMotion.fieldOpen(m: any, t: number): number
	return 1 - (1 - math.min(1, t / m.fieldOpenTime)) ^ 3
end

-- Whether a lamp blinking at hz is lit at time t.
function RobotMotion.blinkOn(t: number, hz: number): boolean
	return (t * hz) % 1 < 0.5
end

-- Driving (D102). A robot's front is -Z; left turns are positive.

-- Closes the same share of the gap per second at any frame rate.
function RobotMotion.ease(from: number, to: number, perSecond: number, dt: number): number
	return from + (to - from) * (1 - math.exp(-perSecond * dt))
end

-- A spring one frame on: where it is and how fast it moves. It swings `hz` times a second
-- and settles sooner with more damping (1 = no swing at all).
function RobotMotion.spring(x: number, speed: number, target: number, hz: number, damping: number, dt: number): (number, number)
	local w = hz * 2 * math.pi
	local steps = math.ceil(dt * 120) -- small steps keep it stable when the frame rate drops
	local h = dt / steps
	for _ = 1, steps do
		speed += (w * w * (target - x) - 2 * damping * w * speed) * h
		x += speed * h
	end
	return x, speed
end

-- How far a wheel turns about its axle (X) while its robot rolls `distance` forward.
function RobotMotion.wheelTurn(distance: number, radius: number): number
	return -distance / radius
end

-- Where a track's top run sits (studs along Z) after rolling `distance`. The cleats
-- repeat every `gap`, so it never has to slide more than half a gap.
function RobotMotion.cleatSlide(distance: number, gap: number): number
	return -((distance + gap / 2) % gap - gap / 2)
end

-- A step small enough to read: a pattern that repeats every `period` seems to run
-- backwards once it moves half of that per frame.
function RobotMotion.readable(step: number, period: number): number
	return math.clamp(step, -0.4 * period, 0.4 * period)
end

-- Front wheel angle for a robot moving at these speeds along and across its hull.
function RobotMotion.steer(m: any, forward: number, side: number): number
	if math.abs(forward) + math.abs(side) < m.steerFrom then
		return 0
	end
	local angle = math.atan2(side, math.abs(forward)) * (if forward < 0 then 1 else -1)
	local most = math.rad(m.steerDegrees)
	return math.clamp(angle, -most, most)
end

-- How far the body wants to lean (pitch, roll in radians) for the speed it has just
-- gained along and across the hull; `limits` is that robot's Config suspension row.
function RobotMotion.lean(m: any, limits: any, forward: number, side: number): (number, number)
	return math.rad(limits.pitch) * math.clamp(forward / m.leanFull, -1, 1), math.rad(limits.roll) * math.clamp(side / m.leanFull, -1, 1)
end

-- Gliding: the server moves bots and bosses about 20 times a second, so each new position
-- is reached over the time the last one took to arrive. `key` is the newest position. The
-- result is how far along (0-1) to draw it, and whether the position is new: then the
-- caller starts the next stretch (from, to) where the robot is drawn now.
function RobotMotion.newGlide(): any
	return { key = nil, from = nil, to = nil, t = 0, span = 0.05 }
end

function RobotMotion.glide(m: any, g: any, key: any, dt: number): (number, boolean)
	local fresh = g.key ~= key
	if fresh then
		if g.key ~= nil and g.t <= m.glideMax then -- a longer gap is a pause, not the server's pace
			g.span += (g.t - g.span) * 0.25
		end
		g.key, g.t = key, 0
	end
	g.t += dt
	return math.min(1, g.t / math.max(g.span, 1e-3)), fresh
end

return RobotMotion
