--!strict
-- Put this Script in an NPC. It patrols the parts in workspace.PatrolRoute named
-- "1", "2", "3"... and chases any player who comes within 30 studs.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EasyPath = require(ReplicatedStorage.Packages.EasyPath)

local CHASE_DISTANCE = 30
local GIVE_UP_DISTANCE = 50

local npc = script.Parent :: Model
local agent = EasyPath.new(npc, { AgentRadius = 2, AgentHeight = 5 })

-- GetChildren has no fixed order, so look the points up by number.
local folder = workspace:WaitForChild("PatrolRoute")
local route: { EasyPath.PatrolPoint } = {}
for index = 1, #folder:GetChildren() do
	table.insert(route, folder:FindFirstChild(tostring(index)) :: BasePart)
end

local chasing: Player? = nil

local function patrol()
	chasing = nil
	agent:Patrol(route, { Wait = 1 })
end

local function findPlayer(range: number): Player?
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and (character:GetPivot().Position - npc:GetPivot().Position).Magnitude <= range then
			return player
		end
	end
	return nil
end

agent.Failed:Connect(function(reason, message)
	warn(`{npc.Name}: {reason}, {message}`)
	if reason ~= "Died" and reason ~= "ModelRemoved" then
		task.wait(2)
		patrol()
	end
end)

patrol()
while npc.Parent and agent:GetState() ~= "Destroyed" do
	if not chasing then
		local player = findPlayer(CHASE_DISTANCE)
		if player then
			chasing = player
			agent:Follow(player)
		end
	elseif not findPlayer(GIVE_UP_DISTANCE) then
		patrol()
	end
	task.wait(0.5)
end
