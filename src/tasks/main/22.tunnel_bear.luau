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
const LOOT_RADIUS = 65
const FAIL_RETRY = 30
const KILL_COOLDOWN = 60
const FIGHT_TIMEOUT = 150
const SAFE_DISTANCE = 25

-- Exact rectangular tunnel kite route from atlas v1.lua:57827-57849
const KITE_POINTS = {
	SPAWN_POS,
	SPAWN_POS + Vector3.new(50, 0, 0),
	SPAWN_POS + Vector3.new(100, 0, 0),
	SPAWN_POS + Vector3.new(150, 0, 0),
	SPAWN_POS + Vector3.new(150, 0, -22),
	SPAWN_POS + Vector3.new(100, 0, -22),
	SPAWN_POS + Vector3.new(50, 0, -22),
	SPAWN_POS + Vector3.new(0, 0, -22),
}

local retry_at = 0
local tunnel_ramp: Part?

const function ensure_ramp()
	if not tunnel_ramp or not tunnel_ramp.Parent then
		const part = Instance.new("Part")
		part.Anchored = true
		part.CanCollide = true
		part.Transparency = 1
		part.Position = Vector3.new(284.25, 75, -61)
		part.Orientation = Vector3.new(135, 0, 0)
		part.Size = Vector3.new(10, 1, 30)
		part.Name = "AtlasTunnelRamp"
		part.Parent = workspace
		tunnel_ramp = part
	else
		tunnel_ramp.Position = Vector3.new(284.25, 75, -61)
		tunnel_ramp.Orientation = Vector3.new(135, 0, 0)
		tunnel_ramp.Size = Vector3.new(10, 1, 30)
	end
end

const function remove_ramp()
	if tunnel_ramp then
		tunnel_ramp:Destroy()
		tunnel_ramp = nil
	end
end

const function find_boss(): Model?
	if Items.TunnelBear and Items.TunnelBear.Parent then
		return Items.TunnelBear
	end

	for _, child in workspace.Monsters:GetChildren() do
		if child:IsA("Model") and string.find(child.Name, "Tunnel Bear", 1, true) then
			const target = child:FindFirstChild("Target")
			if target and target:IsA("ObjectValue") then
				const val = target.Value
				if val == Player or (val and val.Name == Player.Name) then
					return child
				end
			end
		end
	end

	return nil
end

const function active(): boolean
	return StateConfig.autofarm and StateConfig.tunnel_bear and not Context.Cancelled
end

const function walk_to(pos: Vector3, timeout: number): boolean
	local last_pos = State.Root.Position
	local stuck_timer = 0
	const deadline = os.clock() + timeout

	while
		(Vector3.new(pos.X, 0, pos.Z) - Vector3.new(State.Root.Position.X, 0, State.Root.Position.Z)).Magnitude > 8
		and active()
		and State.Humanoid.Health > 0
		and os.clock() < deadline
	do
		State.Humanoid:MoveTo(pos)
		const dt = RunService.Heartbeat:Wait()
		const cur_pos = State.Root.Position
		if (cur_pos - last_pos).Magnitude < 0.15 then
			stuck_timer += dt
			if stuck_timer > 0.35 then
				State.Humanoid.Jump = true
				stuck_timer = 0
			end
		else
			stuck_timer = 0
		end
		last_pos = cur_pos
	end

	return active()
end

const function has_glider(): boolean
	const eq = (Remotes.Cache() :: any).EquippedParachute
	return eq == "Glider" or eq == "Parachute"
end

const function toggle_glider(humanoid: Humanoid, root: BasePart, opened: boolean): boolean
	if (root:FindFirstChild("SteeringVelocity") ~= nil) == opened then
		humanoid.Jump = false
		return true
	end
	humanoid.Jump = not humanoid.Jump
	return false
end

const function glide_to(pos: Vector3, timeout: number): boolean
	const humanoid = State.Humanoid
	const root = State.Root
	const deadline = os.clock() + timeout

	if not has_glider() then
		return walk_to(pos, timeout)
	end

	-- Jump to take off, then open glider
	humanoid.Jump = true
	const open_deadline = os.clock() + 1.0
	local opened = false

	while active() and humanoid.Health > 0 and os.clock() < open_deadline do
		const offset = Vector3.new(pos.X - root.Position.X, 0, pos.Z - root.Position.Z)
		if offset.Magnitude <= 12 then
			return active()
		end
		humanoid:Move(offset.Unit, false)
		if toggle_glider(humanoid, root, true) then
			opened = true
			break
		end
		RunService.PreRender:Wait()
	end

	-- Steer straight down the tunnel while gliding
	while active() and humanoid.Health > 0 and os.clock() < deadline do
		const offset = Vector3.new(pos.X - root.Position.X, 0, pos.Z - root.Position.Z)
		if offset.Magnitude <= 12 then
			break
		end
		humanoid:Move(offset.Unit, false)
		if opened and root:FindFirstChild("SteeringVelocity") == nil then
			-- Landed before reaching target; finish on foot
			return walk_to(pos, math.max(deadline - os.clock(), 0.5))
		end
		RunService.PreRender:Wait()
	end

	-- Close glider cleanly upon arrival
	if root:FindFirstChild("SteeringVelocity") ~= nil then
		const close_end = os.clock() + 0.5
		while os.clock() < close_end and not toggle_glider(humanoid, root, false) do
			RunService.PreRender:Wait()
		end
	end

	return active()
