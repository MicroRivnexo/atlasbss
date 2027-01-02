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
const GYRO_MAX_TORQUE = Vector3.new(0, 400000, 0)
const GYRO_ZERO_TORQUE = Vector3.zero

const function clear_stray_gyros(root: BasePart?, keep: BodyGyro?)
	if not root or not root.Parent then
		return
	end
	for _, child in root:GetChildren() do
		if child:IsA("BodyGyro") and child.Name == GYRO_NAME and child ~= keep then
			child:Destroy()
		end
	end
end

const function restore_autorotate()
	const humanoid = State.Humanoid
	if humanoid and humanoid.Parent then
		pcall(function()
			humanoid.AutoRotate = true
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

const function face()
	local was_locked = false
	local shiftlock_cooldown = 0

	while RunService.Heartbeat:Wait() do
		const ok, err = pcall(function()
			const root = State.Root
			const humanoid = State.Humanoid
			if
				State.Status ~= "farm"
				or not root
				or not root.Parent
				or not humanoid
				or not humanoid.Parent
				or humanoid.Health <= 0
			then
				was_locked = false
				State.StopDig = nil
				remove_gyro()
				if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
					ShiftLock(false)
				end
				return
			end

			State.StopDig = nil

			const locked = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
			if was_locked and not locked then
				shiftlock_cooldown = os.clock() + 2
			end
			was_locked = locked

			const field = State.FieldName
			const field_pos = State.FieldPosition

			if not field or not field_pos then
				remove_gyro()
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
				const now = os.clock()
				const refresh = StateConfig.face_refresh
				local normal_near, normal_near_d
				local normal_far, normal_far_d
				local dark_expiring, dark_expiring_d
				local healthy_dark = false

				for pos, data in Flames do
					if not data.Active or GetField(pos, data, Flames, pos) ~= field then
						continue
					end

					const timeleft = data.End - now
					if timeleft <= 0 then
						continue
					end

					const dx = pos.X - start_pos.X
					const dz = pos.Z - start_pos.Z
					const distance = dx * dx + dz * dz

					if not data.Dark then
						if distance > 1 then
							if distance <= 35 * 35 then
								if not normal_near_d or distance < normal_near_d then
									normal_near = pos
									normal_near_d = distance
								end
							elseif not normal_far_d or distance < normal_far_d then
								normal_far = pos
								normal_far_d = distance
							end
						end
					elseif refresh and distance < 30 * 30 then
						if timeleft <= 3 then
							if distance > 1 and (not dark_expiring_d or distance < dark_expiring_d) then
								dark_expiring = pos
								dark_expiring_d = distance
							end
						else
							healthy_dark = true
						end
					end
				end

				const flame_target = normal_near or normal_far
				if flame_target then
					-- Always face non-Dark flames and keep digging so Dark Scythe turns them into Dark Flames.
					nearest = flame_target
					nearestd = normal_near_d or normal_far_d
					State.StopDig = nil
				elseif refresh then
					if dark_expiring then
						nearest = dark_expiring
						nearestd = dark_expiring_d
						State.StopDig = nil
					else
						State.StopDig = healthy_dark or nil
					end
				end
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
					if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
						ShiftLock(false)
					end
					if
						State.Status ~= "farm"
						or StateConfig.face_method ~= "BodyGyro"
						or State.Root ~= root
						or not root.Parent
						or not humanoid.Parent
						or humanoid.Health <= 0
					then
						return
					end
					gyro = Instance.new("BodyGyro")
					gyro.Name = GYRO_NAME
					gyro.P = 3000
					gyro.D = 500
					gyro.MaxTorque = GYRO_ZERO_TORQUE
					gyro.CFrame = root.CFrame
					gyro.Parent = root
					State.Gyro = gyro
				end
				clear_stray_gyros(root, gyro)
				assert(gyro)

				if nearest or StateConfig.face_direction then
					const target = if nearest
						then Vector3.new(nearest.X, start_pos.Y, nearest.Z)
						else start_pos + (DIRECTIONS[StateConfig.face_direction_dir] or assert(DIRECTIONS.North))
					const offset = target - start_pos
					if offset.X * offset.X + offset.Z * offset.Z > 0.0625 then
						humanoid.AutoRotate = false
						gyro.MaxTorque = GYRO_MAX_TORQUE
						gyro.CFrame = CFrame.lookAt(start_pos, target)
					else
						humanoid.AutoRotate = true
						gyro.MaxTorque = GYRO_ZERO_TORQUE
					end
				else
					humanoid.AutoRotate = true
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

					ShiftLock(true)
					const camera = workspace.CurrentCamera
					if camera then
						camera.CFrame = CFrame.lookAt(camera_pos, target)
					end
				end
			end
		end)

		if not ok then
			remove_gyro()
			const console = State.Console
			if console and console.Warn then
				pcall(console.Warn, "[Face] Error: " .. tostring(err))
			end
		end
	end
end

return function(enabled: Types.ConfigValue?)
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
		State.StopDig = false
		remove_gyro()
		ShiftLock(false)
	end
end
