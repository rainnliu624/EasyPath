--!strict
local Schema = require(script.Parent.Schema)

-- Returns a fresh table of every setting at its default value.
return function(): { [string]: any }
	local defaults = {}
	for _, field in Schema.Fields do
		defaults[field.Name] = if type(field.Default) == "table"
			then table.clone(field.Default)
			else field.Default
	end
	return defaults
end
