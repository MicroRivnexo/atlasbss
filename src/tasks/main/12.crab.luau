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
const Field = require("@s/movement/field")
const Movement = require("@s/movement")
const Walk = require("@s/movement/walk")
const Pathfind = require("@s/movement/pathfinding").Pathfind
const Materials = require("@s/features/materials").Run

const COCONUT_FIELD = "Coconut Field"
const LOOT_RADIUS = 75
const FAIL_RETRY = 10
const KILL_COOLDOWN = 60
const COCO_SAFE_RADIUS = 21
const COCO_LOOKAHEAD = 24
const DIRECTION_LOCK = 1.6
const HIT_FLIP_DEBOUNCE = 1.2

local retry_at = 0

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
	console.Status(true, "Collecting Coconut Crab loot")

	const start = os.clock()
	local last_loot = start
	const skip: { [Instance]: number } = {}

	while StateConfig.autofarm and StateConfig.crab and not Context.Cancelled and State.Humanoid.Health > 0 and os.clock() - start < 15 do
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

const function get_crab_body(crab: Model): Vector3?
	const body = crab:FindFirstChild("HumanoidRootPart")
	if body and body:IsA("BasePart") then
		return body.Position
	end
	if crab.PrimaryPart then
		return crab.PrimaryPart.Position
	end
	return nil
end

const function find_crab(): Model?
	if Items.CocoCrab and Items.CocoCrab.Parent then
		return Items.CocoCrab
	end

	const monsters = workspace:FindFirstChild("Monsters")
	if not monsters then
		return nil
	end

	local fallback: Model?
	for _, child in monsters:GetChildren() do
		if child:IsA("Model") and string.find(child.Name, "Coconut Crab", 1, true) then
			const target = child:FindFirstChild("Target")
			if target and target:IsA("ObjectValue") then
				const val = target.Value
				if val == Player or (val and val.Name == Player.Name) then
					return child
				elseif val == nil and not fallback then
					fallback = child
				end
			elseif not fallback then
				fallback = child
			end
		end
	end

	return fallback
end

