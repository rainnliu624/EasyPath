--!strict
local Shared = script.Parent.Shared
local Defaults = require(Shared.Defaults)
local Schema = require(Shared.Schema)
local Types = require(script.Parent.Types)
local Validation = require(Shared.Validation)

local Config = {}

local function assertValid(config: any, level: number)
	local problems = Validation.Check(config)
	if #problems > 0 then
		error(`EasyPath: invalid configuration\n  - {table.concat(problems, "\n  - ")}`, level + 1)
	end
end

local function copyInto(target: any, source: any)
	for name, value in source do
		target[name] = if type(value) == "table" then table.clone(value) else value
	end
end

-- Fills a partial configuration with defaults. Errors on invalid settings.
function Config.Resolve(config: Types.Config?): Types.ResolvedConfig
	local resolved = Defaults()
	if config ~= nil then
		assertValid(config, 3)
		copyInto(resolved, config)
	end
	return resolved :: any
end

-- Applies changes in place. Returns whether existing paths are now out of date.
function Config.Apply(current: Types.ResolvedConfig, changes: Types.Config): boolean
	assertValid(changes, 3)
	local affectsPath = false
	for name in changes :: any do
		if Schema.ByName[name].AffectsPath then
			affectsPath = true
		end
	end
	copyInto(current, changes)
	return affectsPath
end

function Config.Copy(config: Types.ResolvedConfig): Types.ResolvedConfig
	local copy = {}
	copyInto(copy, config)
	return copy :: any
end

return Config
