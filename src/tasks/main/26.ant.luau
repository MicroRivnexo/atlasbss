const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const RunService = require("@s/services").RunService
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Field = require("@s/movement/field")
const Toys = require("@s/features/toys")
const Farm = require("@s/tasks").Farm

const RETRY_COOLDOWN = 60
const BUY_RETRY_COOLDOWN = 300

local retry_at = 0
local buy_retry_at = 0

const function find_toy(name: string): (Instance?, BasePart?)
	const toy = workspace.Toys:FindFirstChild(name)
	const platform = if toy then toy:FindFirstChild("Platform") else nil
	if toy and platform and platform:IsA("BasePart") then
		return toy, platform
	end
	return nil, nil
end

const function try_buy_pass(): boolean
	if not StateConfig.ant_buy_pass or State.Bees < 20 or os.clock() < buy_retry_at then
		return false
	end

	const data = Remotes.Cache()
	const tickets = data.Eggs.Ticket or 0
	const passes = data.Eggs.AntPass or 0
	if tickets < 10 or passes >= 10 then
		return false
	end

	const toy, platform = find_toy("Ant Pass Dispenser")
	if not toy or not platform then
		return false
	end

	buy_retry_at = os.clock() + BUY_RETRY_COOLDOWN
	return Toys.DoToy("Ant Pass Dispenser", { Instance = toy, Position = platform.Position })
end

const function in_ant_challenge(): boolean
	return Field.Find(State.Root.Position) == "Ant Field" or Remotes.GetBuffInfo("Ant Challenge") ~= nil
end

Manager.Add("antchallenge", function()
	if not StateConfig.ant then
		Manager.EnabledTasks.antchallenge = nil
		return true
	end

	if os.clock() < retry_at then
		return true
	end

	const toy, platform = find_toy("Ant Challenge")
	if not toy or not platform then
		return true
	end

	const busy = toy:FindFirstChild("Busy")
	if busy and busy:IsA("BoolValue") and busy.Value then
		return true
	end

	const data = Remotes.Cache()
	if (data.Eggs.AntPass or 0) < 1 then
		if not try_buy_pass() then
			return true
		end
		if (Remotes.Cache().Eggs.AntPass or 0) < 1 then
			return true
		end
	end

	const console = assert(State.Console)
	console.Status(nil, "Starting Ant Challenge")

	if not Movement.Move(platform.Position, "Ant Challenge") then
		retry_at = os.clock() + RETRY_COOLDOWN
		return false
	end

	task.wait(1.5)
	if busy and busy:IsA("BoolValue") and busy.Value then
		return true
	end

	Remotes.Button("Toys", false, toy)

	const start_wait = os.clock() + 4
	while not in_ant_challenge() and not Context.Cancelled and os.clock() < start_wait do
		RunService.Heartbeat:Wait()
	end

	if not in_ant_challenge() then
		retry_at = os.clock() + RETRY_COOLDOWN
		return true
	end

	Field.Set("Ant Field", true)
	console.Status(true, "Farming Ant Challenge")

	const deadline = os.clock() + 300
	while
		in_ant_challenge()
		and State.Humanoid.Health > 0
		and not Context.Cancelled
		and os.clock() < deadline
		and RunService.Heartbeat:Wait()
	do
		Farm()
	end

	retry_at = os.clock() + 5
	return not Context.Cancelled
end)

const function refresh()
	retry_at = 0
	Manager.Cancel("antchallenge", StateConfig.ant, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("ant", refresh)
return nil
