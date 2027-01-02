const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State
const Guiding = require("@s/listeners/state").Items.Guiding

const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")

const function get_instance_pos(instance: Instance): Vector3?
	if instance:IsA("BasePart") then
		return instance.Position
	end
	if instance:IsA("Model") then
		const ok, pivot = pcall(instance.GetPivot, instance)
		if ok and typeof(pivot) == "CFrame" then
			return pivot.Position
		end
	end
	const part = instance:FindFirstChildWhichIsA("BasePart", true)
	return if part then part.Position else nil
end

const function pick_field(): string?
	const blacklist = StateConfig.guidingfieldsbl
	const current = State.FieldName
	const root = State.Root
	local best_field: string?
	local best_dist = math.huge

	for instance in Guiding do
		if not instance.Parent then
			Guiding[instance] = nil
			continue
		end

		const pos = get_instance_pos(instance)
		if not pos then
			continue
		end

		const field = Field.Find(pos)
		if not field or (blacklist and blacklist[field]) or not FieldAvailable(field) then
			continue
		end

		if field == current then
			return field
		end

		const dist = if root then (root.Position - pos).Magnitude else 0
		if dist < best_dist then
			best_field = field
			best_dist = dist
		end
	end

	return best_field
end

const function scan_existing()
	const particles = workspace:FindFirstChild("Particles")
	if not particles then
		return
	end
	for _, child in particles:GetChildren() do
		if child.Name == "Guiding Star" and (child:IsA("BasePart") or child:IsA("Folder")) then
			Guiding[child] = Guiding[child] or {}
		end
	end
end

Manager.Add("guiding", function()
	if not StateConfig.guiding then
		Manager.EnabledTasks.guiding = nil
		return true
	end

	if not next(Guiding) then
		Manager.EnabledTasks.guiding = nil
		return true
	end

	const field = pick_field()
	if not field then
		return true
	end

	if field ~= State.FieldName then
		Field.Set(field, true, true)
	end

	const console = assert(State.Console)
	console.Status(true, `Farming Guiding Star in {field}`)
	return "farm"
end)

const function refresh()
	if StateConfig.guiding then
		scan_existing()
	end
	Manager.Cancel("guiding", StateConfig.guiding and next(Guiding) ~= nil, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("guiding", refresh)
Config.OnChange("guidingfieldsbl", refresh)
return nil
