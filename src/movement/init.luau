const Types = require("@s/types")
const Items = require("@s/listeners/state").Items

const State = require("@s/state")
const Context = State.Context

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer
const WaitWhile = Services.WaitWhile

const Remotes = require("@s/remotes")
const Shops = require("@s/movement/shops")

const Pathfind = require("@s/movement/pathfinding").Pathfind
const Walk = require("@s/movement/walk")
const Stopped = Walk.Stopped

const MenuTask = require("@s/tasks/main/2.menus")
const DoDialog = MenuTask.DoDialog
const Dialog = MenuTask.Dialog

const CAVE_RANGE = 500
const JUMP_POS = Vector3.new(-2, 0, 8)

const params = RaycastParams.new()
params.IncludeInstances = { workspace.Cave }

local GummyLeave: () -> boolean
local MoveToGlueDispenser: (Vector3) -> boolean

--todo pathfinding to glue dispenser > use cannon
--todo if glider is active, disable it
--todo use glider for movement

const function Move(waypoint: Vector3, name: string?, waypoints: { Types.Waypoint }?, skip_cave_exit: boolean?): boolean
	if name == "Glue Dispenser" or name == "Gummy Mask" or name == "Gummyballer" then
		return MoveToGlueDispenser(waypoint)
	end

	if not skip_cave_exit and (State.Root.Position - waypoint).Magnitude > 9 and not GummyLeave() then
		return false
	end

	const root = State.Root
	const humanoid = State.Humanoid
	if (root.Position - waypoint).Magnitude <= 9 then
		return true
	end

	-- Global anti-stuck & retry across all toys/dispensers/NPCs/bosses:
	-- 3 Pathfind attempts with real back/sideways step-out if wedged under a tree/ledge,
	-- plus direct WalkTo finish if we stopped just short of the target.
	for attempt = 1, 3 do
		if Stopped(humanoid) then
			return false
		end

		Pathfind(waypoint, name, waypoints)
		if Stopped(humanoid) then
			return false
		end

		WaitWhile(function()
			return not Stopped(humanoid) and root.AssemblyLinearVelocity.Magnitude > 0.1
		end, 1.5)

		if Stopped(humanoid) then
			return false
		end

		local dist = (root.Position - waypoint).Magnitude
		if dist <= 10 then
			return true
		end

		if dist <= 32 then
			Walk.WalkTo(humanoid, root, waypoint, 6, false)
			dist = (root.Position - waypoint).Magnitude
			if dist > 10 and not Stopped(humanoid) then
				Walk.Jump()
				Walk.WalkTo(humanoid, root, waypoint, 6, false)
				dist = (root.Position - waypoint).Magnitude
			end
			if dist <= 10 then
				return true
			end
		end

		if attempt < 3 and not Stopped(humanoid) then
			-- Actually pull free from under trees/ledges before retrying Pathfind
			const to_wp = Vector3.new(waypoint.X - root.Position.X, 0, waypoint.Z - root.Position.Z)
			const flat_dir = if to_wp.Magnitude > 0.1 then to_wp.Unit else Vector3.new(1, 0, 0)
			const escape_dir = if attempt == 1
				then Vector3.new(-flat_dir.Z, 0, flat_dir.X) -- step sideways first
				else -flat_dir -- step straight back on second retry

			Walk.Jump()
			const esc_end = os.clock() + 0.55
			while os.clock() < esc_end and not Stopped(humanoid) do
				humanoid:Move(escape_dir, false)
				RunService.PreRender:Wait()
			end
			humanoid:Move(Vector3.zero, false)
			task.wait(0.1)
		end
	end

	return false
end

--todo update glue dispenser
MoveToGlueDispenser = function(waypoint: Vector3): boolean
	const character = State.Character
	const humanoid = State.Humanoid
	const root = State.Root

	if (root.Position - waypoint).Magnitude > CAVE_RANGE then
		const claimer = workspace.Toys:FindFirstChild("Gummy Bee Claimer")
		const platform = if claimer then claimer:FindFirstChild("Platform") else nil

		if
			not platform
			or not platform:IsA("BasePart")
			or not Move(platform.Position + JUMP_POS, "Gummy Bee Claimer", nil, true)
		then
			return false
		end

		const now = workspace:GetServerTimeNow()
		const last = Remotes.Cache().PlayerActiveTimes.Gumdrops
		local cooldown = if type(last) == "number" then math.clamp(2 - (now - last), 0, 2) else 0

		while cooldown > 0 and not Stopped(humanoid) do
			cooldown -= RunService.Heartbeat:Wait()
		end

		if not Walk.WaitUntilLanded(character, humanoid) then
			return false
		end

		Walk.Jump()
		const end_time = os.clock() + 4

		while not Items.GummyBee and os.clock() < end_time and RunService.Heartbeat:Wait() do
			if Stopped(humanoid) then
				return false
			end
		end

		Remotes.Event.PlayerActivesCommand({
			Name = "Gumdrops",
		})

		if
			not WaitWhile(function()
				return not Stopped(humanoid) and (root.Position - waypoint).Magnitude > CAVE_RANGE
			end, 4) or Stopped(humanoid)
		then
			return false
		end

		if not Walk.WaitUntilLanded(character, humanoid) then
			return false
		end
	end

	return Walk.WalkTo(humanoid, root, waypoint, 8, true)
