--!strict
-- The public agent: owns the active behaviour, state, events and cleanup.
local RunService = game:GetService("RunService")

local Bridge = require(script.Parent.Debug.Bridge)
local Config = require(script.Parent.Config)
local FollowBehaviour = require(script.Parent.Behaviours.Follow)
local HumanoidMover = require(script.Parent.HumanoidMover)
local MoveToBehaviour = require(script.Parent.Behaviours.MoveTo)
local Navigator = require(script.Parent.Navigator)
local PatrolBehaviour = require(script.Parent.Behaviours.Patrol)
local Scheduler = require(script.Parent.Scheduler)
local Signal = require(script.Parent.Signal)
local Types = require(script.Parent.Types)
local WanderBehaviour = require(script.Parent.Behaviours.Wander)

local Agent = {}
Agent.__index = Agent

type Fields = {
	Model: Model,
	Reached: Signal.Signal<Vector3, number?>,
	Blocked: Signal.Signal<number>,
	Failed: Signal.Signal<Types.FailureReason, string>,
	StateChanged: Signal.Signal<Types.State, Types.State>,
	_config: Types.ResolvedConfig,
	_mover: Types.Mover,
	_navigator: Navigator.Navigator,
	_host: Types.Host,
	_behaviour: Types.Behaviour?,
	_state: Types.State,
	_stateBeforePause: Types.State?,
	_home: Vector3,
	_clock: number, -- seconds spent unpaused; every timer uses this
	_heartbeat: RBXScriptConnection?,
	_destroying: RBXScriptConnection?,
	_bridge: Bridge.Bridge?,
	_counts: { Computes: number, Recoveries: number, Blocked: number },
	_lastResult: Types.PathResult?,
}
type AgentImpl = typeof(setmetatable({} :: Fields, Agent))

local registry: { [Model]: AgentImpl } = {}

local function checkPosition(value: any, what: string)
	if typeof(value) ~= "Vector3" then
		error(`EasyPath: {what} must be a Vector3, got {typeof(value)}`, 3)
	end
	if value ~= value or value.Magnitude == math.huge then
		error(`EasyPath: {what} must be a finite position`, 3)
	end
end

function Agent.new(model: Model, config: Types.Config?, options: Types.AgentOptions?): Types.Agent
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		error(`EasyPath: expected a Model, got {typeof(model)}`, 3)
	end
	if registry[model] then
		error(`EasyPath: {model:GetFullName()} already has an agent; use EasyPath.GetAgent to find it`, 3)
	end
	local resolved = Config.Resolve(config)

	local mover: Types.Mover
	if options and options.Mover then
		mover = options.Mover
	else
		local humanoidMover, problem = HumanoidMover.new(model)
		if not humanoidMover then
			error(`EasyPath: {model:GetFullName()} cannot be an agent because {problem}`, 3)
		end
		mover = humanoidMover :: any
	end

	local self: AgentImpl = setmetatable({
		Model = model,
		Reached = Signal.new() :: any,
		Blocked = Signal.new() :: any,
		Failed = Signal.new() :: any,
		StateChanged = Signal.new() :: any,
		_config = resolved,
		_mover = mover,
		_navigator = nil :: any,
		_host = nil :: any,
		_behaviour = nil :: Types.Behaviour?,
		_state = "Idle" :: Types.State,
		_stateBeforePause = nil :: Types.State?,
		_home = mover:GetPosition(),
		_clock = 0,
		_heartbeat = nil :: RBXScriptConnection?,
		_destroying = nil :: RBXScriptConnection?,
		_bridge = nil :: Bridge.Bridge?,
		_counts = { Computes = 0, Recoveries = 0, Blocked = 0 },
		_lastResult = nil :: Types.PathResult?,
	}, Agent)

	self._navigator = Navigator.new(self, mover, resolved, { model }, {
		Arrived = function()
			if self._behaviour then
				self._behaviour:Arrived(mover:GetPosition())
			end
		end,
		Failed = function(reason, message)
			mover:Stop()
			if self._behaviour then
				self._behaviour:Failed(reason, message)
			end
		end,
		Blocked = function(index)
			self._counts.Blocked += 1
			self:_log("Blocked", `waypoint {index}`)
			self.Blocked:Fire(index)
		end,
		StateChanged = function(state)
			if state == "Stuck" then
				self._counts.Recoveries += 1
			end
			self:_setState(state)
		end,
		PathChanged = function(result)
			self._counts.Computes += 1
			self._lastResult = result
			self:_log(
				if result.Success then "Path" else "PathFailed",
				if result.Success then `{#result.Waypoints} waypoints` else result.Message
			)
			if self._bridge and result.Success then
				self._bridge:SetPath(result.Waypoints)
			end
		end,
		Log = function(kind, detail)
			self:_log(kind, detail)
		end,
	})

	self._host = {
		Config = resolved,
		Mover = mover,
		Model = model,
		GetClock = function()
			return self._clock
		end,
		Go = function(goal, goOptions)
			self._navigator:Go(goal, self._clock, goOptions)
		end,
		UpdateGoal = function(goal)
			self._navigator:UpdateGoal(goal, self._clock)
		end,
		Halt = function()
			self._navigator:Cancel()
			mover:Stop()
		end,
		SetState = function(state)
			self:_setState(state)
		end,
		FireReached = function(position, index)
			self:_log("Reached", if index then `waypoint {index}` else nil)
			self.Reached:Fire(position, index)
		end,
		Finish = function()
			self:_end("Idle")
		end,
		Fail = function(reason, message)
			self:_fail(reason, message)
		end,
		Log = function(kind, detail)
			self:_log(kind, detail)
		end,
	}

	registry[model] = self
	self._destroying = model.Destroying:Connect(function()
		self:Destroy()
	end)
	self:_updateBridge()
	return self :: any
