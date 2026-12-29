--!strict
local Players = game:GetService("Players")

local Types = require(script.Parent.Parent.Types)

-- Slack before moving again, so the agent does not twitch at the edge.
local RESUME_MARGIN = 1

local Follow = {}
Follow.__index = Follow

function Follow.new(host: Types.Host, target: Types.FollowTarget): Types.Behaviour
	return setmetatable({
		Name = "Follow",
		_host = host,
		_target = target,
		_moving = false,
		_restedAt = nil,
	}, Follow) :: any
end

-- Returns the target's position, or nil and whether it is gone for good.
local function locate(target: any): (Vector3?, boolean)
	if target:IsA("Player") then
		-- Between respawns a player has no character; that is not a lost target.
		local character = target.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsDescendantOf(workspace) then
			return root.Position, false
		end
		return nil, target.Parent ~= Players
	elseif not target:IsDescendantOf(workspace) then
		return nil, true
	elseif target:IsA("Model") then
		return target:GetPivot().Position, false
	end
	return target.Position, false
end

-- Height is ignored: a jumping target has not gone anywhere.
function Follow._isAway(self: any, position: Vector3): boolean
	local offset = position - self._host.Mover:GetPosition()
	return Vector3.new(offset.X, 0, offset.Z).Magnitude > self._host.Config.FollowDistance + RESUME_MARGIN
end

function Follow._rest(self: any, position: Vector3?)
	self._moving = false
	self._restedAt = position
	self._host.SetState("Waiting")
end

function Follow._go(self: any, position: Vector3)
	self._moving = true
	self._host.Go(position, { StopDistance = self._host.Config.FollowDistance, Following = true })
end

function Follow.Start(self: any)
	self:Step()
end

function Follow.Step(self: any)
	local host = self._host
	local position, lost = locate(self._target)
	if lost then
		host.Fail("TargetLost", "The followed target was removed")
		return
	elseif not position then
		if self._moving or not self._waitingForTarget then
			self._waitingForTarget = true
			host.Halt()
			self:_rest(nil)
		end
		return
	end
	self._waitingForTarget = false

	if self._moving then
		host.UpdateGoal(position)
		return
	end
	-- Resting: move again once the target leaves, or moves enough that a wall
	-- could now be between them.
	local rested = self._restedAt
	if not rested or self:_isAway(position) or (position - rested).Magnitude > host.Config.RepathDistance then
		self:_go(position)
	end
end

function Follow.Arrived(self: any)
	local position = locate(self._target)
	if position and self:_isAway(position) then
		self:_go(position)
		return
	end
	self:_rest(position)
	if position then
		self._host.FireReached(position)
	end
end

function Follow.Failed(self: any, reason: Types.FailureReason, message: string)
	self._host.Fail(reason, message)
end

return Follow
