const Manager = require("@s/core/manager")
const State = require("@s/state")

const Config = require("@s/core/config")
const StateConfig = Config.State
const Bucket = require("@s/listeners/state").Items.ComboCoconut

const Field = require("@s/movement/field")
const GetField = require("@s/tasks/farm/get_field")
const GetBuffInfo = require("@s/remotes").GetBuffInfo

const function has_target_combo(): boolean
	if StateConfig.combo_amount >= 100 then
		return false
	end

	const started, combo = GetBuffInfo("Coconut Combo")
	return started ~= nil
		and combo ~= nil
		and workspace:GetServerTimeNow() - started < 10
		and combo >= StateConfig.combo_amount
end

const function pick_field(): string?
	const current_field = State.FieldName
	const now = os.clock()

	local best_field: string?
	local best_points = -1
	local best_end = math.huge

	for pos, data in Bucket do
		if data.End <= now then
			Bucket[pos] = nil
			continue
		end

		const field = GetField(pos, data, Bucket, pos)
		if not field then
			continue
		end

		const points = data.Points or 0
		if
			not best_field
			or points > best_points
			or (points == best_points and field == current_field and best_field ~= current_field)
			or (points == best_points and field == best_field and data.End < best_end)
		then
			best_field = field
			best_points = points
			best_end = data.End
		end
	end

	return best_field
end

Manager.Add("combococonutfield", function()
	if not StateConfig.combo or not StateConfig.combo_field or not next(Bucket) then
		Manager.EnabledTasks.combococonutfield = nil
		return true
	end

	if has_target_combo() then
		Manager.EnabledTasks.combococonutfield = nil
		return true
	end

	const field = pick_field()
	if not field then
		Manager.EnabledTasks.combococonutfield = nil
		return true
	end

	if field ~= State.FieldName then
		Field.Set(field, true)
	end

	const console = assert(State.Console)
	console.Status(true, `Catching combo coconut in {field}`)
	return "farm"
end)

const function refresh()
	const enabled = StateConfig.combo and StateConfig.combo_field and next(Bucket) ~= nil
	Manager.Cancel("combococonutfield", enabled, State.Task1, "Cancelled", true)
end

Config.OnChange("combo", refresh)
Config.OnChange("combo_field", refresh)
return nil