end

-- Finds the agent that controls a model.
function Agent.Get(model: Model): Types.Agent?
	return registry[model] :: any
end

function Agent.GetStats(): Types.Stats
	local agents, active, stuck = 0, 0, 0
	for _, agent in registry do
		agents += 1
		if agent._behaviour then
			active += 1
		end
		if agent._state == "Stuck" then
			stuck += 1
		end
	end
	local scheduler = Scheduler.GetStats()
	return {
		Agents = agents,
		ActiveAgents = active,
		StuckAgents = stuck,
		QueuedComputes = scheduler.Queued,
		RunningComputes = scheduler.Running,
		TotalComputes = scheduler.Total,
		FailedComputes = scheduler.Failed,
		AverageComputeTime = scheduler.AverageTime,
	}
end

-- Internal -------------------------------------------------------------------

function Agent._log(self: AgentImpl, kind: string, detail: string?)
	if self._bridge then
		self._bridge:Log(kind, detail)
	end
end

function Agent._publish(self: AgentImpl, force: boolean?)
	local bridge = self._bridge
	if not bridge then
		return
	end
	bridge:Publish(function()
		local result = self._lastResult
		local controller = self._navigator.Controller
		return {
			State = self._state,
			Behaviour = if self._behaviour then self._behaviour.Name else "",
			WaypointIndex = if controller:HasPath() then controller.Index else 0,
			WaypointCount = #controller.Waypoints,
			PathLength = if result then result.Length else 0,
			ComputeTime = if result then result.Duration else 0,
			Computes = self._counts.Computes,
			Recoveries = self._counts.Recoveries,
			BlockedCount = self._counts.Blocked,
			AgentRadius = self._config.AgentRadius,
			AgentHeight = self._config.AgentHeight,
			Destination = if result then result.Goal else nil,
		} :: { [string]: any }
	end, Agent.GetStats, force)
end

function Agent._updateBridge(self: AgentImpl)
	local wanted = self._config.Debug and Bridge.IsAvailable()
	if wanted and not self._bridge then
		self._bridge = Bridge.new(self.Model)
		self:_publish(true)
	elseif not wanted and self._bridge then
		self._bridge:Destroy()
		self._bridge = nil
	end
end

function Agent._setState(self: AgentImpl, state: Types.State)
	local previous = self._state
	if previous == state then
		return
	end
	self._state = state
	self:_log("State", state)
	self:_publish(true)
	self.StateChanged:Fire(state, previous)
end

-- Ends the current behaviour and stops all per-frame work.
function Agent._end(self: AgentImpl, state: Types.State)
	self._behaviour = nil
	self._stateBeforePause = nil
	self._navigator:Cancel()
	if self._heartbeat then
		self._heartbeat:Disconnect()
		self._heartbeat = nil
	end
	self:_setState(state)
end

function Agent._fail(self: AgentImpl, reason: Types.FailureReason, message: string)
	-- A body that is gone or dead has nothing left to stop.
	if not self._mover:GetProblem() then
		self._mover:Stop()
	end
	self:_log("Failed", `{reason}: {message}`)
	self:_end("Failed")
	self.Failed:Fire(reason, message)
end

function Agent._step(self: AgentImpl, dt: number)
	self._clock += dt
	local problem = self._mover:GetProblem()
	if problem then
		self:_fail(problem, `The agent cannot move ({problem})`)
		return
	end
	local behaviour = self._behaviour
	if behaviour and behaviour.Step then
		behaviour:Step()
	end
	self._navigator:Step(self._clock)
	self:_publish()
end

