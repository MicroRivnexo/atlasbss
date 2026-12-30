const Manager = require("@s/core/manager")
const State = require("@s/state")
const Items = require("@s/listeners/state").Items
const AvoidContext = require("@s/tasks/farm/avoid/settings")

local last_coconut_count = 0
local z_sweep_counter = 0

Manager.Add("avoidcrab", function(context)
	if State.FieldName ~= "Coconut Field" then
		return true
	end

	const crab = Items.CocoCrab
	if not crab or not crab.Parent then
		Manager.EnabledTasks.avoidcrab = nil
		return true
	end

	const body = crab:FindFirstChild("HumanoidRootPart")
	if not body or not body:IsA("BasePart") then
		return true
	end

	const avoid = AvoidContext(context)
	const crab_pos = body.Position

	-- Avoid crab body (radius 50)
	avoid[crab_pos] = 50

	-- Track falling coconuts and avoid each one
	local coconut_count = 0
	for pos in Items.CrabCoconut do
		avoid[pos] = 20
		coconut_count += 1
	end

	if coconut_count > last_coconut_count then
		z_sweep_counter += coconut_count - last_coconut_count
	end
	last_coconut_count = coconut_count

	-- Avoid horizontal claw strike zones along X (matching v1.lua:57987)
	for i = 1, 5 do
		avoid[crab_pos + Vector3.new(30 * i, 0, 0)] = 30
		avoid[crab_pos + Vector3.new(-30 * i, 0, 0)] = 30
	end

	-- Periodically avoid vertical claw sweep zones along Z (matching v1.lua:57992)
	if z_sweep_counter == 0 or z_sweep_counter >= 8 then
		if z_sweep_counter >= 8 then
			z_sweep_counter = 0
		end
		for i = 1, 4 do
			avoid[crab_pos + Vector3.new(0, 0, 40 * i)] = 40
			avoid[crab_pos + Vector3.new(0, 0, -40 * i)] = 40
		end
	end

	context.Range = nil
	return true
end, true, { "NoField" })

return nil
