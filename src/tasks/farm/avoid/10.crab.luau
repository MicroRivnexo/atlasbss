const Manager = require("@s/core/manager")
const State = require("@s/state")
const Player = require("@s/services").LocalPlayer
const Items = require("@s/listeners/state").Items
const AvoidContext = require("@s/tasks/farm/avoid/settings")

local seen_coconuts: { [Vector3]: boolean } = {}
local total_coconuts = 0
local z_sweep_counter = 0
local z_sweep_until = 0
local cached_crab: Model? = nil
local claw_parts: { BasePart } = {}

const function snap(n: number, step: number): number
	return math.floor(n / step + 0.5) * step
end

const function get_floor_y(): number
	const field_pos = State.FieldPosition
	const field_size = State.FieldSize
	if field_pos and field_size then
		return math.floor(field_pos.Y - field_size.Y * 0.5 + 1)
	end
	return math.floor(State.Root.Position.Y)
end

const function refresh_claw_parts(crab: Model)
	if cached_crab == crab then
		return
	end

	cached_crab = crab
	table.clear(claw_parts)

	for _, desc in crab:GetDescendants() do
		if desc:IsA("BasePart") then
			const name = string.lower(desc.Name)
			if string.find(name, "claw", 1, true) or string.find(name, "pincer", 1, true) or string.find(name, "arm", 1, true) then
				table.insert(claw_parts, desc)
			end
		end
	end
end

const function reset_state()
	table.clear(seen_coconuts)
	total_coconuts = 0
	z_sweep_counter = 0
	z_sweep_until = 0
	cached_crab = nil
	table.clear(claw_parts)
end

const function find_crab(): Model?
	if Items.CocoCrab and Items.CocoCrab.Parent then
		return Items.CocoCrab
	end

	const monsters = workspace:FindFirstChild("Monsters")
	if not monsters then
		return nil
	end

	local fallback: Model?
	for _, child in monsters:GetChildren() do
		if child:IsA("Model") and string.find(child.Name, "Coconut Crab", 1, true) then
			const target = child:FindFirstChild("Target")
			if target and target:IsA("ObjectValue") then
				const val = target.Value
				if val == Player or (val and val.Name == Player.Name) then
					return child
				elseif val == nil and not fallback then
					fallback = child
				end
			elseif not fallback then
				fallback = child
			end
		end
	end

	return fallback
end

Manager.Add("avoidcrab", function(context)
	if State.FieldName ~= "Coconut Field" then
		return true
	end

	const crab = find_crab()
	if not crab or not crab.Parent then
		Manager.EnabledTasks.avoidcrab = nil
		reset_state()
		return true
	end

	const body = crab:FindFirstChild("HumanoidRootPart")
	if not body or not body:IsA("BasePart") then
		return true
	end

	refresh_claw_parts(crab)

	const avoid = AvoidContext(context)
	const now = os.clock()
	const floor_y = get_floor_y()
	const raw_pos = body.Position
	-- Project onto floor_y so mesh.luau / hit.luau 3D sphere checks apply full 2D radius on the flowers
	const crab_pos = Vector3.new(snap(raw_pos.X, 2), floor_y, snap(raw_pos.Z, 2))

	-- Avoid crab body with full ground radius (matches atlas v1 effective zone)
	avoid[crab_pos] = 48

	-- Track falling coconuts (projected onto floor_y) and count unique new spawns
	const active_coconuts: { [Vector3]: boolean } = {}
	for pos in Items.CrabCoconut do
		active_coconuts[pos] = true
		avoid[Vector3.new(pos.X, floor_y, pos.Z)] = 23

		if not seen_coconuts[pos] then
			seen_coconuts[pos] = true
			total_coconuts += 1
			z_sweep_counter += 1
			if z_sweep_counter >= 8 then
				z_sweep_counter = 0
				z_sweep_until = now + 3.0
			end
		end
	end
	for pos in seen_coconuts do
		if not active_coconuts[pos] then
			seen_coconuts[pos] = nil
		end
	end

	-- Avoid solid horizontal claw strike band along X (zero gaps at dy = 0)
	for i = 1, 5 do
		avoid[crab_pos + Vector3.new(28 * i, 0, 0)] = 28
		avoid[crab_pos + Vector3.new(-28 * i, 0, 0)] = 28
	end

	-- Avoid vertical claw sweep band along Z at the start of the fight and after every 8th coconut
	if total_coconuts == 0 or now < z_sweep_until then
		for i = 1, 4 do
			avoid[crab_pos + Vector3.new(0, 0, 34 * i)] = 32
			avoid[crab_pos + Vector3.new(0, 0, -34 * i)] = 32
		end
	end

	-- Track actual physical claw/arm parts (snapped to 4-stud grid to keep mesh cache fast)
	for _, claw in claw_parts do
		if claw.Parent then
			const cp = claw.Position
			avoid[Vector3.new(snap(cp.X, 4), floor_y, snap(cp.Z, 4))] = 22
		end
	end

	context.Range = nil
	return true
end, true, { "NoField" })

return nil
