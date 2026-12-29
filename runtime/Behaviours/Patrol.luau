--!strict
local Types = require(script.Parent.Parent.Types)

-- Pause used when the agent already stood at a point, so that a route of points
-- on top of each other cannot fire every frame.
local STANDING_WAIT = 0.25

local Patrol = {}
Patrol.__index = Patrol

local function readPoint(point: any): (Vector3?, number?)
	if typeof(point) == "Vector3" then
		return point, nil
	elseif typeof(point) == "Instance" then
		if point:IsA("BasePart") then
			return point.Position, nil
		elseif point:IsA("Attachment") then
			return point.WorldPosition, nil
		end
	elseif type(point) == "table" and typeof(point.Position) == "Vector3" then
		return point.Position, point.Wait
	end
	return nil, nil
end

function Patrol.new(
	host: Types.Host,
	points: { Types.PatrolPoint },
	options: Types.PatrolOptions?
): Types.Behaviour
	assert(
		type(points) == "table" and #points > 0,
		"EasyPath: Patrol needs a list with at least one waypoint"
	)
	for index, point in points do
		local position, wait = readPoint(point)
		assert(
			position,
			`EasyPath: Patrol waypoint {index} must be a Vector3, BasePart, Attachment or \{ Position = Vector3 }`
		)
		assert(
			wait == nil or (type(wait) == "number" and wait >= 0),
			`EasyPath: Patrol waypoint {index} has an invalid Wait`
		)
	end
	local settings: Types.PatrolOptions = options or {}
	local order = settings.Order or "Forward"
	assert(
		order == "Forward" or order == "PingPong" or order == "Random",
		'EasyPath: Patrol Order must be "Forward", "PingPong" or "Random"'
	)
	local wait = settings.Wait or 0
	assert(type(wait) == "number" and wait >= 0, "EasyPath: Patrol Wait must be a number of 0 or more")

	return setmetatable({
		Name = "Patrol",
		_host = host,
		_points = table.clone(points),
		-- One point has nowhere to loop to.
		_loop = settings.Loop ~= false and #points > 1,
		_wait = wait,
		_order = order,
		_index = 1,
		_direction = 1,
		_visited = 1,
		_failures = 0,
		_resumeAt = nil,
	}, Patrol) :: any
end

-- Picks the next point. Returns false when the route is complete.
function Patrol._advance(self: any): boolean
	local count = #self._points
	if self._order == "Random" then
		if not self._loop and self._visited >= count then
			return false
		end
		self._visited += 1
		if count > 1 then
			local offset = math.random(1, count - 1)
			self._index = (self._index - 1 + offset) % count + 1
		end
		return true
	end

	local nextIndex = self._index + self._direction
	if nextIndex >= 1 and nextIndex <= count then
		self._index = nextIndex
		return true
	end
	if self._order == "PingPong" and count > 1 then
		-- Without looping, one trip there and back is the whole route.
		if self._direction == -1 and not self._loop then
			return false
		end
		self._direction = -self._direction
		self._index += self._direction
		return true
	end
	self._index = 1
	return self._loop
end

function Patrol._goToCurrent(self: any)
	self._resumeAt = nil
	self._departedAt = self._host.GetClock()
	-- Read now, so waypoint parts may be moved while patrolling.
	local position = readPoint(self._points[self._index])
	self._host.Go(position :: Vector3)
end

function Patrol.Start(self: any)
	self:_goToCurrent()
end

function Patrol.Step(self: any)
	if self._resumeAt and self._host.GetClock() >= self._resumeAt then
		self:_goToCurrent()
	end
end

function Patrol._next(self: any, wait: number)
	if not self:_advance() then
		self._host.Finish()
	else
		if wait > 0 then
			self._host.SetState("Waiting")
		end
		self._resumeAt = self._host.GetClock() + wait
	end
end

function Patrol.Arrived(self: any, position: Vector3)
	self._failures = 0
	local index = self._index
	local _, wait = readPoint(self._points[index])
	wait = wait or self._wait
	if self._host.GetClock() - self._departedAt < 0.05 then
		wait = math.max(wait, STANDING_WAIT)
	end
	self:_next(wait)
	self._host.FireReached(position, index)
end

-- Skips a point that cannot be reached; gives up when none can.
function Patrol.Failed(self: any, reason: Types.FailureReason, message: string)
	self._failures += 1
	if self._failures >= #self._points then
		self._host.Fail(
			"NoReachablePoint",
			`No patrol waypoint could be reached. Last failure: {reason}, {message}`
		)
		return
	end
	self._host.Log("PatrolSkip", `waypoint {self._index}: {reason}`)
	self:_next(0)
end

return Patrol
