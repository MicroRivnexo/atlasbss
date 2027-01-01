const State = require("@s/state")
const Context = State.Context
const StateConfig = require("@s/core/config").State

const Services = require("@s/services")
const UserInputService = Services.UserInputService
const Heartbeat = Services.RunService.Heartbeat
const PreRender = Services.RunService.PreRender

const function InAir(character: Model, humanoid: Humanoid): boolean
	if humanoid.Jump then
		return true
	end

	const state = humanoid:GetState()
	return state == Enum.HumanoidStateType.Freefall
		or state == Enum.HumanoidStateType.Landed
		or character:FindFirstChild("Glider") ~= nil
end

const function HorizontalDistanceSquared(from: Vector3, to: Vector3): number
	const dx, dz = to.X - from.X, to.Z - from.Z
	return dx * dx + dz * dz
end

const function Stopped(humanoid: Humanoid): boolean
	return humanoid.Health == 0 or Context.Cancelled == true or not StateConfig.autofarm
end

const function Jump()
	const disabled: { ConnectionGarbage? } = {}
	for _, v in getconnections(UserInputService.JumpRequest) do
		table.insert(disabled, v)
		v:Disable()
	end

	-- stylua: ignore start
	State.Humanoid.Jump = true
	for _, v in disabled do v:Enable() end
end

const function WaitUntilLanded(character: Model, humanoid: Humanoid): boolean
	const end_time = os.clock() + 4

	while not Stopped(humanoid) and os.clock() < end_time do
		if not InAir(character, humanoid) then
			return true
		end

		Heartbeat:Wait()
	end

	return false
end

const function MoveScaled(
	humanoid: Humanoid,
	root: BasePart,
	target: Vector3,
	max_speed: number,
	brake_radius: number
)
	const rp = root.Position
	const dx = target.X - rp.X
	const dz = target.Z - rp.Z
	const horiz = math.sqrt(dx * dx + dz * dz)

	if horiz <= 0.1 then
		humanoid:Move(Vector3.zero, false)
		return
	end

	const dir = Vector3.new(dx / horiz, 0, dz / horiz)
	const vel = root.AssemblyLinearVelocity
	const hvel = Vector3.new(vel.X, 0, vel.Z)
	const hspeed = hvel.Magnitude
	const forward_speed = hvel:Dot(dir)
	const ws = math.max(humanoid.WalkSpeed, 16)

	if horiz <= brake_radius then
		if hspeed > 6 then
			humanoid:Move(-hvel.Unit * math.clamp(hspeed / ws, 0.15, 0.85), false)
		else
			humanoid:Move(Vector3.zero, false)
		end
		return
	end

	const desired_speed = math.clamp(horiz * 2.4, 8, max_speed)
	if forward_speed > desired_speed + 6 then
		if forward_speed > desired_speed + 14 then
			const brake_mag = math.clamp((forward_speed - desired_speed) / ws, 0.15, 0.65)
			humanoid:Move(-dir * brake_mag, false)
		else
			humanoid:Move(Vector3.zero, false)
		end
	else
		const throttle = math.clamp(desired_speed / ws, 0.15, 1)
		const lateral = hvel - dir * forward_speed
		const corrected = dir * throttle - (lateral / ws) * 0.5
		if corrected.Magnitude > 1 then
			humanoid:Move(corrected.Unit, false)
		else
			humanoid:Move(corrected, false)
		end
	end
end

const function BrakeToSpeed(humanoid: Humanoid, root: BasePart, max_speed: number, timeout: number)
	const end_time = os.clock() + timeout
	while not Stopped(humanoid) and os.clock() < end_time do
		const vel = root.AssemblyLinearVelocity
		const hvel = Vector3.new(vel.X, 0, vel.Z)
		const hspeed = hvel.Magnitude
		if hspeed <= max_speed then
			break
		end
		const ws = math.max(humanoid.WalkSpeed, 16)
		humanoid:Move(-hvel.Unit * math.clamp(hspeed / ws, 0.15, 0.85), false)
		PreRender:Wait()
	end
	humanoid:Move(Vector3.zero, false)
end

const function MoveTowardFor(
	humanoid: Humanoid,
	root: BasePart,
	target: Vector3,
	duration: number,
	max_speed: number?,
	stop_radius: number?
): boolean
	const x, z = target.X, target.Z
	const stop_sq = if stop_radius then stop_radius * stop_radius else 16

	while not Stopped(humanoid) do
		const pos = root.Position
		const dx, dz = x - pos.X, z - pos.Z

		if dx * dx + dz * dz < stop_sq or duration <= 0 then
			if max_speed then
				humanoid:Move(Vector3.zero, false)
			end
			return true
		end

		if max_speed then
			MoveScaled(humanoid, root, target, max_speed, if stop_radius then math.min(stop_radius, 1.5) else 1.5)
		else
			humanoid:Move(Vector3.new(dx, 0, dz).Unit, false)
		end
		duration -= PreRender:Wait()
	end

	if max_speed then
		humanoid:Move(Vector3.zero, false)
	end
	return false
end

-- At a low frame rate 0.1 seconds is one or two frames, too few to call the character stuck.
const STUCK_FRAMES = 6
const STUCK_SECONDS = 0.65