end

GummyLeave = function(): boolean
	if (State.Root.Position - Shops.GummyBearShop).Magnitude >= CAVE_RANGE then
		return true
	end

	if table.find(Remotes.Cache().Accessories, "Gummy Mask") then
		const npc = workspace.NPCs["Gummy Bear"]
		if not Move(npc.Platform.Position, "Gummy Bear", nil, true) then
			return false
		end

		-- stylua: ignore start
		Remotes.Button("NPCs", nil, Player, npc)
		const visible = WaitWhile(function() return not Dialog.Visible end, 4)
		-- stylua: ignore end

		if not visible then
			return false
		end

		const root = State.Root
		const ok = DoDialog()

		if not ok then
			return false
		end

		if
			not WaitWhile(function()
				return (root.Position - npc.Platform.Position).Magnitude < CAVE_RANGE
			end, 4)
		then
			return false
		end
	else
		State.Humanoid.Health = 0
		Player.CharacterAdded:Wait()
		task.wait(1)
	end

	return not Context.Cancelled
end

const CLOUD_BOOSTS = {
	"Cloud Boost",
	"Cloud Boost+",
}

-- Use the same render interval across the whole route, including the last
-- turn into a pickup. Start conservatively until the first frame arrives.
const function approach(dx: number, dz: number, distance: number, speed: number): Vector3
	const step = math.max(distance, speed * (Context.MoveDelta or 1 / 8), 0.001)
	return Vector3.new(dx / step, 0, dz / step)
end

const function wait_step(): number
	const dt = RunService.PreRender:Wait()
	-- A single fast frame between slow ones must not produce a full-speed
	-- step right through a bend. Decay the observed peak over a few frames.
	Context.MoveDelta = math.clamp(math.max(dt, (Context.MoveDelta or 0) * 0.88), 1 / 120, 0.2)
	return dt
end

-- A path endpoint only means we reached the vicinity. The game acknowledges
-- tokens with Collect and target practice disks with Touch.
const function pickup(pos: Vector3, id: number, entry: Types.Token | Types.TargetData, beam: boolean, active: (() -> boolean)?): boolean
	const root, humanoid = State.Root, State.Humanoid
	const field = State.FieldName
	const radius = if beam then 2.6 else 2.25
	const started = os.clock()
	local last_progress = started
	local stalled_frames = 0
	local best = math.huge
	local arrived: number? = nil
	const function finish(confirmed: boolean): boolean
		Context.PickupUntil = nil
		if State.Root == root and State.Humanoid == humanoid and humanoid.Health > 0 then
			humanoid:Move(Vector3.zero, false)
		end
		return confirmed
	end
	while true do
		const now = os.clock()
		if Context.Cancelled or Context.Cancelled2 or State.Root ~= root or State.Humanoid ~= humanoid
			or humanoid.Health <= 0 or State.FieldName ~= field or (active and not active()) then
			return finish(false)
		end
		if beam then
			if Items.Precise[id] ~= entry then return finish(false) end
			if (entry :: Types.TargetData).Touched then return finish(true) end
		else
			if (entry :: Types.Token).Collected then return finish(true) end
			if Items.TokensIdMap[id] ~= entry then return finish(false) end
		end
		if now >= entry.End then return finish(false) end

		const delta = pos - root.Position
		const distance = math.sqrt(delta.X * delta.X + delta.Z * delta.Z)
		if distance < best - 0.25 then
			best = distance
			last_progress = now
			stalled_frames = 0
		else
			stalled_frames += 1
		end
		if (now - last_progress > (if beam then 0.75 else 0.45) and stalled_frames >= 3) or (arrived and now - arrived >= (if beam then 0.16 else 0.05)) then
			-- A missing acknowledgement must not stall the queue or erase the item.
			if beam then
				entry.RetryAt = now + 0.12
			else
				const token = entry :: Types.Token
				token.Misses = (token.Misses or 0) + 1
				token.RetryAt = now + math.min(2, 0.4 * token.Misses)
				-- Add a short detour cost to ranking only. Keep the actual ETA
				-- and the token's priority class unchanged.
				token.RetryCost = (humanoid.WalkSpeed * math.min(1, 0.5 * token.Misses)) ^ 2
			end
			return finish(false)
		end
		if not beam and not Context.PickupUntil and distance <= radius + math.min(3, humanoid.WalkSpeed * 0.1) then
			-- Let a token complete its last step and acknowledge before changing direction.
			Context.PickupUntil = now + 0.14
		end
		-- Aim at the center when no acknowledgement has arrived yet.
		-- The approach radius is only an ETA, not proof of collection.
		if distance <= 0.75 then
			arrived = arrived or now
			humanoid:Move(Vector3.zero, false)
		else
			-- Avoid crossing a small target repeatedly at high speed / low FPS.
			humanoid:Move(approach(delta.X, delta.Z, distance, humanoid.WalkSpeed), false)
		end
		wait_step()
	end
