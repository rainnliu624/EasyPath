--!strict
-- Gets the agent to one goal: requests paths, walks them, replaces them when the
-- goal moves or the way is blocked, and recovers from getting stuck.
--
-- Everything happens inside Step. Path results and Blocked signals only leave a
-- note for the next step, so nothing here can be re-entered.
local MovementController = require(script.Parent.MovementController)
local PathComputer = require(script.Parent.PathComputer)
local Scheduler = require(script.Parent.Scheduler)
local StuckDetector = require(script.Parent.StuckDetector)
local Types = require(script.Parent.Types)

export type Callbacks = {
	Arrived: () -> (),
	Failed: (reason: Types.FailureReason, message: string) -> (),
	Blocked: (waypointIndex: number) -> (),
	StateChanged: (state: Types.State) -> (),
	PathChanged: (result: Types.PathResult) -> (),
	Log: (kind: string, detail: string?) -> (),
}

export type GoOptions = { StopDistance: number?, Following: boolean?, Retry: boolean? }

-- Longest wait for a falling agent to land before computing anyway.
local LANDING_WAIT = 2
local MANOEUVRE_TIME = 0.5
-- Seconds between checks for new obstacles on the path ahead.
local BLOCK_CHECK_INTERVAL = 1
local MAX_BACKOFF = 4
-- Seconds of path left at which a follower fetches the next one early.
local RUN_OUT_TIME = 0.35
-- An attempt limit starts over only after this much real progress.
local PROGRESS_DISTANCE = 4
-- Being blocked is normal in a changing map, so allow more of it than of stuck.
local BLOCKED_ALLOWANCE = 4

local Navigator = {}
Navigator.__index = Navigator

-- Counts incidents that happen without progress between them.
type Limit = { Count: number, Best: number, Position: Vector3? }

type Fields = {
	Controller: MovementController.MovementController,
	Active: boolean,
	_key: any,
	_mover: Types.Mover,
	_config: Types.ResolvedConfig,
	_callbacks: Callbacks,
	_ignore: { Instance },
	_stuck: StuckDetector.StuckDetector,
	_goal: Vector3,
	_pathGoal: Vector3?,
	_stopDistance: number?,
	_following: boolean,
	_retry: boolean,
	_checkArrival: boolean,
	_computeAt: number?,
	_lastCompute: number,
	_cancelRequest: (() -> ())?,
	_result: Types.PathResult?,
	_path: Path?,
	_nextBlockCheck: number,
	_blockedIndex: number?,
	_blockReported: boolean,
	_blockedConnection: RBXScriptConnection?,
	_pathInvalid: boolean,
	_manoeuvreUntil: number?,
	_noPathCount: number,
	_stuckLimit: Limit,
	_blockedLimit: Limit,
}
export type Navigator = typeof(setmetatable({} :: Fields, Navigator))

local function newLimit(): Limit
	return { Count = 0, Best = math.huge, Position = nil }
end

function Navigator.new(
	key: any,
	mover: Types.Mover,
	config: Types.ResolvedConfig,
	ignore: { Instance },
	callbacks: Callbacks
): Navigator
	return setmetatable({
		Controller = MovementController.new(mover, config),
		Active = false,
		_key = key,
		_mover = mover,
		_config = config,
		_callbacks = callbacks,
		_ignore = ignore,
		_stuck = StuckDetector.new(),
		_goal = Vector3.zero,
		_pathGoal = nil :: Vector3?,
		_stopDistance = nil :: number?,
		_following = false,
		_retry = true,
		_checkArrival = false,
		_computeAt = nil :: number?,
		_lastCompute = -math.huge,
		_cancelRequest = nil :: (() -> ())?,
		_result = nil :: Types.PathResult?,
		_path = nil :: Path?,
		_nextBlockCheck = 0,
		_blockedIndex = nil :: number?,
		_blockReported = false,
		_blockedConnection = nil :: RBXScriptConnection?,
		_pathInvalid = false,
		_manoeuvreUntil = nil :: number?,
		_noPathCount = 0,
		_stuckLimit = newLimit(),
		_blockedLimit = newLimit(),
	}, Navigator)
end

function Navigator._dropRequest(self: Navigator)
	if self._cancelRequest then
		self._cancelRequest()
		self._cancelRequest = nil
	end
	self._computeAt = nil
	self._result = nil
end

function Navigator._dropPath(self: Navigator)
	if self._blockedConnection then
		self._blockedConnection:Disconnect()
		self._blockedConnection = nil
	end
	self._path = nil
	self._blockedIndex = nil
	self._blockReported = false
	self._pathInvalid = false
	self._pathGoal = nil
	self.Controller:Clear()
end

-- Forgets everything in progress without touching the body.
function Navigator.Cancel(self: Navigator)
	self:_dropRequest()
	self:_dropPath()
	self._manoeuvreUntil = nil
	self.Active = false
end