const function WalkTo(
	humanoid: Humanoid,
	root: BasePart,
	target: Vector3,
	radius: number,
	spatial: boolean?,
	next_target: Vector3?,
	route_start_y: number?,
	farm_path: boolean?
): boolean
	const limit = radius * radius
	const bounded = not route_start_y and not farm_path
	const x, y, z = target.X, target.Y, target.Z
	local elapsed, stuck, stuck_frames = 0, 0, 0
	local last = root.Position
	local pos = last
	local moved_step = false

	const init_dist = math.sqrt(HorizontalDistanceSquared(last, target))
	const init_dy = if spatial then y - last.Y else 0
	const init_dist_3d = math.sqrt(init_dist * init_dist + init_dy * init_dy)
	local best_dist_sq = init_dist_3d * init_dist_3d
	local prev_dist_sq = best_dist_sq
	local last_progress = elapsed
	const visited_cells: { [string]: boolean? } = {}
	local cycle_revisits = 0
	local last_cell_key: string? = nil
	local cell_entered_at = elapsed
	const max_elapsed = if bounded
		then math.clamp(init_dist_3d / math.max(humanoid.WalkSpeed, 12) + 3.5, 6, 14)
		else math.huge

	const final_stop = not farm_path and not next_target
	const use_scaled = not farm_path and final_stop and radius <= 3 and humanoid.WalkSpeed > 55

	while not Stopped(humanoid) and not (farm_path and Context.Cancelled2) do
		const dx, dz = x - pos.X, z - pos.Z
		const dy = if spatial then y - pos.Y else 0
		const horizontal = dx * dx + dz * dz

		if horizontal + dy * dy < limit then
			if final_stop then
				humanoid:Move(Vector3.zero, false)
			end
			return true
		end

		if next_target and route_start_y and route_start_y > pos.Y + 2 then
			if horizontal > HorizontalDistanceSquared(pos, next_target) then
				return true
			end
		end

		const dist_3d_sq = horizontal + dy * dy
		const cy = if spatial then math.floor(pos.Y / 2) else 0
		const cell_key = `{math.floor(pos.X / 2)},{cy},{math.floor(pos.Z / 2)}`
		const approaching = dist_3d_sq < prev_dist_sq - 0.01
		if dist_3d_sq < best_dist_sq - 1 then
			best_dist_sq = dist_3d_sq
			last_progress = elapsed
			cell_entered_at = elapsed
			cycle_revisits = 0
			table.clear(visited_cells)
		elseif not approaching then
			if cell_key ~= last_cell_key then
				cell_entered_at = elapsed
				if visited_cells[cell_key] then
					cycle_revisits += 1
				else
					visited_cells[cell_key] = true
				end
			elseif elapsed - cell_entered_at >= 4 then
				break
			end
			if cycle_revisits >= 3 or elapsed - last_progress >= 12 then
				break
			end
		elseif elapsed - last_progress >= 12 then
			break
		end
		last_cell_key = cell_key
		prev_dist_sq = dist_3d_sq

		if
			(bounded and elapsed >= max_elapsed)
			or (stuck >= STUCK_SECONDS and stuck_frames >= STUCK_FRAMES)
			or (not spatial and horizontal == 0)
			or dist_3d_sq == 0
		then
			break
		end

		if horizontal == 0 then
			humanoid:Move(Vector3.zero, false)
		elseif use_scaled then
			const cap = if horizontal < 18 * 18 then 30 else 55
			MoveScaled(humanoid, root, target, cap, math.min(radius * 0.5, 1.5))
		else
			humanoid:Move(Vector3.new(dx, 0, dz).Unit, false)
		end

		const dt = PreRender:Wait()
		elapsed += dt

		pos = root.Position
		moved_step = (pos - last).Magnitude >= 0.1
		if elapsed > 0.2 and not moved_step then
			stuck += dt
			stuck_frames += 1

		else
			last = pos
			stuck, stuck_frames = 0, 0
		end
	end

	return false
end

-- At low fps, walking into a ladder doesn't start a climb unless the character is in the air,
-- so a blocked step that goes up is retried with a jump.
const function WalkRoute(
	humanoid: Humanoid,
	root: BasePart,
	target: Vector3,
	next_target: Vector3?,
	route_start_y: number
): boolean
	local reached = WalkTo(humanoid, root, target, 4, false, next_target, route_start_y)
	local misses = 0

	for _ = 1, 12 do
		const y = root.Position.Y
		if reached or misses >= 3 or Stopped(humanoid) or target.Y < y + 3 then
			break
		end

		Jump()
		reached = WalkTo(humanoid, root, target, 4, false, next_target, route_start_y)
		misses = if root.Position.Y > y + 1 then 0 else misses + 1
	end

	return reached
end

return {
	InAir = InAir,
	HorizontalDistanceSquared = HorizontalDistanceSquared,
	Stopped = Stopped,
	Jump = Jump,
	WaitUntilLanded = WaitUntilLanded,

	MoveScaled = MoveScaled,
	BrakeToSpeed = BrakeToSpeed,
	MoveTowardFor = MoveTowardFor,
	WalkTo = WalkTo,
	WalkRoute = WalkRoute,
}
