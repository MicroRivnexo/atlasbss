const Manager = require("@s/core/manager")
const State = require("@s/state")
const StateConfig = require("@s/core/config").State
const Player = require("@s/services").LocalPlayer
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

	const half_x = field_size.X * 0.5 + 12
	const half_z = field_size.Z * 0.5 + 12
	const floor_y = get_floor_y()
	local avoid: { [any]: number }? = nil
	local found_any = false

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
		if not target or not target:IsA("ObjectValue") or target.Value ~= Player then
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
	end

	if not found_any then
		Manager.EnabledTasks.avoidmobs = nil
	end

	return true
end, true, { "NoField", "SkipAvoidMobs" })

return nil