function Navigator.Go(self: Navigator, goal: Vector3, now: number, options: GoOptions?)
	self:Cancel()
	self.Active = true
	self._goal = goal
	self._stopDistance = if options then options.StopDistance else nil
	self._following = if options and options.Following then true else false
	self._retry = not (options and options.Retry == false)
	self._noPathCount = 0
	self._stuckLimit = newLimit()
	self._blockedLimit = newLimit()
	self._checkArrival = true
	-- A follower restarts often, so it stays within its repath rate.
	self._computeAt = if self._following
		then math.max(now, self._lastCompute + self._config.RepathInterval)
		else now
end

-- Moves the goal without interrupting the current path.
function Navigator.UpdateGoal(self: Navigator, goal: Vector3, now: number)
	self._goal = goal
	local pathGoal = self._pathGoal
	if
		not self.Active
		or not pathGoal
		or self._cancelRequest
		or self._manoeuvreUntil
		or self._noPathCount > 0
	then
		return
	end
	local moved = (goal - pathGoal).Magnitude
	local distance = self:_flatDistanceToGoal()
	if
		moved > 1
		and distance > (self._stopDistance or self._config.ArrivalDistance)
		and self.Controller:GetRemaining() < self._mover:GetSpeed() * RUN_OUT_TIME
	then
		-- About to run out of path behind a moving target. Replace it now, ahead of
		-- RepathInterval, or the agent would stop and start.
		self._computeAt = now
	elseif not self._computeAt and moved >= math.max(self._config.RepathDistance, distance * 0.1) then
		-- Far away, small movements of the target barely change the path.
		self:_queue(now)
	end
end

-- Schedules a compute no sooner than RepathInterval after the last one.
function Navigator._queue(self: Navigator, earliest: number)
	self:_dropRequest()
	self._computeAt = math.max(earliest, self._lastCompute + self._config.RepathInterval)
end

function Navigator.Recompute(self: Navigator, now: number)
	if self.Active then
		self._manoeuvreUntil = nil
		self:_dropRequest()
		self._computeAt = now
	end
end

function Navigator._request(self: Navigator, now: number)
	self._computeAt = nil
	self._lastCompute = now
	if not self.Controller:HasPath() then
		self._callbacks.StateChanged("Recalculating")
	end
	local cancel
	cancel = Scheduler.Request(self._key, function()
		return PathComputer.ComputeAsync(self._mover:GetPosition(), self._goal, self._config)
	end, function(result)
		self._result = result
	end)
	self._cancelRequest = cancel
end

function Navigator._fail(self: Navigator, reason: Types.FailureReason, message: string)
	self:Cancel()
	self._callbacks.Failed(reason, message)
end

function Navigator._consumeResult(self: Navigator, result: Types.PathResult, now: number)
	self._result = nil
	self._cancelRequest = nil
	self._callbacks.PathChanged(result)

	if result.Success then
		self:_dropPath()
		self._noPathCount = 0
		self._pathGoal = result.Goal
		self.Controller:SetPath(result.Waypoints, now)
		self._stuck:Reset(now, self.Controller:GetRemaining())
		self._path = result.Path
		self._nextBlockCheck = now + BLOCK_CHECK_INTERVAL
		if result.Path then
			self._blockedConnection = result.Path.Blocked:Connect(function(index: number)
				self._blockedIndex = index
			end)
		end
		self._callbacks.StateChanged(if self._following then "Following" else "Navigating")
		return
	end

	-- Keep walking an older path that still works; stop if it is known bad.
	if self._pathInvalid then
		self:_dropPath()
		self._mover:Stop()
	end
	local reason = result.Reason or "NoPath"
	local message = result.Message or "No path was found"
	self._noPathCount += 1
	if
		reason == "ComputeError"
		or not self._retry
		or not self._config.AutoRepath
		or self._noPathCount > self._config.MaxRecoveryAttempts
	then
		self:_fail(reason, message)
		return
	end
	local backoff = math.min(MAX_BACKOFF, 0.5 * 2 ^ (self._noPathCount - 1))
	self._callbacks.Log("Retry", `{reason}, next attempt in {backoff}s`)
	self:_queue(now + backoff)
end

-- Records an incident and returns how many have happened without progress. For a
-- fixed goal, progress means getting closer than ever before, which can only
-- happen a limited number of times, so navigation always ends. A followed goal
-- moves, so there it means having covered some ground.
function Navigator._countIncident(self: Navigator, limit: Limit): number
	local remaining = self.Controller:GetRemaining()
	local position = self._mover:GetPosition()
	local progressed
	if self._following then
		progressed = limit.Position ~= nil and (position - limit.Position).Magnitude > PROGRESS_DISTANCE * 2
	else
		progressed = remaining < limit.Best - PROGRESS_DISTANCE
	end
	if progressed then
		limit.Count = 0
	end
	if progressed or not limit.Position then
		limit.Position = position
	end
	limit.Best = math.min(limit.Best, remaining)
	limit.Count += 1
	return limit.Count
end

function Navigator._handleBlocked(self: Navigator, index: number, now: number)
	self._blockedIndex = nil
	-- A block behind the agent does not matter.
	if self._blockReported or index < self.Controller.Index then
		return
	end
	self._blockReported = true
	self._callbacks.Blocked(index)
	if not self._config.AutoRepath then
		return
	end
	if self:_countIncident(self._blockedLimit) > self._config.MaxRecoveryAttempts * BLOCKED_ALLOWANCE then
		self:_fail("Blocked", "The path kept being blocked without progress")
		return
	end
	self._pathInvalid = true
	if not self._cancelRequest then
		self:_queue(now)
	end
