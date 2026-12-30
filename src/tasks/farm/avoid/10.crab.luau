const Manager = require("@s/core/manager")
const State = require("@s/state")
const Items = require("@s/listeners/state").Items
const AvoidContext = require("@s/tasks/farm/avoid/settings")

local last_coconut_count = 0
local z_sweep_counter = 0
local z_sweep_until = 0

Manager.Add("avoidcrab", function(context)
	if State.FieldName ~= "Coconut Field" then
		return true
	end

	const crab = Items.CocoCrab
	if not crab or not crab.Parent then
		Manager.EnabledTasks.avoidcrab = nil
		last_coconut_count = 0
		z_sweep_counter = 0
		z_sweep_until = 0
		return true
	end

	const body = crab:FindFirstChild("HumanoidRootPart")
	if not body or not body:IsA("BasePart") then
		return true
	end

	const avoid = AvoidContext(context)
	const crab_pos = body.Position
	const now = os.clock()

	-- Avoid crab body without blocking the entire Coconut Field
	avoid[crab_pos] = 32

	-- Track falling coconuts and avoid each one (radius 22 for safety margin)
	local coconut_count = 0
	for pos in Items.CrabCoconut do
		avoid[pos] = 22
		coconut_count += 1
	end

	if coconut_count > last_coconut_count then
		z_sweep_counter += coconut_count - last_coconut_count
		if z_sweep_counter >= 8 then
			z_sweep_counter = 0
			z_sweep_until = now + 2.5
		end
	end
	last_coconut_count = coconut_count

	-- Avoid horizontal claw strike band along X
	for i = 1, 4 do
		avoid[crab_pos + Vector3.new(28 * i, 0, 0)] = 20
		avoid[crab_pos + Vector3.new(-28 * i, 0, 0)] = 20
	end

	-- Temporarily avoid vertical claw sweep band along Z after every 8th coconut
	if now < z_sweep_until then
		for i = 1, 3 do
			avoid[crab_pos + Vector3.new(0, 0, 34 * i)] = 26
			avoid[crab_pos + Vector3.new(0, 0, -34 * i)] = 26
		end
	end

	context.Range = nil
	return true
end, true, { "NoField" })

return nil
