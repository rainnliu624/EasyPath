--!strict
-- The only module that talks to PathfindingService. It has no agent state, so
-- the Studio plugin can use it for edit-mode path tests.
local PathfindingService = game:GetService("PathfindingService")

local Types = require(script.Parent.Types)

-- Occlusion checks are optional, so past this limit they are skipped, not queued.
local MAX_CONCURRENT_CHECKS = 4

local PathComputer = {}

local checksRunning = 0

function PathComputer.GetLength(waypoints: { PathWaypoint }): number
	local length = 0
	for index = 2, #waypoints do
		length += (waypoints[index].Position - waypoints[index - 1].Position).Magnitude
	end
	return length
end

-- Computes one path. Yields. A new Path is made each time so that a slow, older
-- request can never overwrite the path an agent is walking.
function PathComputer.ComputeAsync(
	start: Vector3,
	goal: Vector3,
	config: Types.ResolvedConfig
): Types.PathResult
	local startedAt = os.clock()
	local path: Path?
	local ok, message = pcall(function()
		local newPath = PathfindingService:CreatePath({
			AgentRadius = config.AgentRadius,
			AgentHeight = config.AgentHeight,
			AgentCanJump = config.AgentCanJump,
			AgentCanClimb = config.AgentCanClimb,
			WaypointSpacing = config.WaypointSpacing,
			Costs = config.Costs,
		})
		path = newPath
		newPath:ComputeAsync(start, goal)
	end)

	local result: Types.PathResult = {
		Success = false,
		Waypoints = {},
		Length = 0,
		Duration = os.clock() - startedAt,
		Goal = goal,
	}
	if not ok or not path then
		result.Reason = "ComputeError"
		result.Message = tostring(message)
	elseif path.Status ~= Enum.PathStatus.Success then
		result.Reason = "NoPath"
		result.Message = `The engine found no path (status {path.Status.Name})`
	else
		result.Success = true
		result.Path = path
		result.Waypoints = path:GetWaypoints()
		result.Length = PathComputer.GetLength(result.Waypoints)
	end
	return result
end

-- Looks for a blocked waypoint at or after fromIndex. Path.Blocked cannot be
-- relied on alone: it has been observed not to fire at all for new or moved
-- parts. Calls found with the index when there is one. Returns false if too many
-- checks are running; try again later.
function PathComputer.TryFindBlocked(path: Path, fromIndex: number, found: (index: number) -> ()): boolean
	if checksRunning >= MAX_CONCURRENT_CHECKS then
		return false
	end
	checksRunning += 1
	task.spawn(function()
		local ok, index = pcall(function()
			return path:CheckOcclusionAsync(fromIndex)
		end)
		checksRunning -= 1
		if ok and index >= fromIndex then
			found(index)
		end
	end)
	return true
end

return PathComputer
