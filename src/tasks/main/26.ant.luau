const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer
const Remotes = require("@s/remotes")
const Movement = require("@s/movement")
const Field = require("@s/movement/field")
const Toys = require("@s/features/toys")
const Quests = require("@s/features/quests")
const Materials = require("@s/features/materials").Run

const function has_ant_quest(): boolean
	if not StateConfig.quest_enabled or not StateConfig.quest_ants then
		return false
	end
	Quests.Refresh()
	for _, quest in Quests.State.Priority do
		if quest.Type == "Ant" then
			return true
		end
	end
	return false
end

const function ant_wanted(): boolean
	return StateConfig.ant or has_ant_quest()
end

const RETRY_COOLDOWN = 30
const BUY_RETRY_COOLDOWN = 300

local retry_at = 0
local buy_retry_at = 0
local last_skip_log = 0

const function log_skip(msg: string)
	const now = os.clock()
	if now - last_skip_log >= 30 then
		last_skip_log = now
		const console = State.Console
		if console then
			console.Log(msg)
		end
	end
end

const function get_ant_passes(data: any): number
	const eggs = data and data.Eggs
	if not eggs then
		return 0
	end
	return tonumber(eggs.AntPass) or tonumber(eggs["Ant Pass"]) or 0
end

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
	const passes = get_ant_passes(data)
	if tickets < 10 or passes >= 10 then
		return false
	end

	const toy, platform = find_toy("Ant Pass Dispenser")
	if not toy or not platform then
		return false
	end

	const console = State.Console
	if console then
		console.Status(true, "Buying Ant Pass (10 Tickets)")
	end

	if not Movement.Move(platform.Position, "Ant Pass Dispenser", nil, true) then
		buy_retry_at = os.clock() + 10
		return false
	end

	task.wait(0.4)
	const fresh = Remotes.Cache()
	if
		not State.Active
		or not StateConfig.autofarm
		or not ant_wanted()
		or not StateConfig.ant_buy_pass
		or Context.Cancelled
		or State.Humanoid.Health <= 0
		or type(fresh) ~= "table"
		or type(fresh.Eggs) ~= "table"
		or (fresh.Eggs.Ticket or 0) < 10
		or get_ant_passes(fresh) >= 10
	then
		return false
	end
	const _, color = Remotes.Button("Toys", true, Player, toy)
	if color == "Red" then
		buy_retry_at = os.clock() + BUY_RETRY_COOLDOWN
		return false
	end
	Remotes.Button("Toys", false, Player, toy)

	const buy_wait = os.clock() + 2.5
	while get_ant_passes(Remotes.Cache()) < 1 and StateConfig.autofarm and ant_wanted() and os.clock() < buy_wait do
		RunService.Heartbeat:Wait()
	end

	if get_ant_passes(Remotes.Cache()) >= 1 then
		buy_retry_at = 0
		return true
	end

	buy_retry_at = os.clock() + BUY_RETRY_COOLDOWN
	return false
end

const function in_ant_field(): boolean
	const zone = workspace.FlowerZones:FindFirstChild("Ant Field")
	if not zone or not zone:IsA("BasePart") then
		return false
	end
	const p = State.Root.Position
	const zp = zone.Position
	const zs = zone.Size
	return math.abs(p.X - zp.X) <= zs.X * 0.5 + 6
		and math.abs(p.Z - zp.Z) <= zs.Z * 0.5 + 6
		and math.abs(p.Y - zp.Y) <= 25
end

const function is_safe_point(p: Vector3, avoid: { { Pos: Vector3, R: number } }): boolean
	for _, z in avoid do
		const dx = p.X - z.Pos.X
		const dz = p.Z - z.Pos.Z
		if dx * dx + dz * dz < z.R * z.R then
			return false
		end
	end
	return true
end