end

const function walk_to_spawn(pos: Vector3): boolean
	ensure_ramp()
	if not Movement.GummyLeave() then
		return false
	end

	Pathfind(pos, "Tunnel Bear")
	if not active() then
		return false
	end

	return walk_to(pos, 5)
end

const function find_nearest_loot(center: Vector3): BasePart?
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return nil
	end

	const root_pos = State.Root.Position
	local best: BasePart?
	local best_dist = math.huge

	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.8 then
			continue
		end

		if (item.Position - center).Magnitude > LOOT_RADIUS then
			continue
		end

		const dist = (item.Position - root_pos).Magnitude
		if dist < best_dist then
			best = item
			best_dist = dist
		end
	end

	return best
end

const function collect_loot(center: Vector3)
	const console = assert(State.Console)
	console.Status(true, "Collecting Tunnel Bear loot")

	const start = os.clock()
	local last_loot = start

	while active() and State.Humanoid.Health > 0 and os.clock() - start < 10 do
		const token = find_nearest_loot(center)
		if token then
			last_loot = os.clock()
			const target = Vector3.new(token.Position.X, State.Root.Position.Y, token.Position.Z)
			State.Humanoid:MoveTo(target)
		elseif os.clock() - last_loot > 2.5 then
			break
		end

		RunService.Heartbeat:Wait()
	end
end

Manager.Add("tunnel_bear", function()
	if not StateConfig.autofarm or not StateConfig.tunnel_bear then
		remove_ramp()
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
		remove_ramp()
		if StateConfig.autofarm and StateConfig.tunnel_bear then
			retry_at = os.clock() + FAIL_RETRY
		end
		return false
	end

	local boss: Model?
	const wait_end = os.clock() + 6
	while not boss and active() and os.clock() < wait_end do
		boss = find_boss()
		if not boss then
			State.Humanoid:MoveTo(SPAWN_POS)
			RunService.Heartbeat:Wait()
		end
	end

	const boss_root = if boss then boss:FindFirstChild("HumanoidRootPart") else nil
	if not boss or not boss_root or not boss_root:IsA("BasePart") then
		remove_ramp()
		if active() then
			console.Log("Tunnel Bear did not spawn (retrying in 30s)")
			retry_at = os.clock() + FAIL_RETRY
		end
		return true
	end

	console.Status(true, "Tunnel Bear engaged — kiting")

	local last_boss_pos = boss_root.Position
	local index = 3 -- glide straight past the spawn toward +100 immediately so bear cannot catch up
	const deadline = os.clock() + FIGHT_TIMEOUT

	while boss.Parent and boss_root.Parent and State.Humanoid.Health > 0 and active() and os.clock() < deadline do
		last_boss_pos = boss_root.Position
		const wp = KITE_POINTS[index]
		glide_to(wp, 3.5)

		-- Hold position safely while bear is more than SAFE_DISTANCE studs away
		while
			boss.Parent
			and boss_root.Parent
			and State.Humanoid.Health > 0
			and active()
			and os.clock() < deadline
		do
			last_boss_pos = boss_root.Position
			const dist = (
				Vector3.new(last_boss_pos.X, 0, last_boss_pos.Z)
				- Vector3.new(State.Root.Position.X, 0, State.Root.Position.Z)
			).Magnitude
			if dist <= SAFE_DISTANCE then
				break
			end
			RunService.Heartbeat:Wait()
		end

		index = (index % #KITE_POINTS) + 1
	end

	if not active() then
		remove_ramp()
		return false
	end

	if State.Humanoid.Health > 0 and not boss.Parent then
		collect_loot(last_boss_pos)
	end

	remove_ramp()
	retry_at = os.clock() + KILL_COOLDOWN
	return true
end)

const function refresh()
	retry_at = 0
	const enabled = StateConfig.autofarm and StateConfig.tunnel_bear
	if not enabled then
		remove_ramp()
	end
	Manager.Cancel("tunnel_bear", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("tunnel_bear", refresh)
Config.OnChange("autofarm", refresh)
return nil
