const Manager = require("@s/core/manager")
const State = require("@s/state")
const Context = State.Context

const Config = require("@s/core/config")
const StateConfig = Config.State

const Field = require("@s/movement/field")
const Equip = require("@s/features/equipment").Equip
const RbcToggle = require("@s/listeners/events/rbc")

const function pick_rbc_field(): string
	const configured = StateConfig.rbc_best_blue_field
	if configured and configured ~= "" and Field.FieldNames[configured] then
		return configured
	end
	return StateConfig.field
end

Manager.Add("rbc", function()
	if not StateConfig.rbc_enabled then
		Manager.EnabledTasks.rbc = nil
		return true
	end

	const field = pick_rbc_field()
	if field and field ~= State.FieldName then
		Field.Set(field, true, true)
	end

	if StateConfig.rbc_mask then
		const mask = StateConfig.rbc_blue_mask
		if mask and not State.Character:FindFirstChild(mask) then
			Equip(mask)
		end
	end

	const console = assert(State.Console)
	console.Status(true, `RBC active — farming {field}`)
	Context.SkipMask = StateConfig.rbc_mask or nil
	return "farm"
end)

const function refresh()
	RbcToggle(StateConfig.rbc_enabled)
	if not StateConfig.rbc_enabled then
		Manager.EnabledTasks.rbc = nil
	end
end

refresh()
Config.OnChange("rbc_enabled", refresh)
return nil