Manager.Add("crab", function(context)
	if not StateConfig.autofarm or not StateConfig.crab then
		Manager.EnabledTasks.crab = nil
		Manager.EnabledTasks.avoidcrab = nil
		return true
	end

	if not find_crab() and (os.clock() < retry_at or not Remotes.IsMobReady("CoconutCrab")) then
		return true
	end

	if StateConfig.baby_love and not Remotes.GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Killing Coconut Crab")
	Field.Set(COCONUT_FIELD, true)

	if Field.Find(State.Root.Position) ~= COCONUT_FIELD then
		if not Movement.GummyLeave() then
			retry_at = os.clock() + FAIL_RETRY
			return false
		end

		const target_pos = assert(State.FieldPosition) + Vector3.new(0, 0, -10)
		Pathfind(target_pos, COCONUT_FIELD)
		if Context.Cancelled or not StateConfig.autofarm or not StateConfig.crab then
			return false
		end

		if Field.Find(State.Root.Position) ~= COCONUT_FIELD then
			State.Humanoid:MoveTo(target_pos)
			const walk_end = os.clock() + 4
			while
				Field.Find(State.Root.Position) ~= COCONUT_FIELD
				and StateConfig.autofarm
				and StateConfig.crab
				and not Context.Cancelled
				and os.clock() < walk_end
			do
				RunService.Heartbeat:Wait()
			end
		end
	end

	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.crab then
		return false
	end

	local crab = find_crab()
	const wait_end = os.clock() + 6
	while not crab and StateConfig.autofarm and StateConfig.crab and not Context.Cancelled and os.clock() < wait_end do
		crab = find_crab()
		if not crab then
			RunService.Heartbeat:Wait()
		end
	end

	if not crab then
		if StateConfig.autofarm and StateConfig.crab then
			console.Status(true, "Coconut Crab did not spawn (retrying in 30s)")
			retry_at = os.clock() + FAIL_RETRY
		end
		return true
	end

	console.Status(true, "Coconut Crab engaged — far-edge lane")

	if crab and crab.Parent then
		Items.CocoCrab = crab
	end
	const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Coconut Crab"] else nil
	const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Coconut Crab"] else nil
	const field_center = State.FieldPosition or State.Root.Position
	const field_size = State.FieldSize or Vector3.new(108, 4, 76)
	const half_x = math.max(field_size.X * 0.5 - 8, 10)
	const half_z = math.max(field_size.Z * 0.5 - 8, 10)

	-- Lock ONE far-edge lane opposite the crab for the whole fight (no mid-field switching)
	const init_crab_pos = get_crab_body(crab) or field_center
	const along_x = math.abs(init_crab_pos.Z - field_center.Z) >= math.abs(init_crab_pos.X - field_center.X)
	const lane_min = if along_x then field_center.X - half_x else field_center.Z - half_z
	const lane_max = if along_x then field_center.X + half_x else field_center.Z + half_z
	const fixed_far = if along_x
		then field_center.Z + (if init_crab_pos.Z >= field_center.Z then -half_z else half_z)
		else field_center.X + (if init_crab_pos.X >= field_center.X then -half_x else half_x)

	const start_lane = if along_x then State.Root.Position.X else State.Root.Position.Z
	local direction = if math.abs(lane_max - start_lane) >= math.abs(lane_min - start_lane) then 1 else -1
	local lock_until = os.clock() + DIRECTION_LOCK
	local last_hit_flip = -99
	local last_mat_check = 0
	local last_hp = State.Humanoid.Health
	local last_pos = State.Root.Position
	local stuck_time = 0
	const coconuts: { Vector3 } = {}

	while crab.Parent and State.Humanoid.Health > 0 and StateConfig.autofarm and StateConfig.crab and not Context.Cancelled do
		const now = os.clock()
		if (stingers or starsaw or StateConfig.crab_oil) and now - last_mat_check >= 0.4 then
			last_mat_check = now
			Materials(context, {
				Skip = true,
				Stingers = stingers,
				StarSaw = starsaw,
				Oil = StateConfig.crab_oil,
			})
		end

		table.clear(coconuts)
		for pos in Items.CrabCoconut do
			table.insert(coconuts, pos)
		end

		const rp = State.Root.Position
		const hp = State.Humanoid.Health
		const player_lane = if along_x then rp.X else rp.Z
		const player_perp = if along_x then rp.Z else rp.X

		-- Hit reaction: flip direction cleanly (debounced so we never jitter back into the claw)
		if hp < last_hp and now - last_hit_flip >= HIT_FLIP_DEBOUNCE then
			last_hit_flip = now
			direction = -direction
			lock_until = now + DIRECTION_LOCK
		end
		last_hp = hp

		-- Inspect falling coconuts relative to our current lane & direction
		local inside_coco: Vector3? = nil
		local inside_dsq = math.huge
		local blocked_ahead = false
		local blocked_behind = false

		for _, cpos in coconuts do
			const dx = cpos.X - rp.X
			const dz = cpos.Z - rp.Z
			const dsq = dx * dx + dz * dz
			if dsq < COCO_SAFE_RADIUS * COCO_SAFE_RADIUS and dsq < inside_dsq then
				inside_dsq = dsq
				inside_coco = cpos
			end

			const coco_lane = if along_x then cpos.X else cpos.Z
			const coco_perp = if along_x then cpos.Z else cpos.X
			if math.abs(coco_perp - fixed_far) < COCO_SAFE_RADIUS then
				const delta = (coco_lane - player_lane) * direction
				if delta > 0 and delta <= COCO_LOOKAHEAD then
					blocked_ahead = true
				elseif delta < 0 and -delta <= COCO_LOOKAHEAD then
					blocked_behind = true
				end
			end
		end

		local move_vec = Vector3.zero
		local should_move = true

		if inside_coco then
			-- Currently inside a falling coconut: exit straight outward, staying on the far side
			const ex = rp.X - inside_coco.X
			const ez = rp.Z - inside_coco.Z
			const ed = math.sqrt(ex * ex + ez * ez)
			if ed > 0.1 then
				move_vec = Vector3.new(ex / ed, 0, ez / ed)
			else
				move_vec = if along_x then Vector3.new(direction, 0, 0) else Vector3.new(0, 0, direction)
			end
		else
			const end_coord = if direction == 1 then lane_max else lane_min
			const dist_to_end = (end_coord - player_lane) * direction

			if dist_to_end <= 5 then
				-- Clean endpoint flip (only when we actually reach the opposite corner)
				direction = -direction
				lock_until = now + DIRECTION_LOCK
			elseif blocked_ahead then
				if now >= lock_until and not blocked_behind then
					direction = -direction
					lock_until = now + DIRECTION_LOCK
				else
					-- Sandwiched or freshly flipped: hold safely outside the coconut until one clears
					should_move = false
				end
			end

			if should_move then
				const target_coord = if direction == 1 then lane_max else lane_min
				const d_lane = target_coord - player_lane
				const d_perp = (fixed_far - player_perp) * 2
				const vx = if along_x then d_lane else d_perp
				const vz = if along_x then d_perp else d_lane
				const vlen = math.sqrt(vx * vx + vz * vz)
				if vlen > 0.2 then
					move_vec = Vector3.new(vx / vlen, 0, vz / vlen)
				end
			end
		end

		State.Humanoid:Move(move_vec, false)

		const dt = RunService.PreRender:Wait()
		if should_move and move_vec.Magnitude > 0.5 then
			const new_pos = State.Root.Position
			const moved = Vector3.new(new_pos.X - last_pos.X, 0, new_pos.Z - last_pos.Z).Magnitude
			if moved < 0.15 then
				stuck_time += dt
				if stuck_time >= 0.35 then
					Walk.Jump()
					const end_coord = if direction == 1 then lane_max else lane_min
					if math.abs(end_coord - (if along_x then new_pos.X else new_pos.Z)) <= 18 then
						direction = -direction
						lock_until = os.clock() + DIRECTION_LOCK
					end
					stuck_time = 0
				end
			else
				stuck_time = 0
			end
			last_pos = new_pos
		else
			stuck_time = 0
			last_pos = State.Root.Position
		end
	end

	State.Humanoid:Move(Vector3.zero, false)
	Manager.EnabledTasks.avoidcrab = nil
	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.crab then
		return false
	end

	if State.Humanoid.Health > 0 and not crab.Parent then
		collect_loot(field_center)
		retry_at = os.clock() + KILL_COOLDOWN
	else
		-- Player died or crab still alive: retry right after respawn instead of going off to farm
		retry_at = os.clock() + 2
	end
	return true
end)

const function refresh()
	retry_at = 0
	const enabled = StateConfig.autofarm and StateConfig.crab
	if not enabled then
		Manager.EnabledTasks.avoidcrab = nil
	end
	Manager.Cancel("crab", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("crab", refresh)
Config.OnChange("autofarm", refresh)
return nil
