--!strict
-- EasyPath: NPC navigation on top of PathfindingService.
--
--   local agent = EasyPath.new(workspace.Guard, { AgentRadius = 2 })
--   agent:MoveTo(workspace.Destination.Position)
local Agent = require(script.Agent)
local Config = require(script.Config)
local PathComputer = require(script.PathComputer)
local Scheduler = require(script.Scheduler)
local Schema = require(script.Shared.Schema)
local Types = require(script.Types)
local Validation = require(script.Shared.Validation)

export type Agent = Types.Agent
export type AgentOptions = Types.AgentOptions
export type Budget = Types.Budget
export type Config = Types.Config
export type FailureReason = Types.FailureReason
export type FollowTarget = Types.FollowTarget
export type Mover = Types.Mover
export type PathResult = Types.PathResult
export type PatrolOptions = Types.PatrolOptions
export type PatrolPoint = Types.PatrolPoint
export type State = Types.State
export type Stats = Types.Stats
export type WanderArea = Types.WanderArea
export type WanderOptions = Types.WanderOptions

local EasyPath = {
	Version = "0.1.0",
	SchemaVersion = Schema.Version,
}

-- Creates an agent for a model. Errors if the model or configuration is invalid.
function EasyPath.new(model: Model, config: Types.Config?, options: Types.AgentOptions?): Types.Agent
	return Agent.new(model, config, options)
end

-- Returns the agent controlling a model, if there is one.
function EasyPath.GetAgent(model: Model): Types.Agent?
	return Agent.Get(model)
end

-- Computes a path without an agent. Yields. Also works in edit mode.
function EasyPath.ComputePathAsync(start: Vector3, goal: Vector3, config: Types.Config?): Types.PathResult
	return PathComputer.ComputeAsync(start, goal, Config.Resolve(config))
end

-- Returns every problem in a configuration. An empty list means it is valid.
function EasyPath.CheckConfig(config: any): { string }
	return Validation.Check(config)
end

-- Changes the computation budget that all agents share.
function EasyPath.SetBudget(budget: Types.Budget)
	Scheduler.SetBudget(budget)
end

function EasyPath.GetStats(): Types.Stats
	return Agent.GetStats()
end

return table.freeze(EasyPath)
