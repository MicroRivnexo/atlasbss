const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")

const SPAWN_POS = Vector3.new(403, 7, -37)
const RETRY_COOLDOWN = 600
const FIGHT_TIMEOUT = 300
const SAFE_DISTANCE = 25

local retry_at = 0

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

	if not Movement.Move(SPAWN_POS, "Tunnel Bear") then
		retry_at = os.clock() + RETRY_COOLDOWN
		return false
	end

	const wait_end = os.clock() + 3
	while not Items.TunnelBear and not Context.Cancelled and os.clock() < wait_end do
		RunService.Heartbeat:Wait()
	end

	const boss = Items.TunnelBear
	const boss_root = if boss then boss:FindFirstChild("HumanoidRootPart") else nil
	if not boss or not boss_root or not boss_root:IsA("BasePart") then
		retry_at = os.clock() + RETRY_COOLDOWN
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

	retry_at = os.clock() + RETRY_COOLDOWN
	return not Context.Cancelled
end)

const function refresh()
	retry_at = 0
	Manager.Cancel("tunnel_bear", StateConfig.tunnel_bear, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("tunnel_bear", refresh)
return nil
