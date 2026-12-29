return function(t)
	local EasyPath = require(game.ReplicatedStorage.Packages.EasyPath)
	local Config = require(game.ReplicatedStorage.Packages.EasyPath.Config)
	local Defaults = require(game.ReplicatedStorage.Packages.EasyPath.Shared.Defaults)
	local expect = t.expect

	t.test("defaults are valid", function()
		expect.equal(#EasyPath.CheckConfig(Defaults()), 0)
	end)
	t.test("accepts the documented example", function()
		local problems = EasyPath.CheckConfig({
			AgentRadius = 2,
			AgentHeight = 5,
			WaypointSpacing = math.huge,
			Costs = { Water = math.huge, Mud = 5 },
		})
		expect.equal(#problems, 0)
	end)
	t.test("rejects bad values", function()
		for name, value in
			{
				AgentRadius = -1,
				AgentHeight = 0 / 0,
				AgentCanJump = 1,
				WaypointSpacing = 0,
				StuckTime = math.huge,
				MaxRecoveryAttempts = 1.5,
				Costs = { Water = -1 },
				AgentRadus = 2,
			} :: any
		do
			expect.equal(#EasyPath.CheckConfig({ [name] = value }), 1)
		end
		expect.equal(#EasyPath.CheckConfig("nope"), 1)
	end)
	t.test("resolving does not share tables", function()
		local costs = { Water = 5 }
		local resolved = Config.Resolve({ Costs = costs })
		costs.Water = 9
		expect.equal(resolved.Costs.Water, 5)
		Config.Resolve().Costs.Mud = 1
		expect.equal(Config.Resolve().Costs.Mud, nil)
	end)
	t.test("an invalid change leaves the config alone", function()
		local resolved = Config.Resolve()
		expect.throws(function()
			Config.Apply(resolved, { AgentRadius = 3, AgentHeight = -1 })
		end, "AgentHeight")
		expect.equal(resolved.AgentRadius, 2)
	end)
	t.test("reports which changes affect paths", function()
		expect.equal(Config.Apply(Config.Resolve(), { StuckTime = 2 }), false)
		expect.equal(Config.Apply(Config.Resolve(), { AgentRadius = 3 }), true)
	end)
end
