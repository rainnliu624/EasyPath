--!strict
-- Publishes live agent state for the Studio plugin. A plugin cannot read a
-- running game's module state, so everything goes through plain instances:
--
--   ReplicatedStorage.EasyPathDebug            SchemaVersion, and Stats as JSON
--     <agent>  (Configuration)                 one attribute per live value
--       Model  (ObjectValue)                   the NPC
--
-- Attributes: State, Behaviour, WaypointIndex, WaypointCount, PathLength,
-- ComputeTime, Computes, Recoveries, BlockedCount, AgentRadius, AgentHeight, Destination,
-- Path (JSON list of [x, y, z, jump, label]) and Events (JSON list of
-- [clock, kind, detail], oldest first).
--
-- Bridges are only ever created in a running Studio session.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "EasyPathDebug"
local PROTOCOL_VERSION = 1
local MAX_EVENTS = 50
local UPDATE_INTERVAL = 0.2

local Bridge = {}
Bridge.__index = Bridge

type Fields = {
	_node: Configuration,
	_events: { { any } },
	_eventsDirty: boolean,
	_nextUpdate: number,
}
export type Bridge = typeof(setmetatable({} :: Fields, Bridge))

function Bridge.IsAvailable(): boolean
	return RunService:IsStudio() and RunService:IsRunning()
end

local function getFolder(): Instance
	-- Client-side agents get their own folder so they never write into the
	-- server's replicated one.
	local name = if RunService:IsServer() then FOLDER_NAME else FOLDER_NAME .. "Client"
	local folder = ReplicatedStorage:FindFirstChild(name)
	if not folder then
		local created = Instance.new("Folder")
		created.Name = name
		created:SetAttribute("SchemaVersion", PROTOCOL_VERSION)
		created.Parent = ReplicatedStorage
		return created
	end
	return folder
end

function Bridge.new(model: Model): Bridge
	local node = Instance.new("Configuration")
	node.Name = model.Name
	local reference = Instance.new("ObjectValue")
	reference.Name = "Model"
	reference.Value = model
	reference.Parent = node
	node.Parent = getFolder()
	return setmetatable({ _node = node, _events = {}, _eventsDirty = false, _nextUpdate = 0 }, Bridge)
end

function Bridge.Log(self: Bridge, kind: string, detail: string?)
	table.insert(self._events, { math.round(os.clock() * 1000) / 1000, kind, detail or "" })
	if #self._events > MAX_EVENTS then
		table.remove(self._events, 1)
	end
	self._eventsDirty = true
end

function Bridge.SetPath(self: Bridge, waypoints: { PathWaypoint })
	local encoded = table.create(#waypoints)
	for _, waypoint in waypoints do
		local position = waypoint.Position
		table.insert(
			encoded,
			{
				math.round(position.X * 100) / 100,
				math.round(position.Y * 100) / 100,
				math.round(position.Z * 100) / 100,
				waypoint.Action == Enum.PathWaypointAction.Jump,
				waypoint.Label,
			} :: { any }
		)
	end
	self._node:SetAttribute("Path", HttpService:JSONEncode(encoded))
end

-- Writes the current values, at most five times a second unless forced.
function Bridge.Publish(self: Bridge, values: () -> { [string]: any }, stats: () -> any, force: boolean?)
	local now = os.clock()
	if not force and now < self._nextUpdate then
		return
	end
	self._nextUpdate = now + UPDATE_INTERVAL
	for name, value in values() do
		self._node:SetAttribute(name, value)
	end
	if self._eventsDirty then
		self._eventsDirty = false
		self._node:SetAttribute("Events", HttpService:JSONEncode(self._events))
	end
	local folder = self._node.Parent
	if folder then
		folder:SetAttribute("Stats", HttpService:JSONEncode(stats()))
	end
end

function Bridge.Destroy(self: Bridge)
	local folder = self._node.Parent
	self._node:Destroy()
	if folder and #folder:GetChildren() == 0 then
		folder:Destroy()
	end
end

return Bridge
