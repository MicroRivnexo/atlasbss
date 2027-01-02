const Types = require("@s/types")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Tasks = require("@s/core/tasks")

const Services = require("@s/services")
const RunService = Services.RunService
const UserInputService = Services.UserInputService

const ShiftLock = require("@s/movement/face").ShiftLock
const GetBuffInfo = require("@s/remotes").GetBuffInfo
const GetField = require("@s/tasks/farm/get_field")

const Items = require("@s/listeners/state").Items
const Bubbles = Items.Bubble
const Balloons = Items.Balloon
const Blooms = Items.Bloom
const Flames = Items.Flame

const DIRECTIONS: { [string]: Vector3? } = {
	North = Vector3.new(0, 0, -1),
	West = Vector3.new(-1, 0, 0),
	South = Vector3.new(0, 0, 1),
	East = Vector3.new(1, 0, 0),
}

const GYRO_NAME = "AtlasFaceGyro"
const GYRO_MAX_TORQUE = Vector3.new(0, 1000000, 0)
const GYRO_ZERO_TORQUE = Vector3.zero
const GYRO_P = 30000
const GYRO_D = 400

const FLAME_REACH_SQ = 22 * 22
const FLAME_FAR_SQ = 35 * 35
const DARK_REFRESH_RANGE_SQ = 26 * 26
const DARK_REFRESH_TIME = 4.5
const FLAME_HOLD_SECONDS = 0.52

-- Keep yaw independent from the current pickup. The flame packet, not the
-- player's movement direction, tells us when the swing changed a flame.
local aim: {
	Root: BasePart,
	Field: string,
	Position: Vector3,
	Flame: Types.FlameData,
	ID: number?,
	Dark: boolean?,
	End: number,
	Until: number,
}? = nil

const function pick_flame(root: BasePart, field: string): Vector3?
	const now = os.clock()
	const origin = root.Position
	const refresh = StateConfig.face_refresh
	const hold = math.clamp((State.DigCooldown or 0.47) + 0.05, 0.15, FLAME_HOLD_SECONDS)
	const last = aim
	aim = nil

	local best, best_rank, best_end, best_distance = nil, math.huge, math.huge, math.huge
	local healthy_dark = false
	for pos, data in Flames do
		const remaining = data.End - now
		if not data.Active or remaining <= 0.25 or (data.Dark and not refresh) then
			continue
		end
		const dx, dz = pos.X - origin.X, pos.Z - origin.Z
		const d = dx * dx + dz * dz
		if d > (if data.Dark then DARK_REFRESH_RANGE_SQ else FLAME_FAR_SQ) or GetField(pos, data, Flames, pos) ~= field then
			continue
		end
		if data.Dark and remaining > DARK_REFRESH_TIME then
			healthy_dark = true
			continue
		end
		if d <= 1 then
			continue
		end

		const far = not data.Dark and d > FLAME_REACH_SQ
		if last and last.Flame == data and last.ID == data.FID and last.Root == root and last.Field == field
			and last.Position == pos and last.Dark == data.Dark and data.End <= last.End + 0.05 and not far then
			if now < last.Until then
				aim = last
				return pos
			end
			-- No conversion or refresh during a whole swing. Try another
			-- reachable flame before retrying this one.
			data.AimRetryAt = now + hold * 1.5
		end

		local rank = if far then 6 elseif not data.Dark then 1 elseif remaining <= 1.75 then 0 else 2
		if not far and data.AimRetryAt and data.AimRetryAt > now then
			rank += 3
		end
		const deadline = if far then math.huge else data.End
		if rank < best_rank or (rank == best_rank and (deadline < best_end or (deadline == best_end and d < best_distance))) then
			best, best_rank, best_end, best_distance = pos, rank, deadline, d
		end
	end

	if not best then
		State.StopDig = healthy_dark or nil
		return nil
	end
	const flame = Flames[best]
	if flame and best_rank < 6 then
		aim = {
			Root = root, Field = field, Position = best, Flame = flame,
			ID = flame.FID, Dark = flame.Dark, End = flame.End, Until = now + hold,
		}
	end
	return best
end

local rotated: Humanoid? = nil
local original_auto = true
local swept_root: BasePart? = nil
local sweep_after = 0

