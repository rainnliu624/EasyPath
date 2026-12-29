--!strict
-- The single description of every EasyPath setting. The runtime, the Studio
-- plugin and generated code all read this, so they can never disagree.

export type Kind = "number" | "boolean" | "costs"

export type Field = {
	Name: string,
	Kind: Kind,
	Default: any,
	Min: number?,
	Max: number?,
	AllowInfinite: boolean?,
	Integer: boolean?,
	-- True when changing the value means existing paths are out of date.
	AffectsPath: boolean?,
	Description: string,
}

local fields: { Field } = {
	{
		Name = "AgentRadius",
		Kind = "number",
		Default = 2,
		Min = 0.5,
		Max = 100,
		AffectsPath = true,
		Description = "Horizontal clearance the agent needs, in studs.",
	},
	{
		Name = "AgentHeight",
		Kind = "number",
		Default = 5,
		Min = 0.5,
		Max = 200,
		AffectsPath = true,
		Description = "Vertical clearance the agent needs, in studs.",
	},
	{
		Name = "AgentCanJump",
		Kind = "boolean",
		Default = true,
		AffectsPath = true,
		Description = "Whether paths and stuck recovery may use jumps.",
	},
	{
		Name = "AgentCanClimb",
		Kind = "boolean",
		Default = false,
		AffectsPath = true,
		Description = "Whether paths may climb TrussParts.",
	},
	{
		Name = "WaypointSpacing",
		Kind = "number",
		Default = 4,
		Min = 1,
		AllowInfinite = true,
		AffectsPath = true,
		Description = "Studs between intermediate waypoints. math.huge removes them.",
	},
	{
		Name = "Costs",
		Kind = "costs",
		Default = {},
		AffectsPath = true,
		Description = "Traversal cost by material name or PathfindingModifier label. math.huge forbids it.",
	},
	{
		Name = "AutoRepath",
		Kind = "boolean",
		Default = true,
		Description = "Recompute when the path ahead is blocked, and retry when no path is found.",
	},
	{
		Name = "RepathInterval",
		Kind = "number",
		Default = 0.5,
		Min = 0.1,
		Max = 60,
		Description = "Minimum seconds between automatic recomputes. A follower about to run out of path may go sooner.",
	},
	{
		Name = "RepathDistance",
		Kind = "number",
		Default = 4,
		Min = 0.5,
		Max = 500,
		Description = "How far a followed target must move before the path is recomputed.",
	},
	{
		Name = "ArrivalDistance",
		Kind = "number",
		Default = 2,
		Min = 1,
		Max = 100,
		Description = "Distance from the destination that counts as reached.",
	},
	{
		Name = "FollowDistance",
		Kind = "number",
		Default = 5,
		Min = 1,
		Max = 500,
		Description = "Distance kept from a followed target.",
	},
	{
		Name = "WaypointTimeout",
		Kind = "number",
		Default = 4,
		Min = 0.5,
		Max = 120,
		Description = "Seconds allowed per waypoint beyond the expected travel time.",
	},
	{
		Name = "StuckRecovery",
		Kind = "boolean",
		Default = true,
		Description = "Try to free a stuck agent before failing.",
	},
	{
		Name = "StuckTime",
		Kind = "number",
		Default = 1.5,
		Min = 0.25,
		Max = 60,
		Description = "Seconds without progress before the agent counts as stuck.",
	},
	{
		Name = "StuckDistance",
		Kind = "number",
		Default = 1.5,
		Min = 0.1,
		Max = 50,
		Description = "Studs of progress along the path expected within StuckTime.",
	},
	{
		Name = "MaxRecoveryAttempts",
		Kind = "number",
		Default = 3,
		Min = 0,
		Max = 20,
		Integer = true,
		Description = "Recoveries, and retries after NoPath, allowed before navigation fails.",
	},
	{
		Name = "ServerOwnership",
		Kind = "boolean",
		Default = true,
		Description = "Keep the NPC's physics on the server. Only applies to agents created on the server.",
	},
	{
		Name = "Debug",
		Kind = "boolean",
		Default = false,
		Description = "Publish live state for the EasyPath plugin. Ignored outside Studio.",
	},
}

local byName: { [string]: Field } = {}
for _, field in fields do
	byName[field.Name] = field
end

return table.freeze({
	-- Bump when a field is renamed, removed or changes meaning.
	Version = 1,
	Fields = fields,
	ByName = byName,
})
