-- Shared by the agent cases: every case builds its own arena, far from the others,
-- so all of them can run at the same time.
local Players = game:GetService("Players")

local templates = {}
for _, rig in { Enum.HumanoidRigType.R15, Enum.HumanoidRigType.R6 } do
	templates[rig] = Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), rig)
end
local arenas = workspace:FindFirstChild("EasyPathArenas") or Instance.new("Folder")
arenas.Name = "EasyPathArenas"
arenas.Parent = workspace
local lane = 0

local function part(arena, size, offset, properties)
	local new = Instance.new("Part")
	new.Anchored = true
	new.Size = size
	new.Position = arena.Origin + offset
	for name, value in properties or {} do
		new[name] = value
	end
	new.Parent = arena.Folder
	return new
end

-- A 100 x 60 floor whose surface is at arena.Origin, with an NPC at its left end.
local function newArena(rig)
	lane += 1
	local folder = Instance.new("Folder")
	folder.Name = `Arena{lane}`
	folder.Parent = arenas
	local arena =
		{ Folder = folder, Origin = Vector3.new((lane % 6) * 250, 100, 300 + math.floor(lane / 6) * 200) }
	part(arena, Vector3.new(100, 4, 60), Vector3.new(0, -2, 0))
	function arena.spawn(offset)
		local npc = templates[rig or Enum.HumanoidRigType.R15]:Clone()
		npc:PivotTo(CFrame.new(arena.Origin + (offset or Vector3.new(-40, 0, 0)) + Vector3.new(0, 3.2, 0)))
		npc.Parent = folder
		return npc
	end
	function arena.at(x, z, y)
		return arena.Origin + Vector3.new(x, y or 0, z)
	end
	arena.Npc = arena.spawn()
	return arena
end

local function record(agent)
	local log = { Reached = {}, Failed = {}, Blocked = {}, States = {} }
	agent.Reached:Connect(function(position, index)
		table.insert(log.Reached, { Position = position, Index = index, At = os.clock() })
	end)
	agent.Failed:Connect(function(reason, message)
		table.insert(log.Failed, reason)
		log.Message = message
	end)
	agent.Blocked:Connect(function(index)
		table.insert(log.Blocked, index)
	end)
	agent.StateChanged:Connect(function(state)
		table.insert(log.States, state)
	end)
	return log
end

local function waitFor(what, seconds, condition)
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			error(`waited {seconds}s for {what}`, 2)
		end
		task.wait()
	end
end

local function waitReached(log, count, seconds)
	local deadline = os.clock() + (seconds or 15)
	while #log.Reached < count do
		if #log.Failed > 0 then
			error(`failed with {log.Failed[1]}: {log.Message} [{table.concat(log.States, " ")}]`, 2)
		elseif os.clock() > deadline then
			error(`only {#log.Reached}/{count} reached [{table.concat(log.States, " ")}]`, 2)
		end
		task.wait()
	end
end

local function flatDistance(a, b)
	return ((a - b) * Vector3.new(1, 0, 1)).Magnitude
end
local function rootOf(npc)
	return npc.HumanoidRootPart
end

return {
	part = part,
	newArena = newArena,
	record = record,
	waitFor = waitFor,
	waitReached = waitReached,
	flatDistance = flatDistance,
	rootOf = rootOf,
}
