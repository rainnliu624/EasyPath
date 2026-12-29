--!strict
-- Decides whether an agent is stuck from how much shorter its remaining path
-- became over a time window, not from its velocity at one moment. An agent that
-- jitters against a wall is stuck; one that briefly slows down is not.
local StuckDetector = {}
StuckDetector.__index = StuckDetector

type Fields = { _best: number, _since: number }
export type StuckDetector = typeof(setmetatable({} :: Fields, StuckDetector))

function StuckDetector.new(): StuckDetector
	return setmetatable({ _best = math.huge, _since = 0 }, StuckDetector)
end

function StuckDetector.Reset(self: StuckDetector, now: number, remaining: number)
	self._best = remaining
	self._since = now
end

function StuckDetector.Update(
	self: StuckDetector,
	now: number,
	remaining: number,
	speed: number,
	stuckTime: number,
	stuckDistance: number
): boolean
	-- An agent that is not allowed to move (stunned, frozen) is not stuck.
	if speed < 0.1 then
		self:Reset(now, remaining)
		return false
	end
	-- Slow agents cannot be expected to cover the full distance in time.
	local required = math.min(stuckDistance, speed * stuckTime * 0.25)
	if self._best - remaining >= required then
		self:Reset(now, remaining)
		return false
	end
	return now - self._since >= stuckTime
end

return StuckDetector
