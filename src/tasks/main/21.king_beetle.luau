const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")

const SPAWN_POS = Vector3.new(182, 9, 150)
const RETRY_COOLDOWN = 600
const FIGHT_TIMEOUT = 300

const PATROL_POINTS = {
	Vector3.new(132, 5, 160),
	Vector3.new(122, 5, 180),
	Vector3.new(132, 5, 220),
	Vector3.new(182, 5, 240),
	Vector3.new(232, 5, 220),
	Vector3.new(242, 5, 180),
	Vector3.new(232, 5, 160),
	Vector3.new(182, 5, 150),
}

local retry_at = 0

Manager.Add("king_beetle", function()
	if not StateConfig.king_beetle then
		Manager.EnabledTasks.king_beetle = nil
		return true
	end

	if os.clock() < retry_at or not Remotes.IsMobReady("KingBeetle") then
		return true
	end

	if StateConfig.baby_love and not Remotes.GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Killing King Beetle")

	if not Movement.Move(SPAWN_POS, "King Beetle") then
		retry_at = os.clock() + RETRY_COOLDOWN
		return false
	end

	const wait_end = os.clock() + 3
	while not Items.KingBeetle and not Context.Cancelled and os.clock() < wait_end do
		RunService.Heartbeat:Wait()
	end

	const boss = Items.KingBeetle
	if not boss then
		retry_at = os.clock() + RETRY_COOLDOWN
		return true
	end

	local index = 1
	const deadline = os.clock() + FIGHT_TIMEOUT
	while boss.Parent and State.Humanoid.Health > 0 and not Context.Cancelled and os.clock() < deadline do
		const target = PATROL_POINTS[index]
		index = (index % #PATROL_POINTS) + 1

		State.Humanoid:MoveTo(target)
		const step_end = os.clock() + 1.2
		while
			boss.Parent
			and State.Humanoid.Health > 0
			and not Context.Cancelled
			and os.clock() < step_end
			and (State.Root.Position - target).Magnitude > 8
		do
			RunService.Heartbeat:Wait()
		end
	end

	retry_at = os.clock() + RETRY_COOLDOWN
	return not Context.Cancelled
end)

const function refresh()
	retry_at = 0
	Manager.Cancel("king_beetle", StateConfig.king_beetle, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("king_beetle", refresh)
return nil
