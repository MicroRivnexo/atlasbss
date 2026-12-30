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
const Farm = require("@s/tasks").Farm

const PARTY_MOBS: { read [string]: boolean } = {
	["Party Cogmower"] = true,
	["Party Cogturret"] = true,
	["Party Mechsquito"] = true,
	["Party Mega Mechsquito"] = true,
}

const function match_party_mob(name: string): string?
	for mob_name in PARTY_MOBS do
		if string.find(name, mob_name, 1, true) then
			return mob_name
		end
	end
	return nil
end

const function find_party_mob(target_field: string?): (Instance?, BasePart?, string?, string?)
	for _, instance in workspace.Monsters:GetChildren() do
		if not instance:IsA("Model") then
			continue
		end

		const mob_name = match_party_mob(instance.Name)
		if not mob_name or StateConfig.roboparty_mobs_bl[mob_name] then
			continue
		end

		const root = instance:FindFirstChild("HumanoidRootPart") or instance:FindFirstChild("Body")
		if not root or not root:IsA("BasePart") then
			continue
		end

		const field = Field.Find(root.Position)
		if field and (not target_field or field == target_field) then
			return instance, root, field, mob_name
		end
	end

	return nil, nil, nil, nil
end

const function try_spawn_party(): boolean
	if not StateConfig.roboparty_spawn then
		return false
	end

	const cake = workspace.Toys:FindFirstChild("Robo Party Cake")
	const platform = if cake then cake:FindFirstChild("Platform") else nil
	if not cake or not platform or not platform:IsA("BasePart") then
		return false
	end

	if Toys.GetCooldown("Robo Party Cake", cake, Remotes.Cache()) > 0 then
		return false
	end

	return Toys.DoToy("Robo Party Cake", { Instance = cake, Position = platform.Position })
end

Manager.Add("roboparty", function()
	if not Remotes.IsBeesmas or not StateConfig.roboparty then
		Manager.EnabledTasks.roboparty = nil
		return true
	end

	local mob, _root, field, mob_name = find_party_mob(nil)
	if not mob then
		if try_spawn_party() then
			const wait_end = os.clock() + 8
			while not mob and not Context.Cancelled and os.clock() < wait_end do
				RunService.Heartbeat:Wait()
				mob, _root, field, mob_name = find_party_mob(nil)
			end
		end
	end

	if not mob or not field or not mob_name then
		return true
	end

	if field == "Mountain Top Field" and Items.Mondo then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, `Robo Party: Killing {mob_name} in {field}`)
	Field.Set(field, true)

	local last_seen = os.clock()
	while not Context.Cancelled and os.clock() - last_seen < 4 and RunService.Heartbeat:Wait() do
		if field == "Mountain Top Field" and Items.Mondo then
			break
		end

		const current_mob = find_party_mob(field)
		if current_mob then
			last_seen = os.clock()
		end

		Farm()
	end

	return not Context.Cancelled
end)

const function refresh()
	const enabled = Remotes.IsBeesmas and StateConfig.roboparty
	Manager.Cancel("roboparty", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("roboparty", refresh)
return nil
