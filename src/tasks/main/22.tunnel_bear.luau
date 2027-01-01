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
const Walk = require("@s/movement/walk")
const Pathfind = require("@s/movement/pathfinding").Pathfind
const AbilityTokens = require("@s/utils/constants/priority/duped")
const PriorityTokens = require("@s/utils/constants/priority/tokens")
const BearMorphIcons = require("@s/utils/constants/bear_morph")

const TUNNEL_ENTRY = Vector3.new(284, 6, -46)
const TUNNEL_START_X = 403
const TUNNEL_MIN_X = 320
const TUNNEL_Z_MAIN = -37
const LOOT_RADIUS = 220

const skip_ability_icons: { [string]: boolean? } = {
	["rbxassetid://1472135114"] = true, -- Honey
	["http://www.roblox.com/asset/?id=1472135114"] = true,
	["rbxassetid://1629547638"] = true, -- Token Link
	["http://www.roblox.com/asset/?id=1629547638"] = true,
}
const priority_loot_icons: { [string]: boolean? } = {}

const function add_icon(map: { [string]: boolean? }, icon: string)
	if string.find(icon, "://", 1, true) then
		map[icon] = true
	else
		map[`rbxassetid://{icon}`] = true
		map[`http://www.roblox.com/asset/?id={icon}`] = true
	end
end

for _, token in AbilityTokens do
	add_icon(skip_ability_icons, token.Icon)
end
for _, token in PriorityTokens.Ability do
	add_icon(skip_ability_icons, token.Icon)
end
for _, icon in BearMorphIcons do
	add_icon(skip_ability_icons, icon)
end
for _, token in PriorityTokens.Loot do
	add_icon(priority_loot_icons, token.Icon)
end
for _, token in PriorityTokens.Treats do
	add_icon(priority_loot_icons, token.Icon)
end
for _, decal in Services.ReplicatedStorage.EggTypes:GetChildren() do
	if decal:IsA("Decal") then
		add_icon(priority_loot_icons, decal.Texture)
	end
end

const function get_token_texture(item: BasePart): string?
	const front = item:FindFirstChild("FrontDecal")
	if front and front:IsA("Decal") then
		return front.Texture
	end
	const decal = item:FindFirstChildOfClass("Decal")
	return if decal then decal.Texture else nil
end
const FAIL_RETRY = 30
const KILL_COOLDOWN = 60
const FIGHT_TIMEOUT = 150
const KITE_START_DIST = 48
const KITE_STOP_DIST = 62
const APEX_MIN_ELAPSED = 0.12
const APEX_MAX_ELAPSED = 0.45
const APEX_VY = 2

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

const function active(): boolean
	return StateConfig.autofarm and StateConfig.tunnel_bear and not Context.Cancelled
end

const function has_glider(): boolean
	return Remotes.Cache().EquippedParachute == "Glider"
end

const function is_in_tunnel(pos: Vector3): boolean
	return pos.X >= 270 and pos.Y <= 25 and pos.Z >= -85 and pos.Z <= -10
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

-- Rush straight down the tunnel (no intermediate stops, no going around the bear).
-- Limits glider jumps when max_jumps is provided (2 jumps on entry is enough).
const function rush_tunnel_straight(
	target_x: number,
	timeout: number,
	use_glider: boolean,
	stop_on_dead: Model?,
	max_jumps: number?
): boolean
	const humanoid = State.Humanoid
	const root = State.Root
	const started = os.clock()
	const deadline = started + timeout
	const dir_sign = if target_x >= root.Position.X then 1 else -1

	local jump_started: number? = nil
	local jumps_used = 0
	local last_x = root.Position.X
	local stuck_time = 0

	while active() and humanoid.Health > 0 and os.clock() < deadline do
		if stop_on_dead and not stop_on_dead.Parent then
			break
		end

		const pos = root.Position
		const rem_x = (target_x - pos.X) * dir_sign
		if rem_x <= 8 then
			break
		end

		-- Pure straight line along X (no Z sidestepping / trying to go around Tunnel Bear)
		humanoid:Move(Vector3.new(dir_sign, 0, 0), false)

		const gliding = root:FindFirstChild("SteeringVelocity") ~= nil
		const can_jump = not max_jumps or jumps_used < max_jumps
		if use_glider then
			const on_ground = humanoid.FloorMaterial ~= Enum.Material.Air
			if gliding then
				humanoid.Jump = false
				jump_started = nil
			elseif on_ground and can_jump then
				Walk.Jump()
				jumps_used += 1
				jump_started = os.clock()
			elseif jump_started then
				-- Open glider right at the jump apex (Vy <= 2) for maximum glide distance
				const elapsed = os.clock() - jump_started
				const vy = root.AssemblyLinearVelocity.Y
				if (elapsed >= APEX_MIN_ELAPSED and vy <= APEX_VY) or elapsed >= APEX_MAX_ELAPSED then
					humanoid.Jump = not humanoid.Jump
				end
			end
		end

		const dt = RunService.PreRender:Wait()
		const progress = (root.Position.X - last_x) * dir_sign
		if progress < 0.08 then
			stuck_time += dt
			if stuck_time >= 0.55 then
				break
			end
		else
			stuck_time = 0
			last_x = root.Position.X
		end
	end

	close_glider_if_open()
	humanoid:Move(Vector3.zero, false)
	return active()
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

