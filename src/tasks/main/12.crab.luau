const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const Services = require("@s/services")
const RunService = Services.RunService
const Player = Services.LocalPlayer
const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const Movement = require("@s/movement")
const Pathfind = require("@s/movement/pathfinding").Pathfind
const Materials = require("@s/features/materials").Run
const Farm = require("@s/tasks").Farm

const COCONUT_FIELD = "Coconut Field"
const LOOT_RADIUS = 75
const FAIL_RETRY = 30
const KILL_COOLDOWN = 60

local retry_at = 0

const function find_nearest_loot(center: Vector3, skip: { [Instance]: number }): BasePart?
	const collectibles = workspace:FindFirstChild("Collectibles")
	if not collectibles then
		return nil
	end

	const now = os.clock()
	const root_pos = State.Root.Position
	local best: BasePart?
	local best_dist = math.huge

	for _, item in collectibles:GetChildren() do
		if not item:IsA("BasePart") or item.Transparency >= 0.7 then
			continue
		end

		const skip_until = skip[item]
		if skip_until and now < skip_until then
			continue
		end

		const cdx = item.Position.X - center.X
		const cdz = item.Position.Z - center.Z
		if cdx * cdx + cdz * cdz > LOOT_RADIUS * LOOT_RADIUS then
			continue
		end

		const dx = item.Position.X - root_pos.X
		const dz = item.Position.Z - root_pos.Z
		const dist_sq = dx * dx + dz * dz
		if dist_sq < best_dist then
			best = item
			best_dist = dist_sq
		end
	end

	return best
end

const function collect_loot(center: Vector3)
	const console = assert(State.Console)
	console.Status(true, "Collecting Coconut Crab loot")

	const start = os.clock()
	local last_loot = start
	const skip: { [Instance]: number } = {}

	while StateConfig.autofarm and StateConfig.crab and not Context.Cancelled and State.Humanoid.Health > 0 and os.clock() - start < 15 do
		const token = find_nearest_loot(center, skip)
		if token then
			last_loot = os.clock()
			const root_pos = State.Root.Position
			const dx = token.Position.X - root_pos.X
			const dz = token.Position.Z - root_pos.Z
			const dist = math.sqrt(dx * dx + dz * dz)

			if dist <= 4 then
				skip[token] = os.clock() + 1.5
			else
				State.Humanoid:Move(Vector3.new(dx / dist, 0, dz / dist), false)
			end
		else
			State.Humanoid:Move(Vector3.zero, false)
			if os.clock() - last_loot > 2.0 then
				break
			end
		end

		RunService.PreRender:Wait()
	end

	State.Humanoid:Move(Vector3.zero, false)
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

Manager.Add("crab", function(context)
	if not StateConfig.autofarm or not StateConfig.crab then
		Manager.EnabledTasks.crab = nil
		Manager.EnabledTasks.avoidcrab = nil
		return true
	end

	if not find_crab() and (os.clock() < retry_at or not Remotes.IsMobReady("CoconutCrab")) then
		return true
	end

	if StateConfig.baby_love and not Remotes.GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, "Killing Coconut Crab")
	Field.Set(COCONUT_FIELD, true)

	if Field.Find(State.Root.Position) ~= COCONUT_FIELD then
		if not Movement.GummyLeave() then
			retry_at = os.clock() + FAIL_RETRY
			return false
		end

		const target_pos = assert(State.FieldPosition) + Vector3.new(0, 0, -10)
		Pathfind(target_pos, COCONUT_FIELD)
		if Context.Cancelled or not StateConfig.autofarm or not StateConfig.crab then
			return false
		end

		if Field.Find(State.Root.Position) ~= COCONUT_FIELD then
			State.Humanoid:MoveTo(target_pos)
			const walk_end = os.clock() + 4
			while
				Field.Find(State.Root.Position) ~= COCONUT_FIELD
				and StateConfig.autofarm
				and StateConfig.crab
				and not Context.Cancelled
				and os.clock() < walk_end
			do
				RunService.Heartbeat:Wait()
			end
		end
	end

	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.crab then
		return false
	end

	local crab = find_crab()
	const wait_end = os.clock() + 6
	while not crab and StateConfig.autofarm and StateConfig.crab and not Context.Cancelled and os.clock() < wait_end do
		crab = find_crab()
		if not crab then
			RunService.Heartbeat:Wait()
		end
	end

	if not crab then
		if StateConfig.autofarm and StateConfig.crab then
			console.Status(true, "Coconut Crab did not spawn (retrying in 30s)")
			retry_at = os.clock() + FAIL_RETRY
		end
		return true
	end

	console.Status(true, "Coconut Crab engaged — dodging")

	if crab and crab.Parent then
		Items.CocoCrab = crab
	end
	const stingers = if StateConfig.stingers then StateConfig.stingers_wl["Coconut Crab"] else nil
	const starsaw = if StateConfig.starsaw then StateConfig.starsaw_wl["Coconut Crab"] else nil
	const field_center = State.FieldPosition or State.Root.Position
	const claw_parts: { BasePart } = {}
	for _, desc in crab:GetDescendants() do
		if desc:IsA("BasePart") then
			const name = string.lower(desc.Name)
			if string.find(name, "claw", 1, true) or string.find(name, "pincer", 1, true) or string.find(name, "arm", 1, true) then
				table.insert(claw_parts, desc)
			end
		end
	end

	local last_cancel = 0
	const claw_watch = RunService.Heartbeat:Connect(function()
		if not Manager.EnabledTasks.avoidcrab or not crab.Parent or not StateConfig.autofarm or not StateConfig.crab then
			return
		end
		const now = os.clock()
		if now - last_cancel < 0.25 then
			return
		end

		const rp = State.Root.Position
		for _, claw in claw_parts do
			if claw.Parent then
				const cp = claw.Position
				const dx = cp.X - rp.X
				const dz = cp.Z - rp.Z
				if dx * dx + dz * dz < 22 * 22 then
					last_cancel = now
					Context.Cancelled2 = true
					return
				end
			end
		end
	end)

	Manager.EnabledTasks.avoidcrab = true

	while crab.Parent and State.Humanoid.Health > 0 and StateConfig.autofarm and StateConfig.crab and not Context.Cancelled and RunService.Heartbeat:Wait() do
		if stingers or starsaw or StateConfig.crab_oil then
			Materials(context, {
				Skip = true,
				Stingers = stingers,
				StarSaw = starsaw,
				Oil = StateConfig.crab_oil,
			})
		end

		Farm()
	end

	claw_watch:Disconnect()
	Manager.EnabledTasks.avoidcrab = nil
	if Context.Cancelled or not StateConfig.autofarm or not StateConfig.crab then
		return false
	end

	if State.Humanoid.Health > 0 and not crab.Parent then
		collect_loot(field_center)
	end

	retry_at = os.clock() + KILL_COOLDOWN
	return true
end)

const function refresh()
	retry_at = 0
	const enabled = StateConfig.autofarm and StateConfig.crab
	if not enabled then
		Manager.EnabledTasks.avoidcrab = nil
	end
	Manager.Cancel("crab", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("crab", refresh)
Config.OnChange("autofarm", refresh)
return nil
