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

	console.Status(true, "Coconut Crab engaged — perimeter orbit")

	if crab and crab.Parent then
		Items.CocoCrab = crab
	end
	const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Coconut Crab"] else nil
	const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Coconut Crab"] else nil
	const field_center = State.FieldPosition or State.Root.Position
	-- State.FieldSize already subtracts (-10, 0, -10) for Coconut Field!
	-- Use the real FlowerZone Part.Size so the perimeter orbit isn't shrunk by 28 studs into the crab.
	const raw_size = if State.Field then State.Field.Size else Vector3.new(118, 4, 86)
	const half_x = math.max(raw_size.X * 0.5 - 3.5, 10)
	const half_z = math.max(raw_size.Z * 0.5 - 3.5, 10)

	const corners = {
		Vector3.new(field_center.X - half_x, field_center.Y, field_center.Z - half_z),
		Vector3.new(field_center.X + half_x, field_center.Y, field_center.Z - half_z),
		Vector3.new(field_center.X + half_x, field_center.Y, field_center.Z + half_z),
		Vector3.new(field_center.X - half_x, field_center.Y, field_center.Z + half_z),
	}

	const function step_corner(idx: number, dir: number): number
		return ((idx - 1 + dir) % 4) + 1
	end

	-- Start by heading to the corner farthest from Coconut Crab, orbiting away from it
	const init_crab = get_crab_body(crab) or field_center
	local corner_idx = 1
	local best_cd = -1
	for i, c in corners do
		const dx = c.X - init_crab.X
		const dz = c.Z - init_crab.Z
		const d = dx * dx + dz * dz
		if d > best_cd then
			best_cd = d
			corner_idx = i
		end
	end
	const cw_c = corners[step_corner(corner_idx, 1)]
	const ccw_c = corners[step_corner(corner_idx, -1)]
	const cw_d = (cw_c.X - init_crab.X) * (cw_c.X - init_crab.X) + (cw_c.Z - init_crab.Z) * (cw_c.Z - init_crab.Z)
	const ccw_d = (ccw_c.X - init_crab.X) * (ccw_c.X - init_crab.X) + (ccw_c.Z - init_crab.Z) * (ccw_c.Z - init_crab.Z)
	local lap_dir = if cw_d >= ccw_d then 1 else -1
	local flip_lock = os.clock() + 1.2
	local last_hit_flip = -99
	local unstuck_until = 0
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

		-- Advance corner cleanly as we orbit around the outer rectangle
		local goal = corners[corner_idx]
		local to_goal = Vector3.new(goal.X - rp.X, 0, goal.Z - rp.Z)
		if to_goal.Magnitude <= 6 then
			corner_idx = step_corner(corner_idx, lap_dir)
			goal = corners[corner_idx]
			to_goal = Vector3.new(goal.X - rp.X, 0, goal.Z - rp.Z)
		end

		const fwd = if to_goal.Magnitude > 0.1 then to_goal.Unit else Vector3.new(1, 0, 0)
		const crab_pos = get_crab_body(crab)
		local crab_dist = math.huge
		local crab_dot = -1
		if crab_pos then
			const to_crab = Vector3.new(crab_pos.X - rp.X, 0, crab_pos.Z - rp.Z)
			crab_dist = to_crab.Magnitude
			if crab_dist > 0.1 then
				crab_dot = (to_crab.X * fwd.X + to_crab.Z * fwd.Z) / crab_dist
			end
		end

		-- Only reverse if the crab is IN FRONT of us blocking our path (never flip into a crab behind us)
		-- Emergency flip (ignores lock) if the crab is dangerously close right ahead (< 28 studs)
		const emergency_block = crab_dist < 28 and crab_dot > 0.2
		if (emergency_block or (crab_dist < 42 and crab_dot > 0.35 and now >= flip_lock)) then
			lap_dir = -lap_dir
			corner_idx = step_corner(corner_idx, lap_dir)
			flip_lock = now + 2.0
			goal = corners[corner_idx]
			to_goal = Vector3.new(goal.X - rp.X, 0, goal.Z - rp.Z)
		elseif hp < last_hp and now - last_hit_flip >= 1.5 and crab_dot > 0.15 then
			last_hit_flip = now
			lap_dir = -lap_dir
			corner_idx = step_corner(corner_idx, lap_dir)
			flip_lock = now + 2.0
			goal = corners[corner_idx]
			to_goal = Vector3.new(goal.X - rp.X, 0, goal.Z - rp.Z)
		end
		last_hp = hp

		const move_fwd = if to_goal.Magnitude > 0.1 then to_goal.Unit else fwd
		local inside_coco: Vector3? = nil
		local inside_dsq = math.huge
		local coco_ahead = false

		for _, cpos in coconuts do
			const dx = cpos.X - rp.X
			const dz = cpos.Z - rp.Z
			const dsq = dx * dx + dz * dz
			if dsq < COCO_SAFE_RADIUS * COCO_SAFE_RADIUS and dsq < inside_dsq then
				inside_dsq = dsq
				inside_coco = cpos
			end

			const proj = dx * move_fwd.X + dz * move_fwd.Z
			const perp = math.abs(-dx * move_fwd.Z + dz * move_fwd.X)
			if proj > 0 and proj <= COCO_LOOKAHEAD and perp < COCO_SAFE_RADIUS then
				coco_ahead = true
			end
		end

		local move_vec = move_fwd
		local should_move = true

		if inside_coco then
			-- Exit directly away from the coconut we're inside
			const ex = rp.X - inside_coco.X
			const ez = rp.Z - inside_coco.Z
			const ed = math.sqrt(ex * ex + ez * ez)
			if ed > 0.1 then
				move_vec = Vector3.new(ex / ed, 0, ez / ed)
			end
		elseif coco_ahead then
			if now >= flip_lock and crab_dot > -0.25 then
				-- Flip only when safe (won't run straight backward into the crab)
				lap_dir = -lap_dir
				corner_idx = step_corner(corner_idx, lap_dir)
				flip_lock = now + 1.8
				const ng = corners[corner_idx]
				const nv = Vector3.new(ng.X - rp.X, 0, ng.Z - rp.Z)
				if nv.Magnitude > 0.1 then
					move_vec = nv.Unit
				end
			else
				-- Hold outside the coconut until it lands
				should_move = false
				move_vec = Vector3.zero
			end
		elseif now < unstuck_until then
			-- Slide gently inward past palm tree / giant coconut snag on the corner
			const to_c = Vector3.new(field_center.X - rp.X, 0, field_center.Z - rp.Z)
			if to_c.Magnitude > 0.1 then
				move_vec = (move_fwd + to_c.Unit * 0.45).Unit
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
					unstuck_until = os.clock() + 0.55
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