const function clear_stray_gyros(root: BasePart?, keep: BodyGyro?)
	if not root or not root.Parent then
		return
	end
	const now = os.clock()
	if root == swept_root and now < sweep_after then
		return
	end
	swept_root, sweep_after = root, now + 1
	for _, child in root:GetChildren() do
		if child:IsA("BodyGyro") and child.Name == GYRO_NAME and child ~= keep then
			child:Destroy()
		end
	end
end

const function restore_autorotate()
	const humanoid = rotated
	rotated = nil
	if humanoid and humanoid.Parent then
		pcall(function()
			humanoid.AutoRotate = original_auto
		end)
	end
end

const function remove_gyro()
	const gyro = State.Gyro
	if gyro then
		State.Gyro = nil
		pcall(function()
			gyro:Destroy()
		end)
	end
	clear_stray_gyros(State.Root, nil)
	restore_autorotate()
end

local owns_shift = false
const function release_shift()
	if owns_shift then
		owns_shift = false
		if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then ShiftLock(false) end
	end
end

const function farming(): boolean
	if State.Active == false or StateConfig.autofarm == false then return false end
	if State.Status == "farm" then return true end
	return State.Status == nil and not State.Task1 and not State.Task2 and State.Active and StateConfig.autofarm
		and StateConfig.face_fires and State.FarmIdleField == State.FieldName
		and State.FarmIdleUntil ~= nil and os.clock() < State.FarmIdleUntil
end

