const Manager = require("@s/core/manager")
const Listeners = require("@s/core/listeners")
const StateConfig = require("@s/core/config").State
const State = require("@s/state")
const FindField = require("@s/movement/field").Find
const RunService = require("@s/services").RunService

const Items = require("@s/listeners/state").Items
const Balls = Items.PuppyBall

const FLAT = Vector3.new(1, 0, 1)
const TOUCH_RANGE = 5.5
const TOUCH_TIME = 0.18
const KICK_GAIN = 2
const HIT_CHANGE = 7
const TRAIL_RATE = 8
const ROLL_SLOWDOWN = 18
const IDLE_SPEED = 5
const IDLE_READY_DELAY = 0.25
const RE_ENGAGE_TIMEOUT = 0.85
const FETCH_RANGE = 35
const FETCH_TIME = 15

const function is_toward_player(ball_pos: Vector3, velocity: Vector3): boolean
	const root = State.Root
	if not root then
		return false
	end
	const offset = (ball_pos - root.Position) * FLAT
	if offset.Magnitude < 1 then
		return false
	end
	return velocity:Dot(offset) < 0
end

const function watch(ball: Part)
	const data = {
		Ball = ball,
		Ready = true,
		LastKickAt = 0,
		LastTouchedAt = 0,
		KickCount = 0,
	}
	Balls[ball] = data

	Manager.EnabledTasks.puppy_ball = true
	Manager.CancelTask2("puppy_ball")

	local peak = 0
	local touched = 0
	local not_ready_since = 0
	local trail = Vector3.zero
	local prev_vel = Vector3.zero

	while Balls[ball] == data and ball.Parent ~= nil and Listeners.Get("puppy_ball1") do
		const dt = RunService.Heartbeat:Wait()
		if Balls[ball] ~= data or not ball.Parent then
			break
		end

		const now = os.clock()
		const velocity = ball.AssemblyLinearVelocity * FLAT
		const speed = velocity.Magnitude
		const change = (velocity - trail).Magnitude
		const step_delta = (velocity - prev_vel).Magnitude

		trail = trail:Lerp(velocity, math.min(dt * TRAIL_RATE, 1))

		const root = State.Root
		const offset = if root then (ball.Position - root.Position) * FLAT else Vector3.zero
		const dist = offset.Magnitude
		if root and dist < TOUCH_RANGE then
			touched = now
			data.LastTouchedAt = now
		end

		const velocity_flip = prev_vel.Magnitude > 3
			and speed > 3
			and prev_vel:Dot(velocity) < 0

		const kicked_event = speed > peak + KICK_GAIN
			or (touched == now and (change > HIT_CHANGE or step_delta > HIT_CHANGE))
			or velocity_flip

		if kicked_event then
			peak = speed
			const moving_toward = is_toward_player(ball.Position, velocity)
			const remote_hit = dist >= TOUCH_RANGE or now - touched > TOUCH_TIME

			if moving_toward and remote_hit then
				-- Puppy Bee or a wall bounced it back toward us: chase immediately.
				data.Ready = true
				not_ready_since = 0
				Manager.EnabledTasks.puppy_ball = true
				Manager.CancelTask2("puppy_ball")
			elseif not moving_toward and (touched == now or now - touched <= TOUCH_TIME) then
				-- Confirmed our kick pushed the ball away from us.
				data.Ready = false
				data.LastKickAt = now
				data.KickCount += 1
				not_ready_since = now
			elseif remote_hit and velocity_flip then
				-- Rebounded elsewhere; re-engage so we never stall waiting.
				data.Ready = true
				not_ready_since = 0
				Manager.EnabledTasks.puppy_ball = true
				Manager.CancelTask2("puppy_ball")
			end
		else
			peak = math.max(speed, peak - ROLL_SLOWDOWN * dt)
		end

		-- Recovery: quickly re-engage after a kick once the ball bounces back,
		-- slows down, or 0.85s passes (never ignore the ball after one hit).
		if not data.Ready then
			if not_ready_since == 0 then
				not_ready_since = now
			end
			const elapsed_wait = now - not_ready_since
			const rolling_back = speed > 2 and is_toward_player(ball.Position, velocity) and (dist >= TOUCH_RANGE or elapsed_wait > 0.15)
			const slowed_far = dist >= TOUCH_RANGE and speed < 12 and elapsed_wait >= 0.2
			const stopped_or_slow = speed <= IDLE_SPEED and elapsed_wait >= IDLE_READY_DELAY
			const hard_timeout = elapsed_wait >= RE_ENGAGE_TIMEOUT
			if rolling_back or slowed_far or stopped_or_slow or hard_timeout then
				data.Ready = true
				not_ready_since = 0
				Manager.EnabledTasks.puppy_ball = true
				Manager.CancelTask2("puppy_ball")
			end
		else
			not_ready_since = 0
		end

		prev_vel = velocity
	end

	if Balls[ball] == data then
		Balls[ball] = nil
	end
end

const function is_own(ball: Part): boolean
	const token = Items.FetchToken
	if token and os.clock() - token.Time < FETCH_TIME then
		if ((ball.Position - token.Pos) * FLAT).Magnitude < FETCH_RANGE then
			return true
		end
	end

	-- Fallback: handle late FetchToken hook arrival or pre-existing ball on active field.
	const field = State.FieldName
	return field ~= nil and FindField(ball.Position) == field
end

const function added(instance: Instance)
	if instance.Name == "TennisBall" and instance:IsA("Part") and not Balls[instance] and is_own(instance) then
		task.spawn(watch, instance)
	end
end

const function removed(instance: Instance)
	Balls[instance] = nil
end

return function()
	const enabled = StateConfig.puppy_ball
	Items.TaskPrioTokens.Fetch = if enabled then true else nil

	if enabled and not Listeners.Get("puppy_ball1") then
		Listeners.Add("puppy_ball1", workspace.ChildAdded:Connect(added))
		Listeners.Add("puppy_ball2", workspace.ChildRemoved:Connect(removed))

		for _, instance in workspace:GetChildren() do
			added(instance)
		end
	elseif not enabled then
		Listeners.Disconnect("puppy_ball1")
		Listeners.Disconnect("puppy_ball2")

		table.clear(Balls)
		Items.FetchToken = nil
		Manager.EnabledTasks.puppy_ball = nil
	end
end
