const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer

const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Pathfind = require("@s/movement/pathfinding").Pathfind

const SPAWN_POS = Vector3.new(182, 9, 150)
const FAIL_RETRY = 30
const KILL_COOLDOWN = 60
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

const function find_boss(): Model?
	if Items.KingBeetle and Items.KingBeetle.Parent then
		return Items.KingBeetle
	end

	for _, child in workspace.Monsters:GetChildren() do
		if child:IsA("Model") and string.find(child.Name, "King Beetle", 1, true) then
			const target = child:FindFirstChild("Target")
			if target and target:IsA("ObjectValue") and target.Value == Player then
				return child
			end
		end
	end

	return nil
end

const function walk_to_spawn(pos: Vector3): boolean
	if not Movement.GummyLeave() then
		return false
	end

	Pathfind(pos, "King Beetle")
	if Context.Cancelled then
		return false
	end

	-- Walk the final studs directly onto the trigger spot in case Pathfind stopped short
	const walk_end = os.clock() + 4
	while
		(State.Root.Position - pos).Magnitude > 6
		and not Context.Cancelled
		and State.Humanoid.Health > 0
		and os.clock() < walk_end
	do
		State.Humanoid:MoveTo(pos)
		RunService.Heartbeat:Wait()
	end

	return not Context.Cancelled
end

Manager.Add("king_beetle", function()
	if not StateConfig.king_beetle then
		Manager.EnabledTasks.king_beetle = nil
		return true
	end

	if os.clock() < retry_at or not Remotes.IsMobReady("King Beetle Cave") then
		return true
	end

	if StateConfig.baby_love and not Remotes.GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Killing King Beetle")

	if not walk_to_spawn(SPAWN_POS) then
		retry_at = os.clock() + FAIL_RETRY
		return false
	end

	local boss: Model?
	const wait_end = os.clock() + 6
	while not boss and not Context.Cancelled and os.clock() < wait_end do
		boss = find_boss()
		if not boss then
			State.Humanoid:MoveTo(SPAWN_POS)
			RunService.Heartbeat:Wait()
		end
	end

	if not boss then
		retry_at = os.clock() + FAIL_RETRY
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

	retry_at = os.clock() + KILL_COOLDOWN
	return not Context.Cancelled
end)

const function refresh()
	retry_at = 0
	Manager.Cancel("king_beetle", StateConfig.king_beetle, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("king_beetle", refresh)
return nil
