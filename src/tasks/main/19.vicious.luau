const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const GetBuffInfo = require("@s/remotes").GetBuffInfo
const Field = require("@s/movement/field")
const Farm = require("@s/tasks").Farm

const function wait_for_baby_love(field: string): boolean
	if not StateConfig.baby_love or GetBuffInfo("Baby Love") then
		return true
	end

	const console = assert(State.Console)
	console.Status(true, `Waiting for Baby Love in {field}`)

	const deadline = os.clock() + 20
	while not Context.Cancelled and not GetBuffInfo("Baby Love") and os.clock() < deadline do
		if StateConfig.baby_love_farm then
			Farm()
		else
			RunService.Heartbeat:Wait()
		end
	end

	return not Context.Cancelled
end

Manager.Add("vicious", function()
	const data = Items.Vicious
	if not StateConfig.vicious or not data or not data.Instance.Parent then
		Manager.EnabledTasks.vicious = nil
		return true
	end

	if data.Lvl < StateConfig.vicious_min or data.Lvl > StateConfig.vicious_max then
		return true
	end

	if StateConfig.vicious_gifted and not data.Gifted then
		return true
	end

	-- TODO: verify exact daily stinger bonus key in ClientStatCache for vicious_daily / vicious_ignore

	const console = assert(State.Console)
	const kind = if data.Gifted then "Gifted Vicious Bee" else "Vicious Bee"
	console.Status(nil, `Killing Lvl {data.Lvl} {kind} in {data.Field}`)

	Field.Set(data.Field, true)
	if not wait_for_baby_love(data.Field) then
		return false
	end

	while data.Instance.Parent and not Context.Cancelled and RunService.Heartbeat:Wait() do
		Farm()
	end

	if Context.Cancelled then
		return false
	end

	return true
end)

const function refresh()
	const enabled = StateConfig.vicious and Items.Vicious ~= nil
	Manager.Cancel("vicious", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("vicious", refresh)
Config.OnChange("autofarm", function(value)
	if value == true and StateConfig.vicious and Items.Vicious ~= nil then
		Manager.EnabledTasks.vicious = true
	end
end)
return nil