end

const function FarmParticle<K, V>(
	target: Vector3 | BasePart,
	range: number,
	bucket: ({ [K]: V? } | Types.TokenBucket)?,
	id: K?,
	remove: boolean?,
	collect: boolean?,
	moving: boolean?,
	cloud: boolean?,
	target_active: (() -> boolean)?
): boolean
	if bucket and type(id) == "number" and not moving and not cloud then
		if collect and bucket == Items.Precise then
			const entry = Items.Precise[id]
			return if entry then pickup(target :: Vector3, id, entry, true, target_active) else false
		elseif remove and Items.TokensIdMap then
			const entry = Items.TokensIdMap[id]
			if entry and (entry.Bucket1 == bucket or entry.Bucket2 == bucket) then
				return pickup(target :: Vector3, id, entry, false, target_active)
			end
		end
	end
	const root = State.Root
	const humanoid = State.Humanoid

	const range_sq = range * range
	const start = os.clock()

	local last, walking = root.Position, nil
	local stuck, stuck_frames = 0, 0
	local best_dist_sq = math.huge
	local last_progress = start
	local cloud_started: number? = nil

	while true do
		if Context.Cancelled or Context.Cancelled2 or State.Root ~= root or State.Humanoid ~= humanoid
			or humanoid.Health <= 0 or bucket and id and not bucket[id] or target_active and not target_active() then
			if target_active and walking and State.Humanoid == humanoid and State.Root == root then
				humanoid:Move(Vector3.zero, false)
			end
			return false
		end

		const now_clk = os.clock()
		const player_pos = root.Position
		const pos = if moving then target.Position else target

		const dx = pos.X - player_pos.X
		const dz = pos.Z - player_pos.Z
		const distance = dx * dx + dz * dz

		if distance < best_dist_sq - 1 then
			best_dist_sq = distance
			last_progress = now_clk
		elseif not cloud_started and now_clk - last_progress > (if target_active then 0.75 else 4) then
			if target_active then humanoid:Move(Vector3.zero, false) end
			return false
		end

		if distance < range_sq then
			if target_active and walking then humanoid:Move(Vector3.zero, false) end
			if cloud then
				const now = workspace:GetServerTimeNow()
				for _, v in CLOUD_BOOSTS do
					const started = Remotes.GetBuffInfo(v)
					if started and now - started < 1 then
						cloud = nil
						cloud_started = nil
						break
					end
				end

				if cloud then
					if not cloud_started then
						cloud_started = now_clk
					elseif now_clk - cloud_started > 4 then
						return false
					end

					if not (walking and distance > 9) then
						walking = nil
						RunService.Heartbeat:Wait()
						continue
					end
				else
					if remove and bucket and id then
						bucket[id] = nil
					end

					return true
				end
			else
				if remove and bucket and id then
					bucket[id] = nil
				end

				return true
			end
		else
			cloud_started = nil
		end

		walking = true
		if target_active and humanoid.WalkSpeed and humanoid.WalkSpeed > 0 then
			humanoid:Move(approach(dx, dz, math.sqrt(distance), humanoid.WalkSpeed), false)
		else
			humanoid:Move(Vector3.new(dx, 0, dz).Unit, false)
		end
		const dt = wait_step()

		if os.clock() - start > 0.2 and (root.Position - last).Magnitude < 0.1 then
			stuck += dt
			-- Match WalkTo: a single stalled render frame is not a blocked path.
			stuck_frames += 1
			if stuck >= 0.65 and stuck_frames >= 6 then
				if target_active then humanoid:Move(Vector3.zero, false) end
				return false
			end
		else
			last = root.Position
			stuck, stuck_frames = 0, 0
		end
	end
end

return {
	Move = Move,
	GummyLeave = GummyLeave,
	FarmParticle = FarmParticle,
}
