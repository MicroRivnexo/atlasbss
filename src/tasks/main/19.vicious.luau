const Types = require("@s/types")
const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State
const Items = require("@s/listeners/state").Items

const RunService = require("@s/services").RunService
const Remotes = require("@s/remotes")
const GetBuffInfo = Remotes.GetBuffInfo
const Field = require("@s/movement/field")
const FieldAvailable = require("@s/features/field_available")
const Farm = require("@s/tasks").Farm

const DAILY_COOLDOWN = 24 * 3600

const function is_daily_ready(now: number): boolean
	const cache = Remotes.Cache() :: any
	const sys = if type(cache) == "table" and type(cache.SystemTimes) == "table" then cache.SystemTimes else nil
	const last = if sys then sys.DailyVStingers else nil
	return type(last) ~= "number" or now - last > DAILY_COOLDOWN
end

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
	if not StateConfig.autofarm or not StateConfig.vicious or not data or not data.Instance.Parent then
		Manager.EnabledTasks.vicious = nil
		return true
	end

	if data.Lvl < StateConfig.vicious_min or data.Lvl > StateConfig.vicious_max then
		return true
	end

	if StateConfig.vicious_gifted and not data.Gifted then
		return true
	end

	if not FieldAvailable(data.Field) then
		return true
	end

	const now = workspace:GetServerTimeNow()
	if StateConfig.vicious_daily and not is_daily_ready(now) then
		if not (StateConfig.vicious_ignore and data.Gifted) then
			return true
		end
	end

	const console = assert(State.Console)
	const kind = if data.Gifted then "Gifted Vicious Bee" else "Vicious Bee"
	console.Status(nil, `Killing Lvl {data.Lvl} {kind} in {data.Field}`)

	Field.Set(data.Field, true)
	if not wait_for_baby_love(data.Field) then
		return false
	end

	const field_y = assert(State.FieldPosition).Y
	const options: Types.Context = {
		Range = 30,
		SkipMask = true,
		SkipMats = true,
		SkipConvert = true,
		SkipSprinklers = true,
		SkipAvoidMobs = true,
		SkipStatus = true,
	}

	while data.Instance.Parent and StateConfig.autofarm and not Context.Cancelled and RunService.Heartbeat:Wait() do
		const pos = data.Root.Position
		options.Origin = Vector3.new(pos.X, field_y, pos.Z)
		Farm(options)
	end

	if Context.Cancelled then
		return false
	end

	return true
end)

const function refresh()
	const enabled = StateConfig.autofarm and StateConfig.vicious and Items.Vicious ~= nil
	Manager.Cancel("vicious", enabled, State.Task1, "Cancelled", true)
end

refresh()
Config.OnChange("vicious", refresh)
Config.OnChange("autofarm", refresh)
return nil
