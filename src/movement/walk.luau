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

	const init_dist = math.sqrt(HorizontalDistanceSquared(last, target))
	const max_elapsed = if bounded
		then math.clamp(init_dist / math.max(humanoid.WalkSpeed, 12) + 3.5, 6, 14)
		else math.huge

	-- Determine whether we should slow down on arrival (sharp turn, ledge/climb, narrow radius, or final stop)
	local slow_on_arrive = not farm_path
	local straight_pass = false
	if not farm_path and next_target then
		const to_cur = Vector3.new(x - last.X, 0, z - last.Z)
		const to_nxt = Vector3.new(next_target.X - x, 0, next_target.Z - z)
		const height_step = math.abs(next_target.Y - target.Y)
		if to_cur.Magnitude > 0.5 and to_nxt.Magnitude > 0.5 and height_step <= 2 then
			straight_pass = to_cur.Unit:Dot(to_nxt.Unit) > 0.72
		end
	end
	if straight_pass and radius >= 4 then
		slow_on_arrive = false
	end

	while not Stopped(humanoid) and not (farm_path and Context.Cancelled2) do
		const dx, dz = x - pos.X, z - pos.Z
		const dy = if spatial then y - pos.Y else 0
		const horizontal = dx * dx + dz * dz

		if horizontal + dy * dy < limit then
			if slow_on_arrive then
				humanoid:Move(Vector3.zero, false)
			end
			return true
		end

		if next_target and route_start_y and route_start_y > pos.Y + 2 then
			if horizontal > HorizontalDistanceSquared(pos, next_target) then
				return true
			end
		end

		if (bounded and elapsed >= max_elapsed) or (stuck > 0.1 and stuck_frames >= STUCK_FRAMES) or horizontal == 0 then
			break
		end

		if not farm_path and humanoid.WalkSpeed > 36 then
			const cap = if radius <= 3
				then (if horizontal < 18 * 18 then 30 else 55)
				elseif slow_on_arrive
					then (if horizontal < 18 * 18 then 36 else 60)
					else 60
			MoveScaled(humanoid, root, target, cap, if slow_on_arrive then math.min(radius * 0.5, 1.5) else 0)
		else
			humanoid:Move(Vector3.new(dx, 0, dz).Unit, false)
		end

		const dt = PreRender:Wait()
		elapsed += dt

		pos = root.Position
		if elapsed > 0.2 and (pos - last).Magnitude < 0.1 then
			stuck += dt
			stuck_frames += 1

			if not bounded and stuck > 0.1 and stuck_frames >= STUCK_FRAMES then
				break
			end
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
