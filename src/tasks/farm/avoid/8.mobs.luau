const Manager = require("@s/core/manager")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer
const Items = require("@s/listeners/state").Items
const AvoidContext = require("@s/tasks/farm/avoid/settings")

const Mobs = Items.Mob

const function snap(n: number, step: number): number
	return math.floor(n / step + 0.5) * step
end

const function get_mob_radius(name: string): number?
	if string.find(name, "Ladybug", 1, true) or string.find(name, "Rhino", 1, true) then
		return 10
	elseif
		name == "Spider (Lvl 4)"
		or string.find(name, "Mantis", 1, true)
		or string.find(name, "Scorpion", 1, true)
		or name == "Werewolf (Lvl 7)"
	then
		return 14
	end
	return nil
end

const function get_floor_y(): number
	const field_pos = State.FieldPosition
	const field_size = State.FieldSize
	if field_pos and field_size then
		return math.floor(field_pos.Y - field_size.Y * 0.5 + 1)
	end
	return math.floor(State.Root.Position.Y)
end

Manager.Add("avoidmobs", function(context)
	if not StateConfig.avoid_mobs then
		Manager.EnabledTasks.avoidmobs = nil
		return true
	end

	const field_pos = State.FieldPosition
	const field_size = State.FieldSize
	if not field_pos or not field_size then
		return true
	end

	const rp = State.Root.Position
	const half_x = field_size.X * 0.5 + 12
	const half_z = field_size.Z * 0.5 + 12
	const floor_y = get_floor_y()
	local avoid: { [any]: number }? = nil
	local found_any = false
	local repel_x, repel_z = 0, 0
	local need_escape = false

	for mob in Mobs do
		if not mob.Parent then
			Mobs[mob] = nil
			continue
		end

		const radius = get_mob_radius(mob.Name)
		if not radius then
			continue
		end

		const target = mob:FindFirstChild("Target")
		if not target or not target:IsA("ObjectValue") or not target.Value or target.Value.Name ~= Player.Name then
			continue
		end

		const body = mob:FindFirstChild("HumanoidRootPart")
		if not body or not body:IsA("BasePart") then
			continue
		end

		const mp = body.Position
		if
			math.abs(mp.X - field_pos.X) > half_x
			or math.abs(mp.Z - field_pos.Z) > half_z
			or math.abs(mp.Y - floor_y) > 16
		then
			continue
		end

		found_any = true
		if not avoid then
			avoid = AvoidContext(context)
		end
		(avoid :: any)[Vector3.new(snap(mp.X, 2), floor_y, snap(mp.Z, 2))] = radius

		const dx = rp.X - mp.X
		const dz = rp.Z - mp.Z
		const dist = math.sqrt(dx * dx + dz * dz)
		const trigger = radius + 4
		if dist < trigger and dist > 0.05 then
			const weight = (trigger - dist) / trigger
			repel_x += (dx / dist) * weight
			repel_z += (dz / dist) * weight
			need_escape = true
		end
	end

	if not found_any then
		Manager.EnabledTasks.avoidmobs = nil
		return true
	end

	-- Actively step clear when already inside a mob's threat radius so 35.flower/GetPath doesn't freeze us in place
	if need_escape then
		const mag = math.sqrt(repel_x * repel_x + repel_z * repel_z)
		if mag > 0.05 then
			local dir_x = repel_x / mag
			local dir_z = repel_z / mag
			const hx = math.max(field_size.X * 0.5 - 4, 4)
			const hz = math.max(field_size.Z * 0.5 - 4, 4)
			const clamped_x = math.clamp(rp.X + dir_x * 6, field_pos.X - hx, field_pos.X + hx) - rp.X
			const clamped_z = math.clamp(rp.Z + dir_z * 6, field_pos.Z - hz, field_pos.Z + hz) - rp.Z
			const cmag = math.sqrt(clamped_x * clamped_x + clamped_z * clamped_z)
			if cmag > 0.1 then
				dir_x = clamped_x / cmag
				dir_z = clamped_z / cmag
			else
				-- Near a corner/edge: sidestep perpendicular to the mob vector instead of standing still
				dir_x, dir_z = -dir_z, dir_x
			end

			const esc_end = os.clock() + 0.25
			while os.clock() < esc_end and State.Humanoid.Health > 0 and StateConfig.autofarm and not context.Cancelled do
				State.Humanoid:Move(Vector3.new(dir_x, 0, dir_z), false)
				RunService.PreRender:Wait()
			end
			context.SkipFlower = true
		end
	end

	return true
end, true, { "NoField", "SkipAvoidMobs" })

return nil
