--!strict
-- Walks one list of waypoints. Knows nothing about computing paths or recovery.
local Types = require(script.Parent.Types)

export type StepResult = "Moving" | "Arrived" | "TimedOut"

local JUMP_RETRY = 0.7

local MovementController = {}
MovementController.__index = MovementController

type Fields = {
	Waypoints: { PathWaypoint },
	Index: number, -- the waypoint being walked to
	_mover: Types.Mover,
	_config: Types.ResolvedConfig,
	_tail: { number }, -- path length from each waypoint to the end
	_deadline: number,
	_lastStep: number,
	_jumpAt: number,
}
export type MovementController = typeof(setmetatable({} :: Fields, MovementController))

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

function MovementController.new(mover: Types.Mover, config: Types.ResolvedConfig): MovementController
	return setmetatable({
		Waypoints = {},
		Index = 1,
		_mover = mover,
		_config = config,
		_tail = {},
		_deadline = 0,
		_lastStep = 0,
		_jumpAt = math.huge,
	}, MovementController)
end

function MovementController.HasPath(self: MovementController): boolean
	return #self.Waypoints > 0
end

function MovementController.Clear(self: MovementController)
	self.Waypoints = {}
	self._tail = {}
	self.Index = 1
end

local function isJump(waypoint: PathWaypoint): boolean
	return waypoint.Action == Enum.PathWaypointAction.Jump
end

local function isClimb(waypoint: PathWaypoint): boolean
	return waypoint.Label == "Climb"
end

function MovementController._begin(self: MovementController, index: number, now: number)
	self.Index = index
	local waypoint = self.Waypoints[index]
	if not waypoint then
		return
	end
	local distance = (waypoint.Position - self._mover:GetFeetPosition()).Magnitude
	local speed = math.max(self._mover:GetSpeed(), 0.1)
	self._deadline = now + distance / speed * 1.5 + self._config.WaypointTimeout
	self._jumpAt = if isJump(waypoint) then now else math.huge
end

-- Replaces the path. The agent keeps moving through the change.
function MovementController.SetPath(self: MovementController, waypoints: { PathWaypoint }, now: number)
	self.Waypoints = waypoints
	self._lastStep = now
	local tail = table.create(#waypoints, 0)
	for index = #waypoints - 1, 1, -1 do
		tail[index] = tail[index + 1] + (waypoints[index + 1].Position - waypoints[index].Position).Magnitude
	end
	self._tail = tail
	-- The first waypoint is where the agent already stands.
	self:_begin(math.min(2, #waypoints), now)
end

function MovementController._heightError(self: MovementController, waypoint: PathWaypoint): number
	local feet = self._mover:GetFeetPosition()
	-- Rigs and slopes make the feet height approximate, so allow some slack.
	local slack = math.max(2, self._config.AgentHeight * 0.5)
	return math.max(0, math.abs(feet.Y - waypoint.Position.Y) - slack)
end

-- Distance left along the path.
function MovementController.GetRemaining(self: MovementController): number
	local waypoint = self.Waypoints[self.Index]
	if not waypoint then
		return 0
	end
	local offset = waypoint.Position - self._mover:GetFeetPosition()
	local distance = if isClimb(waypoint)
		then offset.Magnitude
		else flat(offset).Magnitude + self:_heightError(waypoint)
	return distance + self._tail[self.Index]
end

function MovementController._hasReached(self: MovementController, waypoint: PathWaypoint): boolean
	local feet = self._mover:GetFeetPosition()
	if isClimb(waypoint) then
		return feet.Y >= waypoint.Position.Y - 1 and flat(waypoint.Position - feet).Magnitude < 4
	end
	if self:_heightError(waypoint) > 0 then
		return false
	end
	if isJump(waypoint) and not self._mover:IsGrounded() then
		return false
	end
	local offset = flat(waypoint.Position - feet)
	if offset.Magnitude <= math.max(1.25, self._mover:GetSpeed() * 0.08) then
		return true
	end
	-- Also count it when the agent has already passed it, as happens after a
	-- repath in motion, unless it was pushed far off to the side.
	local previous = self.Waypoints[self.Index - 1]
	if not previous then
		return false
	end
	local direction = flat(waypoint.Position - previous.Position)
	return direction.Magnitude > 0.01
		and direction:Dot(offset) <= 0
		and offset.Magnitude <= self._config.AgentRadius + 1
end

function MovementController.Step(self: MovementController, now: number, stopDistance: number): StepResult
	local elapsed = now - self._lastStep
	self._lastStep = now

	while true do
		local waypoint = self.Waypoints[self.Index]
		if not waypoint then
			return "Arrived"
		end
		if not self:_hasReached(waypoint) then
			break
		end
		self:_begin(self.Index + 1, now)
	end

	local mover = self._mover
	if self:GetRemaining() <= stopDistance and mover:IsGrounded() then
		return "Arrived"
	end

	if mover:GetSpeed() < 0.1 then
		self._deadline += elapsed
	elseif now > self._deadline then
		return "TimedOut"
	end

	local waypoint = self.Waypoints[self.Index]
	mover:MoveTo(waypoint.Position, isClimb(waypoint))
	if now >= self._jumpAt and mover:IsGrounded() then
		mover:Jump()
		self._jumpAt = now + JUMP_RETRY
	end
	return "Moving"
end

return MovementController
