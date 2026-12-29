-- Runs the case modules in tests/Cases during Play, on the server:
--   require(game.ServerStorage.UnitTest.RunUnitTest)(filter, timeout)
-- t.test runs a case on its own; t.parallel runs it alongside the module's other
-- parallel cases. Returns totals and one line per failure.
local function format(value)
	return if type(value) == "string" then string.format("%q", value) else tostring(value)
end

local expect = {}
function expect.equal(actual, expected)
	if actual ~= expected then
		error(`expected {format(expected)}, got {format(actual)}`, 2)
	end
end
function expect.truthy(value, what)
	if not value then
		error(`expected truthy: {what or format(value)}`, 2)
	end
end
function expect.throws(fn, pattern)
	local ok, message = pcall(fn)
	if ok then
		error("expected the function to throw", 2)
	elseif pattern and not string.find(tostring(message), pattern, 1, true) then
		error(`expected an error containing {format(pattern)}, got {format(message)}`, 2)
	end
end

return function(filter, timeout)
	timeout = timeout or 30
	local result = { run = 0, passed = 0, failures = {} }
	local startedAt = os.clock()

	local function runCase(name, fn)
		result.run += 1
		local caseStart = os.clock()
		local done, ok, message = false, false, nil
		local thread = task.spawn(function()
			ok, message = xpcall(fn, function(e)
				return `{e}`
			end)
			done = true
		end)
		while not done and os.clock() - caseStart < timeout do
			task.wait()
		end
		if not done then
			pcall(task.cancel, thread)
			message = `timed out after {timeout}s`
		end
		local elapsed = string.format("%.2fs", os.clock() - caseStart)
		if ok then
			result.passed += 1
			print(`[PASS] {name} ({elapsed})`)
		else
			table.insert(result.failures, `{name} ({elapsed}): {message}`)
			warn(`[FAIL] {name} ({elapsed}) | {message}`)
		end
	end

	local modules = script.Parent.Cases:GetChildren()
	table.sort(modules, function(a, b)
		return a.Name > b.Name -- quick unit cases (V, S) before the world cases (A)
	end)
	for _, module in modules do
		local pending = 0
		local t = { expect = expect }
		local function wanted(name)
			return filter == nil or string.find(`{module.Name} {name}`, filter, 1, true) ~= nil
		end
		function t.test(name, fn)
			if wanted(name) then
				runCase(`{module.Name} > {name}`, fn)
			end
		end
		function t.parallel(name, fn)
			if wanted(name) then
				pending += 1
				task.spawn(function()
					runCase(`{module.Name} > {name}`, fn)
					pending -= 1
				end)
			end
		end
		require(module)(t)
		while pending > 0 do
			task.wait()
		end
	end
	result.seconds = os.clock() - startedAt
	print(`[SUMMARY] {result.passed}/{result.run} passed in {string.format("%.1f", result.seconds)}s`)
	return result
end
