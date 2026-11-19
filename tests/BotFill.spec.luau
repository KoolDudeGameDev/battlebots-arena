-- Bot fill (D96): how many bots a server wants, when one joins, and which one leaves.
local Config = require("../src/shared/Config")
local BotFill = require("../src/shared/BotFill")

local T = Config.Bots.target

return function(test)
	test("wanted fills to the target", function()
		assert(BotFill.wanted(8, 0) == 0, "an empty server gets no bots")
		assert(BotFill.wanted(8, 1) == 7)
		assert(BotFill.wanted(8, 2) == 6)
		assert(BotFill.wanted(8, 4) == 4)
		assert(BotFill.wanted(8, 8) == 0)
		assert(BotFill.wanted(8, 12) == 0)
		assert(BotFill.wanted(20, 1) == 19)
	end)

	test("first human: one bot every joinEvery", function()
		local s, act = BotFill.decide(Config, BotFill.new(), 0, 1, 0, 0, T, false)
		assert(act == "add", "first bot at once: " .. tostring(act))
		local s2, act2 = BotFill.decide(Config, s, 1, 1, 1, 0, T, false)
		assert(act2 == nil, "waits joinEvery: " .. tostring(act2))
		local _, act3 = BotFill.decide(Config, s2, Config.Bots.joinEvery, 1, 1, 0, T, false)
		assert(act3 == "add")
	end)

	test("over the target asks for a removal", function()
		local _, act = BotFill.decide(Config, BotFill.new(), 0, 4, 5, 0, T, false)
		assert(act == "remove")
		local _, act2 = BotFill.decide(Config, BotFill.new(), 0, 4, 4, 0, T, false)
		assert(act2 == nil)
	end)

	test("human leaves: wait refillDelay", function()
		local s = BotFill.decide(Config, BotFill.new(), 0, 2, 6, 0, T, false)
		local act
		s, act = BotFill.decide(Config, s, 10, 1, 6, 0, T, false)
		assert(act == nil, "no bot right after a leave")
		s, act = BotFill.decide(Config, s, 10 + Config.Bots.refillDelay - 1, 1, 6, 0, T, false)
		assert(act == nil)
		_, act = BotFill.decide(Config, s, 10 + Config.Bots.refillDelay, 1, 6, 0, T, false)
		assert(act == "add")
	end)

	test("human leaves while a bot is leaving", function()
		-- 3 humans, 5 bots: one is leaving, so 4 count as staying.
		local s = BotFill.decide(Config, BotFill.new(), 0, 3, 5, 0, T, false)
		local act
		s, act = BotFill.decide(Config, s, 10, 2, 5, 0, T, false)
		assert(act == nil)
		s, act = BotFill.decide(Config, s, 24, 2, 5, 0, T, false)
		assert(act == nil)
		_, act = BotFill.decide(Config, s, 25, 2, 5, 0, T, false)
		assert(act == "add")
	end)

	test("short a bot while one is leaving: keep it instead of adding one", function()
		-- 2 humans then 3 (one bot marked leaving), then back to 2 before it has gone.
		local s = BotFill.decide(Config, BotFill.new(), 0, 3, 5, 1, T, false)
		local act
		s, act = BotFill.decide(Config, s, 10, 2, 5, 1, T, false)
		assert(act == "unmark", "keeps the leaving bot at once: " .. tostring(act))
		_, act = BotFill.decide(Config, s, 10, 2, 5, 0, T, false)
		assert(act == nil, "with nobody leaving it still waits refillDelay")
	end)

	test("frozen does nothing", function()
		for _, t in { 0, 5, 100 } do
			local _, act = BotFill.decide(Config, BotFill.new(), t, 1, 0, 0, T, true)
			assert(act == nil)
		end
	end)

	test("pickLeaver: longest without a fight, then lowest level", function()
		local id = BotFill.pickLeaver({
			{ id = 1, calmSince = 50, level = 3 },
			{ id = 2, calmSince = 10, level = 9 },
			{ id = 3, calmSince = 10, level = 2 },
		})
		assert(id == 3, "got " .. tostring(id))
		assert(BotFill.pickLeaver({}) == nil)
	end)
end
