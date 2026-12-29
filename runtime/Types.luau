--!strict
local Signal = require(script.Parent.Signal)

export type Config = {
	AgentRadius: number?,
	AgentHeight: number?,
	AgentCanJump: boolean?,
	AgentCanClimb: boolean?,
	WaypointSpacing: number?,
	Costs: { [string]: number }?,
	AutoRepath: boolean?,
	RepathInterval: number?,
	RepathDistance: number?,
	ArrivalDistance: number?,
	FollowDistance: number?,
	WaypointTimeout: number?,
	StuckRecovery: boolean?,
	StuckTime: number?,
	StuckDistance: number?,
	MaxRecoveryAttempts: number?,
	ServerOwnership: boolean?,
	Debug: boolean?,
}

export type ResolvedConfig = {
	AgentRadius: number,
	AgentHeight: number,
	AgentCanJump: boolean,
	AgentCanClimb: boolean,
	WaypointSpacing: number,
	Costs: { [string]: number },
	AutoRepath: boolean,
	RepathInterval: number,
	RepathDistance: number,
	ArrivalDistance: number,
	FollowDistance: number,
	WaypointTimeout: number,
	StuckRecovery: boolean,
	StuckTime: number,
	StuckDistance: number,
	MaxRecoveryAttempts: number,
	ServerOwnership: boolean,
	Debug: boolean,
}

export type State =
	"Idle"
	| "Recalculating" -- waiting for a path, not moving
	| "Navigating"
	| "Following"
	| "Waiting" -- between patrol points, wander points, or next to a followed target
	| "Stuck" -- running a recovery manoeuvre
	| "Paused"
	| "Failed"
	| "Destroyed"

export type FailureReason =
	"NoPath" -- the engine found no route
	| "ComputeError" -- the engine raised an error; see the message
	| "ComputeTimeout"
	| "Blocked" -- the route kept being blocked without progress
	| "Stuck"
	| "TargetLost"
	| "NoReachablePoint" -- patrol or wander ran out of usable points
	| "RootAnchored"
	| "Died"
	| "ModelRemoved"

-- Moves the body. Supply your own to drive something other than a Humanoid.
export type Mover = {
	MoveTo: (self: any, position: Vector3, climbing: boolean) -> (),
	Jump: (self: any) -> (),
	Stop: (self: any) -> (),
	GetPosition: (self: any) -> Vector3,
	GetFeetPosition: (self: any) -> Vector3,
	GetSpeed: (self: any) -> number,
	IsGrounded: (self: any) -> boolean,
	-- Why the body cannot move at all, or nil.
	GetProblem: (self: any) -> FailureReason?,
}

export type AgentOptions = {
	Mover: Mover?,
}

export type FollowTarget = BasePart | Model | Player

export type PatrolPoint = Vector3 | BasePart | Attachment | { Position: Vector3, Wait: number? }

export type PatrolOptions = {
	Loop: boolean?, -- default true
	Wait: number?, -- seconds at each point, default 0
	Order: ("Forward" | "PingPong" | "Random")?, -- default "Forward"
}

export type WanderArea = BasePart | { Center: Vector3, Radius: number }

export type WanderOptions = {
	MinWait: number?, -- default 1
	MaxWait: number?, -- default 3
}

export type PathResult = {
	Success: boolean,
	Reason: FailureReason?,
	Message: string?,
	Path: Path?,
	Waypoints: { PathWaypoint },
	Length: number,
	Duration: number, -- seconds
	Goal: Vector3,
}

export type Budget = {
	MaxConcurrent: number?,
	MaxPerSecond: number?,
	MinAgentInterval: number?,
}

export type Stats = {
	Agents: number,
	ActiveAgents: number,
	StuckAgents: number,
	QueuedComputes: number,
	RunningComputes: number,
	TotalComputes: number,
	FailedComputes: number,
	AverageComputeTime: number, -- seconds
}

export type Agent = {
	Model: Model,
	-- (position, patrolIndex) patrolIndex is nil unless patrolling.
	Reached: Signal.Signal<Vector3, number?>,
	Blocked: Signal.Signal<number>,
	Failed: Signal.Signal<FailureReason, string>,
	StateChanged: Signal.Signal<State, State>,

	MoveTo: (self: Agent, destination: Vector3) -> (),
	Follow: (self: Agent, target: FollowTarget) -> (),
	Patrol: (self: Agent, waypoints: { PatrolPoint }, options: PatrolOptions?) -> (),
	Wander: (self: Agent, area: WanderArea, options: WanderOptions?) -> (),
	Return: (self: Agent) -> (),
	SetHome: (self: Agent, position: Vector3) -> (),
	Pause: (self: Agent) -> (),
	Resume: (self: Agent) -> (),
	Stop: (self: Agent) -> (),
	Recompute: (self: Agent) -> (),
	GetState: (self: Agent) -> State,
	GetPath: (self: Agent) -> { PathWaypoint },
	GetConfig: (self: Agent) -> ResolvedConfig,
	SetConfig: (self: Agent, config: Config) -> (),
	Destroy: (self: Agent) -> (),
}

-- What a behaviour may do to its agent.
export type Host = {
	Config: ResolvedConfig,
	Mover: Mover,
	Model: Model,
	GetClock: () -> number,
	-- stopDistance defaults to ArrivalDistance. retry = false fails on the first NoPath.
	Go: (goal: Vector3, options: { StopDistance: number?, Following: boolean?, Retry: boolean? }?) -> (),
	UpdateGoal: (goal: Vector3) -> (),
	Halt: () -> (),
	SetState: (state: State) -> (),
	FireReached: (position: Vector3, index: number?) -> (),
	Finish: () -> (),
	Fail: (reason: FailureReason, message: string) -> (),
	Log: (kind: string, detail: string?) -> (),
}

export type Behaviour = {
	Name: string,
	Start: (self: any) -> (),
	Step: ((self: any) -> ())?,
	Arrived: (self: any, position: Vector3) -> (),
	Failed: (self: any, reason: FailureReason, message: string) -> (),
}

return nil
