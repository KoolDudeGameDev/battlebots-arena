-- The sun has to reach the fight (D106): at 17:48 behind 30-stud walls it never did, and
-- every robot was lit flat. Roblox puts the sun at sin/-cos of the clock, tilted by 23.5
-- degrees minus the latitude; it sets at 18:00.
local Config = require("../src/shared/Config")
local MapLayouts = require("../src/shared/MapLayouts")
local MapQuery = require("../src/shared/MapQuery")

local LATITUDE = 41.733 -- Lighting's default
local ROBOT = 4 -- studs: the height of a small robot

local function sun(clock: number): (number, number, number)
	local a, tilt = 2 * math.pi * clock / 24, math.rad(23.5 - LATITUDE)
	return math.sin(a) * math.cos(tilt), -math.cos(a) * math.cos(tilt), math.sin(tilt)
end

-- Does the sun reach (x, z) at robot height? Steps toward it until above everything.
local function lit(map, x: number, z: number, sx: number, sy: number, sz: number): boolean
	local flat = math.sqrt(sx * sx + sz * sz)
	for step = 1, 400 do
		local d = step * 1.5
		local px, pz, h = x + sx / flat * d, z + sz / flat * d, ROBOT + sy / flat * d
		if h > 31 then
			return true
		elseif math.max(math.abs(px), math.abs(pz)) >= map.half then
			return h > map.wallHeight
		end
		for _, b in map.boxes do
			if b.h > h and MapQuery.touchesBox(b, px, pz, 0) then
				return false
			end
		end
		for _, c in map.circles do
			if c.h > h and (px - c.x) ^ 2 + (pz - c.z) ^ 2 < c.r ^ 2 then
				return false
			end
		end
	end
	return false
end

return function(test)
	test("the sun reaches most of every map's floor", function()
		for name, map in MapLayouts do
			local sx, sy, sz = sun(Config.Maps.lighting[name].clock)
			local sunny, all = 0, 0
			for i = 0, 440 do
				local x, z = (i % 21 / 10 - 1) * (map.inner - 6), (math.floor(i / 21) / 10 - 1) * (map.inner - 6)
				if not MapQuery.inCover(map, x, z, 3) then
					all += 1
					sunny += if lit(map, x, z, sx, sy, sz) then 1 else 0
				end
			end
			assert(sunny / all > 0.7, `{name}: only {math.floor(sunny / all * 100)}% of the floor gets sun at {Config.Maps.lighting[name].clock}`)
		end
	end)
end
