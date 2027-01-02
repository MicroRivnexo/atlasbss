const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const Remotes = require("@s/remotes")
const Field = require("@s/movement/field")
const Farm = require("@s/tasks").Farm

const DEGRADED_DAILY_KILLS = 4
local daily_kills = 0
local last_day = os.date("!*t").yday
local next_vial_check = 0

const function reset_daily_if_needed()
	const today = os.date("!*t").yday
	if today ~= last_day then
		daily_kills = 0
		last_day = today
	end
end

const function pick_windy(): (Instance?, BasePart?, string?, number)
	for instance in Items.WindyMob do
		if not instance.Parent then
			Items.WindyMob[instance] = nil
			continue
		end

		const lvl = tonumber(string.match(instance.Name, "%d+")) or 1
		if lvl < StateConfig.windy_min or lvl > StateConfig.windy_max then
			continue
		end

		const root = instance:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			continue
		end

		const field = Field.Find(root.Position)
		if field then
			return instance, root, field, lvl
		end
	end

	return nil, nil, nil, 0
end

const function maybe_donate_cloud_vial()
	if
		not StateConfig.vials_donate
		or not State.Active
		or not StateConfig.autofarm
		or Context.Cancelled
		or State.Humanoid.Health <= 0
		or os.clock() < next_vial_check
	then
		return
	end

	next_vial_check = os.clock() + 30
	const data = Remotes.Cache()
	if type(data) ~= "table" or type(data.SystemTimes) ~= "table" or type(data.Eggs) ~= "table" then
		return
	end
	const last = data.SystemTimes.WindShrine
	if type(last) == "number" and workspace:GetServerTimeNow() - last < 3600 then
		return
	end

	const vials = data.Eggs.CloudVial or 0
	if vials < StateConfig.vials_min or vials < 1 then
		return
	end

	const console = assert(State.Console)
	console.Status(nil, "Donating Cloud Vial to Wind Shrine")
	Remotes.Event.WindShrineDonation("CloudVial", 1)
	Remotes.Event.WindShrineTrigger()
end

Manager.Add("windy", function()
	reset_daily_if_needed()
	maybe_donate_cloud_vial()

	if not StateConfig.windy then
		if not StateConfig.vials_donate then
			Manager.EnabledTasks.windy = nil
		end
		return true
	end

	if daily_kills >= StateConfig.windy_max_kills then
		return true
	end

	if StateConfig.windy_degrade and daily_kills >= DEGRADED_DAILY_KILLS then
		return true
	end

	const instance, root, field, lvl = pick_windy()
	if not instance or not root or not field then
		return true
	end

	const console = assert(State.Console)
	console.Status(nil, `Killing Lvl {lvl} Windy Bee in {field}`)
	Field.Set(field, true)

	while
		instance.Parent
		and root.Parent
		and StateConfig.autofarm
		and StateConfig.windy
		and not Context.Cancelled
		and RunService.Heartbeat:Wait()
	do
		const current_field = Field.Find(root.Position)
		if current_field and current_field ~= State.FieldName then
			Field.Set(current_field, true)
		end

		Farm()
	end

	if not instance.Parent and not Context.Cancelled then
		daily_kills += 1
	end

	return not Context.Cancelled
end)

const function refresh()
	const enabled = StateConfig.windy or StateConfig.vials_donate
	Manager.Cancel("windy", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("windy", refresh)
Config.OnChange("vials_donate", refresh)
return nil
