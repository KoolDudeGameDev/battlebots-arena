--!strict
-- A robot's look as one small record (D101): everything its body is built from. The server
-- writes it on the robot as the Look attribute (JSON), and each client builds the body from
-- it (client RobotBuilder). A card pick then sends about 200 bytes instead of 150 parts and
-- welds, and the server moves one part per bot instead of a hundred. Pure.

local Look = {}

-- `color` is { r, g, b }, 0-255. The level only shows in bands of 20 (stripes, light bar...).
function Look.of(build: any, chassisId: string, scale: number, level: number, color: { number }): any
	return {
		robot = chassisId,
		scale = scale,
		band = math.floor(level / 20) * 20,
		color = color,
		stacks = build.stacks,
		mounts = build.mounts,
		small = build.small == true,
		boss = build.boss,
		skill = build.skill,
	}
end

-- The build a body is dressed from, out of a look that made the trip. `chassis` is the
-- robot's row in Chassis.
function Look.build(look: any, chassis: any): any
	return {
		stacks = look.stacks,
		mounts = look.mounts,
		small = look.small == true,
		boss = look.boss,
		skill = look.skill,
		chassis = chassis,
		tags = chassis.tags,
	}
end

return Look
