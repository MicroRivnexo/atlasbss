const Manager = require("@s/core/manager")
const Listeners = require("@s/core/listeners")
const StateConfig = require("@s/core/config").State
const State = require("@s/state")
const FindField = require("@s/movement/field").Find
const Services = require("@s/services")
const RunService = Services.RunService
const Remotes = require("@s/remotes")

const Items = require("@s/listeners/state").Items
const Balls = Items.PuppyBall

const GUIDANCE_MAX = 10
const GUIDANCE_REFRESH_AT = 90

const function should_focus_ball(ball: BasePart): boolean
	if ball.Name ~= "ReindeerBall" or type(Remotes.GetBuffTile) ~= "function" then
		return false
	end
	const ok, tile = pcall(Remotes.GetBuffTile, "Reindeer Guidance")
	if not ok then
		return false
	end
	if not tile then
		return true
	end
	const stacks = tile.Combo
	if type(stacks) ~= "number" or stacks ~= stacks or stacks < GUIDANCE_MAX then
		return true
	end
	const start = tile.TimerStart
	const dur = tile.TimerDur
	if type(start) ~= "number" or type(dur) ~= "number" or dur <= 0 then
		return false
	end
	return dur - (workspace:GetServerTimeNow() - start) <= GUIDANCE_REFRESH_AT
end

const function wake_tasks(ball: BasePart)
	Manager.EnabledTasks.puppy_ball = true
	Manager.EnabledTasks.puppy_ball_focus = true
	Manager.CancelTask2("puppy_ball")
	if should_focus_ball(ball) then
		Manager.CancelTask2("puppy_ball_focus")
	end
end

const FLAT = Vector3.new(1, 0, 1)
const TOUCH_RANGE = 5.5
const MAX_TOUCH_HEIGHT = 7.5
const LATE_TOUCH_WINDOW = 0.25
const LATE_TOUCH_RANGE = 12
const KICK_DEBOUNCE = 0.35
const KICK_GAIN = 2
const HIT_CHANGE = 7
const TRAIL_RATE = 8
const ROLL_SLOWDOWN = 18
const FETCH_RANGE = 45
const FETCH_TIME = 20
const REPLICATE_WAIT = 1.5
const DEFAULT_COOLDOWN = 0.5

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

const function is_puppy_ball(instance: Instance): boolean
	return (instance.Name == "TennisBall" or instance.Name == "ReindeerBall") and instance:IsA("BasePart")
end

const function is_own(ball: BasePart): boolean
	const pos = ball.Position
	const token = Items.FetchToken
	if token and os.clock() - token.Time < FETCH_TIME then
		if ((pos - token.Pos) * FLAT).Magnitude < FETCH_RANGE then
			return true
		end
	end

	-- Fallback (matches Atlas 1.0 behavior): accept any Puppy Ball in the active field.
	const field = State.FieldName
	return field ~= nil and FindField(pos) == field
end

const function log_ball(msg: string)
	const console = State.Console
	if console and console.Log then
		pcall(console.Log, "[PuppyBall] " .. msg)
	end
end