const function collect_ant_avoid(mower_lane: string?, ant_fires: { [Instance]: boolean? }): ({ { Pos: Vector3, R: number } }, boolean)
	const avoid: { { Pos: Vector3, R: number } } = {}
	local has_ants = false
	const monsters = workspace:FindFirstChild("Monsters")
	if monsters then
		for _, mob in monsters:GetChildren() do
			if mob:IsA("Model") and string.find(mob.Name, "Ant", 1, true) then
				has_ants = true
				const hrp = mob:FindFirstChild("HumanoidRootPart")
				if hrp and hrp:IsA("BasePart") then
					const r = if string.find(mob.Name, "Giant Ant", 1, true) then 20 else 9
					table.insert(avoid, { Pos = hrp.Position, R = r })
				end
			end
		end
	end

	-- Ant fire hazards (FireParticles parent parts on workspace.Flowers, radius 8)
	for fire_part in ant_fires do
		if fire_part.Parent and fire_part:IsA("BasePart") then
			table.insert(avoid, { Pos = fire_part.Position, R = 8 })
		end
	end

	-- Back wall lane (R = 13 leaves a clean safe corridor during "front" lawnmower)
	for x = 20, 160, 20 do
		table.insert(avoid, { Pos = Vector3.new(x, 39, 612), R = 13 })
	end

	-- Active lawnmower lane from wall doors
	if mower_lane == "front" then
		for x = 20, 160, 20 do
			table.insert(avoid, { Pos = Vector3.new(x, 39, 574), R = 13 })
		end
	elseif mower_lane == "middle" then
		for x = 20, 160, 20 do
			table.insert(avoid, { Pos = Vector3.new(x, 39, 593), R = 13 })
		end
	end

	return avoid, has_ants
end

const function dist_to_seg_sq(p: Vector3, a: Vector3, b: Vector3): number
	const abx = b.X - a.X
	const abz = b.Z - a.Z
	const len_sq = abx * abx + abz * abz
	if len_sq <= 1e-4 then
		const dx = p.X - a.X
		const dz = p.Z - a.Z
		return dx * dx + dz * dz
	end
	const t = math.clamp(((p.X - a.X) * abx + (p.Z - a.Z) * abz) / len_sq, 0, 1)
	const cx = a.X + abx * t - p.X
	const cz = a.Z + abz * t - p.Z
	return cx * cx + cz * cz
end

const function is_path_safe(start_p: Vector3, end_p: Vector3, avoid: { { Pos: Vector3, R: number } }): boolean
	for _, z in avoid do
		const r_sq = z.R * z.R
		const edx = end_p.X - z.Pos.X
		const edz = end_p.Z - z.Pos.Z
		if edx * edx + edz * edz < r_sq then
			return false
		end

		-- If we're already inside this danger circle, allow walking outward to escape it
		const sdx = start_p.X - z.Pos.X
		const sdz = start_p.Z - z.Pos.Z
		if sdx * sdx + sdz * sdz <= r_sq then
			continue
		end

		if dist_to_seg_sq(z.Pos, start_p, end_p) < r_sq then
			return false
		end
	end
	return true
end

const function find_safe_token(
	field_pos: Vector3,
	half_x: number,
	half_z: number,
	avoid: { { Pos: Vector3, R: number } },
	skip_tokens: { [Instance]: number },
	now: number
): BasePart?
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return nil
	end

	const rp = State.Root.Position
	local best: BasePart? = nil
	local best_score = math.huge

	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.7 then
			continue
		end

		const skip_until = skip_tokens[item]
		if skip_until and now < skip_until then
			continue
		end

		const p = item.Position
		if math.abs(p.X - field_pos.X) > half_x or math.abs(p.Z - field_pos.Z) > half_z then
			continue
		end

		if not is_path_safe(rp, p, avoid) then
			continue
		end

		const dx = p.X - rp.X
		const dz = p.Z - rp.Z
		const dsq = dx * dx + dz * dz
		if dsq <= 4 then
			skip_tokens[item] = now + 1.5
			continue
		end

		-- Slightly prefer tokens closer to the center of Ant Field instead of far corners
		const cdx = p.X - field_pos.X
		const cdz = p.Z - field_pos.Z
		const score = dsq + (cdx * cdx + cdz * cdz) * 0.25
		if score < best_score then
			best_score = score
			best = item
		end
	end

	return best
end

