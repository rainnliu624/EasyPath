--!strict
-- The engine accepts nonsense such as a negative radius without complaint, so
-- every value is checked here before it reaches PathfindingService.
local Schema = require(script.Parent.Schema)

local Validation = {}

local function checkNumber(field: Schema.Field, value: any): string?
	local name = field.Name
	if type(value) ~= "number" or value ~= value then
		return `{name} must be a number, got {if value ~= value then "NaN" else typeof(value)}`
	end
	if value == math.huge and field.AllowInfinite then
		return nil
	end
	if field.Min and value < field.Min then
		return `{name} must be at least {field.Min}, got {value}`
	end
	if value == math.huge or (field.Max and value > field.Max) then
		return `{name} must be at most {field.Max or "a finite number"}, got {value}`
	end
	if field.Integer and value % 1 ~= 0 then
		return `{name} must be a whole number, got {value}`
	end
	return nil
end

local function checkCosts(value: any): string?
	if type(value) ~= "table" then
		return `Costs must be a table, got {typeof(value)}`
	end
	for key, cost in value do
		if type(key) ~= "string" then
			return `Costs keys must be material names or modifier labels, got {typeof(key)}`
		end
		if type(cost) ~= "number" or cost ~= cost or cost < 0 then
			return `Costs.{key} must be a number of 0 or more, got {tostring(cost)}`
		end
	end
	return nil
end

-- Returns the problem with one setting, or nil when it is valid.
function Validation.CheckField(name: string, value: any): string?
	local field = Schema.ByName[name]
	if not field then
		return `Unknown setting "{name}"`
	end
	if field.Kind == "number" then
		return checkNumber(field, value)
	elseif field.Kind == "costs" then
		return checkCosts(value)
	elseif type(value) ~= "boolean" then
		return `{name} must be true or false, got {typeof(value)}`
	end
	return nil
end

-- Returns every problem in a partial configuration. Empty means valid.
function Validation.Check(config: any): { string }
	if type(config) ~= "table" then
		return { `Configuration must be a table, got {typeof(config)}` }
	end
	local problems = {}
	for name, value in config do
		local problem = Validation.CheckField(tostring(name), value)
		if problem then
			table.insert(problems, problem)
		end
	end
	table.sort(problems)
	return problems
end

return table.freeze(Validation)
