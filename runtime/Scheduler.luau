--!strict
-- Shares one path computation budget between all agents. Requests are served in
-- order, each agent has at most one waiting request, and no agent may compute
-- more often than MinAgentInterval.
local RunService = game:GetService("RunService")

local Types = require(script.Parent.Types)

type Entry = {
	Key: any,
	Work: () -> Types.PathResult,
	Done: (Types.PathResult) -> (),
	Cancelled: boolean,
}

-- A computation that has not returned by now gives its slot back.
local COMPUTE_TIMEOUT = 15

local Scheduler = {}

local budget = {
	MaxConcurrent = 8,
	MaxPerSecond = 60,
	MinAgentInterval = 0.1,
}
local queue: { Entry } = {}
local lastStart: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any
local running = 0
local windowStart = 0
local windowCount = 0
local heartbeat: RBXScriptConnection? = nil

local total = 0
local failed = 0
local averageTime = 0

local pump

local function start(entry: Entry)
	running += 1
	windowCount += 1
	total += 1
	lastStart[entry.Key] = os.clock()

	local finished = false
	local function finish(result: Types.PathResult)
		if finished then
			return
		end
		finished = true
		running -= 1
		averageTime = if averageTime == 0 then result.Duration else averageTime * 0.9 + result.Duration * 0.1
		if not result.Success then
			failed += 1
		end
		if not entry.Cancelled then
			entry.Done(result)
		end
		pump()
	end

	local function abort(reason: Types.FailureReason, message: string)
		finish({
			Success = false,
			Reason = reason,
			Message = message,
			Waypoints = {},
			Length = 0,
			Duration = 0,
			Goal = Vector3.zero,
		})
	end

	local timer = task.delay(COMPUTE_TIMEOUT, function()
		abort("ComputeTimeout", `Path computation did not finish within {COMPUTE_TIMEOUT} seconds`)
	end)
	task.spawn(function()
		local ok, result = pcall(entry.Work)
		if not finished then
			task.cancel(timer)
		end
		if ok then
			finish(result)
		else
			abort("ComputeError", tostring(result))
		end
	end)
end

function pump()
	local now = os.clock()
	if now - windowStart >= 1 then
		windowStart = now
		windowCount = 0
	end

	local index = 1
	while index <= #queue and running < budget.MaxConcurrent and windowCount < budget.MaxPerSecond do
		local entry = queue[index]
		if entry.Cancelled then
			table.remove(queue, index)
		elseif now - (lastStart[entry.Key] or -math.huge) >= budget.MinAgentInterval then
			table.remove(queue, index)
			start(entry)
		else
			index += 1
		end
	end

	-- Only poll while something is waiting for budget.
	if #queue > 0 and not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(pump)
	elseif #queue == 0 and heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

-- Queues work for key, replacing its waiting request. Returns a cancel function;
-- after cancelling, done is never called.
function Scheduler.Request(key: any, work: () -> Types.PathResult, done: (Types.PathResult) -> ()): () -> ()
	for index, entry in queue do
		if entry.Key == key then
			entry.Cancelled = true
			table.remove(queue, index)
			break
		end
	end
	local entry: Entry = { Key = key, Work = work, Done = done, Cancelled = false }
	table.insert(queue, entry)
	pump()
	return function()
		entry.Cancelled = true
		local index = table.find(queue, entry)
		if index then
			table.remove(queue, index)
		end
	end
end

function Scheduler.SetBudget(changes: Types.Budget)
	assert(type(changes) == "table", "EasyPath: budget must be a table")
	for name, value in changes :: any do
		assert((budget :: any)[name] ~= nil, `EasyPath: unknown budget setting "{name}"`)
		local minimum = if name == "MinAgentInterval" then 0 else 1
		assert(
			type(value) == "number" and value >= minimum,
			`EasyPath: {name} must be a number of {minimum} or more`
		)
	end
	for name, value in changes :: any do
		(budget :: any)[name] = value
	end
	pump()
end

function Scheduler.GetStats()
	return {
		Queued = #queue,
		Running = running,
		Total = total,
		Failed = failed,
		AverageTime = averageTime,
	}
end

return Scheduler