const function watch(ball: BasePart)
	if not StateConfig.puppy_ball or not Listeners.Get("puppy_ball1") or ball.Parent ~= workspace or not is_puppy_ball(ball) or Balls[ball] then
		return
	end
	const data = {
		Ball = ball,
		Ready = true,
		CooldownUntil = 0,
		LastKickAt = 0,
		LastTouchedAt = 0,
		KickCount = 0,
	}
	Balls[ball] = data

	wake_tasks(ball)
	log_ball("Tracking " .. ball.Name .. " in " .. tostring(FindField(ball.Position) or State.FieldName or "?"))

	const initial_vel = (ball.AssemblyLinearVelocity or Vector3.zero) * FLAT
	local peak = initial_vel.Magnitude
	local touched = 0
	local trail = initial_vel
	local prev_vel = initial_vel

	while Balls[ball] == data and ball.Parent ~= nil and StateConfig.puppy_ball and Listeners.Get("puppy_ball1") do
		const dt = RunService.Heartbeat:Wait()
		if Balls[ball] ~= data or ball.Parent ~= workspace or not is_puppy_ball(ball) or not StateConfig.puppy_ball or not Listeners.Get("puppy_ball1") then
			break
		end

		const now = os.clock()
		const velocity = (ball.AssemblyLinearVelocity or Vector3.zero) * FLAT
		const speed = velocity.Magnitude
		const change = (velocity - trail).Magnitude
		const step_delta = (velocity - prev_vel).Magnitude

		trail = trail:Lerp(velocity, math.min(dt * TRAIL_RATE, 1))

		const root = State.Root
		const offset = if root then (ball.Position - root.Position) * FLAT else Vector3.zero
		const dist = offset.Magnitude
		const dy = if root then math.abs(ball.Position.Y - root.Position.Y) else math.huge
		if root and dist < TOUCH_RANGE and dy <= MAX_TOUCH_HEIGHT then
			touched = now
			data.LastTouchedAt = now
		end

		const velocity_flip = prev_vel.Magnitude > 3 and speed > 3 and prev_vel:Dot(velocity) < 0
		const kicked_event = speed > peak + KICK_GAIN
			or (touched == now and (change > HIT_CHANGE or step_delta > HIT_CHANGE))
			or velocity_flip

		if kicked_event then
			peak = speed
			const moving_toward = is_toward_player(ball.Position, velocity)
			if moving_toward and dist >= TOUCH_RANGE and now > data.LastKickAt then
				-- Bounced/hit back toward us: re-engage immediately.
				data.Ready = true
				data.CooldownUntil = 0
				wake_tasks(ball)
			elseif
				not moving_toward
				and speed > KICK_GAIN
				and dy <= MAX_TOUCH_HEIGHT
				and touched > 0
				and (touched == now or (now - touched <= LATE_TOUCH_WINDOW and dist < LATE_TOUCH_RANGE))
				and now - data.LastKickAt >= KICK_DEBOUNCE
			then
				-- Confirmed our kick launched the ball away from us.
				data.KickCount += 1
				data.LastKickAt = now
				data.Ready = false
				data.CooldownUntil = now + DEFAULT_COOLDOWN
			end
		else
			peak = math.max(speed, peak - ROLL_SLOWDOWN * dt)
		end

		-- Atlas 1.0-style safety: always re-engage once the short cooldown expires
		-- (or earlier if the ball is heading back toward us / stopped far away).
		if not data.Ready then
			const bounced_back = speed > 2 and is_toward_player(ball.Position, velocity) and dist >= TOUCH_RANGE and now > data.LastKickAt
			if now >= data.CooldownUntil or bounced_back then
				data.Ready = true
				data.CooldownUntil = 0
				wake_tasks(ball)
			end
		end

		prev_vel = velocity
	end

	if Balls[ball] == data then
		Balls[ball] = nil
	end
end

const function try_attach(instance: Instance)
	if not StateConfig.puppy_ball or not Listeners.Get("puppy_ball1") or not is_puppy_ball(instance) or Balls[instance] then
		return
	end
	if is_own(instance) then
		watch(instance)
		return
	end

	-- Roblox can fire ChildAdded before the server-replicated Position leaves (0, 0, 0).
	const deadline = os.clock() + REPLICATE_WAIT
	while instance.Parent ~= nil and os.clock() < deadline and StateConfig.puppy_ball and Listeners.Get("puppy_ball1") do
		RunService.Heartbeat:Wait()
		if not StateConfig.puppy_ball or not Listeners.Get("puppy_ball1") or instance.Parent ~= workspace or not is_puppy_ball(instance) or Balls[instance] then
			return
		end
		if is_own(instance) then
			watch(instance)
			return
		end
	end
end

const function added(instance: Instance)
	if is_puppy_ball(instance) and not Balls[instance] then
		task.spawn(try_attach, instance)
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
		Manager.EnabledTasks.puppy_ball_focus = nil
	end
end
