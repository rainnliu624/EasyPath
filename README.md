# EasyPath

NPC navigation for Roblox on top of `PathfindingService`: walking, following,
patrolling and wandering, with repathing, stuck recovery and one shared
computation budget. Typed Luau, no dependencies.

```lua
local EasyPath = require(game.ReplicatedStorage.Packages.EasyPath)

local agent = EasyPath.new(workspace.Guard, {
	AgentRadius = 2,
	Costs = { Water = math.huge, Mud = 5 },
})

agent.Reached:Connect(function(position) print("Arrived at", position) end)
agent.Failed:Connect(function(reason, message) warn(reason, message) end)

agent:MoveTo(workspace.Destination.Position)
```

## Install

### Option 1: Download the model (recommended)

1. Download [EasyPath.rbxm](https://github.com/rainnliu624/EasyPath/releases/latest/download/EasyPath.rbxm)
   from the [latest release](https://github.com/rainnliu624/EasyPath/releases/latest).
2. In Studio, add a Folder named `Packages` to `ReplicatedStorage`.
3. Drag the file into Studio and move `EasyPath` into that folder.

### Option 2: Rojo

Clone this repository and point your project at `default.project.json`, or build
the model yourself:

```sh
rojo build default.project.json -o EasyPath.rbxm
```

`place.project.json` builds a baseplate with the library already installed.

### Requirements

Create agents from a server Script. The model needs a Humanoid, a
HumanoidRootPart or PrimaryPart, and an unanchored root.

## Agent

| Method | |
|---|---|
| `EasyPath.new(model, config?, options?)` | One agent per model. Errors on an invalid model or setting. |
| `agent:MoveTo(position)` | Walk to a position. |
| `agent:Follow(target)` | Follow a BasePart, Model or Player until stopped. |
| `agent:Patrol(points, { Loop, Wait, Order }?)` | Points are Vector3s, BaseParts, Attachments or `{ Position, Wait }`. Order is `"Forward"`, `"PingPong"` or `"Random"`. Unreachable points are skipped. |
| `agent:Wander(area, { MinWait, MaxWait }?)` | Area is a BasePart or `{ Center, Radius }`. |
| `agent:Return()`, `agent:SetHome(position)` | Home starts as the position at creation. |
| `agent:Pause()`, `agent:Resume()`, `agent:Stop()` | Pausing also freezes every timer. |
| `agent:Recompute()` | Request a new path now. |
| `agent:GetState()`, `agent:GetPath()`, `agent:GetConfig()` | |
| `agent:SetConfig(changes)` | Changes only the settings given. `Costs` is replaced as a whole. |
| `agent:Destroy()` | Automatic when the model is destroyed. Call it yourself if you only unparent the model. |

A new command replaces the current one. A failed agent can be given new commands.

| Event | Arguments |
|---|---|
| `Reached` | `position, patrolIndex?`. Also fires at each patrol and wander point, and when a follower catches up. |
| `Blocked` | `waypointIndex`, for obstacles ahead only |
| `Failed` | `reason, message` |
| `StateChanged` | `state, previousState` |

**States:** Idle, Recalculating, Navigating, Following, Waiting, Stuck, Paused, Failed, Destroyed

**Failure reasons:** NoPath, ComputeError, ComputeTimeout, Blocked, Stuck, TargetLost, NoReachablePoint, RootAnchored, Died, ModelRemoved

## Settings

| Setting | Default | |
|---|---|---|
| `AgentRadius`, `AgentHeight` | 2, 5 | Clearance in studs |
| `AgentCanJump`, `AgentCanClimb` | true, false | |
| `WaypointSpacing` | 4 | `math.huge` removes intermediate waypoints |
| `Costs` | `{}` | By material name or PathfindingModifier label |
| `AutoRepath` | true | Repath when blocked, and retry after NoPath |
| `RepathInterval`, `RepathDistance` | 0.5, 4 | Limits on automatic repathing |
| `ArrivalDistance`, `FollowDistance` | 2, 5 | |
| `WaypointTimeout` | 4 | Seconds beyond the expected travel time |
| `StuckRecovery`, `StuckTime`, `StuckDistance` | true, 1.5, 1.5 | |
| `MaxRecoveryAttempts` | 3 | Recoveries without progress, or NoPath retries, before failing |
| `ServerOwnership` | true | Keep the NPC's physics on the server |
| `Debug` | false | Publish live state for the plugin (Studio only) |

`shared/Schema.luau` holds the ranges and descriptions.

## Module functions

- `EasyPath.GetAgent(model)`
- `EasyPath.ComputePathAsync(start, goal, config?)`: one path without an agent. Works in edit mode.
- `EasyPath.CheckConfig(config)`: list of problems, empty when valid.
- `EasyPath.SetBudget({ MaxConcurrent = 8, MaxPerSecond = 60, MinAgentInterval = 0.1 })`
- `EasyPath.GetStats()`

To drive something other than a Humanoid, pass `{ Mover = yourMover }` as the
third argument of `EasyPath.new`; see `Mover` in `runtime/Types.luau`.

## Engine behaviour to know about

- New obstacles are noticed after the engine rebuilds its navigation mesh, which
  took about two seconds in testing. Until then an NPC may walk up to them.
- A truss is only climbable when its top is level with the ledge.
- PathfindingLinks with custom actions are not handled.

## Development

`rojo build dev.project.json -o build/EasyPathDev.rbxlx` makes a place with the
library, tests and an example. Start Play, then on the server run:

```lua
require(game.ServerStorage.UnitTest.RunUnitTest)()
```

## License

[MIT](LICENSE)