Manager.Add("antchallenge", function(context)
	if not StateConfig.autofarm or not ant_wanted() then
		if not StateConfig.ant and not (StateConfig.quest_enabled and StateConfig.quest_ants) then
			Manager.EnabledTasks.antchallenge = nil
		end
		return true
	end

	const toy, platform = find_toy("Ant Challenge")
	if not toy or not platform then
		log_skip("Ant Challenge skipped: toy not found")
		return true
	end

	const busy = toy:FindFirstChild("Busy") :: BoolValue?
	const console = assert(State.Console)
	const already_in = in_ant_field()

	if not already_in then
		if os.clock() < retry_at then
			return true
		end

		if busy and busy:IsA("BoolValue") and busy.Value then
			log_skip("Ant Challenge skipped: busy")
			return true
		end

		const data = Remotes.Cache()
		const passes = get_ant_passes(data)
		if passes < 1 then
			-- Grab Free Ant Pass Dispenser immediately if available before falling back to ticket purchase
			const free_toy, free_plat = find_toy("Free Ant Pass Dispenser")
			if free_toy and free_plat and Toys.GetCooldown("Free Ant Pass Dispenser", free_toy, data) == 0 then
				Toys.DoToy("Free Ant Pass Dispenser", { Instance = free_toy, Position = free_plat.Position })
			end

			if get_ant_passes(Remotes.Cache()) < 1 then
				if not try_buy_pass() then
					log_skip(`Ant Challenge skipped: no Ant Pass (count={get_ant_passes(Remotes.Cache())}, Auto Buy={StateConfig.ant_buy_pass})`)
					return true
				end
				if get_ant_passes(Remotes.Cache()) < 1 then
					log_skip("Ant Challenge skipped: failed to buy Ant Pass")
					return true
				end
			end
		end

		console.Status(nil, "Starting Ant Challenge")

		if not Movement.Move(platform.Position, "Ant Challenge") then
			retry_at = os.clock() + RETRY_COOLDOWN
			return false
		end

		task.wait(1.5)
		if busy and busy:IsA("BoolValue") and busy.Value then
			return true
		end

		-- IMPORTANT: Activatables.Toys.ButtonEffect expects (Player, toy)
		Remotes.Button("Toys", false, Player, toy)

		const start_wait = os.clock() + 5
		while not in_ant_field() and (not busy or not busy.Value) and StateConfig.autofarm and ant_wanted() and os.clock() < start_wait do
			RunService.Heartbeat:Wait()
		end

		if not in_ant_field() and (not busy or not busy.Value) then
			console.Status(true, "Failed to activate Ant Challenge")
			retry_at = os.clock() + RETRY_COOLDOWN
			return true
		end
	else
		console.Status(true, "Resuming active Ant Challenge")
	end

	Field.Set("Ant Field", true)
	console.Status(true, "Farming Ant Challenge")

	const ant_zone = workspace.FlowerZones:FindFirstChild("Ant Field")
	const field_pos = if ant_zone and ant_zone:IsA("BasePart") then ant_zone.Position else (State.FieldPosition or State.Root.Position)
	const zone_size = if ant_zone and ant_zone:IsA("BasePart") then ant_zone.Size else (State.FieldSize or Vector3.new(120, 4, 40))
	const half_x = math.max(zone_size.X * 0.5 - 3, 10)
	const half_z = math.max(zone_size.Z * 0.5 - 3, 6)

	local mower_lane: string? = nil
	const obstacles = toy:FindFirstChild("Obstacles")
	const obs_conn = if obstacles
		then obstacles.ChildRemoved:Connect(function()
			mower_lane = nil
		end)
		else nil

	-- Track active FireParticles inside workspace.Flowers (exact atlas v1.lua source)
	const ant_fires: { [Instance]: boolean? } = {}
	const flowers = workspace:FindFirstChild("Flowers")
	if flowers then
		for _, desc in flowers:GetDescendants() do
			if desc.Name == "FireParticles" and desc.Parent and desc.Parent:IsA("BasePart") then
				ant_fires[desc.Parent] = true
			end
		end
	end
	const fire_add_conn = if flowers
		then flowers.DescendantAdded:Connect(function(desc)
			if desc.Name == "FireParticles" and desc.Parent and desc.Parent:IsA("BasePart") then
				ant_fires[desc.Parent] = true
			end
		end)
		else nil
	const fire_rem_conn = if flowers
		then flowers.DescendantRemoving:Connect(function(desc)
			if desc.Name == "FireParticles" and desc.Parent then
				ant_fires[desc.Parent] = nil
			end
		end)
		else nil

	const walls = toy:FindFirstChild("Walls")
	const wall_left = if walls then walls:FindFirstChild("WallLeft") else nil
	const wall_right = if walls then walls:FindFirstChild("WallRight") else nil
	const l_door1 = if wall_left then wall_left:FindFirstChild("Door1") :: BasePart? else nil
	const r_door1 = if wall_right then wall_right:FindFirstChild("Door1") :: BasePart? else nil
	const l_door2 = if wall_left then wall_left:FindFirstChild("Door2") :: BasePart? else nil
	const r_door2 = if wall_right then wall_right:FindFirstChild("Door2") :: BasePart? else nil

	const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Ant Challenge"] else nil
	const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Ant Challenge"] else nil
	const LocalCollect = Remotes.LocalCollect
	const ClickMask = Services.ReplicatedStorage.ClickManager
	const has_sprinkler = (Remotes.Cache().EquippedSprinkler or "") ~= ""
	local sprinkler_placed = false
	local next_dig = 0
	local next_move = 0
	local last_mat = 0
	local current_token: BasePart? = nil
	local current_goal: Vector3? = nil
	const skip_tokens: { [Instance]: number } = {}
	const deadline = os.clock() + 300

	while
		(in_ant_field() or (busy ~= nil and busy.Value))
		and State.Humanoid.Health > 0
		and StateConfig.autofarm
		and ant_wanted()
		and os.clock() < deadline
	do
		-- Clear stale cancel flag and ensure auto-dig is never paused inside Ant Challenge
		Context.Cancelled = nil
		State.StopDig = nil
		const now = os.clock()

		-- Place sprinkler once upon entering Ant Field
		if not sprinkler_placed and has_sprinkler and in_ant_field() and State.Humanoid.FloorMaterial ~= Enum.Material.Air then
			sprinkler_placed = true
			State.SprinklersField = "Ant Field"
			Remotes.Event.PlayerActivesCommand({ Name = "Sprinkler Builder" })
		end

		-- Actively swing tool (auto dig) inside Ant Challenge
		if now >= next_dig then
			Remotes.SecureCall(LocalCollect.Run, ClickMask)
			const cd = Remotes.SecureCall(LocalCollect.GetCollectorCooldown, ClickMask)
			next_dig = now + math.max(if type(cd) == "number" then cd else 0.35, 0.1)
		end

		if (stingers or starsaw) and now - last_mat >= 0.4 then
			last_mat = now
			Materials(context, { Skip = true, Stingers = stingers, StarSaw = starsaw })
		end

		const prev_lane = mower_lane
		if (l_door1 and l_door1.BrickColor.Name == "Really red") or (r_door1 and r_door1.BrickColor.Name == "Really red") then
			mower_lane = "front"
		elseif (l_door2 and l_door2.BrickColor.Name == "Really red") or (r_door2 and r_door2.BrickColor.Name == "Really red") then
			mower_lane = "middle"
		end
		if mower_lane ~= prev_lane and mower_lane ~= nil then
			next_move = 0
		end

		const avoid, has_ants = collect_ant_avoid(mower_lane, ant_fires)
		const rp = State.Root.Position

		-- Validate committed token: keep running straight to it until picked up or blocked
		if current_token then
			if not current_token.Parent or current_token.Transparency >= 0.7 then
				current_token = nil
				current_goal = nil
			else
				const tp = current_token.Position
				const tdx = tp.X - rp.X
				const tdz = tp.Z - rp.Z
				if tdx * tdx + tdz * tdz <= 3.5 * 3.5 then
					skip_tokens[current_token] = now + 1.5
					current_token = nil
					current_goal = nil
				else
					current_goal = tp
				end
			end
		elseif current_goal then
			const gdx = current_goal.X - rp.X
			const gdz = current_goal.Z - rp.Z
			if gdx * gdx + gdz * gdz <= 4 * 4 then
				current_goal = nil
			end
		end

		const danger_here = has_ants and not is_safe_point(rp, avoid)
		const path_blocked = current_goal ~= nil and not is_path_safe(rp, current_goal, avoid)
		const need_pick = current_goal == nil or danger_here or path_blocked or (current_token == nil and now >= next_move)

		if need_pick then
			local picked_token = find_safe_token(field_pos, half_x, half_z, avoid, skip_tokens, now)
			local chosen: Vector3? = if picked_token then picked_token.Position else nil

			if not chosen then
				-- First prefer safe points near the center of Ant Field (keeps bees attacking & avoids corner trapping)
				const inner_x = half_x * 0.6
				const inner_z = half_z * 0.6
				for _ = 1, 20 do
					const tx = field_pos.X + math.random(-inner_x, inner_x)
					const tz = field_pos.Z + math.random(-inner_z, inner_z)
					const cand = Vector3.new(tx, field_pos.Y, tz)
					if is_path_safe(rp, cand, avoid) then
						chosen = cand
						break
					end
				end
			end

			if not chosen then
				-- Expand to full Ant Field if center is currently blocked
				for _ = 1, 20 do
					const tx = field_pos.X + math.random(-half_x, half_x)
					const tz = field_pos.Z + math.random(-half_z, half_z)
					const cand = Vector3.new(tx, field_pos.Y, tz)
					if is_path_safe(rp, cand, avoid) then
						chosen = cand
						break
					end
				end
			end

			if not chosen then
				-- Fallback: endpoint-safe point (if trapped behind an ant wall)
				for _ = 1, 20 do
					const tx = field_pos.X + math.random(-half_x, half_x)
					const tz = field_pos.Z + math.random(-half_z, half_z)
					const cand = Vector3.new(tx, field_pos.Y, tz)
					if is_safe_point(cand, avoid) then
						chosen = cand
						break
					end
				end
			end

			if not chosen then
				-- Last resort: step directly away from the nearest danger center, clamped to Ant Field
				local nearest: Vector3? = nil
				local near_dsq = math.huge
				for _, z in avoid do
					const dx = z.Pos.X - rp.X
					const dz = z.Pos.Z - rp.Z
					const dsq = dx * dx + dz * dz
					if dsq < near_dsq then
						near_dsq = dsq
						nearest = z.Pos
					end
				end
				if nearest then
					const ex = rp.X - nearest.X
					const ez = rp.Z - nearest.Z
					const el = math.sqrt(ex * ex + ez * ez)
					if el > 0.1 then
						chosen = Vector3.new(
							math.clamp(rp.X + (ex / el) * 16, field_pos.X - half_x, field_pos.X + half_x),
							field_pos.Y,
							math.clamp(rp.Z + (ez / el) * 16, field_pos.Z - half_z, field_pos.Z + half_z)
						)
					end
				end
			end

			current_token = picked_token
			current_goal = chosen
			next_move = now + (if picked_token then 0.2 else 0.7)
		end

		if current_goal then
			State.Humanoid:MoveTo(current_goal)
		end

		RunService.Heartbeat:Wait()
	end

	if obs_conn then
		obs_conn:Disconnect()
	end
	if fire_add_conn then
		fire_add_conn:Disconnect()
	end
	if fire_rem_conn then
		fire_rem_conn:Disconnect()
	end

	pcall(function()
		State.Humanoid:Move(Vector3.zero, false)
	end)
	State.SprinklersField = nil
	State.StopDig = nil
	retry_at = os.clock() + 5
	return true
end)

const function refresh()
	retry_at = 0
	const enabled = StateConfig.autofarm and (StateConfig.ant or (StateConfig.quest_enabled and StateConfig.quest_ants))
	Manager.Cancel("antchallenge", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("ant", refresh)
Config.OnChange("quest_enabled", refresh)
Config.OnChange("quest_ants", refresh)
Config.OnChange("autofarm", refresh)
return nil