function Agent._startHeartbeat(self: AgentImpl)
	if not self._heartbeat then
		self._heartbeat = RunService.Heartbeat:Connect(function(dt)
			self:_step(dt)
		end)
	end
end

function Agent._assertAlive(self: AgentImpl)
	if self._state == "Destroyed" then
		error("EasyPath: this agent was destroyed", 3)
	end
end

function Agent._run(self: AgentImpl, behaviour: Types.Behaviour)
	self._stateBeforePause = nil
	-- The body keeps moving until the new path arrives, so changing destination
	-- mid-walk does not make the agent stutter.
	self._navigator:Cancel()
	self._behaviour = behaviour
	if self._config.ServerOwnership and getmetatable(self._mover :: any) == HumanoidMover then
		(self._mover :: any):TakeServerOwnership()
	end
	self:_log("Behaviour", behaviour.Name)
	self:_startHeartbeat()
	behaviour:Start()
end

-- Public ---------------------------------------------------------------------

function Agent.MoveTo(self: AgentImpl, destination: Vector3)
	self:_assertAlive()
	checkPosition(destination, "MoveTo destination")
	self:_run(MoveToBehaviour.new(self._host, destination))
end

function Agent.Follow(self: AgentImpl, target: Types.FollowTarget)
	self:_assertAlive()
	local instance = target :: any
	if
		typeof(instance) ~= "Instance"
		or not (instance:IsA("BasePart") or instance:IsA("Model") or instance:IsA("Player"))
	then
		error(`EasyPath: Follow target must be a BasePart, Model or Player, got {typeof(instance)}`, 2)
	end
	self:_run(FollowBehaviour.new(self._host, target))
end

function Agent.Patrol(self: AgentImpl, waypoints: { Types.PatrolPoint }, options: Types.PatrolOptions?)
	self:_assertAlive()
	self:_run(PatrolBehaviour.new(self._host, waypoints, options))
end

function Agent.Wander(self: AgentImpl, area: Types.WanderArea, options: Types.WanderOptions?)
	self:_assertAlive()
	self:_run(WanderBehaviour.new(self._host, area, options))
end

function Agent.Return(self: AgentImpl)
	self:_assertAlive()
	self:_run(MoveToBehaviour.new(self._host, self._home, "Return"))
end

function Agent.SetHome(self: AgentImpl, position: Vector3)
	self:_assertAlive()
	checkPosition(position, "Home")
	self._home = position
end

-- Freezes the behaviour and all of its timers. Does nothing when idle.
function Agent.Pause(self: AgentImpl)
	self:_assertAlive()
	if not self._behaviour or self._state == "Paused" then
		return
	end
	self._stateBeforePause = self._state
	if self._heartbeat then
		self._heartbeat:Disconnect()
		self._heartbeat = nil
	end
	self._mover:Stop()
	self:_setState("Paused")
end

function Agent.Resume(self: AgentImpl)
	self:_assertAlive()
	if self._state ~= "Paused" then
		return
	end
	self:_setState(self._stateBeforePause or "Idle")
	self._stateBeforePause = nil
	-- The map may have changed, so walk the old path only until a new one is ready.
	self._navigator:Recompute(self._clock)
	self:_startHeartbeat()
end

function Agent.Stop(self: AgentImpl)
	self:_assertAlive()
	if self._behaviour then
		if not self._mover:GetProblem() then
			self._mover:Stop()
		end
		self:_log("Stopped")
	end
	self:_end("Idle")
end

function Agent.Recompute(self: AgentImpl)
	self:_assertAlive()
	self._navigator:Recompute(self._clock)
end

function Agent.GetState(self: AgentImpl): Types.State
	return self._state
end

function Agent.GetPath(self: AgentImpl): { PathWaypoint }
	return table.clone(self._navigator.Controller.Waypoints)
end

function Agent.GetConfig(self: AgentImpl): Types.ResolvedConfig
	return Config.Copy(self._config)
end

function Agent.SetConfig(self: AgentImpl, config: Types.Config)
	self:_assertAlive()
	if Config.Apply(self._config, config) then
		self._navigator:Recompute(self._clock)
	end
	self:_updateBridge()
end

function Agent.Destroy(self: AgentImpl)
	if self._state == "Destroyed" then
		return
	end
	if self._behaviour and not self._mover:GetProblem() then
		self._mover:Stop()
	end
	self:_end("Destroyed")
	registry[self.Model] = nil
	if self._destroying then
		self._destroying:Disconnect()
		self._destroying = nil
	end
	if self._bridge then
		self._bridge:Destroy()
		self._bridge = nil
	end
	self.Reached:DisconnectAll()
	self.Blocked:DisconnectAll()
	self.Failed:DisconnectAll()
	self.StateChanged:DisconnectAll()
end

return Agent
