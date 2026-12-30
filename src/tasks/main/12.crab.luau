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
const DANGER_TTL = 3.2
const DANGER_RADIUS = 28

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

const function dist_to_segment_sq(p: Vector3, a: Vector3, b: Vector3): number
	const abx = b.X - a.X
	const abz = b.Z - a.Z
	const apx = p.X - a.X
	const apz = p.Z - a.Z
	const ab_len_sq = abx * abx + abz * abz
	if ab_len_sq <= 1e-4 then
		return apx * apx + apz * apz
	end
	const t = math.clamp((apx * abx + apz * abz) / ab_len_sq, 0, 1)
	const cx = a.X + abx * t - p.X
	const cz = a.Z + abz * t - p.Z
	return cx * cx + cz * cz
end

const function dist_to_part_xz(rp: Vector3, part: BasePart): number
	const local_p = part.CFrame:PointToObjectSpace(rp)
	const half = part.Size * 0.5
	const dx = math.max(math.abs(local_p.X) - half.X, 0)
	const dz = math.max(math.abs(local_p.Z) - half.Z, 0)
	return math.sqrt(dx * dx + dz * dz)
end

const function build_edge_points(center: Vector3, size: Vector3): { { Pos: Vector3, IsCorner: boolean } }
	-- Inset by 8 studs to stay clear of the field edge cliffs and palm tree trunks
	const half_x = math.max(size.X * 0.5 - 8, 10)
	const half_z = math.max(size.Z * 0.5 - 8, 10)
	const min_x = center.X - half_x
	const max_x = center.X + half_x
	const min_z = center.Z - half_z
	const max_z = center.Z + half_z
	const y = center.Y

	const points: { { Pos: Vector3, IsCorner: boolean } } = {}
	table.insert(points, { Pos = Vector3.new(min_x, y, min_z), IsCorner = true })
	table.insert(points, { Pos = Vector3.new(max_x, y, min_z), IsCorner = true })
	table.insert(points, { Pos = Vector3.new(min_x, y, max_z), IsCorner = true })
	table.insert(points, { Pos = Vector3.new(max_x, y, max_z), IsCorner = true })

	const step = 6
	local x = min_x + step
	while x < max_x - 2 do
		table.insert(points, { Pos = Vector3.new(x, y, min_z), IsCorner = false })
		table.insert(points, { Pos = Vector3.new(x, y, max_z), IsCorner = false })
		x += step
	end

	local z = min_z + step
	while z < max_z - 2 do
		table.insert(points, { Pos = Vector3.new(min_x, y, z), IsCorner = false })
		table.insert(points, { Pos = Vector3.new(max_x, y, z), IsCorner = false })
		z += step
	end

	-- Inner safe lane points so we can stand cleanly between two falling coconuts or dodge palm trees
	const inner_hx = math.max(half_x - 10, 6)
	const inner_hz = math.max(half_z - 10, 6)
	const ix_min, ix_max = center.X - inner_hx, center.X + inner_hx
	const iz_min, iz_max = center.Z - inner_hz, center.Z + inner_hz
	local ix = ix_min
	while ix <= ix_max + 1 do
		table.insert(points, { Pos = Vector3.new(ix, y, iz_min), IsCorner = false })
		table.insert(points, { Pos = Vector3.new(ix, y, iz_max), IsCorner = false })
		ix += 12
	end
	local iz = iz_min + 12
	while iz < iz_max - 2 do
		table.insert(points, { Pos = Vector3.new(ix_min, y, iz), IsCorner = false })
		table.insert(points, { Pos = Vector3.new(ix_max, y, iz), IsCorner = false })
		iz += 12
	end

	return points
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

type DangerSpot = {
	Pos: Vector3,
	Radius: number,
	Until: number,
}

