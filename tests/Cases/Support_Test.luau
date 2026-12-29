return function(t)
	local package = game.ReplicatedStorage.Packages.EasyPath
	local Scheduler = require(package.Scheduler)
	local Signal = require(package.Signal)
	local StuckDetector = require(package.StuckDetector)
	local expect = t.expect

	local function result(success)
		return { Success = success, Waypoints = {}, Length = 0, Duration = 0.01, Goal = Vector3.zero }
	end

	t.test("signal delivers, disconnects and waits", function()
		local signal = Signal.new()
		local seen = {}
		local connection = signal:Connect(function(value)
			table.insert(seen, value)
		end)
		signal:Once(function(value)
			table.insert(seen, value * 10)
		end)
		signal:Fire(1)
		task.wait()
		signal:Fire(2)
		task.wait()
		connection:Disconnect()
		signal:Fire(3)
		task.wait()
		table.sort(seen)
		expect.equal(table.concat(seen, ","), "1,2,10")
		task.delay(0.05, function()
			signal:Fire(7)
		end)
		expect.equal(signal:Wait(), 7)
	end)

	t.test("stuck detector follows progress, not speed", function()
		local detector = StuckDetector.new()
		detector:Reset(0, 100)
		-- Steady progress.
		for step = 1, 30 do
			expect.equal(detector:Update(step * 0.1, 100 - step * 1.6, 16, 1.5, 1.5), false)
		end
		-- Jittering in place.
		local stuckAt
		for step = 31, 60 do
			if detector:Update(step * 0.1, 52 + step % 2, 16, 1.5, 1.5) then
				stuckAt = step * 0.1
				break
			end
		end
		expect.truthy(stuckAt and stuckAt >= 4.4 and stuckAt <= 4.7, `stuck at {stuckAt}`)
	end)

	t.test("stuck detector allows slow and frozen agents", function()
		local detector = StuckDetector.new()
		detector:Reset(0, 100)
		for step = 1, 50 do
			expect.equal(detector:Update(step * 0.1, 100 - step * 0.05, 0.5, 1.5, 1.5), false)
		end
		for step = 51, 100 do
			expect.equal(detector:Update(step * 0.1, 97.5, 0, 1.5, 1.5), false)
		end
	end)

	t.test("scheduler respects concurrency and serves everyone", function()
		Scheduler.SetBudget({ MaxConcurrent = 2 })
		local now, peak, done = 0, 0, 0
		for _ = 1, 8 do
			Scheduler.Request({}, function()
				now += 1
				peak = math.max(peak, now)
				task.wait(0.03)
				now -= 1
				return result(true)
			end, function()
				done += 1
			end)
		end
		while done < 8 do
			task.wait()
		end
		Scheduler.SetBudget({ MaxConcurrent = 8 })
		expect.equal(peak, 2)
		expect.equal(done, 8)
	end)

	t.test("scheduler throttles one agent, replaces and cancels", function()
		local key, starts, finished = {}, {}, {}
		local function request(name)
			return Scheduler.Request(key, function()
				table.insert(starts, os.clock())
				return result(true)
			end, function()
				table.insert(finished, name)
			end)
		end
		request("first")
		request("replaced")
		request("second")
		while #finished < 2 do
			task.wait()
		end
		expect.equal(table.concat(finished, ","), "first,second")
		expect.truthy(starts[2] - starts[1] >= 0.1, "throttled")
		request("third")
		while #finished < 3 do
			task.wait()
		end
		request("cancelled")() -- still throttled, so it has not started
		task.wait(0.3)
		expect.equal(table.concat(finished, ","), "first,second,third")
	end)

	t.test("scheduler survives failing work", function()
		local reason
		Scheduler.Request({}, function()
			error("boom")
		end, function(value)
			reason = value.Reason
		end)
		task.wait(0.05)
		expect.equal(reason, "ComputeError")
		expect.equal(Scheduler.GetStats().Running, 0)
		expect.throws(function()
			Scheduler.SetBudget({ MaxConcurrent = 0 })
		end, "MaxConcurrent")
	end)
end