const function face()
	local was_locked = false
	local shiftlock_cooldown = 0
	local warn_after = 0
	while RunService.Heartbeat:Wait() do
		const ok, err = pcall(function()
			const root = State.Root
			const humanoid = State.Humanoid
			if
				not farming()
				or not root
				or not root.Parent
				or not humanoid
				or not humanoid.Parent
				or humanoid.Health <= 0
			then
				was_locked = false
				aim = nil
				State.StopDig = nil
				remove_gyro()
				release_shift()
				return
			end

			State.StopDig = nil

			const locked = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
			if was_locked and not locked then
				shiftlock_cooldown = os.clock() + 2
				owns_shift = false
			end
			was_locked = locked

			const field = State.FieldName
			const field_pos = State.FieldPosition

			if not field or not field_pos then
				aim = nil
				remove_gyro()
				release_shift()
				return
			end

			const start_pos = root.Position
			local nearest, nearestd

			const bubbles = StateConfig.face_bubbles
			const gbubbles = StateConfig.face_gbubbles

			if bubbles or gbubbles then
				for i, data in Bubbles do
					if not bubbles and not data.Gold then
						continue
					end

					const pos = data.Position

					if GetField(pos, data, Bubbles, i) ~= field then
						continue
					end

					const dx = pos.X - start_pos.X
					const dz = pos.Z - start_pos.Z
					const distance = dx * dx + dz * dz

					if distance > 36 and (not nearestd or distance > nearestd) then
						nearest = pos
						nearestd = distance
					end
				end
			end

			const balloons = StateConfig.face_balloons
			const gballoons = StateConfig.face_gballoons

			if (balloons or gballoons) and GetBuffInfo("Tidal Surge") then
				for i, data in Balloons do
					if not balloons and data.Body.BrickColor.Name ~= "Gold" then
						continue
					end

					const pos = data.Body.Position

					if GetField(pos, data, Balloons, i) ~= field then
						continue
					end

					const dx = pos.X - start_pos.X
					const dz = pos.Z - start_pos.Z
					const distance = dx * dx + dz * dz

					if distance > 25 and (not nearestd or distance > nearestd) then
						nearest = pos
						nearestd = distance
					end
				end
			end

			if StateConfig.face_blooms then
				for i, data in Blooms do
					const pos = data.Position

					if GetField(pos, data, Blooms, i) ~= field then
						continue
					end

					const dx = pos.X - start_pos.X
					const dz = pos.Z - start_pos.Z
					const distance = dx * dx + dz * dz

					if distance > 36 and (not nearestd or distance > nearestd) then
						nearest = pos
						nearestd = distance
					end
				end
			end

			if StateConfig.face_fires then
				nearest = pick_flame(root, field) or nearest
			else
				aim = nil
			end

			if not nearest and StateConfig.face_center then
				const dx = field_pos.X - start_pos.X
				const dz = field_pos.Z - start_pos.Z
				const distance = dx * dx + dz * dz

				if distance > 36 then
					nearest = field_pos
				end
			end

			if StateConfig.face_method ~= "BodyGyro" then
				remove_gyro()
			end

			if StateConfig.face_method == "BodyGyro" then
				local gyro = State.Gyro
				if not gyro or gyro.Parent ~= root then
					remove_gyro()
					release_shift()
					if
						not farming()
						or StateConfig.face_method ~= "BodyGyro"
						or State.Root ~= root
						or State.Humanoid ~= humanoid
						or State.FieldName ~= field
						or not root.Parent
						or not humanoid.Parent
						or humanoid.Health <= 0
					then
						return
					end
					gyro = Instance.new("BodyGyro")
					gyro.Name = GYRO_NAME
					gyro.P = GYRO_P
					gyro.D = GYRO_D
					gyro.MaxTorque = GYRO_ZERO_TORQUE
					gyro.CFrame = root.CFrame
					gyro.Parent = root
					State.Gyro = gyro
				else
					gyro.P = GYRO_P
					gyro.D = GYRO_D
				end
				clear_stray_gyros(root, gyro)
				assert(gyro)

				if nearest or StateConfig.face_direction then
					const target = if nearest
						then Vector3.new(nearest.X, start_pos.Y, nearest.Z)
						else start_pos + (DIRECTIONS[StateConfig.face_direction_dir] or assert(DIRECTIONS.North))
					const offset = target - start_pos
					if offset.X * offset.X + offset.Z * offset.Z > 0.0625 then
						if rotated ~= humanoid then
							restore_autorotate()
							rotated, original_auto = humanoid, humanoid.AutoRotate
						end
						humanoid.AutoRotate = false
						gyro.MaxTorque = GYRO_MAX_TORQUE
						gyro.CFrame = CFrame.lookAt(start_pos, target)
					else
						restore_autorotate()
						gyro.MaxTorque = GYRO_ZERO_TORQUE
					end
				else
					restore_autorotate()
					gyro.MaxTorque = GYRO_ZERO_TORQUE
				end
			elseif (nearest or StateConfig.face_direction) and os.clock() >= shiftlock_cooldown then
				const raw_dir = if nearest
					then Vector3.new(nearest.X - start_pos.X, 0, nearest.Z - start_pos.Z)
					else DIRECTIONS[StateConfig.face_direction_dir] or assert(DIRECTIONS.North)
				if raw_dir.X * raw_dir.X + raw_dir.Z * raw_dir.Z > 0.0625 then
					const direction = raw_dir.Unit
					const target = root.Position
					const camera_pos = target - direction * 12 + Vector3.new(0, 8, 0)
					--12 studs back, 8 studs up

					if not locked and not ShiftLock(true) then
						shiftlock_cooldown = os.clock() + 1
						return
					end
					if not locked then owns_shift = true end
					if State.Root ~= root or State.Humanoid ~= humanoid or not farming()
						or State.FieldName ~= field or StateConfig.face_method == "BodyGyro" then
						release_shift()
						return
					end
					const camera = workspace.CurrentCamera
					if camera then
						camera.CFrame = CFrame.lookAt(camera_pos, target)
					end
				end
			elseif not nearest and not StateConfig.face_direction and owns_shift then
				was_locked = false
				release_shift()
			end
		end)

		if not ok then
			aim = nil
			State.StopDig = nil
			remove_gyro()
			release_shift()
			const console = State.Console
			if console and console.Warn and os.clock() >= warn_after then
				warn_after = os.clock() + 5
				pcall(console.Warn, "[Face] Error: " .. tostring(err))
			end
		end
	end
end

return function(enabled: Types.ConfigValue?)
	if enabled == "Shift Lock" or enabled == "BodyGyro" then
		aim = nil
		State.StopDig = nil
		remove_gyro()
		if enabled == "BodyGyro" then release_shift() end
		return
	end
	if not StateConfig.face_fires then
		aim = nil
		State.StopDig = nil
	end
	if enabled and not Tasks.Get("face") then
		Tasks.Add("face", face)
	elseif
		not enabled
		and not StateConfig.face_balloons
		and not StateConfig.face_gballoons
		and not StateConfig.face_bubbles
		and not StateConfig.face_gbubbles
		and not StateConfig.face_blooms
		and not StateConfig.face_center
		and not StateConfig.face_direction
		and not StateConfig.face_fires
	then
		Tasks.Cancel("face")
		aim = nil
		State.StopDig = false
		remove_gyro()
		release_shift()
	end
end
