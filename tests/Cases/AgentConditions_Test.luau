-- Terrain, damage, cleanup, debugging and crowds.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Arena = require(script.Parent.Parent.Arena)

return function(t)
	local EasyPath = require(ReplicatedStorage.Packages.EasyPath)
	local expect = t.expect
	local part = Arena.part
	local newArena = Arena.newArena
	local record = Arena.record
	local waitFor = Arena.waitFor
	local waitReached = Arena.waitReached
	local rootOf = Arena.rootOf

	t.parallel("jumps onto a ledge", function()
		local arena = newArena()
		part(arena, Vector3.new(20, 5, 60), Vector3.new(-10, 2.5, 0))
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		agent:MoveTo(arena.at(-10, 0, 5))
		waitReached(log, 1, 15)
		expect.truthy(rootOf(arena.Npc).Position.Y > arena.Origin.Y + 6, "on the ledge")
		expect.equal(#log.Blocked, 0)
	end)

	t.parallel("climbs a truss", function()
		local arena = newArena()
		part(arena, Vector3.new(20, 16, 60), Vector3.new(-10, 8, 0))
		local truss = Instance.new("TrussPart")
		truss.Anchored = true
		-- The engine only links a truss whose top is level with the ledge.
		truss.Size = Vector3.new(2, 16, 2)
		truss.Position = arena.at(-21, 0, 8)
		truss.Parent = arena.Folder
		local agent = EasyPath.new(arena.Npc, { AgentCanClimb = true })
		local log = record(agent)
		agent:MoveTo(arena.at(-10, 0, 16))
		waitReached(log, 1, 25)
		expect.truthy(rootOf(arena.Npc).Position.Y > arena.Origin.Y + 16, "on top")
		expect.equal(#log.Blocked, 0)
	end)

	t.parallel("slow and stunned agents are not stuck", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		local humanoid = arena.Npc.Humanoid
		humanoid.WalkSpeed = 3
		agent:MoveTo(arena.at(-28, 0))
		task.wait(1)
		humanoid.WalkSpeed = 0
		task.wait(2.5)
		humanoid.WalkSpeed = 3
		waitReached(log, 1, 12)
		expect.equal(table.find(log.States, "Stuck"), nil)
	end)

	t.parallel("death, anchoring and removal are reported", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		rootOf(arena.Npc).Anchored = true
		agent:MoveTo(arena.at(0, 0))
		task.wait(0.2)
		expect.equal(log.Failed[1], "RootAnchored")
		rootOf(arena.Npc).Anchored = false
		agent:MoveTo(arena.at(0, 0))
		task.wait(0.5)
		arena.Npc.Humanoid.Health = 0
		task.wait(0.2)
		expect.equal(log.Failed[2], "Died")

		local other = arena.spawn(Vector3.new(-40, 0, 10))
		local second = EasyPath.new(other)
		local secondLog = record(second)
		second:MoveTo(arena.at(0, 0))
		task.wait(0.3)
		other.Parent = nil
		task.wait(0.2)
		expect.equal(secondLog.Failed[1], "ModelRemoved")
	end)

	t.parallel("destroying the model cleans up", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		local log = record(agent)
		expect.equal(EasyPath.GetAgent(arena.Npc), agent)
		expect.throws(function()
			EasyPath.new(arena.Npc)
		end, "already has an agent")
		agent:MoveTo(arena.at(0, 0))
		local npc = arena.Npc
		npc:Destroy()
		task.wait(0.5)
		expect.equal(agent:GetState(), "Destroyed")
		expect.equal(EasyPath.GetAgent(npc), nil)
		expect.equal(#log.Reached + #log.Failed, 0)
		expect.throws(function()
			agent:MoveTo(Vector3.zero)
		end, "destroyed")
		agent:Destroy() -- twice is fine
	end)

	t.parallel("bad arguments are explained", function()
		local arena = newArena()
		local agent = EasyPath.new(arena.Npc)
		expect.throws(function()
			EasyPath.new(Instance.new("Model"))
		end, "no Humanoid")
		expect.throws(function()
			EasyPath.new(arena.spawn(Vector3.new(0, 0, 10)), { AgentRadus = 1 } :: any)
		end, "AgentRadus")
		expect.throws(function()
			agent:MoveTo(arena.Npc :: any)
		end, "Vector3")
		expect.throws(function()
			agent:MoveTo(Vector3.new(0 / 0, 0, 0))
		end, "finite")
		expect.throws(function()
			agent:Follow(nil :: any)
		end, "Follow target")
		expect.throws(function()
			agent:Patrol({})
		end, "at least one")
		expect.throws(function()
			agent:Wander({ Radius = 5 } :: any)
		end, "Wander area")
		expect.equal(agent:GetState(), "Idle")
	end)

	t.parallel("debug publishing", function()
		local arena = newArena()
		arena.Npc.Name = "DebuggedNpc"
		local agent = EasyPath.new(arena.Npc, { Debug = true })
		local log = record(agent)
		local node = ReplicatedStorage.EasyPathDebug.DebuggedNpc
		expect.equal(node.Model.Value, arena.Npc)
		agent:MoveTo(arena.at(0, 0))
		waitFor("a path", 5, function()
			return node:GetAttribute("State") == "Navigating"
		end)
		task.wait(0.5)
		expect.truthy(node:GetAttribute("WaypointCount") > 2, "waypoints published")
		expect.truthy(string.find(node:GetAttribute("Path"), "[[", 1, true), "path published")
		expect.truthy(string.find(node:GetAttribute("Events"), "Behaviour", 1, true), "events published")
		waitReached(log, 1)
		agent:SetConfig({ Debug = false })
		expect.equal(node.Parent, nil)
	end)

	t.parallel("twenty agents at once", function()
		local arena = newArena()
		part(arena, Vector3.new(2, 12, 40), Vector3.new(0, 6, 0))
		local logs = {}
		for index = 1, 20 do
			local z = -28 + (index - 1) * 2.9
			local npc = arena.spawn(Vector3.new(-30 - (index % 2) * 5, 0, z))
			local agent = EasyPath.new(npc)
			logs[index] = record(agent)
			agent:MoveTo(arena.at(30 + (index % 2) * 5, z))
		end
		waitFor("everyone", 28, function()
			for _, log in logs do
				if #log.Reached + #log.Failed == 0 then
					return false
				end
			end
			return true
		end)
		local failures = {}
		for _, log in logs do
			for _, reason in log.Failed do
				table.insert(failures, `{reason}: {log.Message}`)
			end
		end
		expect.equal(table.concat(failures, "; "), "")
	end)
end
