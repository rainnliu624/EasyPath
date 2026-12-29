--!strict
local Types = require(script.Parent.Parent.Types)

local MoveTo = {}
MoveTo.__index = MoveTo

-- Also used by Return, which is a MoveTo with a different name.
function MoveTo.new(host: Types.Host, destination: Vector3, name: string?): Types.Behaviour
	return setmetatable({ Name = name or "MoveTo", _host = host, _destination = destination }, MoveTo) :: any
end

function MoveTo.Start(self: any)
	self._host.Go(self._destination)
end

function MoveTo.Arrived(self: any, position: Vector3)
	self._host.Finish()
	self._host.FireReached(position)
end

function MoveTo.Failed(self: any, reason: Types.FailureReason, message: string)
	self._host.Fail(reason, message)
end

return MoveTo
