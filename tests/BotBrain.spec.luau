-- Bot brain (D96): who a bot fights, how it picks cards, how it steers and moves.
local Config = require("../src/shared/Config")
local BotBrain = require("../src/shared/BotBrain")

local function always(): boolean
	return true
end

local function me(o: { [string]: any }?): any
	local m = {
		id = 100,
		x = 0,
		z = 0,
		r = 2,
		hp = 100,
		maxHp = 100,
		level = 0,
		range = 40, -- sight 52
		melee = false,
		skill = 0.5,
		skillReady = false,
		targetId = nil,
		targetSince = 0,
		lastHitById = nil,
		wanderX = 0,
		wanderZ = 0,
	}
	for k, v in o or {} do
		m[k] = v
	end
	return m
end

local function robot(id: number, x: number, z: number, o: { [string]: any }?): any
	local s = { id = id, x = x, z = z, r = 2, level = 0, human = false, ally = false }
	for k, v in o or {} do
		s[k] = v
	end
	return s
end

return function(test)
	test("target: the nearest enemy it can see clearly", function()
		local seen = { robot(1, 30, 0), robot(2, 20, 0) }
		local clear = function(_, _, x2: number, _): boolean
			return x2 ~= 20 -- cover hides robot 2
		end
		assert(BotBrain.chooseTarget(Config, me(), seen, {}, 10, clear) == 1)
	end)

	test("target: allies are never targets", function()
		assert(BotBrain.chooseTarget(Config, me(), { robot(1, 10, 0, { ally = true }), robot(2, 40, 0) }, {}, 10, always) == 2)
		assert(BotBrain.chooseTarget(Config, me(), { robot(1, 10, 0, { ally = true }) }, {}, 10, always) == nil)
	end)

	test("target: out of sight is ignored", function()
		assert(BotBrain.chooseTarget(Config, me(), { robot(1, 60, 0) }, {}, 10, always) == nil)
	end)

	test("target: two bots on one human is the limit", function()
		local h = robot(7, 20, 0, { human = true })
		assert(BotBrain.chooseTarget(Config, me(), { h }, { [7] = 2 }, 10, always) == nil)
		assert(BotBrain.chooseTarget(Config, me({ targetId = 7, targetSince = 9 }), { h }, { [7] = 2 }, 10, always) == 7, "keeps a target it already has")
	end)

	test("target: no picking on new players", function()
		local m = me({ level = 15 })
		assert(BotBrain.chooseTarget(Config, m, { robot(7, 20, 0, { human = true, level = 4 }) }, {}, 10, always) == nil)
		assert(BotBrain.chooseTarget(Config, m, { robot(7, 20, 0, { human = true, level = 5 }) }, {}, 10, always) == 7)
		local hit = me({ level = 15, lastHitById = 7 })
		assert(BotBrain.chooseTarget(Config, hit, { robot(7, 20, 0, { human = true, level = 4 }) }, {}, 10, always) == 7, "fights back")
	end)

	test("target: keeps its target for targetHold", function()
		local seen = { robot(1, 40, 0), robot(2, 10, 0) }
		assert(BotBrain.chooseTarget(Config, me({ targetId = 1, targetSince = 9 }), seen, {}, 10, always) == 1)
		assert(BotBrain.chooseTarget(Config, me({ targetId = 1, targetSince = 7 }), seen, {}, 10, always) == 2)
	end)

	test("pickCard prefers cards the build already has", function()
		local cards = { { id = "a" }, { id = "b" }, { id = "c" } } -- weights 1, 3, 1
		local stacks = { b = 1 }
		assert(BotBrain.pickCard(Config, cards, stacks, 0.1) == 1)
		assert(BotBrain.pickCard(Config, cards, stacks, 0.3) == 2)
		assert(BotBrain.pickCard(Config, cards, stacks, 0.79) == 2)
		assert(BotBrain.pickCard(Config, cards, stacks, 0.81) == 3)
		for _, roll in { 0, 0.5, 0.999 } do
			assert(BotBrain.pickCard(Config, { { id = "x" } }, {}, roll) == 1)
		end
	end)
end