const function is_point_safe(
	p: Vector3,
	crab_pos: Vector3?,
	crab_parts: { BasePart },
	coconuts: { Vector3 },
	danger_spots: { DangerSpot },
	now: number
): (boolean, number, number)
	local min_coco_sq = math.huge
	for _, cpos in coconuts do
		const dx = p.X - cpos.X
		const dz = p.Z - cpos.Z
		const dsq = dx * dx + dz * dz
		if dsq < min_coco_sq then
			min_coco_sq = dsq
		end
	end

	local min_part_dist = math.huge
	for _, part in crab_parts do
		if part.Parent then
			const d = dist_to_part_xz(p, part)
			if d < min_part_dist then
				min_part_dist = d
			end
		end
	end

	local crab_dist = math.huge
	if crab_pos then
		const dx = p.X - crab_pos.X
		const dz = p.Z - crab_pos.Z
		crab_dist = math.sqrt(dx * dx + dz * dz)
	end

	local safe_danger = true
	for _, spot in danger_spots do
		if now < spot.Until then
			const dx = p.X - spot.Pos.X
			const dz = p.Z - spot.Pos.Z
			if dx * dx + dz * dz < spot.Radius * spot.Radius then
				safe_danger = false
				break
			end
		end
	end

	const safe_coco = min_coco_sq >= COCO_SAFE_RADIUS * COCO_SAFE_RADIUS
	const safe_part = min_part_dist >= 28
	const safe_crab = crab_dist >= 48
	const safe_xband = not crab_pos or math.abs(p.Z - crab_pos.Z) >= 24

	return (safe_coco and safe_part and safe_crab and safe_xband and safe_danger), crab_dist, min_part_dist
end

