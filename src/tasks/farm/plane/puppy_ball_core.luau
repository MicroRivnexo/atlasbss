const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")
const Services = require("@s/services")
const Remotes = require("@s/remotes")
const RunService = Services.RunService
const LocalPlayer = Services.LocalPlayer

const Items = require("@s/listeners/state").Items
const Bucket = Items.PuppyBall
const FindField = require("@s/movement/field").Find
const CheckRange = require("@s/tasks/farm/check_range")
const Hit = require("@s/utils/hit")

const FLAT = Vector3.new(1, 0, 1)
const MAX_LEAD_TIME = 0.65
const BASE_PASS_THROUGH = 4.5
const MAX_PING_OVERSHOOT = 6
const SWEEP_LOCK_DIST = 5
const MAX_CHASE_TIME = 2.6
const FOCUS_MAX_CHASE_TIME = 4.5
const STUCK_PUSH_TIME = 0.25
const JUMP_COOLDOWN = 0.45
const CHASE_COOLDOWN = 0.8
const FOCUS_CHASE_COOLDOWN = 0.45
const GUIDANCE_MAX = 10
const GUIDANCE_REFRESH_AT = 90

const function log_ball(msg: string)
	const console = State.Console
	if console and console.Log then
		pcall(console.Log, "[PuppyBall] " .. msg)
	end
end

const function get_ping(): number
	if LocalPlayer and type(LocalPlayer.GetNetworkPing) == "function" then
		const ok, ping = pcall(function()
			return LocalPlayer:GetNetworkPing()
		end)
		if ok and type(ping) == "number" and ping == ping then
			return math.clamp(ping, 0, 0.5)
		end
	end
	return 0.12
end

const function needs_guidance_focus(ball: BasePart): boolean
	-- Plain TennisBall does not grant Reindeer Guidance; only focus ReindeerBall.
	if ball.Name ~= "ReindeerBall" then
		return false
	end
	if type(Remotes.GetBuffTile) ~= "function" then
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
	const left = dur - (workspace:GetServerTimeNow() - start)
	return left <= GUIDANCE_REFRESH_AT
end

const function has_live_sticker(context: Types.Context): boolean
	const field_name = State.FieldName
	const field = field_name and Items.Field and Items.Field[field_name]
	const stickers = field and field.Sticker
	if not stickers then
		return false
	end
	const now = os.clock()
	const id_map = Items.TokensIdMap
	const origin = context and context.Origin
	const range = context and context.Range
	for id, entry in stickers do
		const token = id_map and id_map[id]
		if token and (token.Collected or token.End <= now or (token.RetryAt and token.RetryAt > now)) then
			continue
		end
		const pos = if typeof(entry) == "Vector3" then entry else entry.Pos
		if pos and CheckRange(pos, origin, range) then
			return true
		end
	end
	return false
end

const function loss_reason(
	context: Types.Context,
	data: Types.PuppyBallData,
	root: BasePart,
	humanoid: Humanoid
): string
	if State.Root ~= root or State.Humanoid ~= humanoid or humanoid.Health <= 0 then
		return "char_changed"
	end
	const ball = data.Ball
	if Bucket[ball] ~= data then
		return if ball.Parent ~= workspace then "despawned" else "unwatched"
	end
	if not ball.Parent then
		return "despawned"
	end
	if not data.Ready then
		return "not_ready"
	end
	if os.clock() < (data.CooldownUntil or 0) then
		return "cooldown"
	end
	const pos = ball.Position
	const field = FindField(pos)
	if field ~= State.FieldName then
		return `out_of_field={tostring(field)}`
	end
	if not CheckRange(pos, context.Origin, context.Range) then
		return "out_of_range"
	end
	if context.Avoid and Hit(context.Avoid, root.Position, pos) then
		return "avoid"
	end
	return "unknown"
end

const function can_chase(context: Types.Context, data: Types.PuppyBallData): boolean
	const ball = data.Ball
	if not ball.Parent then
		return false
	end
	const pos = ball.Position
	const root = State.Root
	return data.Ready
		and root ~= nil
		and os.clock() >= (data.CooldownUntil or 0)
		and FindField(pos) == State.FieldName
		and CheckRange(pos, context.Origin, context.Range)
		and not (context.Avoid and Hit(context.Avoid, root.Position, pos))
end

const function intercept_direction(
	root_pos: Vector3,
	ball_pos: Vector3,
	ball_vel: Vector3,
	walk_speed: number,
	ping: number,
	fallback_dir: Vector3
): (Vector3, number)
	const flat_to_ball = (ball_pos - root_pos) * FLAT
	const dist = flat_to_ball.Magnitude
	const flat_vel = ball_vel * FLAT
	const ball_speed = flat_vel.Magnitude
	const speed = math.max(walk_speed, 16)

	local target = ball_pos
	if ball_speed > 2 and dist > 1.5 then
		const closing = -flat_vel:Dot(flat_to_ball) / dist
		if closing > 0 then
			-- Ball is approaching: solve exact intercept time and never aim behind ourselves.
			const a = ball_speed * ball_speed - speed * speed
			const b = 2 * flat_to_ball:Dot(flat_vel)
			const c = dist * dist
			local lead: number? = nil
			if math.abs(a) < 0.01 then
				if b < 0 then
					lead = -c / b
				end
			else
				const disc = b * b - 4 * a * c
				if disc >= 0 then
					const s = math.sqrt(disc)
					const t1 = (-b - s) / (2 * a)
					const t2 = (-b + s) / (2 * a)
					if t1 > 0 then
						lead = t1
					elseif t2 > 0 then
						lead = t2
					end
				end
			end
			if lead then
				target = ball_pos + flat_vel * math.clamp(lead, 0, MAX_LEAD_TIME)
				if (target - root_pos):Dot(flat_to_ball) < 0 then
					target = ball_pos
				end
			end
		else
			-- Moving sideways or away: lead ahead using travel time + ping compensation.
			const lead = math.clamp(dist / speed + ping * 0.5, 0.05, MAX_LEAD_TIME)
			target = ball_pos + flat_vel * lead
		end
	end

	const offset = (target - root_pos) * FLAT
	if offset.Magnitude > 0.35 then
		return offset.Unit, dist
	end
	if flat_to_ball.Magnitude > 0.1 then
		return flat_to_ball.Unit, dist
	end
	return fallback_dir, dist