const function walk_to_spawn(): boolean
	ensure_ramp()
	close_glider_if_open()

	if not Movement.GummyLeave() then
		return false
	end

	-- Walk only to the tunnel drop-in (284, 6, -46); do NOT walk slowly to 403 on foot.
	-- Pass no_glider=true during the outside approach so Pathfind drops cleanly into the tunnel.
	if not is_in_tunnel(State.Root.Position) then
		Pathfind(TUNNEL_ENTRY, "Tunnel Bear", nil, true)
		close_glider_if_open()
		if not active() then
			return false
		end
		if not is_in_tunnel(State.Root.Position) then
			const rp = State.Root.Position
			const console = assert(State.Console)
			console.Log(
				`[TunnelBear] Entry missed (pos={math.floor(rp.X)},{math.floor(rp.Y)},{math.floor(rp.Z)}, ws={math.floor(State.Humanoid.WalkSpeed)})`
			)
			return false
		end
	end

	-- Upon entering the tunnel, do 1 jump + glider forward to clear the spawn safely (no extra jumps).
	const console = assert(State.Console)
	console.Status(true, "Tunnel Bear — 1 glider jump into tunnel")
	return rush_tunnel_straight(TUNNEL_START_X, 6, has_glider(), nil, 1)
end

const function find_nearest_loot(center: Vector3, skip: { [Instance]: number }): BasePart?
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return nil
	end

	const now = os.clock()
	const root_pos = State.Root.Position
	local best: BasePart?
	local best_is_item = false
	local best_dist = math.huge

	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.7 then
			continue
		end

		const ipos = item.Position
		if not is_in_tunnel(ipos) or math.abs(ipos.Y - root_pos.Y) > 12 then
			continue
		end

		const skip_until = skip[item]
		if skip_until and now < skip_until then
			continue
		end

		const tex = get_token_texture(item)
		if tex and skip_ability_icons[tex] then
			continue
		end

		const cdx = ipos.X - center.X
		const cdz = ipos.Z - center.Z
		if cdx * cdx + cdz * cdz > LOOT_RADIUS * LOOT_RADIUS then
			continue
		end

		const is_item = tex ~= nil and priority_loot_icons[tex] == true
		const dx = ipos.X - root_pos.X
		const dz = ipos.Z - root_pos.Z
		const dist_sq = dx * dx + dz * dz

		if
			not best
			or (is_item and not best_is_item)
			or (is_item == best_is_item and dist_sq < best_dist)
		then
			best = item
			best_is_item = is_item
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

	while active() and State.Humanoid.Health > 0 and os.clock() - start < 30 do
		const token = find_nearest_loot(center, skip)
		if token then
			last_loot = os.clock()
			const root_pos = State.Root.Position
			const dx = token.Position.X - root_pos.X
			const dz = token.Position.Z - root_pos.Z
			const dist = math.sqrt(dx * dx + dz * dz)

			if dist <= 2.5 then
				skip[token] = os.clock() + 1.0
			else
				Walk.MoveScaled(State.Humanoid, State.Root, token.Position, 42, 1.5)
			end
		else
			State.Humanoid:Move(Vector3.zero, false)
			if os.clock() - last_loot > 3.0 then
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

	const existing_boss = find_boss()
	const already_inside = is_in_tunnel(State.Root.Position) and existing_boss ~= nil

	if not already_inside then
		if os.clock() < retry_at or not Remotes.IsMobReady("TunnelBear") then
			return true
		end

		if StateConfig.baby_love and not Remotes.GetBuffInfo("Baby Love") then
			return true
		end
	end

	const console = assert(State.Console)
	console.Status(nil, if already_inside then "Resuming Tunnel Bear" else "Killing Tunnel Bear")

	if not already_inside and not walk_to_spawn() then
		remove_ramp()
		if StateConfig.autofarm and StateConfig.tunnel_bear then
			retry_at = os.clock() + FAIL_RETRY
		end
		return false
	end

	local boss: Model? = existing_boss
	const wait_end = os.clock() + 5
	while not boss and active() and State.Humanoid.Health > 0 and os.clock() < wait_end do
		boss = find_boss()
		if not boss then
			RunService.Heartbeat:Wait()
		end
	end

	const boss_root = if boss then boss:FindFirstChild("HumanoidRootPart") else nil
	if not boss or not boss_root or not boss_root:IsA("BasePart") then
		remove_ramp()
		if active() then
			console.Status(true, "Tunnel Bear did not spawn (retrying in 30s)")
			retry_at = os.clock() + FAIL_RETRY
		end
		return true
	end

	console.Status(true, "Tunnel Bear engaged — straight walk kite")

	local last_boss_pos = boss_root.Position
	local kiting = false
	const deadline = os.clock() + FIGHT_TIMEOUT

	while boss.Parent and boss_root.Parent and State.Humanoid.Health > 0 and active() and os.clock() < deadline do
		close_glider_if_open()
		last_boss_pos = boss_root.Position

		const root_pos = State.Root.Position
		const dx = root_pos.X - last_boss_pos.X
		const dz = root_pos.Z - last_boss_pos.Z
		const dist = math.sqrt(dx * dx + dz * dz)

		if dist <= KITE_START_DIST then
			kiting = true
		elseif dist >= KITE_STOP_DIST then
			kiting = false
		end

		-- Pure walking straight away along X all the way down the tunnel
		-- (never jump, never glide, never stop early at the "Exit This Tunnel" pad)
		const away_sign = if dx >= 0 then 1 else -1

		if kiting then
			State.Humanoid:Move(Vector3.new(away_sign, 0, 0), false)
		else
			State.Humanoid:Move(Vector3.zero, false)
		end

		RunService.PreRender:Wait()
	end

	State.Humanoid:Move(Vector3.zero, false)

	if not active() then
		remove_ramp()
		return false
	end

	if State.Humanoid.Health > 0 and not boss.Parent then
		collect_loot(last_boss_pos)
		retry_at = os.clock() + KILL_COOLDOWN
	else
		retry_at = os.clock() + 2
	end

	remove_ramp()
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
