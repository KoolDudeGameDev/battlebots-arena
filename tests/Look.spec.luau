-- A robot's look (D101): the record the server sends and clients build the body from.
local serde = require("@lune/serde")
local Look = require("../src/shared/Look")
local Chassis = require("../src/shared/Chassis")

-- What a client gets back after the JSON trip.
local function sent(look: any): any
	return serde.decode("json", serde.encode("json", look))
end

return function(test)
	test("look: everything a body is built from survives the trip to the client", function()
		local build = { stacks = { stat_barrels = 2, wpn_gatling = 3 }, mounts = { "wpn_gatling" }, small = false, skill = "skl_flipper", chassis = Chassis.byId.rookie, tags = {} }
		local look = sent(Look.of(build, "rookie", 1.4, 47, { 54, 76, 108 }))
		assert(look.robot == "rookie" and math.abs(look.scale - 1.4) < 1e-9)
		assert(look.color[1] == 54 and look.color[3] == 108)
		local back = Look.build(look, Chassis.byId.rookie)
		assert(back.stacks.stat_barrels == 2 and back.stacks.wpn_gatling == 3)
		assert(#back.mounts == 1 and back.mounts[1] == "wpn_gatling")
		assert(back.skill == "skl_flipper" and back.small == false and back.boss == nil)
		assert(back.chassis == Chassis.byId.rookie and back.tags == Chassis.byId.rookie.tags)
	end)

	test("look: a fresh robot with no cards works too", function()
		local look = sent(Look.of({ stacks = {}, mounts = {}, small = true }, "bomber", 0.7, 0, { 1, 2, 3 }))
		local back = Look.build(look, Chassis.byId.bomber)
		assert(next(back.stacks) == nil and #back.mounts == 0 and back.small == true)
	end)

	test("look: a level-up inside a 20-level band changes nothing, so no body is rebuilt for it", function()
		local build = { stacks = {}, mounts = {}, small = false }
		assert(Look.of(build, "rookie", 1, 20, {}).band == 20 and Look.of(build, "rookie", 1, 39, {}).band == 20)
		assert(Look.of(build, "rookie", 1, 40, {}).band == 40 and Look.of(build, "rookie", 1, 100, {}).band == 100)
	end)
end
