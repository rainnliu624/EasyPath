--!strict
local Types = require(script.Parent.Parent.Types)

local PICK_ATTEMPTS = 10
local MAX_FAILURES = 5
-- Steeper floors than this are not worth walking to.
local MIN_FLOOR_NORMAL = 0.6

local Wander = {}
Wander.__index = Wander

function Wander.new(host: Types.Host, area: Types.WanderArea, options: Types.WanderOptions?): Types.Behaviour
	local shape = area :: any
	local isPart = typeof(shape) == "Instance" and shape:IsA("BasePart")
	assert(
		isPart
			or (
				type(shape) == "table"
				and typeof(shape.Center) == "Vector3"
				and type(shape.Radius) == "number"
				and shape.Radius > 0
			),
		"EasyPath: Wander area must be a BasePart or { Center = Vector3, Radius = number }"
	)
	local settings: Types.WanderOptions = options or {}
	local minWait = settings.MinWait or 1
	local maxWait = settings.MaxWait or math.max(minWait, 3)
	assert(minWait >= 0 and maxWait >= minWait, "EasyPath: Wander needs 0 <= MinWait <= MaxWait")

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if isPart then { host.Model, shape } else { host.Model }
	params.RespectCanCollide = true

	return setmetatable({
		Name = "Wander",
		_host = host,
		_area = area,
		_isPart = isPart,
		_minWait = minWait,
		_maxWait = maxWait,
		_params = params,
		_random = Random.new(),
		_failures = 0,
		_resumeAt = nil,
	}, Wander) :: any
end

-- A random point on the floor inside the area, or nil.
function Wander._pick(self: any): Vector3?
	local random: Random = self._random
	for _ = 1, PICK_ATTEMPTS do
		local origin: Vector3, depth: number
		if self._isPart then
			local part: BasePart = self._area
			local half = part.Size / 2
			local x, z = random:NextNumber(-half.X, half.X), random:NextNumber(-half.Z, half.Z)
			origin = part.CFrame * Vector3.new(x, 0, z) + Vector3.new(0, half.Y, 0)
			-- A flat marker on the floor has no height of its own to search.
			depth = part.Size.Y + self._host.Config.AgentHeight
		else
			local angle = random:NextNumber(0, 2 * math.pi)
			-- The square root spreads points evenly over the circle.
			local radius = self._area.Radius * math.sqrt(random:NextNumber())
			local height = self._host.Config.AgentHeight * 2
			origin = self._area.Center
				+ Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
			depth = height * 2 + self._area.Radius
		end
		local hit = workspace:Raycast(origin, Vector3.new(0, -depth, 0), self._params)
		if hit and hit.Normal.Y >= MIN_FLOOR_NORMAL then
			return hit.Position
		end
	end
	return nil
end

function Wander._goSomewhere(self: any)
	self._resumeAt = nil
	local point = self:_pick()
	if point then
		-- There are plenty of other points, so do not insist on this one.
		self._host.Go(point, { Retry = false })
	else
		self:Failed("NoPath", "No floor was found inside the area")
	end
end

function Wander.Start(self: any)
	self:_goSomewhere()
end

function Wander.Step(self: any)
	if self._resumeAt and self._host.GetClock() >= self._resumeAt then
		self:_goSomewhere()
	end
end

function Wander.Arrived(self: any, position: Vector3)
	self._failures = 0
	self._host.SetState("Waiting")
	self._resumeAt = self._host.GetClock() + self._random:NextNumber(self._minWait, self._maxWait)
	self._host.FireReached(position)
end

function Wander.Failed(self: any, reason: Types.FailureReason, message: string)
	self._failures += 1
	if self._failures >= MAX_FAILURES then
		self._host.Fail(
			"NoReachablePoint",
			`No point in the area could be reached. Last failure: {reason}, {message}`
		)
		return
	end
	self._host.Log("WanderRetry", reason)
	self._resumeAt = self._host.GetClock() + 0.25
end

return Wander
