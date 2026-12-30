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

const SPAWN_POS = Vector3.new(403, 7, -37)
const FAIL_RETRY = 30
const KILL_COOLDOWN = 60
const FIGHT_TIMEOUT = 300
const SAFE_DISTANCE = 25

local retry_at = 0

const function find_boss(): Model?
	if Items.TunnelBear and Items.TunnelBear.Parent then
		return Items.TunnelBear
	end

	for _, child in workspace.Monsters:GetChildren() do
		if child:IsA("Model") and string.find(child.Name, "Tunnel Bear", 1, true) then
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

	Pathfind(pos, "Tunnel Bear")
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

Manager.Add("tunnel_bear", function()
	if not StateConfig.tunnel_bear then
		Manager.EnabledTasks.tunnel_bear = nil
		return true
	end

	if os.clock() < retry_at or not Remotes.IsMobReady("TunnelBear") then
		return true
	end

	if StateConfig.baby_love and not Remotes.GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Killing Tunnel Bear")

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

	const boss_root = if boss then boss:FindFirstChild("HumanoidRootPart") else nil
	if not boss or not boss_root or not boss_root:IsA("BasePart") then
		retry_at = os.clock() + FAIL_RETRY
		return true
	end

	const deadline = os.clock() + FIGHT_TIMEOUT
	while
		boss.Parent
		and boss_root.Parent
		and State.Humanoid.Health > 0
		and not Context.Cancelled
		and os.clock() < deadline
	do
		const dist = (State.Root.Position - boss_root.Position).Magnitude
		if dist < SAFE_DISTANCE then
			const away = Vector3.new(math.max(State.Root.Position.X - 18, 290), State.Root.Position.Y, -37)
			State.Humanoid:MoveTo(away)
		end

		RunService.Heartbeat:Wait()
	end

	retry_at = os.clock() + KILL_COOLDOWN
	return not Context.Cancelled
end)

const function refresh()
	retry_at = 0
	Manager.Cancel("tunnel_bear", StateConfig.tunnel_bear, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("tunnel_bear", refresh)
return nil
