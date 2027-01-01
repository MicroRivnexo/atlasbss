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

const FIELD_LOCK_SECONDS = 8

local locked_field: string?
local locked_until = 0

const function pick_field(): string?
	const current_field = State.FieldName
	const now = os.clock()

	local locked_has_coconut = false
	local locked_points = -1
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
		if field == locked_field then
			locked_has_coconut = true
			if points > locked_points then
				locked_points = points
			end
		end

		if
			not best_field
			or points > best_points
			or (points == best_points and field == current_field and best_field ~= current_field)
			or (
				points == best_points
				and (field == current_field) == (best_field == current_field)
				and (data.End < best_end or (data.End == best_end and field < best_field))
			)
		then
			best_field = field
			best_points = points
			best_end = data.End
		end
	end

	-- Keep the current target field sticky to prevent ping-ponging when multiple players spawn combo coconuts
	if locked_field and locked_has_coconut then
		if now < locked_until or best_points <= locked_points then
			return locked_field
		end
	end

	if best_field and best_field ~= locked_field then
		locked_field = best_field
		locked_until = now + FIELD_LOCK_SECONDS
	elseif not best_field then
		locked_field = nil
		locked_until = 0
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
	const now = os.clock()
	local has_live = false
	for pos, data in Bucket do
		if data.End > now then
			has_live = true
		else
			Bucket[pos] = nil
		end
	end

	const enabled = StateConfig.combo and StateConfig.combo_field and has_live
	if StateConfig.combo and has_live then
		Manager.EnabledTasks.combo = true
	elseif not StateConfig.combo then
		Manager.EnabledTasks.combo = nil
	end
	Manager.Cancel("combococonutfield", enabled, State.Task1, "Cancelled", true)
end

Config.OnChange("combo", refresh)
Config.OnChange("combo_field", refresh)
return nil
