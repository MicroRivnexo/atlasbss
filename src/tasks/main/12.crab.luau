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

const function get_crab_part(crab: Model): BasePart?
	const body = crab:FindFirstChild("HumanoidRootPart")
	if body and body:IsA("BasePart") then
		return body
	end
	if crab.PrimaryPart then
		return crab.PrimaryPart
	end
	const torso = crab:FindFirstChild("Torso")
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return nil
end

const function clamp_dir_to_bounds(rp: Vector3, vx: number, vz: number, min_x: number, max_x: number, min_z: number, max_z: number): (number, number)
	if (rp.X <= min_x and vx < 0) or (rp.X >= max_x and vx > 0) then
		vx = 0
	end
	if (rp.Z <= min_z and vz < 0) or (rp.Z >= max_z and vz > 0) then
		vz = 0
	end
	return vx, vz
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

	console.Status(true, "Coconut Crab engaged — safe X-lane")

	if crab and crab.Parent then
		Items.CocoCrab = crab
	end
	const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Coconut Crab"] else nil
	const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Coconut Crab"] else nil
	const field_center = State.FieldPosition or Vector3.new(-254.48, 68.97, 469.46)
	-- Keep a safe 10-stud buffer inside real FlowerZone.Size so we never walk off the cliff edge
	const raw_size = if State.Field then State.Field.Size else Vector3.new(120.31, 1, 84.33)
	const half_x = math.max(raw_size.X * 0.5 - 10, 10)
	const half_z = math.max(raw_size.Z * 0.5 - 10, 10)
	const min_x = field_center.X - half_x
	const max_x = field_center.X + half_x
	const min_z = field_center.Z - half_z
	const max_z = field_center.Z + half_z

	-- The crab model only contains Torso/Head/HumanoidRootPart (no Claw parts).
	-- Always run the long 112-stud X strip on the Z edge OPPOSITE the crab.
	const init_part = get_crab_part(crab)
	const init_crab = if init_part then init_part.Position else field_center
	local lane_z = if init_crab.Z >= field_center.Z then min_z else max_z
	local direction = if init_crab.X >= State.Root.Position.X then -1 else 1
	local flip_lock = os.clock() + 1.5
	local lane_lock = os.clock() + 3.0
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
		const crab_part = get_crab_part(crab)
		const crab_pos = if crab_part then crab_part.Position else nil

		local crab_dist = math.huge
		local crab_dx = 0
		local strike_center: Vector3? = nil
		local crab_fwd = Vector3.new(0, 0, -1)
		local in_strike = false

		if crab_part and crab_pos then
			const raw_fwd = crab_part.CFrame.LookVector
			const fl = math.sqrt(raw_fwd.X * raw_fwd.X + raw_fwd.Z * raw_fwd.Z)
			if fl > 0.05 then
				crab_fwd = Vector3.new(raw_fwd.X / fl, 0, raw_fwd.Z / fl)
			end
			const vel = crab_part.AssemblyLinearVelocity
			const crab_speed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
			const pred_z = crab_pos.Z + vel.Z * 0.4

			-- Forward claw strike zone: bigger radius when the crab stops to swing
			const strike_radius = if crab_speed < 3 then 32 else 28
			strike_center = crab_pos + crab_fwd * 18
			const sc = strike_center
			const sdx = rp.X - sc.X
			const sdz = rp.Z - sc.Z
			in_strike = (sdx * sdx + sdz * sdz) < strike_radius * strike_radius

			crab_dx = crab_pos.X - rp.X
			const dz = crab_pos.Z - rp.Z
			crab_dist = math.sqrt(crab_dx * crab_dx + dz * dz)

			-- Switch lane_z earlier before the crab arrives in swing range
			if (math.abs(crab_pos.Z - lane_z) < 34 or math.abs(pred_z - lane_z) < 28) and crab_dist < 52 and now >= lane_lock then
				lane_z = if lane_z == min_z then max_z else min_z
				direction = if crab_pos.X >= rp.X then -1 else 1
				lane_lock = now + 3.2
				flip_lock = now + 1.4
			elseif crab_dist < 48 and (crab_dx * direction) > 6 and now >= flip_lock then
				direction = -direction
				flip_lock = now + 1.6
			end
		end

		-- Hit reaction: immediately vacate current Z lane or flip away if crab is ahead
		if hp < last_hp and now - last_hit_flip >= 1.2 then
			last_hit_flip = now
			if crab_pos and math.abs(crab_pos.Z - lane_z) < 38 and now >= lane_lock then
				lane_z = if lane_z == min_z then max_z else min_z
				direction = if crab_pos.X >= rp.X then -1 else 1
				lane_lock = now + 3.2
				flip_lock = now + 1.4
			elseif crab_pos and (crab_dx * direction) > 0 then
				direction = -direction
				flip_lock = now + 1.5
			end
		end
		last_hp = hp

		-- Inspect falling coconuts along our active X lane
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

			if math.abs(cpos.Z - lane_z) < COCO_SAFE_RADIUS then
				const ahead = (cpos.X - rp.X) * direction
				if ahead > 0 and ahead <= COCO_LOOKAHEAD then
					blocked_ahead = true
				elseif ahead < 0 and -ahead <= COCO_LOOKAHEAD then
					blocked_behind = true
				end
			end
		end

		local move_vec = Vector3.zero
		local should_move = true

		if inside_coco then
			-- Exit directly outside the falling coconut, clamped inside field bounds
			const ex = rp.X - inside_coco.X
			const ez = rp.Z - inside_coco.Z
			const ed = math.sqrt(ex * ex + ez * ez)
			local vx, vz = if ed > 0.1 then ex / ed else 0, if ed > 0.1 then ez / ed else 0
			vx, vz = clamp_dir_to_bounds(rp, vx, vz, min_x, max_x, min_z, max_z)
			const vl = math.sqrt(vx * vx + vz * vz)
			if vl > 0.1 then
				move_vec = Vector3.new(vx / vl, 0, vz / vl)
			else
				move_vec = Vector3.new(if rp.X < field_center.X then 1 else -1, 0, if rp.Z < field_center.Z then 1 else -1).Unit
			end
		elseif crab_pos and (in_strike or crab_dist < 28) then
			-- Inside the crab's forward claw strike zone: sidestep perpendicular to crab facing immediately
			const px, pz = -crab_fwd.Z, crab_fwd.X
			const side_sign = if (rp.X - crab_pos.X) * px + (rp.Z - crab_pos.Z) * pz >= 0 then 1 else -1
			local vx = px * side_sign
			local vz = pz * side_sign
			vx, vz = clamp_dir_to_bounds(rp, vx, vz, min_x, max_x, min_z, max_z)
			-- If clamped against the cliff, push straight back away from crab
			if vx * vx + vz * vz < 0.05 then
				const ax = rp.X - crab_pos.X
				const az = rp.Z - crab_pos.Z
				vx, vz = clamp_dir_to_bounds(rp, ax, az, min_x, max_x, min_z, max_z)
			end
			const vl = math.sqrt(vx * vx + vz * vz)
			if vl > 0.1 then
				move_vec = Vector3.new(vx / vl, 0, vz / vl)
			end
		else
			const target_x = if direction == 1 then max_x else min_x
			if (target_x - rp.X) * direction <= 5 then
				direction = -direction
				flip_lock = now + 1.6
			elseif blocked_ahead then
				const crab_behind = crab_pos ~= nil and crab_dist < 46 and (crab_dx * -direction) > 0
				if now >= flip_lock and not blocked_behind and not crab_behind then
					direction = -direction
					flip_lock = now + 1.6
				else
					should_move = false
				end
			end

			if should_move then
				const tx = if direction == 1 then max_x else min_x
				const dx = tx - rp.X
				const dz = lane_z - rp.Z
				const d = math.sqrt(dx * dx + dz * dz)
				if d > 0.2 then
					local vx, vz = dx / d, dz / d
					-- Deflect smoothly around the crab's forward claw strike zone so we never step into it
					if strike_center and crab_pos then
						const nx = rp.X + vx * 10
						const nz = rp.Z + vz * 10
						const sdx = nx - strike_center.X
						const sdz = nz - strike_center.Z
						const bdx = nx - crab_pos.X
						const bdz = nz - crab_pos.Z
						if sdx * sdx + sdz * sdz < 30 * 30 or bdx * bdx + bdz * bdz < 28 * 28 then
							const ax = rp.X - strike_center.X
							const az = rp.Z - strike_center.Z
							const al = math.sqrt(ax * ax + az * az)
							if al > 0.1 then
								vx, vz = clamp_dir_to_bounds(rp, ax / al, az / al, min_x, max_x, min_z, max_z)
							end
						end
					end
					const vl = math.sqrt(vx * vx + vz * vz)
					if vl > 0.1 then
						move_vec = Vector3.new(vx / vl, 0, vz / vl)
					end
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
					const end_x = if direction == 1 then max_x else min_x
					if math.abs(end_x - new_pos.X) <= 18 then
						direction = -direction
						flip_lock = os.clock() + 1.6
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
