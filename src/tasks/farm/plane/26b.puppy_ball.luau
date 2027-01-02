const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")
const RunService = require("@s/services").RunService

const Bucket = require("@s/listeners/state").Items.PuppyBall
const FindField = require("@s/movement/field").Find
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const FLAT = Vector3.new(1, 0, 1)
const MAX_LEAD_TIME = 0.45
const PASS_THROUGH_STUDS = 2.5
const MIN_KICK_CONFIRM_TIME = 0.04
const MAX_CHASE_TIME = 2.5
const STUCK_PUSH_TIME = 0.3
const JUMP_COOLDOWN = 0.45

const function can_chase(context: Types.Context, data: Types.PuppyBallData): boolean
	const ball = data.Ball
	if not ball.Parent then
		return false
	end
	const pos = ball.Position
	const root = State.Root
	return data.Ready
		and root ~= nil
		and FindField(pos) == State.FieldName
		and CheckRange(pos, context.Origin, context.Range)
		and not (context.Avoid and Hit(context.Avoid, root.Position, pos))
end

const function intercept_direction(
	root_pos: Vector3,
	ball_pos: Vector3,
	ball_vel: Vector3,
	walk_speed: number,
	push_through: boolean,
	fallback_dir: Vector3
): (Vector3, number)
	const flat_to_ball = (ball_pos - root_pos) * FLAT
	const dist = flat_to_ball.Magnitude
	const flat_vel = ball_vel * FLAT
	const ball_speed = flat_vel.Magnitude

	local target = ball_pos
	if ball_speed > 2 and dist > 2 then
		const speed = math.max(walk_speed, 16)
		const lead = math.clamp(dist / speed, 0.05, MAX_LEAD_TIME)
		target = ball_pos + flat_vel * lead
	end

	const offset = (target - root_pos) * FLAT
	const offset_mag = offset.Magnitude
	if offset_mag > 0.35 then
		-- Aim past the predicted point so we run straight through the ball instead of stopping on it.
		const through = target + offset.Unit * PASS_THROUGH_STUDS
		const to_through = (through - root_pos) * FLAT
		if to_through.Magnitude > 0.1 then
			return to_through.Unit, dist
		end
		return offset.Unit, dist
	end
	if flat_to_ball.Magnitude > 0.1 then
		return flat_to_ball.Unit, dist
	end
	if push_through and fallback_dir.Magnitude > 0.1 then
		return fallback_dir, dist
	end
	return fallback_dir, dist
end

Manager.Add("puppy_ball", function(context)
	if not next(Bucket) then
		Manager.EnabledTasks.puppy_ball = nil
		return true
	end

	const root = State.Root
	const humanoid = State.Humanoid
	if not root or not humanoid or humanoid.Health <= 0 then
		return true
	end

	local nearest: Types.PuppyBallData?
	local nearestd = math.huge

	for ball, data in Bucket do
		if not data then
			continue
		end
		if not ball.Parent then
			Bucket[ball] = nil
			continue
		end
		const distance = (ball.Position - root.Position).Magnitude
		if distance < nearestd and can_chase(context, data) then
			nearest = data
			nearestd = distance
		end
	end

	if not nearest then
		return true
	end

	const start_kicks = nearest.KickCount
	const started_at = os.clock()
	local close_since: number? = nil
	local last_jump = 0
	local last_dir = (nearest.Ball.Position - root.Position) * FLAT
	if last_dir.Magnitude > 0.1 then
		last_dir = last_dir.Unit
	else
		last_dir = root.CFrame.LookVector * FLAT
		if last_dir.Magnitude > 0.1 then
			last_dir = last_dir.Unit
		end
	end

	local kicked = false
	while
		Bucket[nearest.Ball] == nearest
		and not context.Cancelled
		and not context.Cancelled2
		and humanoid.Health > 0
		and os.clock() - started_at < MAX_CHASE_TIME
	do
		const now = os.clock()
		-- Stop chasing immediately once our kick is confirmed so we flow right into tokens.
		if nearest.KickCount > start_kicks and now - started_at >= MIN_KICK_CONFIRM_TIME then
			kicked = true
			break
		end
		if not can_chase(context, nearest) then
			break
		end

		const ball = nearest.Ball
		const ball_pos = ball.Position
		const root_pos = root.Position
		const ball_vel = ball.AssemblyLinearVelocity or Vector3.zero

		const dir, dist = intercept_direction(
			root_pos,
			ball_pos,
			ball_vel,
			humanoid.WalkSpeed,
			close_since ~= nil and now - close_since >= STUCK_PUSH_TIME,
			last_dir
		)

		if dist <= 3.5 then
			close_since = close_since or now
			if
				(ball_pos.Y - root_pos.Y > 1.2 or now - close_since >= STUCK_PUSH_TIME)
				and now - last_jump >= JUMP_COOLDOWN
			then
				last_jump = now
				humanoid.Jump = true
			end
		else
			close_since = nil
			if ball_pos.Y - root_pos.Y > 1.8 and dist < 8 and now - last_jump >= JUMP_COOLDOWN then
				last_jump = now
				humanoid.Jump = true
			end
		end

		if dir.Magnitude > 0.1 then
			last_dir = dir
		end
		humanoid:Move(dir, false)
		RunService.Heartbeat:Wait()
	end

	-- Don't stop dead after a confirmed kick: return true so the next token task runs seamlessly.
	if kicked then
		return true
	end
	if context.Cancelled or context.Cancelled2 or humanoid.Health <= 0 then
		humanoid:Move(Vector3.zero, false)
	end
	return false
end, true, { "NoFarm" })
return nil
