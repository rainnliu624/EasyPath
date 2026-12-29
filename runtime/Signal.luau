--!strict
-- A small typed event. Handlers are deferred, so they can safely call back into
-- the agent (including Destroy) without interrupting the step that fired them.

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Wait: (self: Signal<T...>) -> T...,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local Signal = {}
Signal.__index = Signal

local Connection = {}
Connection.__index = Connection

function Connection.Disconnect(self: any)
	if self.Connected then
		self.Connected = false
		self._signal._connections[self] = nil
	end
end

local function run(connection: any, ...: any)
	-- It may have been disconnected between firing and running.
	if connection.Connected then
		if connection._once then
			connection:Disconnect()
		end
		connection._handler(...)
	end
end

local function connect(signal: any, handler: any, once: boolean): any
	assert(type(handler) == "function", "EasyPath: event handler must be a function")
	local connection = setmetatable({
		Connected = true,
		_signal = signal,
		_handler = handler,
		_once = once,
	}, Connection)
	signal._connections[connection] = true
	return connection
end

function Signal.Connect(self: any, handler: any): any
	return connect(self, handler, false)
end

function Signal.Once(self: any, handler: any): any
	return connect(self, handler, true)
end

function Signal.Wait(self: any): ...any
	local thread = coroutine.running()
	connect(self, function(...)
		task.spawn(thread, ...)
	end, true)
	return coroutine.yield()
end

function Signal.Fire(self: any, ...: any)
	for connection in self._connections do
		task.defer(run, connection, ...)
	end
end

function Signal.DisconnectAll(self: any)
	for connection in table.clone(self._connections) do
		connection:Disconnect()
	end
end

return {
	new = function<T...>(): Signal<T...>
		return setmetatable({ _connections = {} }, Signal) :: any
	end,
}