end

return function(context: Types.Context, focus_mode: boolean?): boolean
	if not next(Bucket) then
		Manager.EnabledTasks.puppy_ball = nil
		Manager.EnabledTasks.puppy_ball_focus = nil
		return true
	end

	const root = State.Root
	const humanoid = State.Humanoid
	if not root or not humanoid or humanoid.Health <= 0 then
		return true
	end

	-- Even while building Reindeer Guidance to 10x, never skip a rare Rainbow Sticker.
	if focus_mode and has_live_sticker(context) then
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
		if focus_mode and not needs_guidance_focus(ball) then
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
	const max_chase = if focus_mode then FOCUS_MAX_CHASE_TIME else MAX_CHASE_TIME
	const cooldown = if focus_mode then FOCUS_CHASE_COOLDOWN else CHASE_COOLDOWN
	local close_since: number? = nil
	local sweep_dir: Vector3? = nil
	local sweep_until = 0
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
	local swept_done = false
	log_ball(
		string.format(
			"%s %s (dist=%.1f)",
			if focus_mode then "Focusing" else "Chasing",
			nearest.Ball.Name,
			nearestd
		)
	)
	const step_event = RunService.PreSimulation or RunService.PreRender or RunService.Heartbeat
	while true do
		-- Default character controls can overwrite a Heartbeat move before physics.
		step_event:Wait()
		const now = os.clock()
		if Bucket[nearest.Ball] ~= nearest or context.Cancelled or context.Cancelled2
			or State.Root ~= root or State.Humanoid ~= humanoid or humanoid.Health <= 0
			or now - started_at >= max_chase then
			break
		end
		if nearest.KickCount > start_kicks then
			kicked = true
			break
		end
		if sweep_dir and now >= sweep_until then
			swept_done = true
			break
		end
		if focus_mode and has_live_sticker(context) then
			break
		end
		if not can_chase(context, nearest) then
			break
		end

		const ball = nearest.Ball
		const ball_pos = ball.Position
		const root_pos = root.Position
		const ball_vel = ball.AssemblyLinearVelocity or Vector3.zero
		const ping = get_ping()
		const speed = math.max(humanoid.WalkSpeed, 16)

		local dir, dist = intercept_direction(
			root_pos,
			ball_pos,
			ball_vel,
			humanoid.WalkSpeed,
			ping,
			last_dir
		)

		-- Once close to the ball, lock a straight pass-through sweep scaled by ping
		-- (matches Atlas 1.0's run-through + short cooldown instead of stalling).
		if sweep_dir then
			dir = sweep_dir
			if dist <= SWEEP_LOCK_DIST then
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
			end
		elseif dist <= SWEEP_LOCK_DIST then
			close_since = close_since or now
			const pass_through = BASE_PASS_THROUGH + math.clamp(ping * speed * 0.5, 0, MAX_PING_OVERSHOOT)
			sweep_dir = if dir.Magnitude > 0.1 then dir else last_dir
			sweep_until = now + math.clamp(pass_through / speed, 0.18, 0.55) + ping * 0.5
			dir = sweep_dir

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
	end

	if State.Humanoid == humanoid and humanoid.Health > 0 then
		humanoid:Move(Vector3.zero, false)
	end
	-- Put ball on short cooldown after sweeping through (Atlas 1.0 pattern),
	-- then return true so tokens run immediately without stalling.
	if kicked or swept_done then
		if Bucket[nearest.Ball] == nearest then
			nearest.Ready = false
			nearest.CooldownUntil = os.clock() + cooldown
		end
		log_ball(string.format("Done %s (kicked=%s, swept=%s)", nearest.Ball.Name, tostring(kicked), tostring(swept_done)))
		return true
	end
	const reason = if context.Cancelled or context.Cancelled2
		then "cancelled"
		elseif os.clock() - started_at >= max_chase then "timeout"
		elseif focus_mode and has_live_sticker(context) then "sticker"
		else "lost"
	if reason == "lost" then
		const detail = loss_reason(context, nearest, root, humanoid)
		const ball_pos = nearest.Ball.Position
		const d = if State.Root then ((ball_pos - State.Root.Position) * FLAT).Magnitude else -1
		log_ball(string.format("Stop %s (lost: %s, dist=%.1f, field=%s)", nearest.Ball.Name, detail, d, tostring(State.FieldName)))
		-- Only abort the farm pass when the chase was explicitly cancelled or the character died/changed.
		return detail ~= "char_changed"
	end
	log_ball(string.format("Stop %s (%s)", nearest.Ball.Name, reason))
	if reason == "timeout" and Bucket[nearest.Ball] == nearest then
		nearest.Ready = false
		nearest.CooldownUntil = os.clock() + cooldown
		return true
	end
	return reason == "sticker"
end