end

function Navigator._checkForBlock(self: Navigator, now: number)
	local path = self._path
	if not path or self._blockReported or now < self._nextBlockCheck then
		return
	end
	local started = PathComputer.TryFindBlocked(path, self.Controller.Index, function(index)
		-- The path may have been replaced while checking.
		if self._path == path then
			self._blockedIndex = index
		end
	end)
	if started then
		self._nextBlockCheck = now + BLOCK_CHECK_INTERVAL
	end
end

-- A spot beside the agent that has floor and nothing in the way, or nil.
function Navigator._findSidestep(self: Navigator, side: number): Vector3?
	local position = self._mover:GetPosition()
	local waypoint = self.Controller.Waypoints[self.Controller.Index]
	local ahead = if waypoint then waypoint.Position - position else Vector3.zAxis
	ahead = Vector3.new(ahead.X, 0, ahead.Z)
	ahead = if ahead.Magnitude > 0.01 then ahead.Unit else Vector3.zAxis

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = self._ignore
	params.RespectCanCollide = true
	for _, sign in { side, -side } do
		local offset = (ahead:Cross(Vector3.yAxis) * sign - ahead * 0.75).Unit
			* (self._config.AgentRadius + 2)
		local target = position + offset
		if not workspace:Raycast(position, offset, params) then
			if workspace:Raycast(target, Vector3.new(0, -self._config.AgentHeight * 1.5, 0), params) then
				return target
			end
		end
	end
	return nil
end

function Navigator._handleStuck(self: Navigator, now: number, reason: string)
	if not self._config.StuckRecovery then
		self:_fail("Stuck", reason)
		return
	end
	local attempt = self:_countIncident(self._stuckLimit)
	if attempt > self._config.MaxRecoveryAttempts then
		self:_fail("Stuck", `{reason} after {self._config.MaxRecoveryAttempts} recovery attempts`)
		return
	end
	self._callbacks.Log("Recovery", `attempt {attempt}: {reason}`)
	self._callbacks.StateChanged("Stuck")

	-- First hop over whatever it is, then try stepping around it.
	local sidestep = if attempt > 1 then self:_findSidestep(if attempt % 2 == 0 then 1 else -1) else nil
	if sidestep then
		self._mover:MoveTo(sidestep, false)
	elseif self._config.AgentCanJump then
		self._mover:Jump()
	end
	self:_dropRequest()
	self:_dropPath()
	self._manoeuvreUntil = now + MANOEUVRE_TIME
end

function Navigator._flatDistanceToGoal(self: Navigator): number
	local offset = self._goal - self._mover:GetPosition()
	return Vector3.new(offset.X, 0, offset.Z).Magnitude
end

function Navigator._isAtGoal(self: Navigator): boolean
	local height = math.abs(self._goal.Y - self._mover:GetPosition().Y)
	return self:_flatDistanceToGoal() <= self._config.ArrivalDistance and height <= self._config.AgentHeight
end

function Navigator._arrive(self: Navigator)
	self:Cancel()
	self._mover:Stop()
	self._callbacks.Arrived()
end

function Navigator.Step(self: Navigator, now: number)
	if not self.Active then
		return
	end
	-- The engine reports NoPath when start and goal are the same, so the agent
	-- must notice by itself that it is already there.
	if self._checkArrival then
		self._checkArrival = false
		if self:_isAtGoal() then
			self:_arrive()
			return
		end
	end
	if self._result then
		self:_consumeResult(self._result, now)
	end
	if self.Active and self._blockedIndex then
		self:_handleBlocked(self._blockedIndex, now)
	end
	if not self.Active then
		return
	end

	if self._manoeuvreUntil then
		if now < self._manoeuvreUntil then
			return
		end
		self._manoeuvreUntil = nil
		self._computeAt = now
	end
	local computeAt = self._computeAt
	if computeAt and now >= computeAt then
		if self.Controller:HasPath() or self._mover:IsGrounded() or now - computeAt > LANDING_WAIT then
			self:_request(now)
		end
	end

	if not self.Controller:HasPath() then
		return
	end
	local controller = self.Controller
	local stopDistance = self._stopDistance or self._config.ArrivalDistance
	if self._following and self:_flatDistanceToGoal() > stopDistance then
		-- The target has moved on; walk this path to its end while a new one is made.
		stopDistance = 0
	end
	local status = controller:Step(now, stopDistance)
	self:_checkForBlock(now)
	if status == "Arrived" then
		self:_arrive()
	elseif status == "TimedOut" then
		self:_handleStuck(now, "A waypoint was not reached in time")
	elseif
		self._stuck:Update(
			now,
			controller:GetRemaining(),
			self._mover:GetSpeed(),
			self._config.StuckTime,
			self._config.StuckDistance
		)
	then
		self:_handleStuck(now, "The agent stopped making progress")
	end
end

return Navigator
