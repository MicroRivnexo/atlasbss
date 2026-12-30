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
const TUNNEL_START_X = 403
const TUNNEL_END_X = 560
const TUNNEL_Z_MAIN = -37
const TUNNEL_Z_ALT = -58
const LOOT_RADIUS = 65
const FAIL_RETRY = 30
const KILL_COOLDOWN = 60
const FIGHT_TIMEOUT = 150
const SAFE_DISTANCE = 28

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

const function close_glider_if_open()
	const root = State.Root
	const humanoid = State.Humanoid
	if root:FindFirstChild("SteeringVelocity") == nil then
		return
	end

	const deadline = os.clock() + 0.6
	while root:FindFirstChild("SteeringVelocity") ~= nil and os.clock() < deadline do
		humanoid.Jump = not humanoid.Jump
		RunService.PreRender:Wait()
	end
	humanoid.Jump = false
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
		(Vector3.new(pos.X, 0, pos.Z) - Vector3.new(State.Root.Position.X, 0, State.Root.Position.Z)).Magnitude > 6
		and active()
		and State.Humanoid.Health > 0
		and os.clock() < deadline
	do
		close_glider_if_open()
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

const function walk_to_spawn(pos: Vector3): boolean
	ensure_ramp()
	close_glider_if_open()

	if not Movement.GummyLeave() then
		return false
	end

	-- Pass no_glider=true so Pathfind NEVER opens the glider entering Tunnel Bear
	Pathfind(pos, "Tunnel Bear", nil, true)
	close_glider_if_open()
	if not active() then
		return false
	end

	-- Walk final steps to trigger spawn, stopping immediately if bear already spawned
	local last_pos = State.Root.Position
	local stuck_timer = 0
	const deadline = os.clock() + 5
	while
		not find_boss()
		and (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(State.Root.Position.X, 0, State.Root.Position.Z)).Magnitude > 6
		and active()
		and State.Humanoid.Health > 0
		and os.clock() < deadline
	do
		close_glider_if_open()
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

const function find_nearest_loot(center: Vector3, skip: { [Instance]: number }): BasePart?
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return nil
	end

	const now = os.clock()
	const root_pos = State.Root.Position
	local best: BasePart?
	local best_dist = math.huge

	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.7 then
			continue
		end

		const skip_until = skip[item]
		if skip_until and now < skip_until then
			continue
		end

		const cdx = item.Position.X - center.X
		const cdz = item.Position.Z - center.Z
		if cdx * cdx + cdz * cdz > LOOT_RADIUS * LOOT_RADIUS then
			continue
		end

		const dx = item.Position.X - root_pos.X
		const dz = item.Position.Z - root_pos.Z
		const dist_sq = dx * dx + dz * dz
		if dist_sq < best_dist then
			best = item
			best_dist = dist_sq
		end
	end

	return best
end

const function collect_loot(center: Vector3)
	const console = assert(State.Console)
	console.Status(true, "Collecting Tunnel Bear loot")

	const start = os.clock()
	local last_loot = start
	const skip: { [Instance]: number } = {}

	while active() and State.Humanoid.Health > 0 and os.clock() - start < 15 do
		const token = find_nearest_loot(center, skip)
		if token then
			last_loot = os.clock()
			const root_pos = State.Root.Position
			const dx = token.Position.X - root_pos.X
			const dz = token.Position.Z - root_pos.Z
			const dist = math.sqrt(dx * dx + dz * dz)

			if dist <= 4 then
				skip[token] = os.clock() + 1.5
			else
				State.Humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
			end
		else
			State.Humanoid:Move(Vector3.zero, false)
			if os.clock() - last_loot > 2.0 then
				break
			end
		end

		RunService.PreRender:Wait()
	end

	State.Humanoid:Move(Vector3.zero, false)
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

	console.Status(true, "Tunnel Bear engaged — straight kite")

	local last_boss_pos = boss_root.Position
	local direction = 1 -- +1 = walk straight toward far end (+X), -1 = walk back toward entrance (-X)
	local lane_z = TUNNEL_Z_MAIN
	const deadline = os.clock() + FIGHT_TIMEOUT

	while boss.Parent and boss_root.Parent and State.Humanoid.Health > 0 and active() and os.clock() < deadline do
		close_glider_if_open()
		last_boss_pos = boss_root.Position

		const root_pos = State.Root.Position
		const dist = (
			Vector3.new(last_boss_pos.X, 0, last_boss_pos.Z)
			- Vector3.new(root_pos.X, 0, root_pos.Z)
		).Magnitude

		if dist <= SAFE_DISTANCE then
			-- Flip lanes only when we reach either end of the tunnel
			if direction == 1 and root_pos.X >= TUNNEL_END_X - 10 then
				direction = -1
				lane_z = if lane_z == TUNNEL_Z_MAIN then TUNNEL_Z_ALT else TUNNEL_Z_MAIN
				walk_to(Vector3.new(root_pos.X, root_pos.Y, lane_z), 1.5)
			elseif direction == -1 and root_pos.X <= TUNNEL_START_X + 10 then
				direction = 1
				lane_z = if lane_z == TUNNEL_Z_MAIN then TUNNEL_Z_ALT else TUNNEL_Z_MAIN
				walk_to(Vector3.new(root_pos.X, root_pos.Y, lane_z), 1.5)
			else
				const target_x = math.clamp(root_pos.X + direction * 25, TUNNEL_START_X, TUNNEL_END_X)
				State.Humanoid:MoveTo(Vector3.new(target_x, root_pos.Y, lane_z))
			end
		else
			-- Hold ground so bees keep attacking safely
			State.Humanoid:MoveTo(root_pos)
		end

		RunService.Heartbeat:Wait()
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