const function pick_safe_spot(
	rp: Vector3,
	points: { { Pos: Vector3, IsCorner: boolean } },
	crab_pos: Vector3?,
	crab_parts: { BasePart },
	coconuts: { Vector3 },
	danger_spots: { DangerSpot },
	now: number,
	min_move: number?
): Vector3
	local best_pos = points[1].Pos
	local best_score = -math.huge
	const req_dist = min_move or 0

	for _, entry in points do
		const p = entry.Pos
		const move_dist = math.sqrt((p.X - rp.X) * (p.X - rp.X) + (p.Z - rp.Z) * (p.Z - rp.Z))
		const safe, crab_dist, part_dist = is_point_safe(p, crab_pos, crab_parts, coconuts, danger_spots, now)

		local min_coco_dist = 999
		for _, cpos in coconuts do
			const dx = p.X - cpos.X
			const dz = p.Z - cpos.Z
			const d = math.sqrt(dx * dx + dz * dz)
			if d < min_coco_dist then
				min_coco_dist = d
			end
		end

		local score = (if safe then 1000 else 0)
			+ math.min(crab_dist, 95) * 1.6
			+ math.min(part_dist, 65) * 2.2
			+ math.min(min_coco_dist, 42) * 3.0
			+ (if entry.IsCorner then 12 else 0)

		-- Hard penalty: NEVER choose a spot inside a falling coconut's landing circle
		if min_coco_dist < COCO_SAFE_RADIUS then
			score -= 1000
		end

		-- Enforce continuous strafing when already safe, without forcing bad jumps when escaping
		if req_dist > 0 then
			if move_dist < req_dist then
				score -= 220
			elseif move_dist <= 55 then
				score += 45
			else
				score -= (move_dist - 55) * 0.4
			end
		else
			score -= move_dist * 0.8
		end

		for _, spot in danger_spots do
			if now < spot.Until then
				const dx = p.X - spot.Pos.X
				const dz = p.Z - spot.Pos.Z
				const d = math.sqrt(dx * dx + dz * dz)
				if d < spot.Radius then
					score -= 400
				end
			end
		end

		-- Strongly discourage crossing in front of the crab/claws
		if crab_pos and dist_to_segment_sq(crab_pos, rp, p) < 42 * 42 then
			score -= 350
		end
		for _, part in crab_parts do
			if part.Parent and dist_to_segment_sq(part.Position, rp, p) < 24 * 24 then
				score -= 200
				break
			end
		end
		-- Never run THROUGH a falling coconut (unless we're already inside it escaping outward)
		for _, cpos in coconuts do
			const start_dsq = (cpos.X - rp.X) * (cpos.X - rp.X) + (cpos.Z - rp.Z) * (cpos.Z - rp.Z)
			if start_dsq > COCO_SAFE_RADIUS * COCO_SAFE_RADIUS and dist_to_segment_sq(cpos, rp, p) < COCO_SAFE_RADIUS * COCO_SAFE_RADIUS then
				score -= 800
				break
			end
		end

		if score > best_score then
			best_score = score
			best_pos = p
		end
	end

	return best_pos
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

	console.Status(true, "Coconut Crab engaged — edge strafe")

	if crab and crab.Parent then
		Items.CocoCrab = crab
	end
	const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Coconut Crab"] else nil
	const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Coconut Crab"] else nil
	const field_center = State.FieldPosition or State.Root.Position
	const field_size = State.FieldSize or Vector3.new(108, 4, 76)
	const edge_points = build_edge_points(field_center, field_size)
	const half_x = math.max(field_size.X * 0.5 - 8, 10)
	const half_z = math.max(field_size.Z * 0.5 - 8, 10)

	-- Track all significant crab BaseParts (claws, arms, legs, shell) using true OBB surface distance
	const crab_parts: { BasePart } = {}
	for _, desc in crab:GetDescendants() do
		if desc:IsA("BasePart") and desc.Name ~= "HumanoidRootPart" then
			const lname = string.lower(desc.Name)
			if
				desc.Size.Magnitude >= 4
				or string.find(lname, "claw", 1, true)
				or string.find(lname, "pincer", 1, true)
				or string.find(lname, "arm", 1, true)
			then
				table.insert(crab_parts, desc)
			end
		end
	end

	local anchor_target: Vector3? = nil
	local last_mat_check = 0
	local last_hp = State.Humanoid.Health
	local last_hit_at = -99
	local last_pos = State.Root.Position
	local stuck_time = 0
	const coconuts: { Vector3 } = {}
	const danger_spots: { DangerSpot } = {}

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

		-- Prune expired danger spots
		for i = #danger_spots, 1, -1 do
			if now >= danger_spots[i].Until then
				table.remove(danger_spots, i)
			end
		end

		table.clear(coconuts)
		for pos in Items.CrabCoconut do
			table.insert(coconuts, pos)
		end

		const rp = State.Root.Position
		const hp = State.Humanoid.Health
		-- Taking ANY damage immediately marks this spot dangerous and forces an escape
		if hp < last_hp then
			last_hit_at = now
			table.insert(danger_spots, { Pos = rp, Radius = DANGER_RADIUS, Until = now + DANGER_TTL })
			anchor_target = nil
			stuck_time = 0
		end
		last_hp = hp

		const crab_pos = get_crab_body(crab)
		const here_safe = is_point_safe(rp, crab_pos, crab_parts, coconuts, danger_spots, now)
		const target_invalid = if anchor_target
			then not is_point_safe(anchor_target, crab_pos, crab_parts, coconuts, danger_spots, now)
			else true

		-- Also abandon current target immediately if a coconut (we're not already inside) or crab blocks the path
		local path_blocked = false
		if anchor_target and not target_invalid then
			for _, cpos in coconuts do
				const start_dsq = (cpos.X - rp.X) * (cpos.X - rp.X) + (cpos.Z - rp.Z) * (cpos.Z - rp.Z)
				if start_dsq > COCO_SAFE_RADIUS * COCO_SAFE_RADIUS and dist_to_segment_sq(cpos, rp, anchor_target) < COCO_SAFE_RADIUS * COCO_SAFE_RADIUS then
					path_blocked = true
					break
				end
			end
			if not path_blocked and crab_pos and dist_to_segment_sq(crab_pos, rp, anchor_target) < 42 * 42 then
				path_blocked = true
			end
		end

		if target_invalid or path_blocked or not here_safe then
			-- When escaping danger (coconut/hit/claw), take the NEAREST safe pocket (including gaps between coconuts)
			const req = if not here_safe then 0 else 16
			anchor_target = pick_safe_spot(rp, edge_points, crab_pos, crab_parts, coconuts, danger_spots, now, req)
		end

		-- NEVER stand completely still waiting for a claw/coconut hit: keep smoothly strafing along safe edge
		const target = anchor_target
		if target then
			const dx = target.X - rp.X
			const dz = target.Z - rp.Z
			const dist = math.sqrt(dx * dx + dz * dz)
			if dist <= 5 then
				anchor_target = pick_safe_spot(rp, edge_points, crab_pos, crab_parts, coconuts, danger_spots, now, 20)
				const next_t = anchor_target
				if next_t then
					const ndx = next_t.X - rp.X
					const ndz = next_t.Z - rp.Z
					const ndist = math.sqrt(ndx * ndx + ndz * ndz)
					if ndist > 0.5 then
						State.Humanoid:Move(Vector3.new(ndx / ndist, 0, ndz / ndist), false)
					end
				end
			else
				State.Humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
			end
		end

		const dt = RunService.PreRender:Wait()
		if anchor_target then
			const new_pos = State.Root.Position
			const moved = Vector3.new(new_pos.X - last_pos.X, 0, new_pos.Z - last_pos.Z).Magnitude
			if moved < 0.15 then
				stuck_time += dt
				if stuck_time >= 0.35 then
					-- Blacklist blocked tree/wall spot, jump over snag, and re-pick
					table.insert(danger_spots, { Pos = anchor_target, Radius = 16, Until = os.clock() + 4.0 })
					Walk.Jump()
					anchor_target = nil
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
