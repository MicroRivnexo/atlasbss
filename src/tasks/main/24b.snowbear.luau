const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const Toys = require("@s/features/toys")
const Materials = require("@s/features/materials").Run
const Farm = require("@s/tasks").Farm

local retry_spawn_at = 0

const function find_snowbear(): (Model?, BasePart?, string?)
	for instance in Items.Snowbear do
		if not instance.Parent then
			Items.Snowbear[instance] = nil
			continue
		end
		if instance:IsA("Model") then
			const root = instance:FindFirstChild("HumanoidRootPart") or instance:FindFirstChild("Body")
			if root and root:IsA("BasePart") then
				const field = Field.Find(root.Position) or "Spider Field"
				return instance, root, field
			end
		end
	end

	for _, child in workspace.Monsters:GetChildren() do
		if child:IsA("Model") and string.find(child.Name, "Snowbear", 1, true) then
			const root = child:FindFirstChild("HumanoidRootPart") or child:FindFirstChild("Body")
			if root and root:IsA("BasePart") then
				const field = Field.Find(root.Position) or "Spider Field"
				return child, root, field
			end
		end
	end

	return nil, nil, nil
end

const function try_spawn(): boolean
	if os.clock() < retry_spawn_at then
		return false
	end

	const toy = workspace.Toys:FindFirstChild("Snowbear")
	const platform = if toy then toy:FindFirstChild("Platform") else nil
	if not toy or not platform or not platform:IsA("BasePart") then
		retry_spawn_at = os.clock() + 30
		return false
	end

	if Toys.GetCooldown("Snowbear", toy, Remotes.Cache()) > 0 then
		retry_spawn_at = os.clock() + 15
		return false
	end

	const ok = Toys.DoToy("Snowbear", { Instance = toy, Position = platform.Position })
	retry_spawn_at = os.clock() + (if ok then 10 else 30)
	return ok
end

const function wait_for_baby_love(field: string): boolean
	if not StateConfig.baby_love or Remotes.GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(true, `Waiting for Baby Love in {field}`)
	const deadline = os.clock() + 20
	while not Context.Cancelled and not Remotes.GetBuffInfo("Baby Love") and os.clock() < deadline do
		if StateConfig.baby_love_farm then
			Farm()
		else
			RunService.Heartbeat:Wait()
		end
	end
	return not Context.Cancelled
end

Manager.Add("snowbear", function()
	if not Remotes.IsBeesmas or not StateConfig.autofarm or not StateConfig.snowbear then
		Manager.EnabledTasks.snowbear = nil
		return true
	end

	local bear, root, field = find_snowbear()
	if not bear then
		if try_spawn() then
			const wait_end = os.clock() + 6
			while not bear and not Context.Cancelled and os.clock() < wait_end do
				RunService.Heartbeat:Wait()
				bear, root, field = find_snowbear()
			end
		end
	end

	if not bear or not root or not field then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, `Killing {bear.Name} in {field}`)
	Field.Set(field, true)

	if not wait_for_baby_love(field) then
		return false
	end

	while
		bear.Parent
		and StateConfig.autofarm
		and StateConfig.snowbear
		and State.Humanoid.Health > 0
		and not Context.Cancelled
		and RunService.Heartbeat:Wait()
	do
		const current_field = Field.Find(root.Position)
		if current_field and current_field ~= State.FieldName then
			Field.Set(current_field, true)
		end

		const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Snowbear"] else nil
		const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Snowbear"] else nil
		if stingers or starsaw then
			Materials(Context, { Skip = true, Stingers = stingers, StarSaw = starsaw })
		end

		Farm()
	end

	return not Context.Cancelled
end)

const function refresh()
	retry_spawn_at = 0
	const enabled = Remotes.IsBeesmas and StateConfig.autofarm and StateConfig.snowbear
	Manager.Cancel("snowbear", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("snowbear", refresh)
Config.OnChange("autofarm", refresh)
return nil
