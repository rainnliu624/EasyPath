-- Real NPCs carrying out every command.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Arena = require(script.Parent.Parent.Arena)

return function(t)
	local EasyPath = require(ReplicatedStorage.Packages.EasyPath)
	local expect = t.expect
	local part = Arena.part
	local newArena = Arena.newArena
	local record = Arena.record
	local waitFor = Arena.waitFor
	local waitReached = Arena.waitReached
	local flatDistance = Arena.flatDistance
	local rootOf = Arena.rootOf

	for _, rig in { Enum.HumanoidRigType.R15, Enum.HumanoidRigType.R6 } do
		t.parallel(`MoveTo walks around a wall ({rig.Name})`, function()
			local arena = newArena(rig)
			part(arena, Vector3.new(2, 12, 45), Vector3.new(0, 6, -7.5))
			local agent = EasyPath.new(arena.Npc)
			local log = record(agent)
			local goal = arena.at(30, 0)
			agent:MoveTo(goal)
			waitFor("a path", 5, function()
				return agent:GetState() == "Navigating"
			end)
			expect.truthy(#agent:GetPath() > 2, "has waypoints")
			expect.equal(rootOf(arena.Npc):GetNetworkOwner(), nil)
			waitReached(log, 1)
			expect.truthy(flatDistance(rootOf(arena.Npc).Position, goal) <= 2.5, "at the goal")
			expect.equal(agent:GetState(), "Idle")
			expect.equal(#agent:GetPath(), 0)
			task.wait(0.5)
			expect.equal(#log.Reached, 1)
			expect.equal(#log.Failed, 0)
			expect.truthy(not table.find(log.States, "Stuck"), "never stuck")
		end)
	end

	t.parallel("MoveTo where the agent already stands", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(rootOf(arena.Npc).Position)
		waitReached(log, 1, 1)
	end)

	t.parallel("an unreachable goal fails with NoPath", function()
		local arena = newArena()
		part(arena, Vector3.new(10, 4, 10), Vector3.new(80, -2, 0))
		local agent = EasyPath.new(arena.Npc, { MaxRecoveryAttempts = 1 })
		local log = record(agent)
		agent:MoveTo(arena.at(80, 0))
		waitFor("failure", 8, function()
			return #log.Failed > 0
		end)
		expect.equal(log.Failed[1], "NoPath")
		expect.equal(agent:GetState(), "Failed")
		-- A failed agent can be used again.
		agent:MoveTo(arena.at(-20, 0))
		waitFor("reuse", 8, function()
			return #log.Reached == 1
		end)
	end)

	t.parallel("a goal beyond the engine limit fails with its message", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(arena.at(5000, 0))
		waitFor("failure", 5, function()
			return #log.Failed > 0
		end)
		expect.equal(log.Failed[1], "ComputeError")
		expect.truthy(string.find(log.Message, "too long"), log.Message)
	end)

	t.parallel("a blocked path is replaced", function()
		local arena = newArena()
		-- A wall with two gaps; the nearer one closes on the way.
		part(arena, Vector3.new(2, 12, 24), Vector3.new(0, 6, -18))
		part(arena, Vector3.new(2, 12, 18), Vector3.new(0, 6, 11))
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(arena.at(30, 0))
		waitFor("a path", 5, function()
			return agent:GetState() == "Navigating"
		end)
		task.wait(0.5)
		arena.Npc.Humanoid.WalkSpeed = 8
		part(arena, Vector3.new(2, 12, 10), Vector3.new(0, 6, -2))
		waitReached(log, 1, 20)
		expect.truthy(#log.Blocked >= 1, "Blocked fired")
		expect.equal(table.find(log.States, "Stuck"), nil)
	end)

	t.parallel("a sealed route fails instead of retrying forever", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc, { MaxRecoveryAttempts = 2 })
		local log = record(agent)
		agent:MoveTo(arena.at(30, 0))
		waitFor("a path", 5, function()
			return agent:GetState() == "Navigating"
		end)
		part(arena, Vector3.new(2, 30, 60), Vector3.new(0, 15, 0))
		waitFor("failure", 12, function()
			return #log.Failed > 0
		end)
		expect.equal(log.Failed[1], "NoPath")
	end)

	t.parallel("an invisible obstacle ends in Stuck", function()
		local arena = newArena()
		-- The engine is told to path through this wall, but it is solid.
		local wall = part(arena, Vector3.new(2, 30, 60), Vector3.new(0, 15, 0))
		local modifier = Instance.new("PathfindingModifier")
		modifier.PassThrough = true
		modifier.Parent = wall
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(arena.at(30, 0))
		waitFor("failure", 28, function()
			return #log.Failed > 0
		end)
		expect.equal(log.Failed[1], "Stuck")
		local recoveries = 0
		for _, state in log.States do
			recoveries += if state == "Stuck" then 1 else 0
		end
		expect.equal(recoveries, 3)
	end)

	t.parallel("StuckRecovery = false fails at once", function()
		local arena = newArena()
		local wall = part(arena, Vector3.new(2, 30, 60), Vector3.new(-20, 15, 0))
		local modifier = Instance.new("PathfindingModifier")
		modifier.PassThrough = true
		modifier.Parent = wall
		local agent = EasyPath.new(arena.Npc, { StuckRecovery = false })
		local log = record(agent)
		agent:MoveTo(arena.at(30, 0))
		waitFor("failure", 10, function()
			return #log.Failed > 0
		end)
		expect.equal(log.Failed[1], "Stuck")
		expect.equal(table.find(log.States, "Stuck"), nil)
	end)

	t.parallel("Follow tracks a moving target and notices its loss", function()
		local arena = newArena()
		local target = part(arena, Vector3.new(2, 2, 2), Vector3.new(-20, 3, 0), { CanCollide = false })
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:Follow(target)
		local startedAt = os.clock()
		-- Walk away at 12 studs a second, a little slower than the NPC.
		while os.clock() - startedAt < 4 do
			target.Position = arena.at(-20 + 12 * (os.clock() - startedAt), 0, 3)
			task.wait()
		end
		local resting = target.Position
		waitFor("catching up", 6, function()
			return agent:GetState() == "Waiting"
				and flatDistance(rootOf(arena.Npc).Position, resting)
					<= agent:GetConfig().FollowDistance + 1
		end)
		expect.truthy(#log.Reached >= 1, "Reached fired")
		expect.equal(#log.Failed, 0)
		-- Resting must not fire over and over.
		local count = #log.Reached
		task.wait(1)
		expect.equal(#log.Reached, count)
		target.Position = arena.at(0, 15, 3)
		waitFor("moving again", 3, function()
			return agent:GetState() == "Following"
		end)
		target:Destroy()
		waitFor("loss", 2, function()
			return #log.Failed > 0
		end)
		expect.equal(log.Failed[1], "TargetLost")
	end)

	t.parallel("a chase at speed does not stop and start", function()
		local arena = newArena()
		local target = part(arena, Vector3.new(2, 2, 2), Vector3.new(-30, 3, 0), { CanCollide = false })
		local agent = EasyPath.new(arena.Npc)
		agent:Follow(target)
		-- The first path can be slow while the server is still loading.
		waitFor("the chase to begin", 8, function()
			return agent:GetState() == "Following"
		end)
		local startedAt, slow, samples = os.clock(), 0, 0
		while os.clock() - startedAt < 4.5 do
			local elapsed = os.clock() - startedAt
			target.Position = arena.at(-30 + 16 * elapsed, 0, 3)
			if elapsed > 1.5 then
				samples += 1
				local velocity = rootOf(arena.Npc).AssemblyLinearVelocity * Vector3.new(1, 0, 1)
				slow += if velocity.Magnitude < 8 then 1 else 0
			end
			RunService.Heartbeat:Wait()
		end
		expect.truthy(slow / samples < 0.1, `slow for {math.round(slow / samples * 100)}% of the chase`)
	end)

	local function indexes(log)
		local list = {}
		for _, entry in log.Reached do
			table.insert(list, entry.Index)
		end
		return table.concat(list, ",")
	end

	t.parallel("Patrol loops in order", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		local marker = part(arena, Vector3.one, Vector3.new(-25, 0.5, 15), { CanCollide = false })
		agent:Patrol({ arena.at(-25, 0), marker, { Position = arena.at(-40, 15), Wait = 0.8 } })
		waitReached(log, 4, 20)
		expect.equal(string.sub(indexes(log), 1, 7), "1,2,3,1")
		expect.truthy(log.Reached[4].At - log.Reached[3].At > 0.8, "waited at point 3")
		agent:Stop()
	end)

	t.parallel("Patrol PingPong without a loop ends", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:Patrol(
			{ arena.at(-30, 0), arena.at(-20, 0), arena.at(-20, 10) },
			{ Loop = false, Order = "PingPong" }
		)
		waitReached(log, 5, 20)
		task.wait(0.5)
		expect.equal(indexes(log), "1,2,3,2,1")
		expect.equal(agent:GetState(), "Idle")
	end)

	t.parallel("Patrol skips a point it cannot reach", function()
		local arena = newArena()
		part(arena, Vector3.new(10, 4, 10), Vector3.new(80, -2, 0))
		local agent = EasyPath.new(arena.Npc, { MaxRecoveryAttempts = 0 })
		local log = record(agent)
		agent:Patrol({ arena.at(-30, 0), arena.at(80, 0), arena.at(-30, 10) }, { Loop = false })
		waitReached(log, 2, 15)
		expect.equal(indexes(log), "1,3")
	end)

	t.parallel("Patrol on overlapping points does not fire every frame", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:Patrol({ arena.at(-40, 0, 3), arena.at(-40.5, 0, 3) })
		task.wait(1.5)
		expect.truthy(#log.Reached >= 2 and #log.Reached <= 8, `{#log.Reached} events`)
	end)

	t.parallel("Wander stays inside its area", function()
		local arena = newArena()
		local area = part(arena, Vector3.new(30, 1, 30), Vector3.new(-25, 0.5, 0), { CanCollide = false })
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:Wander(area, { MinWait = 0, MaxWait = 0.1 })
		waitReached(log, 4, 25)
		for _, entry in log.Reached do
			local offset = entry.Position - area.Position
			expect.truthy(math.abs(offset.X) <= 17.5 and math.abs(offset.Z) <= 17.5, `inside: {offset}`)
		end
		agent:Wander({ Center = arena.at(20, 0), Radius = 8 }, { MinWait = 0, MaxWait = 0.1 })
		local before = #log.Reached
		waitReached(log, before + 1, 12)
		expect.truthy(
			flatDistance(log.Reached[before + 1].Position, arena.at(20, 0)) <= 10.5,
			"inside the circle"
		)
	end)

	t.parallel("a new command replaces the old one", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(arena.at(-20, 20))
		agent:MoveTo(arena.at(40, 0)) -- before the first path is ready
		task.wait(0.7)
		agent:MoveTo(arena.at(-25, -15)) -- while walking
		waitReached(log, 1)
		task.wait(1)
		expect.equal(#log.Reached, 1)
		expect.truthy(flatDistance(log.Reached[1].Position, arena.at(-25, -15)) <= 2.5, "at the last goal")
	end)

	t.parallel("commands from an event handler work", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent.Reached:Once(function()
			agent:MoveTo(arena.at(-20, 10))
		end)
		agent:MoveTo(arena.at(-30, 0))
		waitReached(log, 2)
	end)

	t.parallel("Pause, Resume and Stop", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(arena.at(0, 0))
		waitFor("a path", 5, function()
			return agent:GetState() == "Navigating"
		end)
		task.wait(0.4)
		agent:Pause()
		expect.equal(agent:GetState(), "Paused")
		task.wait(0.4)
		local position = rootOf(arena.Npc).Position
		-- Longer than StuckTime: a paused agent must not count as stuck.
		task.wait(2)
		expect.truthy(flatDistance(rootOf(arena.Npc).Position, position) < 0.5, "stands still while paused")
		agent:Resume()
		waitReached(log, 1)
		expect.equal(table.find(log.States, "Stuck"), nil)

		agent:MoveTo(arena.at(40, 0))
		task.wait(0.6)
		agent:Stop()
		expect.equal(agent:GetState(), "Idle")
		task.wait(0.4)
		position = rootOf(arena.Npc).Position
		task.wait(0.6)
		expect.truthy(flatDistance(rootOf(arena.Npc).Position, position) < 0.5, "stands still once stopped")
		expect.equal(#log.Reached, 1)
		agent:Return()
		waitReached(log, 2)
		expect.truthy(flatDistance(log.Reached[2].Position, arena.at(-40, 0)) <= 2.5, "returned home")
	end)
end
